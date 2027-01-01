---------------------------------------------------------------------------
-- GHDL VHPIDIRECT testbench for SNES cputest-full.sfc / cputest-basic.sfc
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_snes_cputest is
end entity tb_snes_cputest;

architecture sim of tb_snes_cputest is

	function snes_init return integer;
	attribute foreign of snes_init : function is "VHPIDIRECT snes_init";

	function snes_bus(
		addr    : integer;
		q       : integer;
		rwb     : integer;
		vda     : integer;
		vpa     : integer;
		stopped : integer
	) return integer;
	attribute foreign of snes_bus : function is "VHPIDIRECT snes_bus";

	function snes_is_done return integer;
	attribute foreign of snes_is_done : function is "VHPIDIRECT snes_is_done";

	function snes_finish return integer;
	attribute foreign of snes_finish : function is "VHPIDIRECT snes_finish";

	function snes_init return integer is begin assert false severity failure; return 0; end;
	function snes_bus(
		addr    : integer;
		q       : integer;
		rwb     : integer;
		vda     : integer;
		vpa     : integer;
		stopped : integer
	) return integer is begin assert false severity failure; return 0; end;
	function snes_is_done return integer is begin assert false severity failure; return 0; end;
	function snes_finish return integer is begin assert false severity failure; return 0; end;

	function sl2int(s : std_logic) return integer is
	begin
		if s = '1' then return 1; else return 0; end if;
	end function;

	signal clk     : std_logic := '0';
	signal reset_n : std_logic := '0';
	signal d       : std_logic_vector(7 downto 0) := X"EA";
	signal q       : std_logic_vector(7 downto 0);
	signal addr    : std_logic_vector(23 downto 0);
	signal rwb     : std_logic;
	signal vda     : std_logic;
	signal vpa     : std_logic;
	signal stopped : std_logic;

begin

	dut : entity work.cpu_65816
		generic map (
			enable_abort     => false,
			enable_test_load => false
		)
		port map (
			clk     => clk,
			reset_n => reset_n,
			enable  => '1',
			rdy_in  => '1',
			irq_n   => '1',
			nmi_n   => '1',
			abort_n => '1',
			d       => d,
			q       => q,
			addr    => addr,
			rwb     => rwb,
			vda     => vda,
			vpa     => vpa,
			stopped => stopped
		);

	stim : process
		variable ok    : integer;
		variable rd    : integer;
		variable fails : integer;
	begin
		ok := snes_init;
		assert ok /= 0 report "snes_init failed" severity failure;

		reset_n <= '0';
		wait for 10 ns;
		clk <= '1'; wait for 5 ns; clk <= '0'; wait for 5 ns;
		reset_n <= '1';

		while snes_is_done = 0 loop
			rd := snes_bus(
				to_integer(unsigned(addr)),
				to_integer(unsigned(q)),
				sl2int(rwb),
				sl2int(vda),
				sl2int(vpa),
				sl2int(stopped)
			);
			d <= std_logic_vector(to_unsigned(rd, 8));
			wait for 1 ns;
			clk <= '1'; wait for 5 ns;
			clk <= '0'; wait for 4 ns;
		end loop;

		fails := snes_finish;
		assert fails = 0 report "SNES cputest reported failures" severity failure;
		wait;
	end process;

end architecture sim;
