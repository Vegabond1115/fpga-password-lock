library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.finish;

entity tb_electronic_password_lock is
end entity;

architecture bench of tb_electronic_password_lock is
    constant period : time := 20 ns;
    constant filter_ticks : positive := 3;
    constant key_ticks : positive := 2 + filter_ticks + 1; -- sync, debounce, consume
    constant result_ticks : positive := 32;
    constant lock_ticks : positive := 96;
    signal clk, rst_n, unlock : std_logic := '0';
    signal enter_n, mode_n : std_logic := '1';
    signal switches : std_logic_vector(9 downto 0) := (others => '0');

    subtype segments is std_logic_vector(6 downto 0);
    type display is array (5 downto 0) of segments;
    signal hex : display;
    constant blank : segments := "1111111";
    constant dash : segments := "0111111";
    constant idle : display := (others => blank);
    constant passed : display := (blank, blank, "0001100", "0001000", "0010010", "0010010");
    constant failed : display := (blank, blank, "0001110", "0001000", "1111001", "1000111");
    constant saved : display := (blank, blank, blank, blank, "1000001", "0001100");
    constant blocked : display := (blank, blank, blank, "1000111", "1000000", "1000110");
    constant old_prompt : display := (5 => "0100011", others => blank);
    constant new_prompt : display := (5 => "0101011", others => blank);

    function one_hot(d : natural) return std_logic_vector is
    begin
        return std_logic_vector(to_unsigned(2 ** (9 - d), 10));
    end function;
begin
    clk <= not clk after period / 2;
    dut : entity work.electronic_password_lock
        generic map (filter_ticks, result_ticks, lock_ticks)
        port map (clk, rst_n, enter_n, mode_n, switches, unlock,
                  hex(0), hex(1), hex(2), hex(3), hex(4), hex(5));

    watchdog : process
    begin
        wait for 2 ms;
        assert false report "Bench timeout" severity failure;
    end process;

    stimulus : process
        procedure ticks(n : natural) is
        begin
            for i in 1 to n loop wait until falling_edge(clk); end loop;
        end procedure;

        procedure expect(panel : display; led : std_logic := '0') is
        begin
            assert unlock = led report "Unexpected unlock LED" severity failure;
            for i in hex'range loop
                assert hex(i) = panel(i)
                    report "Unexpected HEX" & integer'image(i) & " segments" severity failure;
            end loop;
        end procedure;

        procedure restart is
        begin
            rst_n <= '0';
            wait for 2 ns;
            expect(idle);
            ticks(2);
            rst_n <= '1';
            ticks(2 + key_ticks);
            expect(idle);
        end procedure;

        procedure press(signal key_n : out std_logic) is
        begin
            key_n <= '0';
            ticks(key_ticks);
            key_n <= '1';
            ticks(key_ticks);
        end procedure;

        procedure send_digit(d : natural) is
        begin
            switches <= one_hot(d);
            ticks(key_ticks);
            press(enter_n);
        end procedure;

        procedure send_code(code : string) is
        begin
            for i in code'range loop
                send_digit(character'pos(code(i)) - character'pos('0'));
            end loop;
        end procedure;

        -- The last press has already spent key_ticks cycles in the result.
        procedure check_result(panel : display; led : std_logic := '0';
                               duration : positive := result_ticks) is
        begin
            expect(panel, led);
            for i in key_ticks + 1 to duration - 1 loop
                ticks(1);
                expect(panel, led);
            end loop;
            ticks(1);
            expect(idle);
        end procedure;

        variable invalid_count : natural := 0;
        variable mask : display;
    begin
        report "01 | Masked entry and exact unlock pulse";
        restart;
        mask := idle;
        for d in 1 to 5 loop
            send_digit(d);
            mask(d - 1) := dash;
            expect(mask);
        end loop;
        send_digit(6);
        check_result(passed, '1');

        report "02 | Last digit mismatch and successful retry";
        send_code("123455");
        check_result(failed);
        send_code("123456");
        check_result(passed, '1');

        report "03 | Press bounce, held key and release bounce";
        switches <= one_hot(1);
        ticks(key_ticks);
        enter_n <= '0'; ticks(2);
        enter_n <= '1'; ticks(key_ticks);
        expect(idle);
        enter_n <= '0'; ticks(3 * key_ticks);
        enter_n <= '1'; ticks(2);
        enter_n <= '0'; ticks(key_ticks);
        enter_n <= '1'; ticks(key_ticks);
        expect((0 => dash, others => blank));
        press(mode_n);
        expect((0 => dash, others => blank));
        send_code("23456");
        check_result(passed, '1');

        report "04 | Held key across reset and unstable switch bus";
        enter_n <= '0';
        restart;
        ticks(2 * key_ticks);
        expect(idle);
        enter_n <= '1'; ticks(key_ticks);
        enter_n <= '0'; ticks(2);
        switches <= one_hot(2); ticks(key_ticks);
        enter_n <= '1'; ticks(key_ticks);
        expect(idle);

        report "05 | Wrong old code, authenticated update, leading zero and repeat digits";
        press(mode_n);
        expect(old_prompt);
        send_code("000000");
        check_result(failed);
        press(mode_n);
        send_code("123456");
        expect(new_prompt);
        send_code("009878");
        check_result(saved);
        send_code("123456");
        check_result(failed);
        send_code("009878");
        check_result(passed, '1');

        report "06 | Shared failure budget, ignored inputs and exact lockout expiry";
        send_code("000000");
        check_result(failed);
        press(mode_n);
        send_code("000000");
        check_result(failed);
        send_code("000000");
        expect(blocked);
        press(mode_n);
        press(enter_n);
        expect(blocked);
        ticks(lock_ticks - 5 * key_ticks - 1);
        expect(blocked);
        ticks(1);
        expect(idle);
        send_code("000000");
        check_result(failed);
        send_code("009878");
        check_result(passed, '1');

        report "07 | Asynchronous reset during grant and partial update";
        send_code("009878");
        expect(passed, '1');
        restart;
        press(mode_n);
        send_code("123456");
        expect(new_prompt);
        send_code("012");
        restart;
        send_code("123456");
        check_result(passed, '1');

        report "08 | All 1,014 invalid binary switch words";
        for word in 0 to 1023 loop
            if word = 0 or (to_unsigned(word, 10) and to_unsigned(word - 1, 10)) /= 0 then
                switches <= std_logic_vector(to_unsigned(word, 10));
                ticks(key_ticks);
                press(enter_n);
                expect(idle);
                invalid_count := invalid_count + 1;
            end if;
        end loop;
        assert invalid_count = 1014 severity failure;
        report "All eight scenarios passed";
        finish;
    end process;
end architecture;
