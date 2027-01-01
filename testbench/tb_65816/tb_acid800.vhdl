---------------------------------------------------------------------------
-- GHDL VHPIDIRECT testbench for Avery Lee's Acid800 standalone CPU tests
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_acid800 is
end entity tb_acid800;

architecture sim of tb_acid800 is

	function acid_init return integer;
	attribute foreign of acid_init : function is "VHPIDIRECT acid_init";

	function acid_bus(
		addr    : integer;
		q       : integer;
		rwb     : integer;
		vda     : integer;
		vpa     : integer;
		y_reg   : integer;
		stopped : integer
	) return integer;
	attribute foreign of acid_bus : function is "VHPIDIRECT acid_bus";

	function acid_get_pin(which : integer) return integer;
	attribute foreign of acid_get_pin : function is "VHPIDIRECT acid_get_pin";

	function acid_is_done return integer;
	attribute foreign of acid_is_done : function is "VHPIDIRECT acid_is_done";

	function acid_finish return integer;
	attribute foreign of acid_finish : function is "VHPIDIRECT acid_finish";

	function acid_init return integer is begin assert false severity failure; return 0; end;
	function acid_bus(
		addr    : integer;
		q       : integer;
		rwb     : integer;
		vda     : integer;
		vpa     : integer;
		y_reg   : integer;
		stopped : integer
	) return integer is begin assert false severity failure; return 0; end;
	function acid_get_pin(which : integer) return integer is begin assert false severity failure; return 1; end;
	function acid_is_done return integer is begin assert false severity failure; return 0; end;
	function acid_finish return integer is begin assert false severity failure; return 0; end;

	function sl2int(s : std_logic) return integer is
	begin
		if s = '1' then return 1; else return 0; end if;
	end function;

	function int2sl(v : integer) return std_logic is
	begin
		if v /= 0 then return '1'; else return '0'; end if;
	end function;

	signal clk     : std_logic := '0';
	signal reset_n : std_logic := '0';
	signal rdy_in  : std_logic := '1';
	signal irq_n   : std_logic := '1';
	signal nmi_n   : std_logic := '1';
	signal d       : std_logic_vector(7 downto 0) := X"EA";
	signal q       : std_logic_vector(7 downto 0);
	signal addr    : std_logic_vector(23 downto 0);
	signal rwb     : std_logic;
	signal vda     : std_logic;
	signal vpa     : std_logic;
	signal stopped : std_logic;
	signal dbg_y   : std_logic_vector(15 downto 0);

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
			rdy_in  => rdy_in,
			irq_n   => irq_n,
			nmi_n   => nmi_n,
			abort_n => '1',
			d       => d,
			q       => q,
			addr    => addr,
			rwb     => rwb,
			vda     => vda,
			vpa     => vpa,
			stopped => stopped,
			debug_y => dbg_y
		);

	stim : process
		variable ok : integer;
		variable rd : integer;
		variable rc : integer;
	begin
		ok := acid_init;
		assert ok /= 0 report "acid_init failed" severity failure;

		reset_n <= '0';
		wait for 10 ns;
		clk <= '1'; wait for 5 ns; clk <= '0'; wait for 5 ns;
		reset_n <= '1';

		while acid_is_done = 0 loop
			rd := acid_bus(
				to_integer(unsigned(addr)),
				to_integer(unsigned(q)),
				sl2int(rwb),
				sl2int(vda),
				sl2int(vpa),
				to_integer(unsigned(dbg_y)),
				sl2int(stopped)
			);
			d      <= std_logic_vector(to_unsigned(rd, 8));
			irq_n  <= int2sl(acid_get_pin(0));
			nmi_n  <= int2sl(acid_get_pin(1));
			rdy_in <= int2sl(acid_get_pin(2));
			wait for 1 ns;
			clk <= '1'; wait for 5 ns;
			clk <= '0'; wait for 4 ns;
		end loop;

		rc := acid_finish;
		assert rc = 0 report "Acid800 test FAILED" severity failure;
		wait;
	end process;

end architecture sim;
