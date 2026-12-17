library ieee;
use ieee.std_logic_1164.all;

-- Both edges must settle before the next press is possible.
entity button_press is
    generic (stable_cycles : positive);
    port (
        clk, reset, key_n : in std_logic;
        pressed : out std_logic
    );
end entity;

architecture rtl of button_press is
    -- Start in the pressed state so a key held through reset cannot trigger.
    signal meta_n, sync_n, stable_n : std_logic := '0';
    signal samples : natural range 0 to stable_cycles - 1 := 0;
begin
    process (clk, reset)
    begin
        if reset = '1' then
            meta_n <= '0';
            sync_n <= '0';
            stable_n <= '0';
            samples <= 0;
            pressed <= '0';
        elsif rising_edge(clk) then
            meta_n <= key_n;
            sync_n <= meta_n;
            pressed <= '0';
            if sync_n = stable_n then
                samples <= 0;
            elsif samples = stable_cycles - 1 then
                stable_n <= sync_n;
                samples <= 0;
                pressed <= not sync_n;
            else
                samples <= samples + 1;
            end if;
        end if;
    end process;
end architecture;
