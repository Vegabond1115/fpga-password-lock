library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity electronic_password_lock is
    generic (
        debounce_cycles : positive := 500_000;     -- 10 ms at 50 MHz
        result_cycles   : positive := 50_000_000;  -- 1 s
        lockout_cycles  : positive := 500_000_000  -- 10 s
    );
    port (
        clk, rst_n, enter_btn_n, mode_btn_n : in std_logic;
        sw_digit : in std_logic_vector(9 downto 0);
        unlock : out std_logic;
        hex0, hex1, hex2, hex3, hex4, hex5 : out std_logic_vector(6 downto 0)
    );
end entity;

architecture rtl of electronic_password_lock is
    type state_t is (normal, verify_old, input_new, granted, denied, updated, locked);
    subtype code_t is unsigned(23 downto 0);
    constant initial_code : code_t := x"123456";
    signal state : state_t := normal;
    signal stored : code_t := initial_code;
    signal entry : code_t := (others => '0');
    signal digits : natural range 0 to 5 := 0;
    signal failures : natural range 0 to 2 := 0;

    function maximum(a, b : positive) return positive is
    begin
        if a > b then return a; end if;
        return b;
    end function;

    signal remaining : natural range 0 to maximum(result_cycles, lockout_cycles) - 1 := 0;
    signal reset_pipe : std_logic_vector(1 downto 0) := "11";
    signal reset, enter_event, mode_event : std_logic;
    signal sw_meta, sw_sync, sw_prev : std_logic_vector(9 downto 0) := (others => '0');
    signal stable_count : natural range 0 to debounce_cycles := 0;

    -- The leftmost switch selects zero. Ten is the invalid-input sentinel.
    function decode(sw : std_logic_vector(9 downto 0)) return natural is
        variable pattern : std_logic_vector(9 downto 0);
    begin
        for d in 0 to 9 loop
            pattern := (others => '0');
            pattern(9 - d) := '1';
            if sw = pattern then return d; end if;
        end loop;
        return 10;
    end function;

    subtype segments_t is std_logic_vector(6 downto 0);
    type panel_t is array (5 downto 0) of segments_t;
    -- Active-low segments, g through a.
    function glyph(c : character) return segments_t is
    begin
        case c is
            when '-' => return "0111111";
            when 'o' => return "0100011";
            when 'n' => return "0101011";
            when 'P' => return "0001100";
            when 'A' => return "0001000";
            when 'S' => return "0010010";
            when 'F' => return "0001110";
            when 'I' => return "1111001";
            when 'L' => return "1000111";
            when 'U' => return "1000001";
            when 'O' => return "1000000";
            when 'C' => return "1000110";
            when others => return "1111111";
        end case;
    end function;
begin
    -- Assert immediately, release on a clock edge after two stages.
    process (clk, rst_n)
    begin
        if rst_n = '0' then
            reset_pipe <= "11";
        elsif rising_edge(clk) then
            reset_pipe <= reset_pipe(0) & '0';
        end if;
    end process;
    reset <= reset_pipe(1);

    enter_key : entity work.button_press
        generic map (debounce_cycles)
        port map (clk, reset, enter_btn_n, enter_event);
    mode_key : entity work.button_press
        generic map (debounce_cycles)
        port map (clk, reset, mode_btn_n, mode_event);

    -- Require a quiet window on the entire bus, including the sampling edge.
    process (clk, reset)
    begin
        if reset = '1' then
            sw_meta <= (others => '0');
            sw_sync <= (others => '0');
            sw_prev <= (others => '0');
            stable_count <= 0;
        elsif rising_edge(clk) then
            sw_meta <= sw_digit;
            sw_sync <= sw_meta;
            sw_prev <= sw_sync;
            if sw_prev /= sw_sync then
                stable_count <= 0;
            elsif stable_count < debounce_cycles then
                stable_count <= stable_count + 1;
            end if;
        end if;
    end process;

    process (clk, reset)
        variable digit : natural range 0 to 10;
        variable candidate : code_t;
    begin
        if reset = '1' then
            state <= normal;
            stored <= initial_code;
            entry <= (others => '0');
            digits <= 0;
            failures <= 0;
            remaining <= 0;
            unlock <= '0';
        elsif rising_edge(clk) then
            case state is
                when normal | verify_old | input_new =>
                    digit := decode(sw_sync);
                    if state = normal and digits = 0 and mode_event = '1' then
                        state <= verify_old;
                    elsif enter_event = '1' and digit < 10 and
                          sw_sync = sw_prev and stable_count = debounce_cycles then
                        -- Include the current digit before comparing or storing.
                        candidate := entry(19 downto 0) & to_unsigned(digit, 4);
                        if digits < 5 then
                            entry <= candidate;
                            digits <= digits + 1;
                        else
                            entry <= (others => '0');
                            digits <= 0;
                            if state = input_new then
                                stored <= candidate;
                                state <= updated;
                                remaining <= result_cycles - 1;
                            elsif candidate /= stored then
                                if failures = 2 then
                                    state <= locked;
                                    remaining <= lockout_cycles - 1;
                                    failures <= 0;
                                else
                                    failures <= failures + 1;
                                    state <= denied;
                                    remaining <= result_cycles - 1;
                                end if;
                            else
                                failures <= 0;
                                if state = verify_old then
                                    state <= input_new;
                                else
                                    state <= granted;
                                    unlock <= '1';
                                    remaining <= result_cycles - 1;
                                end if;
                            end if;
                        end if;
                    end if;
                when granted | denied | updated | locked =>
                    if remaining = 0 then
                        state <= normal;
                        unlock <= '0';
                    else
                        remaining <= remaining - 1;
                    end if;
            end case;
        end if;
    end process;

    process (state, digits)
        variable panel : panel_t;
    begin
        panel := (others => glyph(' '));
        case state is
            when normal | verify_old | input_new =>
                for i in 0 to 4 loop
                    if i < digits then panel(i) := glyph('-'); end if;
                end loop;
                if state = verify_old then panel(5) := glyph('o'); end if;
                if state = input_new then panel(5) := glyph('n'); end if;
            when granted =>
                panel(3 downto 0) := (glyph('P'), glyph('A'), glyph('S'), glyph('S'));
            when denied =>
                panel(3 downto 0) := (glyph('F'), glyph('A'), glyph('I'), glyph('L'));
            when updated =>
                panel(1 downto 0) := (glyph('U'), glyph('P'));
            when locked =>
                panel(2 downto 0) := (glyph('L'), glyph('O'), glyph('C'));
        end case;
        hex5 <= panel(5);
        hex4 <= panel(4);
        hex3 <= panel(3);
        hex2 <= panel(2);
        hex1 <= panel(1);
        hex0 <= panel(0);
    end process;
end architecture;
