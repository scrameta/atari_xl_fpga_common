library ieee;
use ieee.std_logic_1164.all;
package tb_watch is -- signals inside the core. run.sh adds the assignments to its copy
	signal antic_fetch, antic_ready, old_enable : std_logic;
	signal antic_addr : std_logic_vector(15 downto 0);
	signal antic_data : std_logic_vector(31 downto 0);
end package;
