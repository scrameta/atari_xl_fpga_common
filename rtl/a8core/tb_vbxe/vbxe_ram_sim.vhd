-- Simulation models of the entities in vbxe/vbxe_ram.vhdl, without altera_mf. Only what VBXE uses:
-- port a writes, port b reads. The palettes start as 0 rather than from the mif files.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity vbxe_dpram is
	generic (addr_width : integer := 8; data_width : integer := 8; mem_init_file : string := " ");
	port (
		clock : in std_logic;
		address_a : in std_logic_vector(addr_width-1 downto 0);
		data_a : in std_logic_vector(data_width-1 downto 0) := (others=>'0');
		wren_a : in std_logic := '0';
		address_b : in std_logic_vector(addr_width-1 downto 0) := (others=>'0');
		q_b : out std_logic_vector(data_width-1 downto 0) := (others=>'0')
	);
end vbxe_dpram;

architecture sim of vbxe_dpram is
	type mem_t is array(0 to 2**addr_width-1) of std_logic_vector(data_width-1 downto 0);
	signal mem : mem_t := (others=>(others=>'0'));
begin
	process(clock)
	begin
		if rising_edge(clock) then
			if wren_a='1' then mem(to_integer(unsigned(address_a))) <= data_a; end if;
			q_b <= mem(to_integer(unsigned(address_b)));
		end if;
	end process;
end sim;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity vbxe_dpram_dif is
	generic (addr_width_a, data_width_a, addr_width_b, data_width_b : integer := 8);
	port (
		clock : in std_logic;
		address_a : in std_logic_vector(addr_width_a-1 downto 0);
		data_a : in std_logic_vector(data_width_a-1 downto 0) := (others=>'0');
		wren_a : in std_logic := '0';
		address_b : in std_logic_vector(addr_width_b-1 downto 0) := (others=>'0');
		q_b : out std_logic_vector(data_width_b-1 downto 0) := (others=>'0')
	);
end vbxe_dpram_dif;

architecture sim of vbxe_dpram_dif is
	constant ratio : integer := data_width_b/data_width_a;
	type mem_t is array(0 to 2**addr_width_a-1) of std_logic_vector(data_width_a-1 downto 0);
	signal mem : mem_t := (others=>(others=>'0'));
begin
	process(clock)
	begin
		if rising_edge(clock) then
			if wren_a='1' then mem(to_integer(unsigned(address_a))) <= data_a; end if;
			for i in 0 to ratio-1 loop
				q_b((i+1)*data_width_a-1 downto i*data_width_a) <= mem(to_integer(unsigned(address_b))*ratio+i);
			end loop;
		end if;
	end process;
end sim;
