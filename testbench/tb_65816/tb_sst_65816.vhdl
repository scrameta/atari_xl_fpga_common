---------------------------------------------------------------------------
-- GHDL VHPIDIRECT testbench for SingleStepTests/65816 against cpu_65816
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_sst_65816 is
end entity tb_sst_65816;

architecture sim of tb_sst_65816 is

	function sst_init return integer;
	attribute foreign of sst_init : function is "VHPIDIRECT sst_init";

	function sst_next_test return integer;
	attribute foreign of sst_next_test : function is "VHPIDIRECT sst_next_test";

	function sst_get_init(idx : integer) return integer;
	attribute foreign of sst_get_init : function is "VHPIDIRECT sst_get_init";

	function sst_bus_cycle(
		cyc_idx : integer;
		addr    : integer;
		q       : integer;
		vda     : integer;
		vpa     : integer;
		vpb     : integer;
		rwb     : integer;
		e       : integer;
		m       : integer;
		x       : integer;
		mlb     : integer;
		wait_n  : integer;
		stopped : integer
	) return integer;
	attribute foreign of sst_bus_cycle : function is "VHPIDIRECT sst_bus_cycle";

	function sst_check_final(
		pc       : integer;
		s        : integer;
		p        : integer;
		a        : integer;
		x        : integer;
		y        : integer;
		dbr      : integer;
		d        : integer;
		pbr      : integer;
		e        : integer;
		at_fetch : integer;
		wait_n   : integer;
		stopped  : integer
	) return integer;
	attribute foreign of sst_check_final : function is "VHPIDIRECT sst_check_final";

	function sst_finish return integer;
	attribute foreign of sst_finish : function is "VHPIDIRECT sst_finish";

	function sst_init return integer is begin assert false severity failure; return 0; end;
	function sst_next_test return integer is begin assert false severity failure; return 0; end;
	function sst_get_init(idx : integer) return integer is begin assert false severity failure; return 0; end;
	function sst_bus_cycle(
		cyc_idx : integer;
		addr    : integer;
		q       : integer;
		vda     : integer;
		vpa     : integer;
		vpb     : integer;
		rwb     : integer;
		e       : integer;
		m       : integer;
		x       : integer;
		mlb     : integer;
		wait_n  : integer;
		stopped : integer
	) return integer is begin assert false severity failure; return 0; end;

	function sst_check_final(
		pc       : integer;
		s        : integer;
		p        : integer;
		a        : integer;
		x        : integer;
		y        : integer;
		dbr      : integer;
		d        : integer;
		pbr      : integer;
		e        : integer;
		at_fetch : integer;
		wait_n   : integer;
		stopped  : integer
	) return integer is begin assert false severity failure; return 0; end;
	function sst_finish return integer is begin assert false severity failure; return 0; end;

	function sl2int(s : std_logic) return integer is
	begin
		if s = '1' then return 1; else return 0; end if;
	end function;

	signal clk      : std_logic := '0';
	signal reset_n  : std_logic := '0';
	signal enable   : std_logic := '1';
	signal rdy_in   : std_logic := '1';
	signal irq_n    : std_logic := '1';
	signal nmi_n    : std_logic := '1';
	signal abort_n  : std_logic := '1';

	signal d        : std_logic_vector(7 downto 0) := (others => '0');
	signal q        : std_logic_vector(7 downto 0);
	signal addr     : std_logic_vector(23 downto 0);
	signal rwb      : std_logic;
	signal vda      : std_logic;
	signal vpa      : std_logic;
	signal vpb_n    : std_logic;
	signal mlb_n    : std_logic;
	signal e_out    : std_logic;
	signal m_out    : std_logic;
	signal x_out    : std_logic;
	signal wait_n   : std_logic;
	signal stopped  : std_logic;

	signal debug_pc     : std_logic_vector(15 downto 0);
	signal debug_pbr    : std_logic_vector(7 downto 0);
	signal debug_dbr    : std_logic_vector(7 downto 0);
	signal debug_a      : std_logic_vector(15 downto 0);
	signal debug_x      : std_logic_vector(15 downto 0);
	signal debug_y      : std_logic_vector(15 downto 0);
	signal debug_s      : std_logic_vector(15 downto 0);
	signal debug_d      : std_logic_vector(15 downto 0);
	signal debug_p      : std_logic_vector(7 downto 0);
	signal debug_e      : std_logic;
	signal debug_opcode : std_logic_vector(7 downto 0);

	signal test_load : std_logic := '0';
	signal test_pc   : std_logic_vector(15 downto 0) := (others => '0');
	signal test_pbr  : std_logic_vector(7 downto 0)  := (others => '0');
	signal test_dbr  : std_logic_vector(7 downto 0)  := (others => '0');
	signal test_a    : std_logic_vector(15 downto 0) := (others => '0');
	signal test_x    : std_logic_vector(15 downto 0) := (others => '0');
	signal test_y    : std_logic_vector(15 downto 0) := (others => '0');
	signal test_s    : std_logic_vector(15 downto 0) := (others => '0');
	signal test_d    : std_logic_vector(15 downto 0) := (others => '0');
	signal test_p    : std_logic_vector(7 downto 0)  := (others => '0');
	signal test_e    : std_logic := '1';

begin

	dut : entity work.cpu_65816
		generic map (
			enable_abort     => false,
			enable_test_load => true
		)
		port map (
			clk          => clk,
			reset_n      => reset_n,
			enable       => enable,
			rdy_in       => rdy_in,
			irq_n        => irq_n,
			nmi_n        => nmi_n,
			abort_n      => abort_n,
			d            => d,
			q            => q,
			addr         => addr,
			rwb          => rwb,
			vda          => vda,
			vpa          => vpa,
			vpb_n        => vpb_n,
			mlb_n        => mlb_n,
			e_out        => e_out,
			m_out        => m_out,
			x_out        => x_out,
			wait_n       => wait_n,
			stopped      => stopped,
			debug_pc     => debug_pc,
			debug_pbr    => debug_pbr,
			debug_dbr    => debug_dbr,
			debug_a      => debug_a,
			debug_x      => debug_x,
			debug_y      => debug_y,
			debug_s      => debug_s,
			debug_d      => debug_d,
			debug_p      => debug_p,
			debug_e      => debug_e,
			debug_opcode => debug_opcode,
			test_load    => test_load,
			test_pc      => test_pc,
			test_pbr     => test_pbr,
			test_dbr     => test_dbr,
			test_a       => test_a,
			test_x       => test_x,
			test_y       => test_y,
			test_s       => test_s,
			test_d       => test_d,
			test_p       => test_p,
			test_e       => test_e
		);

	stim : process
		variable nfiles     : integer;
		variable num_cycles : integer;
		variable rd_byte    : integer;
		variable ok         : integer;
		variable rc         : integer;
		variable at_fetch   : integer;
	begin
		nfiles := sst_init;
		assert nfiles > 0 report "No SST files loaded" severity failure;

		reset_n <= '0';
		wait for 10 ns;
		reset_n <= '1';
		wait for 10 ns;

		while sst_next_test /= 0 loop
			-- Inject initial architectural state (puts CPU at cycle 0 opcodeFetch)
			test_pc   <= std_logic_vector(to_unsigned(sst_get_init(0), 16));
			test_s    <= std_logic_vector(to_unsigned(sst_get_init(1), 16));
			test_p    <= std_logic_vector(to_unsigned(sst_get_init(2), 8));
			test_a    <= std_logic_vector(to_unsigned(sst_get_init(3), 16));
			test_x    <= std_logic_vector(to_unsigned(sst_get_init(4), 16));
			test_y    <= std_logic_vector(to_unsigned(sst_get_init(5), 16));
			test_dbr  <= std_logic_vector(to_unsigned(sst_get_init(6), 8));
			test_d    <= std_logic_vector(to_unsigned(sst_get_init(7), 16));
			test_pbr  <= std_logic_vector(to_unsigned(sst_get_init(8), 8));
			if sst_get_init(9) /= 0 then
				test_e <= '1';
			else
				test_e <= '0';
			end if;
			num_cycles := sst_get_init(10);

			test_load <= '1';
			clk <= '1'; wait for 5 ns;
			clk <= '0'; wait for 5 ns;
			test_load <= '0';

			-- Execute each cycle
			for cyc in 0 to num_cycles - 1 loop
				rd_byte := sst_bus_cycle(
					cyc,
					to_integer(unsigned(addr)),
					to_integer(unsigned(q)),
					sl2int(vda),
					sl2int(vpa),
					1 - sl2int(vpb_n), -- active-high 'v' in SingleStepTests
					sl2int(rwb),
					sl2int(e_out),
					sl2int(m_out),
					sl2int(x_out),
					1 - sl2int(mlb_n), -- active-high 'l' in SingleStepTests
					sl2int(wait_n),
					sl2int(stopped)
				);
				d <= std_logic_vector(to_unsigned(rd_byte, 8));
				wait for 1 ns;
				clk <= '1'; wait for 5 ns;
				clk <= '0'; wait for 4 ns;
			end loop;

			if vda = '1' and vpa = '1' then
				at_fetch := 1;
			else
				at_fetch := 0;
			end if;

			ok := sst_check_final(
				to_integer(unsigned(debug_pc)),
				to_integer(unsigned(debug_s)),
				to_integer(unsigned(debug_p)),
				to_integer(unsigned(debug_a)),
				to_integer(unsigned(debug_x)),
				to_integer(unsigned(debug_y)),
				to_integer(unsigned(debug_dbr)),
				to_integer(unsigned(debug_d)),
				to_integer(unsigned(debug_pbr)),
				sl2int(debug_e),
				at_fetch,
				sl2int(wait_n),
				sl2int(stopped)
			);
		end loop;

		rc := sst_finish;
		assert rc = 0 report "SingleStepTests FAILED" severity failure;
		wait;
	end process;

end architecture sim;
