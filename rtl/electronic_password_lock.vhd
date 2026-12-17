library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity electronic_password_lock is
    port(
        clk          : in  std_logic;  -- CLOCK_50
        rst_n        : in  std_logic;  -- active-low button
        enter_btn_n  : in  std_logic;  -- active-low button
        mode_btn_n   : in  std_logic;  -- active-low button
        sw_digit     : in  std_logic_vector(9 downto 0); -- one-hot digit input

        unlock       : out std_logic;

        hex0         : out std_logic_vector(6 downto 0);
        hex1         : out std_logic_vector(6 downto 0);
        hex2         : out std_logic_vector(6 downto 0);
        hex3         : out std_logic_vector(6 downto 0);
        hex4         : out std_logic_vector(6 downto 0);
        hex5         : out std_logic_vector(6 downto 0)
    );
end electronic_password_lock;

architecture rtl of electronic_password_lock is

    type state_type is (
        INPUT_NORMAL,
        CHECK_NORMAL,
        OPEN_STATE,
        ERROR_STATE,
        VERIFY_OLD,
        CHECK_OLD,
        INPUT_NEW,
        SAVE_NEW,
        UPDATE_DONE
    );

    type digit6_array is array (0 to 5) of std_logic_vector(3 downto 0);

    signal current_state : state_type := INPUT_NORMAL;

    -- initial password = 123456
    signal stored_password : digit6_array := (
        "0001", -- 1
        "0010", -- 2
        "0011", -- 3
        "0100", -- 4
        "0101", -- 5
        "0110"  -- 6
    );

    signal input_code : digit6_array := (
        "0000", "0000", "0000", "0000", "0000", "0000"
    );

    signal new_password : digit6_array := (
        "0000", "0000", "0000", "0000", "0000", "0000"
    );

    signal digit_count  : integer range 0 to 6 := 0;
    signal error_count  : integer range 0 to 3 := 0;

    constant RESULT_HOLD_COUNT : integer := 50000000; -- 1 second at 50MHz
    signal hold_count : integer range 0 to RESULT_HOLD_COUNT := 0;

    signal rst          : std_logic;
    signal enter_btn    : std_logic;
    signal mode_btn     : std_logic;

    signal enter_d      : std_logic := '0';
    signal mode_d       : std_logic := '0';
    signal enter_pulse  : std_logic := '0';
    signal mode_pulse   : std_logic := '0';

    signal decoded_digit : std_logic_vector(3 downto 0);
    signal digit_valid   : std_logic;

    signal password_ok     : std_logic;
    signal old_password_ok : std_logic;

    function seg7_off return std_logic_vector is
    begin
        return "1111111";
    end function;

    function seg7_dash return std_logic_vector is
    begin
        return "0111111";
    end function;

    function seg7_char(c : character) return std_logic_vector is
    begin
        case c is
            when '0' => return "1000000";
            when '1' => return "1111001";
            when '2' => return "0100100";
            when '3' => return "0110000";
            when '4' => return "0011001";
            when '5' => return "0010010";
            when '6' => return "0000010";
            when '7' => return "1111000";
            when '8' => return "0000000";
            when '9' => return "0010000";

            when 'A' => return "0001000";
            when 'P' => return "0001100";
            when 'S' => return "0010010";
            when 'F' => return "0001110";
            when 'I' => return "1111001";
            when 'L' => return "1000111";
            when 'U' => return "1000001";
            when others => return "1111111";
        end case;
    end function;

    -- mapping:
    function decode_sw(sw : std_logic_vector(9 downto 0)) return std_logic_vector is
    begin
        if    sw = "1000000000" then return "0000"; -- 0
        elsif sw = "0100000000" then return "0001"; -- 1
        elsif sw = "0010000000" then return "0010"; -- 2
        elsif sw = "0001000000" then return "0011"; -- 3
        elsif sw = "0000100000" then return "0100"; -- 4
        elsif sw = "0000010000" then return "0101"; -- 5
        elsif sw = "0000001000" then return "0110"; -- 6
        elsif sw = "0000000100" then return "0111"; -- 7
        elsif sw = "0000000010" then return "1000"; -- 8
        elsif sw = "0000000001" then return "1001"; -- 9
        else
            return "1111";
        end if;
    end function;

    function sw_is_valid(sw : std_logic_vector(9 downto 0)) return std_logic is
    begin
        if    sw = "1000000000" or
              sw = "0100000000" or
              sw = "0010000000" or
              sw = "0001000000" or
              sw = "0000100000" or
              sw = "0000010000" or
              sw = "0000001000" or
              sw = "0000000100" or
              sw = "0000000010" or
              sw = "0000000001" then
            return '1';
        else
            return '0';
        end if;
    end function;

begin

    rst       <= not rst_n;
    enter_btn <= not enter_btn_n;
    mode_btn  <= not mode_btn_n;

    decoded_digit <= decode_sw(sw_digit);
    digit_valid   <= sw_is_valid(sw_digit);

    process(clk, rst)
    begin
        if rst = '1' then
            enter_d     <= '0';
            mode_d      <= '0';
            enter_pulse <= '0';
            mode_pulse  <= '0';
        elsif rising_edge(clk) then
            enter_pulse <= enter_btn and (not enter_d);
            mode_pulse  <= mode_btn and (not mode_d);
            enter_d     <= enter_btn;
            mode_d      <= mode_btn;
        end if;
    end process;

    password_ok <= '1' when (
        input_code(0) = stored_password(0) and
        input_code(1) = stored_password(1) and
        input_code(2) = stored_password(2) and
        input_code(3) = stored_password(3) and
        input_code(4) = stored_password(4) and
        input_code(5) = stored_password(5)
    ) else '0';

    old_password_ok <= '1' when (
        input_code(0) = stored_password(0) and
        input_code(1) = stored_password(1) and
        input_code(2) = stored_password(2) and
        input_code(3) = stored_password(3) and
        input_code(4) = stored_password(4) and
        input_code(5) = stored_password(5)
    ) else '0';

    process(clk, rst)
    begin
        if rst = '1' then
            current_state <= INPUT_NORMAL;

            stored_password(0) <= "0001";
            stored_password(1) <= "0010";
            stored_password(2) <= "0011";
            stored_password(3) <= "0100";
            stored_password(4) <= "0101";
            stored_password(5) <= "0110";

            input_code(0) <= "0000";
            input_code(1) <= "0000";
            input_code(2) <= "0000";
            input_code(3) <= "0000";
            input_code(4) <= "0000";
            input_code(5) <= "0000";

            new_password(0) <= "0000";
            new_password(1) <= "0000";
            new_password(2) <= "0000";
            new_password(3) <= "0000";
            new_password(4) <= "0000";
            new_password(5) <= "0000";

            digit_count <= 0;
            error_count <= 0;
            hold_count  <= 0;

        elsif rising_edge(clk) then
            case current_state is

                when INPUT_NORMAL =>
                    hold_count <= 0;

                    if mode_pulse = '1' and digit_count = 0 then
                        input_code(0) <= "0000";
                        input_code(1) <= "0000";
                        input_code(2) <= "0000";
                        input_code(3) <= "0000";
                        input_code(4) <= "0000";
                        input_code(5) <= "0000";
                        digit_count   <= 0;
                        current_state <= VERIFY_OLD;

                    elsif enter_pulse = '1' and digit_valid = '1' then
                        input_code(digit_count) <= decoded_digit;

                        if digit_count < 5 then
                            digit_count <= digit_count + 1;
                        else
                            digit_count   <= 6;
                            current_state <= CHECK_NORMAL;
                        end if;
                    end if;

                when CHECK_NORMAL =>
                    digit_count <= 0;

                    if password_ok = '1' then
                        error_count   <= 0;
                        hold_count    <= 0;
                        current_state <= OPEN_STATE;
                    else
                        if error_count < 3 then
                            error_count <= error_count + 1;
                        end if;
                        hold_count    <= 0;
                        current_state <= ERROR_STATE;
                    end if;

                when OPEN_STATE =>
                    if hold_count < RESULT_HOLD_COUNT then
                        hold_count <= hold_count + 1;
                    else
                        input_code(0) <= "0000";
                        input_code(1) <= "0000";
                        input_code(2) <= "0000";
                        input_code(3) <= "0000";
                        input_code(4) <= "0000";
                        input_code(5) <= "0000";
                        digit_count   <= 0;
                        hold_count    <= 0;
                        current_state <= INPUT_NORMAL;
                    end if;

                when ERROR_STATE =>
                    if hold_count < RESULT_HOLD_COUNT then
                        hold_count <= hold_count + 1;
                    else
                        input_code(0) <= "0000";
                        input_code(1) <= "0000";
                        input_code(2) <= "0000";
                        input_code(3) <= "0000";
                        input_code(4) <= "0000";
                        input_code(5) <= "0000";
                        digit_count   <= 0;
                        hold_count    <= 0;
                        current_state <= INPUT_NORMAL;
                    end if;

                when VERIFY_OLD =>
                    hold_count <= 0;

                    if enter_pulse = '1' and digit_valid = '1' then
                        input_code(digit_count) <= decoded_digit;

                        if digit_count < 5 then
                            digit_count <= digit_count + 1;
                        else
                            digit_count   <= 6;
                            current_state <= CHECK_OLD;
                        end if;
                    end if;

                when CHECK_OLD =>
                    digit_count <= 0;

                    if old_password_ok = '1' then
                        input_code(0) <= "0000";
                        input_code(1) <= "0000";
                        input_code(2) <= "0000";
                        input_code(3) <= "0000";
                        input_code(4) <= "0000";
                        input_code(5) <= "0000";
                        current_state <= INPUT_NEW;
                    else
                        hold_count    <= 0;
                        current_state <= ERROR_STATE;
                    end if;

                when INPUT_NEW =>
                    hold_count <= 0;

                    if enter_pulse = '1' and digit_valid = '1' then
                        new_password(digit_count) <= decoded_digit;

                        if digit_count < 5 then
                            digit_count <= digit_count + 1;
                        else
                            digit_count   <= 6;
                            current_state <= SAVE_NEW;
                        end if;
                    end if;

                when SAVE_NEW =>
                    stored_password(0) <= new_password(0);
                    stored_password(1) <= new_password(1);
                    stored_password(2) <= new_password(2);
                    stored_password(3) <= new_password(3);
                    stored_password(4) <= new_password(4);
                    stored_password(5) <= new_password(5);

                    digit_count   <= 0;
                    hold_count    <= 0;
                    current_state <= UPDATE_DONE;

                when UPDATE_DONE =>
                    if hold_count < RESULT_HOLD_COUNT then
                        hold_count <= hold_count + 1;
                    else
                        input_code(0) <= "0000";
                        input_code(1) <= "0000";
                        input_code(2) <= "0000";
                        input_code(3) <= "0000";
                        input_code(4) <= "0000";
                        input_code(5) <= "0000";

                        new_password(0) <= "0000";
                        new_password(1) <= "0000";
                        new_password(2) <= "0000";
                        new_password(3) <= "0000";
                        new_password(4) <= "0000";
                        new_password(5) <= "0000";

                        digit_count   <= 0;
                        hold_count    <= 0;
                        current_state <= INPUT_NORMAL;
                    end if;

            end case;
        end if;
    end process;

    process(current_state)
    begin
        unlock <= '0';
        case current_state is
            when OPEN_STATE =>
                unlock <= '1';
            when others =>
                unlock <= '0';
        end case;
    end process;

    process(current_state, digit_count)
        variable h0, h1, h2, h3, h4, h5 : std_logic_vector(6 downto 0);
        variable shown_count            : integer range 0 to 6;
    begin
        h0 := seg7_off;
        h1 := seg7_off;
        h2 := seg7_off;
        h3 := seg7_off;
        h4 := seg7_off;
        h5 := seg7_off;

        shown_count := 0;

        case current_state is
            when INPUT_NORMAL | VERIFY_OLD | INPUT_NEW =>
                shown_count := digit_count;

            when CHECK_NORMAL | CHECK_OLD | SAVE_NEW =>
                shown_count := 6;

            when OPEN_STATE =>
                h3 := seg7_char('P');
                h2 := seg7_char('A');
                h1 := seg7_char('S');
                h0 := seg7_char('S');

            when ERROR_STATE =>
                h3 := seg7_char('F');
                h2 := seg7_char('A');
                h1 := seg7_char('I');
                h0 := seg7_char('L');

            when UPDATE_DONE =>
                h3 := seg7_char('P');
                h2 := seg7_char('A');
                h1 := seg7_char('S');
                h0 := seg7_char('S');

            when others =>
                null;
        end case;

        if current_state = INPUT_NORMAL or
           current_state = VERIFY_OLD or
           current_state = INPUT_NEW or
           current_state = CHECK_NORMAL or
           current_state = CHECK_OLD or
           current_state = SAVE_NEW then

            if shown_count > 0 then h0 := seg7_dash; end if;
            if shown_count > 1 then h1 := seg7_dash; end if;
            if shown_count > 2 then h2 := seg7_dash; end if;
            if shown_count > 3 then h3 := seg7_dash; end if;
            if shown_count > 4 then h4 := seg7_dash; end if;
            if shown_count > 5 then h5 := seg7_dash; end if;
        end if;

        hex0 <= h0;
        hex1 <= h1;
        hex2 <= h2;
        hex3 <= h3;
        hex4 <= h4;
        hex5 <= h5;
    end process;

end rtl;
