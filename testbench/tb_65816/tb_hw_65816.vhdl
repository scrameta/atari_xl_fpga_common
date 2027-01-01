---------------------------------------------------------------------------
-- Hardware-signal and multi-instruction testbench for cpu_65816:
-- Tests RESET, Native/Emulation mode switching, JSL/RTL, IRQ, NMI,
-- RDY stalling (reads & writes), WAI (I=0 and I=1), STP, and ABORTB rollback.
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_hw_65816 is
end entity tb_hw_65816;

architecture sim of tb_hw_65816 is

	type mem_t is array (0 to 65535) of std_logic_vector(7 downto 0);

	-- Instance 1: standard core (enable_abort => false)
	signal clk      : std_logic := '0';
	signal reset_n  : std_logic := '0';
	signal enable   : std_logic := '1';
	signal rdy_in   : std_logic := '1';
	signal irq_n    : std_logic := '1';
	signal nmi_n    : std_logic := '1';
	signal abort_n  : std_logic := '1';

	signal d        : std_logic_vector(7 downto 0) := X"EA";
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

	signal dbg_pc   : std_logic_vector(15 downto 0);
	signal dbg_pbr  : std_logic_vector(7 downto 0);
	signal dbg_dbr  : std_logic_vector(7 downto 0);
	signal dbg_a    : std_logic_vector(15 downto 0);
	signal dbg_x    : std_logic_vector(15 downto 0);
	signal dbg_y    : std_logic_vector(15 downto 0);
	signal dbg_s    : std_logic_vector(15 downto 0);
	signal dbg_d    : std_logic_vector(15 downto 0);
	signal dbg_p    : std_logic_vector(7 downto 0);
	signal dbg_e    : std_logic;

	-- Instance 2: ABORTB-enabled core (enable_abort => true)
	signal ab_reset_n : std_logic := '0';
	signal ab_abort_n : std_logic := '1';
	signal ab_d       : std_logic_vector(7 downto 0) := X"EA";
	signal ab_q       : std_logic_vector(7 downto 0);
	signal ab_addr    : std_logic_vector(23 downto 0);
	signal ab_rwb     : std_logic;
	signal ab_vda     : std_logic;
	signal ab_vpa     : std_logic;
	signal ab_vpb_n   : std_logic;
	signal ab_dbg_pc  : std_logic_vector(15 downto 0);
	signal ab_dbg_a   : std_logic_vector(15 downto 0);
	signal ab_dbg_p   : std_logic_vector(7 downto 0);
	signal ab_dbg_s   : std_logic_vector(15 downto 0);

begin

	dut_std : entity work.cpu_65816
		generic map (
			enable_abort     => false,
			enable_test_load => false
		)
		port map (
			clk       => clk,
			reset_n   => reset_n,
			enable    => enable,
			rdy_in    => rdy_in,
			irq_n     => irq_n,
			nmi_n     => nmi_n,
			abort_n   => '1',
			d         => d,
			q         => q,
			addr      => addr,
			rwb       => rwb,
			vda       => vda,
			vpa       => vpa,
			vpb_n     => vpb_n,
			mlb_n     => mlb_n,
			e_out     => e_out,
			m_out     => m_out,
			x_out     => x_out,
			wait_n    => wait_n,
			stopped   => stopped,
			debug_pc  => dbg_pc,
			debug_pbr => dbg_pbr,
			debug_dbr => dbg_dbr,
			debug_a   => dbg_a,
			debug_x   => dbg_x,
			debug_y   => dbg_y,
			debug_s   => dbg_s,
			debug_d   => dbg_d,
			debug_p   => dbg_p,
			debug_e   => dbg_e
		);

	dut_abort : entity work.cpu_65816
		generic map (
			enable_abort     => true,
			enable_test_load => false
		)
		port map (
			clk       => clk,
			reset_n   => ab_reset_n,
			enable    => '1',
			rdy_in    => '1',
			irq_n     => '1',
			nmi_n     => '1',
			abort_n   => ab_abort_n,
			d         => ab_d,
			q         => ab_q,
			addr      => ab_addr,
			rwb       => ab_rwb,
			vda       => ab_vda,
			vpa       => ab_vpa,
			vpb_n     => ab_vpb_n,
			debug_pc  => ab_dbg_pc,
			debug_a   => ab_dbg_a,
			debug_p   => ab_dbg_p,
			debug_s   => ab_dbg_s
		);

	stim : process
		variable ram0 : mem_t := (others => X"EA"); -- Bank 0
		variable ram2 : mem_t := (others => X"EA"); -- Bank 2
		variable ab_ram : mem_t := (others => X"EA");
		variable seen_vpb : boolean := false;
		variable saved_addr : std_logic_vector(23 downto 0);
		variable saved_q    : std_logic_vector(7 downto 0);

		procedure step is
			variable b  : integer;
			variable a16 : integer;
			variable ab_a16 : integer;
		begin
			-- Serve standard DUT bus
			b   := to_integer(unsigned(addr(23 downto 16)));
			a16 := to_integer(unsigned(addr(15 downto 0)));
			if rwb = '1' then
				if b = 0 then d <= ram0(a16);
				elsif b = 2 then d <= ram2(a16);
				else d <= X"EA"; end if;
			elsif (vda = '1' or vpa = '1') and rdy_in = '1' then
				if b = 0 then ram0(a16) := q;
				elsif b = 2 then ram2(a16) := q; end if;
			end if;

			-- Serve abort DUT bus
			ab_a16 := to_integer(unsigned(ab_addr(15 downto 0)));
			if ab_rwb = '1' then
				ab_d <= ab_ram(ab_a16);
			elsif ab_vda = '1' or ab_vpa = '1' then
				ab_ram(ab_a16) := ab_q;
			end if;

			wait for 1 ns;
			clk <= '1'; wait for 5 ns;
			clk <= '0'; wait for 4 ns;
		end procedure;

	begin
		-- =================================================================
		-- Program for dut_std:
		-- Reset vector -> $0200
		-- $0200: CLC (18), XCE (FB)        -> enter Native mode
		-- $0202: REP #$30 (C2 30)          -> 16-bit A, X, Y
		-- $0204: LDA #$1234 (A9 34 12)
		-- $0207: JSL $028000 (22 00 80 02)
		-- $020B: STA $0300 (8D 00 03)      -> stores $128A (0x1234 + 0x0056)
		-- $020E: SEI (78), WAI (CB)        -> WAI with I=1 (resumes without IRQ vector)
		-- $0210: LDA #$55AA (A9 AA 55)
		-- $0213: CLI (58), WAI (CB)        -> WAI with I=0 (takes native IRQ -> $0400)
		-- $0215: NOP (EA)
		-- $0216: STP (DB)                  -> halts until reset_n
		--
		-- Bank 2 $8000:
		-- $028000: CLC (18), ADC #$0056 (69 56 00), RTL (6B)
		--
		-- Native IRQ handler ($0400):
		-- $0400: INC A (1A), RTI (40)      -> $55AA -> $55AB
		--
		-- Native NMI handler ($0500):
		-- $0500: INC A (1A), RTI (40)      -> $55AB -> $55AC
		-- =================================================================
		ram0(16#FFFC#) := X"00"; ram0(16#FFFD#) := X"02"; -- RESET = $0200
		ram0(16#FFEE#) := X"00"; ram0(16#FFEF#) := X"04"; -- Native IRQ = $0400
		ram0(16#FFEA#) := X"00"; ram0(16#FFEB#) := X"05"; -- Native NMI = $0500

		ram0(16#0200#) := X"18"; -- CLC
		ram0(16#0201#) := X"FB"; -- XCE
		ram0(16#0202#) := X"C2"; ram0(16#0203#) := X"30"; -- REP #$30
		ram0(16#0204#) := X"A9"; ram0(16#0205#) := X"34"; ram0(16#0206#) := X"12"; -- LDA #$1234
		ram0(16#0207#) := X"22"; ram0(16#0208#) := X"00"; ram0(16#0209#) := X"80"; ram0(16#020A#) := X"02"; -- JSL $028000
		ram0(16#020B#) := X"8D"; ram0(16#020C#) := X"00"; ram0(16#020D#) := X"03"; -- STA $0300
		ram0(16#020E#) := X"78"; -- SEI
		ram0(16#020F#) := X"CB"; -- WAI
		ram0(16#0210#) := X"A9"; ram0(16#0211#) := X"AA"; ram0(16#0212#) := X"55"; -- LDA #$55AA
		ram0(16#0213#) := X"58"; -- CLI
		ram0(16#0214#) := X"CB"; -- WAI
		ram0(16#0215#) := X"EA"; -- NOP
		ram0(16#0216#) := X"DB"; -- STP

		ram2(16#8000#) := X"18"; -- CLC
		ram2(16#8001#) := X"69"; ram2(16#8002#) := X"56"; ram2(16#8003#) := X"00"; -- ADC #$0056
		ram2(16#8004#) := X"6B"; -- RTL

		ram0(16#0400#) := X"1A"; -- INC A
		ram0(16#0401#) := X"40"; -- RTI

		ram0(16#0500#) := X"1A"; -- INC A
		ram0(16#0501#) := X"40"; -- RTI

		-- 1. Test RESET sequence (verify RWB stays 1 and VPB goes low)
		reset_n <= '0';
		step; step;
		reset_n <= '1';
		seen_vpb := false;
		for i in 1 to 10 loop
			assert rwb = '1' report "RESET must keep RWB=1 during startup" severity failure;
			if vpb_n = '0' then seen_vpb := true; end if;
			if vda = '1' and vpa = '1' and addr = X"000200" then
				exit;
			end if;
			step;
		end loop;
		assert seen_vpb report "RESET did not assert vpb_n='0'" severity failure;
		assert addr = X"000200" and e_out = '1' and m_out = '1' and x_out = '1'
			report "RESET did not reach $000200 in Emulation mode" severity failure;

		-- 2. Run through CLC, XCE, REP #$30, LDA #$1234, JSL $028000, ADC, RTL, STA $0300,
		--    also test rdy_in='0' stalling on a WRITE cycle during STA $0300!
		for i in 1 to 60 loop
			if rwb = '0' and addr = X"000300" then
				-- Stall for 3 cycles on WRITE!
				saved_addr := addr;
				saved_q    := q;
				rdy_in <= '0';
				step;
				assert addr = saved_addr and q = saved_q and rwb = '0'
					report "RDY=0 did not hold write cycle" severity failure;
				step;
				step;
				rdy_in <= '1';
			end if;
			if wait_n = '0' then
				exit;
			end if;
			step;
		end loop;

		assert wait_n = '0' report "Did not reach first WAI" severity failure;
		assert dbg_a = X"128A" report "JSL/ADC/RTL result wrong" severity failure;
		assert ram0(16#0300#) = X"8A" and ram0(16#0301#) = X"12"
			report "STA $0300 after RDY stall wrote wrong bytes" severity failure;

		-- 3. Wake from WAI with I=1 using irq_n='0': must continue to $0210 without IRQ vector
		irq_n <= '0';
		step;
		irq_n <= '1';
		assert wait_n = '1' report "WAI did not release wait_n on irq_n" severity failure;
		for i in 1 to 20 loop
			if wait_n = '0' then exit; end if;
			step;
		end loop;
		assert wait_n = '0' and dbg_a = X"55AA"
			report "WAI(I=1) resume / LDA #$55AA failed" severity failure;

		-- 4. Wake from WAI with I=0 using irq_n='0': must vector to $0400, INC A -> $55AB, RTI -> $0215
		irq_n <= '0';
		step; -- leaves WAI_WAIT -> ST_FETCH (sees irq_n=0, I=0 -> takes IRQ)
		step; -- ST_FETCH -> ST_INT_IO
		irq_n <= '1';
		for i in 1 to 25 loop
			if vda = '1' and vpa = '1' and addr = X"000215" then exit; end if;
			step;
		end loop;
		assert addr = X"000215" and dbg_a = X"55AB"
			report "Native IRQ + RTI failed" severity failure;

		-- 5. Trigger NMI (edge-sensitive) at $0215 (NOP) -> vectors to $0500, INC A -> $55AC, RTI -> $0216
		nmi_n <= '0';
		step; step;
		-- Hold nmi_n='0' to verify edge-sensitivity (must NOT re-trigger!)
		for i in 1 to 30 loop
			if stopped = '1' then exit; end if;
			step;
		end loop;
		assert stopped = '1' and dbg_a = X"55AC"
			report "NMI edge trigger or STP failed" severity failure;
		nmi_n <= '1';

		-- Verify STP ignores interrupts until reset_n
		irq_n <= '0';
		step; step;
		assert stopped = '1' report "STP woke up on IRQ without reset" severity failure;
		irq_n <= '1';

		-- =================================================================
		-- 6. Test ABORTB rollback + external write suppression on dut_abort
		-- $0100: CLC (18), XCE (FB), REP #$30 (C2 30)
		-- $0104: LDA #$1111 (A9 11 11)
		-- $0107: STA $0700 (8D 00 07)    <-- abort_n pulsed on cycle 2! Must NOT overwrite $0700!
		-- Native ABORT vector ($00FFE8/9) -> $0600 (NOP)
		-- =================================================================
		ab_ram(16#FFFC#) := X"00"; ab_ram(16#FFFD#) := X"01";
		ab_ram(16#FFE8#) := X"00"; ab_ram(16#FFE9#) := X"06";
		ab_ram(16#0100#) := X"18";
		ab_ram(16#0101#) := X"FB";
		ab_ram(16#0102#) := X"C2"; ab_ram(16#0103#) := X"30";
		ab_ram(16#0104#) := X"A9"; ab_ram(16#0105#) := X"11"; ab_ram(16#0106#) := X"11";
		ab_ram(16#0107#) := X"8D"; ab_ram(16#0108#) := X"00"; ab_ram(16#0109#) := X"07";
		ab_ram(16#0600#) := X"EA";
		ab_ram(16#0700#) := X"CC"; ab_ram(16#0701#) := X"DD";

		ab_reset_n <= '0';
		step; step;
		ab_reset_n <= '1';

		-- Wait until fetch of STA $0700 at $000107
		for i in 1 to 40 loop
			if ab_vda = '1' and ab_vpa = '1' and ab_addr = X"000107" then exit; end if;
			step;
		end loop;
		assert ab_addr = X"000107" and ab_dbg_a = X"1111"
			report "ABORT test did not reach $0107 with A=$1111" severity failure;

		-- Step opcode fetch, then pulse abort_n low during cycle 2 of STA $0700
		step;
		ab_abort_n <= '0';
		step;
		ab_abort_n <= '1';

		-- Wait for jump to ABORT vector $000600
		for i in 1 to 20 loop
			if ab_vda = '1' and ab_vpa = '1' and ab_addr = X"000600" then exit; end if;
			step;
		end loop;
		assert ab_addr = X"000600" report "ABORTB did not vector to $000600" severity failure;
		assert ab_dbg_a = X"1111" report "ABORTB failed to roll back A register" severity failure;
		assert ab_ram(16#0700#) = X"CC" and ab_ram(16#0701#) = X"DD"
			report "ABORTB failed to suppress external writes during aborted STA" severity failure;

		-- =================================================================
		-- 7. Test pulsed enable (1-in-4 system clocks) + MVN interrupted mid-copy by IRQ
		-- $0800: CLC (18), XCE (FB), REP #$30 (C2 30), CLI (58)
		-- $0805: LDX #$0900 (A2 00 09), LDY #$0910 (A0 10 09), LDA #$0003 (A9 03 00) -> copy 4 bytes
		-- $080E: MVN $00,$00 (54 00 00)
		-- $0811: STP (DB)
		-- Native IRQ handler ($0400) -> INC $0920 (EE 20 09), RTI (40)
		-- =================================================================
		ram0(16#FFFC#) := X"00"; ram0(16#FFFD#) := X"08";
		ram0(16#FFEE#) := X"00"; ram0(16#FFEF#) := X"04";
		ram0(16#0800#) := X"18"; -- CLC
		ram0(16#0801#) := X"FB"; -- XCE
		ram0(16#0802#) := X"C2"; ram0(16#0803#) := X"30"; -- REP #$30
		ram0(16#0804#) := X"58"; -- CLI
		ram0(16#0805#) := X"A2"; ram0(16#0806#) := X"00"; ram0(16#0807#) := X"09"; -- LDX #$0900
		ram0(16#0808#) := X"A0"; ram0(16#0809#) := X"10"; ram0(16#080A#) := X"09"; -- LDY #$0910
		ram0(16#080B#) := X"A9"; ram0(16#080C#) := X"03"; ram0(16#080D#) := X"00"; -- LDA #$0003
		ram0(16#080E#) := X"54"; ram0(16#080F#) := X"00"; ram0(16#0810#) := X"00"; -- MVN 0,0
		ram0(16#0811#) := X"DB"; -- STP

		ram0(16#0900#) := X"11"; ram0(16#0901#) := X"22";
		ram0(16#0902#) := X"33"; ram0(16#0903#) := X"44";
		ram0(16#0910#) := X"00"; ram0(16#0911#) := X"00";
		ram0(16#0912#) := X"00"; ram0(16#0913#) := X"00";
		ram0(16#0920#) := X"00"; ram0(16#0921#) := X"00";

		-- IRQ handler: PHP, SEP #$20, INC $0920, PLP, RTI
		ram0(16#0400#) := X"08"; -- PHP
		ram0(16#0401#) := X"E2"; ram0(16#0402#) := X"20"; -- SEP #$20
		ram0(16#0403#) := X"EE"; ram0(16#0404#) := X"20"; ram0(16#0405#) := X"09"; -- INC $0920
		ram0(16#0406#) := X"28"; -- PLP
		ram0(16#0407#) := X"40"; -- RTI

		reset_n <= '0';
		enable  <= '1';
		step; step;
		reset_n <= '1';

		-- Run with 1-in-4 pulsed enable, asserting irq_n during the 2nd MVN byte copy!
		for i in 0 to 400 loop
			if (i mod 4) = 0 then
				enable <= '1';
			else
				enable <= '0';
			end if;
			-- Trigger IRQ right when MVN writes byte #1 ($0911)
			if rwb = '0' and addr = X"000911" and enable = '1' then
				irq_n <= '0';
			end if;
			-- Clear IRQ once handler starts executing at $0400
			if vda = '1' and vpa = '1' and addr = X"000400" then
				irq_n <= '1';
			end if;
			if stopped = '1' then
				exit;
			end if;
			-- Only write to ram0 when enable = '1' (matching real system clock-enable)
			if enable = '0' then
				wait for 1 ns;
				clk <= '1'; wait for 5 ns;
				clk <= '0'; wait for 4 ns;
			else
				step;
			end if;
		end loop;
		enable <= '1';

		assert stopped = '1' report "Pulsed-enable MVN+IRQ test did not reach STP" severity failure;
		assert ram0(16#0920#) = X"01" report "IRQ did not fire mid-MVN" severity failure;
		assert ram0(16#0910#) = X"11" and ram0(16#0911#) = X"22" and
		       ram0(16#0912#) = X"33" and ram0(16#0913#) = X"44"
			report "MVN interrupted mid-copy did not complete all 4 bytes" severity failure;

		report "ALL HARDWARE SIGNAL TESTS PASSED!" severity note;
		wait;
	end process;

end architecture sim;
