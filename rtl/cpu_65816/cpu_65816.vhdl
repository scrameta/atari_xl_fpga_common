---------------------------------------------------------------------------
-- Cycle-exact W65C816S CPU core
-- - Table-driven decode inspired by Peter Wendrich's cpu_65xx
-- - Pong Chu _next / _reg style
-- - Area- and timing-optimized for Intel Cyclone 10 LP (>50 MHz):
--   * Registered bus outputs and opcode decode (256x27 ROM -> FFs only)
--   * Single shared 16-bit address/index adder + 8-bit bank incrementer
--   * Byte-serial 8-bit ALU for memory/immediate reads (2-nibble BCD max)
--   * Register-only 16-bit inc/dec/shift ALU with parallel Z-flag detect
--   * Optional ABORTB shadow registers gated by enable_abort generic
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.cpu_65816_pkg.all;

entity cpu_65816 is
	generic (
		enable_abort     : boolean := false;
		enable_test_load : boolean := false
	);
	port (
		clk        : in  std_logic;
		reset_n    : in  std_logic;
		enable     : in  std_logic := '1';
		rdy_in     : in  std_logic := '1';
		irq_n      : in  std_logic := '1';
		nmi_n      : in  std_logic := '1';
		abort_n    : in  std_logic := '1';

		d          : in  std_logic_vector(7 downto 0);
		q          : out std_logic_vector(7 downto 0);
		addr       : out std_logic_vector(23 downto 0);
		addr_next_out : out std_logic_vector(23 downto 0);  -- addr after the next clock, if enable and rdy_in are '1'
		rwb        : out std_logic;  -- '1' = read, '0' = write
		vda        : out std_logic;
		vpa        : out std_logic;
		vpb_n      : out std_logic;  -- active-low Vector Pull (VPB)
		mlb_n      : out std_logic;  -- active-low Memory Lock (MLB)
		e_out      : out std_logic;  -- Emulation status (E)
		m_out      : out std_logic;  -- Memory/Accum select (M; '1' in E=1)
		x_out      : out std_logic;  -- Index select (X; '1' in E=1)
		wait_n     : out std_logic;  -- active-low WAI status (split RDY out)
		stopped    : out std_logic;  -- '1' when halted by STP

		-- Debug outputs
		debug_pc     : out std_logic_vector(15 downto 0);
		debug_pbr    : out std_logic_vector(7 downto 0);
		debug_dbr    : out std_logic_vector(7 downto 0);
		debug_a      : out std_logic_vector(15 downto 0);
		debug_x      : out std_logic_vector(15 downto 0);
		debug_y      : out std_logic_vector(15 downto 0);
		debug_s      : out std_logic_vector(15 downto 0);
		debug_d      : out std_logic_vector(15 downto 0);
		debug_p      : out std_logic_vector(7 downto 0);
		debug_e      : out std_logic;
		debug_opcode : out std_logic_vector(7 downto 0);

		-- Simulation-only state injection (synthesizes away when enable_test_load = false)
		test_load    : in  std_logic := '0';
		test_pc      : in  std_logic_vector(15 downto 0) := (others => '0');
		test_pbr     : in  std_logic_vector(7 downto 0)  := (others => '0');
		test_dbr     : in  std_logic_vector(7 downto 0)  := (others => '0');
		test_a       : in  std_logic_vector(15 downto 0) := (others => '0');
		test_x       : in  std_logic_vector(15 downto 0) := (others => '0');
		test_y       : in  std_logic_vector(15 downto 0) := (others => '0');
		test_s       : in  std_logic_vector(15 downto 0) := (others => '0');
		test_d       : in  std_logic_vector(15 downto 0) := (others => '0');
		test_p       : in  std_logic_vector(7 downto 0)  := (others => '0');
		test_e       : in  std_logic := '1'
	);
end entity cpu_65816;

architecture rtl of cpu_65816 is

	type state_t is (
		ST_RESET_HOLD,
		ST_FETCH,
		ST_CYCLE2,
		ST_IMM_HI,
		ST_IMM_P_IO,
		ST_XBA_IO,
		ST_WAI_IO,
		ST_WAI_WAIT,
		ST_STP_IO,
		ST_STP_HALT,
		ST_BRANCH_TAKEN,
		ST_BRANCH_PAGE,
		ST_REL16_HI,
		ST_REL16_IO,
		ST_DP_IO,
		ST_DP_IDX_IO,
		ST_SR_IO,
		ST_IND_LO,
		ST_IND_HI,
		ST_IND_BANK,
		ST_ABS_HI,
		ST_ABS_BANK,
		ST_IDX_IO,
		ST_DATA_LO,
		ST_DATA_HI,
		ST_RMW_RD_HI,
		ST_RMW_MOD,
		ST_RMW_WR_HI,
		ST_RMW_WR_LO,
		ST_PUSH_HI,
		ST_PUSH_LO,
		ST_PULL_IO,
		ST_PULL_LO,
		ST_PULL_HI,
		ST_JSR_IO,
		ST_JSR_PUSH_H,
		ST_JSR_PUSH_L,
		ST_JSL_PUSH_PBR,
		ST_JSL_IO,
		ST_JSL_BANK,
		ST_JSRX_PUSH_H,
		ST_JSRX_PUSH_L,
		ST_JSRX_AAH,
		ST_JMPX_IO,
		ST_RET_PCL,
		ST_RET_PCH,
		ST_RTS_IO,
		ST_RET_PBR,
		ST_RTI_P,
		ST_RTI_PCL,
		ST_RTI_PCH,
		ST_INT_IO,
		ST_INT_PUSH_PBR,
		ST_INT_PUSH_PCH,
		ST_INT_PUSH_PCL,
		ST_INT_PUSH_P,
		ST_INT_VEC_LO,
		ST_INT_VEC_HI,
		ST_BLK_SBA,
		ST_BLK_RD,
		ST_BLK_WR,
		ST_BLK_IO1,
		ST_BLK_IO2
	);

	type int_type_t is (
		INT_NONE,
		INT_RESET,
		INT_ABORT,
		INT_NMI,
		INT_IRQ,
		INT_BRK,
		INT_COP
	);

	-- FSM and decode registers
	signal state_reg, state_next         : state_t;
	signal opcode_reg, opcode_next       : unsigned(7 downto 0);
	signal opc_info_reg, opc_info_next   : opcode_info_t;
	signal int_type_reg, int_type_next   : int_type_t;

	-- Architectural registers
	signal pc_reg, pc_next               : unsigned(15 downto 0);
	signal pbr_reg, pbr_next             : unsigned(7 downto 0);
	signal dbr_reg, dbr_next             : unsigned(7 downto 0);
	signal a_reg, a_next                 : unsigned(15 downto 0);
	signal x_reg, x_next                 : unsigned(15 downto 0);
	signal y_reg, y_next                 : unsigned(15 downto 0);
	signal s_reg, s_next                 : unsigned(15 downto 0);
	signal d_reg, d_next                 : unsigned(15 downto 0);
	signal p_reg, p_next                 : unsigned(7 downto 0); -- NVMXDIZC
	signal e_reg, e_next                 : std_logic;

	-- Temporary / datapath registers
	signal tl_reg, tl_next               : unsigned(7 downto 0);
	signal th_reg, th_next               : unsigned(7 downto 0);
	signal ea_reg, ea_next               : unsigned(15 downto 0);
	signal eab_reg, eab_next             : unsigned(7 downto 0);
	signal alu_c_mid_reg, alu_c_mid_next : std_logic;
	signal alu_z_lo_reg, alu_z_lo_next   : std_logic;
	signal alu_hi_reg, alu_hi_next       : std_logic;

	-- Registered bus outputs
	signal addr_reg, addr_next           : unsigned(23 downto 0);
	signal q_reg, q_next                 : unsigned(7 downto 0);
	signal rwb_reg, rwb_next             : std_logic;
	signal vda_reg, vda_next             : std_logic;
	signal vpa_reg, vpa_next             : std_logic;
	signal vpb_n_reg, vpb_n_next         : std_logic;
	signal mlb_n_reg, mlb_n_next         : std_logic;
	signal wait_n_reg, wait_n_next       : std_logic;
	signal stopped_reg, stopped_next     : std_logic;

	-- Interrupt synchronization / edge detection / penultimate-cycle poll registers
	signal nmi_prev_reg, nmi_prev_next       : std_logic;
	signal nmi_pend_reg, nmi_pend_next       : std_logic;
	signal nmi_latched_reg, nmi_latched_next : std_logic;
	signal irq_latched_reg, irq_latched_next : std_logic;
	signal abort_prev_reg, abort_prev_next   : std_logic;
	signal abort_pend_reg, abort_pend_next   : std_logic;
	signal abort_armed_reg, abort_armed_next : std_logic;

	-- Shadow registers for ABORTB rollback (synthesized away when enable_abort = false)
	signal sh_pc_reg, sh_pc_next         : unsigned(15 downto 0);
	signal sh_pbr_reg, sh_pbr_next       : unsigned(7 downto 0);
	signal sh_dbr_reg, sh_dbr_next       : unsigned(7 downto 0);
	signal sh_a_reg, sh_a_next           : unsigned(15 downto 0);
	signal sh_x_reg, sh_x_next           : unsigned(15 downto 0);
	signal sh_y_reg, sh_y_next           : unsigned(15 downto 0);
	signal sh_s_reg, sh_s_next           : unsigned(15 downto 0);
	signal sh_d_reg, sh_d_next           : unsigned(15 downto 0);
	signal sh_p_reg, sh_p_next           : unsigned(7 downto 0);
	signal sh_e_reg, sh_e_next           : std_logic;

	-- Combinational helper signals
	signal m_eff        : std_logic;
	signal x_eff        : std_logic;
	signal is_16bit     : std_logic;
	signal dl_nz        : std_logic;
	signal e_dp_wrap    : std_logic;
	signal stack_wrap_e : std_logic;
	signal branch_taken : std_logic;
	signal d_u          : unsigned(7 downto 0);
	signal src_val      : unsigned(15 downto 0);
	signal p_push_val   : unsigned(7 downto 0);
	signal idx16        : unsigned(15 downto 0);

	-- Opcode table lookup output
	signal decoded_opc  : opcode_info_t;

	-- Shared address/counter adders (eliminates ~20 duplicate 16-bit adders!)
	signal pc_p1        : unsigned(15 downto 0);
	signal s_step       : unsigned(15 downto 0);
	signal s_is_inc     : std_logic;
	signal ea_p1        : unsigned(16 downto 0);
	signal data_bank_hi : unsigned(7 downto 0);
	signal t16_idx      : unsigned(16 downto 0);
	signal t16_bank_du  : unsigned(7 downto 0);
	signal t16_bank_dbr : unsigned(7 downto 0);
	signal t16_p1       : unsigned(15 downto 0);
	signal pc_rel_b     : unsigned(15 downto 0);
	signal pc_rel_sum   : unsigned(15 downto 0);
	signal dp_add_a     : unsigned(15 downto 0);
	signal dp_add_b     : unsigned(15 downto 0);
	signal dp_add_sum   : unsigned(15 downto 0);
	signal lo_idx_sum   : unsigned(8 downto 0);
	signal branch_lo_sum: unsigned(8 downto 0);
	signal branch_pg_x  : std_logic;

	-- 8-bit byte-serial ALU combinational outputs
	signal alu8_res     : unsigned(7 downto 0);
	signal alu8_c       : std_logic;
	signal alu8_v       : std_logic;
	signal alu8_n       : std_logic;
	signal alu8_z_byte  : std_logic;
	signal alu8_is_hi   : std_logic;

	-- 16-bit register/RMW ALU combinational outputs
	signal alu16_res    : unsigned(15 downto 0);
	signal alu16_c      : std_logic;
	signal alu16_n      : std_logic;
	signal alu16_z      : std_logic;

begin

	d_u <= unsigned(d);

	-- Effective status flags
	m_eff     <= '1' when e_reg = '1' else p_reg(5);
	x_eff     <= '1' when e_reg = '1' else p_reg(4);
	dl_nz     <= '1' when d_reg(7 downto 0) /= X"00" else '0';
	e_dp_wrap <= '1' when (e_reg = '1' and dl_nz = '0') else '0';

	-- Stack wrapping mode
	stack_wrap_e <= '1' when (e_reg = '1' and (opc_info_reg.new_stack = '0' or int_type_reg /= INT_NONE)) else '0';

	-- Effective operand width
	with opc_info_reg.size_mode select
		is_16bit <= '0'         when SZ_8,
		            not m_eff   when SZ_M,
		            not x_eff   when SZ_X,
		            '1'         when SZ_16;

	-- Table-driven opcode lookup (256x27 ROM)
	decoded_opc <= OPCODE_TABLE(to_integer(d_u));

	-- Index register selector (1-LUT mux using precomputed ROM bit)
	idx16 <= y_reg when opc_info_reg.use_y = '1' else x_reg;

	-- Dedicated PC+1 incrementer (16-bit fast carry chain)
	pc_p1 <= pc_reg + 1;

	-- Single shared stack step (+1 for pull/ret/rti, -1 for push/jsr/jsl/int)
	s_is_inc <= '1' when (state_reg = ST_PULL_IO or state_reg = ST_PULL_LO or
	                      state_reg = ST_RET_PCL or state_reg = ST_RET_PCH or
	                      state_reg = ST_RTI_P   or state_reg = ST_RTI_PCL or
	                      state_reg = ST_RTI_PCH) else '0';

	s_step_proc : process(s_reg, s_is_inc, stack_wrap_e)
		variable delta : unsigned(15 downto 0);
		variable res16 : unsigned(15 downto 0);
	begin
		if s_is_inc = '1' then
			delta := X"0001";
		else
			delta := X"FFFF";
		end if;
		res16 := s_reg + delta;
		if stack_wrap_e = '1' then
			s_step <= X"01" & res16(7 downto 0);
		else
			s_step <= res16;
		end if;
	end process;

	-- Fast 8-bit low-byte index pre-adder (strictly from registers tl_reg + idx16_lo)
	lo_idx_sum <= ('0' & tl_reg) + ('0' & idx16(7 downto 0));

	-- Fast register-only 8-bit branch page-cross detector (off the shared 17-bit adder)
	-- PCH changes iff (pc_reg(7:0) + tl_reg) carry-out differs from sign bit tl_reg(7)
	branch_lo_sum <= ('0' & pc_reg(7 downto 0)) + ('0' & tl_reg);
	branch_pg_x   <= branch_lo_sum(8) xor tl_reg(7);

	-- =======================================================================
	-- Shallow dedicated address adders (avoids deep 14-way state mux before carry)
	-- =======================================================================
	-- 1. EA + 1 (0 LUTs before carry chain: ST_IND_LO, ST_IND_HI, ST_INT_VEC_LO, ST_DATA_LO)
	ea_p1 <= ('0' & ea_reg) + 1;

	data_bank_hi <= (eab_reg + 1)
	                when (ea_p1(16) = '1' and
	                      opc_info_reg.addr_mode /= AM_DP and
	                      opc_info_reg.addr_mode /= AM_DP_X and
	                      opc_info_reg.addr_mode /= AM_DP_Y and
	                      opc_info_reg.addr_mode /= AM_SR)
	                else eab_reg;

	-- 2. (TH:TL) + idx16 (1 LUT before carry chain: ST_IND_BANK, ST_ABS_BANK, ST_IDX_IO, ST_JMPX_IO)
	t16_idx      <= ('0' & th_reg & tl_reg) + ('0' & idx16);
	t16_bank_du  <= (d_u + 1)     when t16_idx(16) = '1' else d_u;
	t16_bank_dbr <= (dbr_reg + 1) when t16_idx(16) = '1' else dbr_reg;

	-- 3. (TH:TL) + 1 (0 LUTs before carry chain: ST_RTS_IO, ST_RET_PBR)
	t16_p1 <= (th_reg & tl_reg) + 1;

	-- 4. PC-relative adder (3-way B mux only: ST_BRANCH_TAKEN, ST_REL16_IO, ST_BLK_IO2)
	pc_rel_b <= (th_reg & tl_reg) when state_reg = ST_REL16_IO else
	            X"FFFE"           when state_reg = ST_BLK_IO2  else
	            unsigned(resize(signed(tl_reg), 16));
	pc_rel_sum <= pc_reg + pc_rel_b;

	-- 5. DP / SR adder (3-way mux only: ST_DP_IO, ST_SR_IO, ST_DP_IDX_IO)
	dp_add_a <= s_reg  when state_reg = ST_SR_IO     else
	            ea_reg when state_reg = ST_DP_IDX_IO else
	            d_reg;
	dp_add_b <= idx16  when state_reg = ST_DP_IDX_IO else
	            (X"00" & tl_reg);
	dp_add_sum <= dp_add_a + dp_add_b;

	-- Branch condition evaluator
	branch_eval : process(opcode_reg, p_reg)
	begin
		if opcode_reg = X"80" then
			branch_taken <= '1'; -- BRA
		else
			case opcode_reg(7 downto 6) is
				when "00"   => if p_reg(7) = opcode_reg(5) then branch_taken <= '1'; else branch_taken <= '0'; end if; -- BPL/BMI
				when "01"   => if p_reg(6) = opcode_reg(5) then branch_taken <= '1'; else branch_taken <= '0'; end if; -- BVC/BVS
				when "10"   => if p_reg(0) = opcode_reg(5) then branch_taken <= '1'; else branch_taken <= '0'; end if; -- BCC/BCS
				when others => if p_reg(1) = opcode_reg(5) then branch_taken <= '1'; else branch_taken <= '0'; end if; -- BNE/BEQ
			end case;
		end if;
	end process;

	-- Source register mux
	src_mux : process(opc_info_reg, a_reg, x_reg, y_reg, s_reg, d_reg, p_reg, dbr_reg, pbr_reg, th_reg, tl_reg, e_reg)
	begin
		case opc_info_reg.src_reg is
			when SRC_A    => src_val <= a_reg;
			when SRC_X    => src_val <= x_reg;
			when SRC_Y    => src_val <= y_reg;
			when SRC_S    => src_val <= s_reg;
			when SRC_D    => src_val <= d_reg;
			when SRC_P    =>
				if e_reg = '1' then
					src_val <= X"00" & p_reg(7 downto 6) & "11" & p_reg(3 downto 0);
				else
					src_val <= X"00" & p_reg;
				end if;
			when SRC_DBR  => src_val <= X"00" & dbr_reg;
			when SRC_PBR  => src_val <= X"00" & pbr_reg;
			when SRC_ZERO => src_val <= X"0000";
			when others   => src_val <= th_reg & tl_reg;
		end case;
	end process;

	-- Status byte pushed during BRK/COP/HW interrupt
	p_push_proc : process(p_reg, e_reg, int_type_reg)
	begin
		if e_reg = '1' then
			if int_type_reg = INT_BRK or int_type_reg = INT_COP then
				p_push_val <= p_reg(7 downto 6) & "11" & p_reg(3 downto 0);
			else
				p_push_val <= p_reg(7 downto 6) & "10" & p_reg(3 downto 0);
			end if;
		else
			p_push_val <= p_reg;
		end if;
	end process;

	-- =======================================================================
	-- 8-bit byte-serial ALU (carry-in folded binary adder + parallel spec. BCD)
	-- =======================================================================
	alu8_is_hi <= alu_hi_reg;

	alu8_proc : process(opc_info_reg, a_reg, x_reg, y_reg, p_reg, d_u, alu8_is_hi, alu_c_mid_reg)
		function bcd_gt9(x : unsigned(4 downto 0)) return std_logic is
		begin
			return x(4) or (x(3) and (x(2) or x(1)));
		end function;

		function bcd_add6(x : unsigned(3 downto 0)) return unsigned is
			variable r : unsigned(3 downto 0);
		begin
			r(0) := x(0);
			r(1) := not x(1);
			r(2) := not (x(2) xor x(1));
			r(3) := x(3) xor (x(2) or x(1));
			return r;
		end function;

		function bcd_sub6(x : unsigned(3 downto 0)) return unsigned is
			variable r : unsigned(3 downto 0);
		begin
			r(0) := x(0);
			r(1) := not x(1);
			r(2) := x(2) xor x(1);
			r(3) := not (x(3) xor (x(2) and x(1)));
			return r;
		end function;

		variable lhs_16    : unsigned(15 downto 0);
		variable lhs       : unsigned(7 downto 0);
		variable rhs       : unsigned(7 downto 0);
		variable rhs_add   : unsigned(7 downto 0);
		variable cin_b     : std_logic;
		variable sum10     : unsigned(9 downto 0);
		variable sum9      : unsigned(8 downto 0);
		variable n0_ext    : unsigned(5 downto 0);
		variable n0        : unsigned(4 downto 0);
		variable n1_0      : unsigned(4 downto 0);
		variable n1_1_ext  : unsigned(5 downto 0);
		variable n1_1      : unsigned(4 downto 0);
		variable c0_adc    : std_logic;
		variable c1_0_adc  : std_logic;
		variable c1_1_adc  : std_logic;
		variable n0_adc    : unsigned(3 downto 0);
		variable n1_0_adc  : unsigned(3 downto 0);
		variable n1_1_adc  : unsigned(3 downto 0);
		variable n1_adc    : unsigned(3 downto 0);
		variable c_adc     : std_logic;
		variable v_adc_b3  : std_logic;
		variable z0_adc    : std_logic;
		variable z1_0_adc  : std_logic;
		variable z1_1_adc  : std_logic;
		variable z_adc     : std_logic;
		variable c0_sbc    : std_logic;
		variable c1_0_sbc  : std_logic;
		variable c1_1_sbc  : std_logic;
		variable n0_sbc    : unsigned(3 downto 0);
		variable n1_0_sbc  : unsigned(3 downto 0);
		variable n1_1_sbc  : unsigned(3 downto 0);
		variable n1_sbc    : unsigned(3 downto 0);
		variable c_sbc     : std_logic;
		variable v_sbc_b3  : std_logic;
		variable z0_sbc    : std_logic;
		variable z1_0_sbc  : std_logic;
		variable z1_1_sbc  : std_logic;
		variable z_sbc     : std_logic;
		variable logic_res : unsigned(7 downto 0);
		variable res       : unsigned(7 downto 0);
		variable c_out     : std_logic;
		variable v_out     : std_logic;
		variable z_out     : std_logic;
	begin
		-- Only CPX (SRC_X) and CPY (SRC_Y) use X/Y as alu8 LHS; all other alu8 ops use A
		if opc_info_reg.src_reg = SRC_X then
			lhs_16 := x_reg;
		elsif opc_info_reg.src_reg = SRC_Y then
			lhs_16 := y_reg;
		else
			lhs_16 := a_reg;
		end if;
		if alu8_is_hi = '1' then
			lhs := lhs_16(15 downto 8);
		else
			lhs := lhs_16(7 downto 0);
		end if;

		rhs   := d_u;
		res   := d_u;
		c_out := p_reg(0);
		v_out := p_reg(6);

		if alu8_is_hi = '1' then
			cin_b := alu_c_mid_reg;
		else
			if opc_info_reg.alu_op = ALU_CMP then
				cin_b := '1';
			else
				cin_b := p_reg(0);
			end if;
		end if;

		-- Shared binary add/sub/cmp 9-bit adder (carry-in folded into bit 0 -> 1 carry chain)
		if opc_info_reg.alu_op = ALU_ADC then
			rhs_add := rhs;
		else
			rhs_add := not rhs;
		end if;
		sum10 := ('0' & lhs & cin_b) + ('0' & rhs_add & cin_b);
		sum9  := sum10(9 downto 1);

		-- Parallel BCD nibble adders: low nibble (with folded cin) + speculative upper nibble for c0=0 and c0=1
		n0_ext   := ('0' & lhs(3 downto 0) & cin_b) + ('0' & rhs_add(3 downto 0) & cin_b);
		n0       := n0_ext(5 downto 1);
		n1_0     := ('0' & lhs(7 downto 4)) + ('0' & rhs_add(7 downto 4));
		n1_1_ext := ('0' & lhs(7 downto 4) & '1') + ('0' & rhs_add(7 downto 4) & '1');
		n1_1     := n1_1_ext(5 downto 1);

		-- Speculative ADC BCD adjustments & parallel 4-bit zero checks
		c0_adc := bcd_gt9(n0);
		if c0_adc = '1' then
			n0_adc := bcd_add6(n0(3 downto 0));
		else
			n0_adc := n0(3 downto 0);
		end if;
		c1_0_adc := bcd_gt9(n1_0);
		if c1_0_adc = '1' then
			n1_0_adc := bcd_add6(n1_0(3 downto 0));
		else
			n1_0_adc := n1_0(3 downto 0);
		end if;
		c1_1_adc := bcd_gt9(n1_1);
		if c1_1_adc = '1' then
			n1_1_adc := bcd_add6(n1_1(3 downto 0));
		else
			n1_1_adc := n1_1(3 downto 0);
		end if;
		if n0_adc = "0000" then z0_adc := '1'; else z0_adc := '0'; end if;
		if n1_0_adc = "0000" then z1_0_adc := '1'; else z1_0_adc := '0'; end if;
		if n1_1_adc = "0000" then z1_1_adc := '1'; else z1_1_adc := '0'; end if;
		if c0_adc = '1' then
			n1_adc   := n1_1_adc;
			c_adc    := c1_1_adc;
			v_adc_b3 := n1_1(3);
			z_adc    := z0_adc and z1_1_adc;
		else
			n1_adc   := n1_0_adc;
			c_adc    := c1_0_adc;
			v_adc_b3 := n1_0(3);
			z_adc    := z0_adc and z1_0_adc;
		end if;

		-- Speculative SBC BCD adjustments & parallel 4-bit zero checks
		c0_sbc := n0(4);
		if c0_sbc = '0' then
			n0_sbc := bcd_sub6(n0(3 downto 0));
		else
			n0_sbc := n0(3 downto 0);
		end if;
		c1_0_sbc := n1_0(4);
		if c1_0_sbc = '0' then
			n1_0_sbc := bcd_sub6(n1_0(3 downto 0));
		else
			n1_0_sbc := n1_0(3 downto 0);
		end if;
		c1_1_sbc := n1_1(4);
		if c1_1_sbc = '0' then
			n1_1_sbc := bcd_sub6(n1_1(3 downto 0));
		else
			n1_1_sbc := n1_1(3 downto 0);
		end if;
		if n0_sbc = "0000" then z0_sbc := '1'; else z0_sbc := '0'; end if;
		if n1_0_sbc = "0000" then z1_0_sbc := '1'; else z1_0_sbc := '0'; end if;
		if n1_1_sbc = "0000" then z1_1_sbc := '1'; else z1_1_sbc := '0'; end if;
		if c0_sbc = '1' then
			n1_sbc   := n1_1_sbc;
			c_sbc    := c1_1_sbc;
			v_sbc_b3 := n1_1(3);
			z_sbc    := z0_sbc and z1_1_sbc;
		else
			n1_sbc   := n1_0_sbc;
			c_sbc    := c1_0_sbc;
			v_sbc_b3 := n1_0(3);
			z_sbc    := z0_sbc and z1_0_sbc;
		end if;

		case opc_info_reg.alu_op is
			when ALU_ORA =>
				logic_res := lhs or rhs;
			when ALU_AND | ALU_BIT | ALU_BIT_IMM =>
				logic_res := lhs and rhs;
			when ALU_EOR =>
				logic_res := lhs xor rhs;
			when others =>
				logic_res := rhs;
		end case;

		if logic_res = X"00" then
			z_out := '1';
		else
			z_out := '0';
		end if;

		case opc_info_reg.alu_op is
			when ALU_ORA | ALU_AND | ALU_BIT | ALU_BIT_IMM | ALU_EOR =>
				res := logic_res;
			when ALU_CMP =>
				res   := sum9(7 downto 0);
				c_out := sum9(8);
				if sum9(7 downto 0) = X"00" then z_out := '1'; else z_out := '0'; end if;
			when ALU_ADC =>
				if p_reg(3) = '0' then
					res   := sum9(7 downto 0);
					c_out := sum9(8);
					v_out := (not (lhs(7) xor rhs(7))) and (lhs(7) xor sum9(7));
					if sum9(7 downto 0) = X"00" then z_out := '1'; else z_out := '0'; end if;
				else
					res   := n1_adc & n0_adc;
					c_out := c_adc;
					v_out := (not (lhs(7) xor rhs(7))) and (lhs(7) xor v_adc_b3);
					z_out := z_adc;
				end if;
			when ALU_SBC =>
				if p_reg(3) = '0' then
					res   := sum9(7 downto 0);
					c_out := sum9(8);
					v_out := (lhs(7) xor rhs(7)) and (lhs(7) xor sum9(7));
					if sum9(7 downto 0) = X"00" then z_out := '1'; else z_out := '0'; end if;
				else
					res   := n1_sbc & n0_sbc;
					c_out := c_sbc;
					v_out := (lhs(7) xor rhs(7)) and (lhs(7) xor v_sbc_b3);
					z_out := z_sbc;
				end if;
			when others =>
				res := logic_res;
		end case;

		alu8_res    <= res;
		alu8_c      <= c_out;
		alu8_v      <= v_out;
		alu8_n      <= res(7);
		alu8_z_byte <= z_out;
	end process;

	-- =======================================================================
	-- 16-bit register / RMW-modify ALU (operands strictly from registers!)
	-- Unified INC/DEC adder + parallel Z-flag detect off the carry chain!
	-- =======================================================================
	alu16_proc : process(opc_info_reg, src_val, a_reg, p_reg, is_16bit)
		variable op_in  : unsigned(15 downto 0);
		variable incdec : unsigned(15 downto 0);
		variable res    : unsigned(15 downto 0);
		variable c_out  : std_logic;
		variable z_val  : std_logic;
		variable n_val  : std_logic;
	begin
		op_in := src_val;
		if opc_info_reg.alu_op = ALU_DEC then
			incdec := op_in + X"FFFF";
		else
			incdec := op_in + X"0001";
		end if;

		res   := op_in;
		c_out := p_reg(0);

		case opc_info_reg.alu_op is
			when ALU_INC | ALU_DEC =>
				res := incdec;
			when ALU_ASL =>
				if is_16bit = '1' then
					c_out := op_in(15);
					res   := op_in(14 downto 0) & '0';
				else
					c_out := op_in(7);
					res   := op_in(15 downto 8) & op_in(6 downto 0) & '0';
				end if;
			when ALU_LSR =>
				c_out := op_in(0);
				if is_16bit = '1' then
					res := '0' & op_in(15 downto 1);
				else
					res := op_in(15 downto 8) & '0' & op_in(7 downto 1);
				end if;
			when ALU_ROL =>
				if is_16bit = '1' then
					c_out := op_in(15);
					res   := op_in(14 downto 0) & p_reg(0);
				else
					c_out := op_in(7);
					res   := op_in(15 downto 8) & op_in(6 downto 0) & p_reg(0);
				end if;
			when ALU_ROR =>
				c_out := op_in(0);
				if is_16bit = '1' then
					res := p_reg(0) & op_in(15 downto 1);
				else
					res := op_in(15 downto 8) & p_reg(0) & op_in(7 downto 1);
				end if;
			when ALU_TSB =>
				res := op_in or a_reg;
			when ALU_TRB =>
				res := op_in and (not a_reg);
			when others =>
				res := op_in;
		end case;

		-- Parallel Z-flag calculation (avoids adder -> 16-bit zero-detect chain!)
		if opc_info_reg.alu_op = ALU_TSB or opc_info_reg.alu_op = ALU_TRB then
			if is_16bit = '1' then
				if (op_in and a_reg) = X"0000" then z_val := '1'; else z_val := '0'; end if;
			else
				if (op_in(7 downto 0) and a_reg(7 downto 0)) = X"00" then z_val := '1'; else z_val := '0'; end if;
			end if;
			n_val := p_reg(7);
		elsif opc_info_reg.alu_op = ALU_INC then
			if is_16bit = '1' then
				if op_in = X"FFFF" then z_val := '1'; else z_val := '0'; end if;
				n_val := incdec(15);
			else
				if op_in(7 downto 0) = X"FF" then z_val := '1'; else z_val := '0'; end if;
				n_val := incdec(7);
			end if;
		elsif opc_info_reg.alu_op = ALU_DEC then
			if is_16bit = '1' then
				if op_in = X"0001" then z_val := '1'; else z_val := '0'; end if;
				n_val := incdec(15);
			else
				if op_in(7 downto 0) = X"01" then z_val := '1'; else z_val := '0'; end if;
				n_val := incdec(7);
			end if;
		else
			if is_16bit = '1' then
				n_val := res(15);
				if res = X"0000" then z_val := '1'; else z_val := '0'; end if;
			else
				n_val := res(7);
				if res(7 downto 0) = X"00" then z_val := '1'; else z_val := '0'; end if;
			end if;
		end if;

		alu16_res <= res;
		alu16_c   <= c_out;
		alu16_n   <= n_val;
		alu16_z   <= z_val;
	end process;

	-- =======================================================================
	-- Main Pong Chu combinational next-state process
	-- =======================================================================
	next_state_proc : process(
		state_reg, opcode_reg, opc_info_reg, int_type_reg,
		pc_reg, pbr_reg, dbr_reg, a_reg, x_reg, y_reg, s_reg, d_reg, p_reg, e_reg,
		tl_reg, th_reg, ea_reg, eab_reg, alu_c_mid_reg, alu_z_lo_reg,
		addr_reg, q_reg, rwb_reg, vda_reg, vpa_reg, vpb_n_reg, mlb_n_reg,
		wait_n_reg, stopped_reg,
		nmi_prev_reg, nmi_pend_reg, nmi_latched_reg, irq_latched_reg,
		abort_prev_reg, abort_pend_reg, abort_armed_reg,
		sh_pc_reg, sh_pbr_reg, sh_dbr_reg, sh_a_reg, sh_x_reg, sh_y_reg, sh_s_reg, sh_d_reg, sh_p_reg, sh_e_reg,
		d_u, decoded_opc, m_eff, x_eff, is_16bit, dl_nz, e_dp_wrap,
		branch_taken, src_val, p_push_val,
		pc_p1, s_step, ea_p1, data_bank_hi, t16_idx, t16_bank_du, t16_bank_dbr,
		t16_p1, pc_rel_sum, dp_add_sum, lo_idx_sum, branch_pg_x,
		alu8_res, alu8_c, alu8_v, alu8_n, alu8_z_byte,
		alu16_res, alu16_c, alu16_n, alu16_z,
		irq_n, nmi_n, abort_n
	)
		variable dp_sum     : unsigned(15 downto 0);
		variable blk_delta  : unsigned(15 downto 0);
		variable blk_x      : unsigned(15 downto 0);
		variable blk_y      : unsigned(15 downto 0);
		variable next_p     : unsigned(7 downto 0);
		variable z_comb     : std_logic;
		variable new_e      : std_logic;
		variable vec_lo     : unsigned(15 downto 0);
		variable i_poll     : std_logic;

		procedure goto_fetch(pb : unsigned(7 downto 0); pc_target : unsigned(15 downto 0)) is
		begin
			state_next    <= ST_FETCH;
			addr_next     <= pb & pc_target;
			rwb_next      <= '1';
			vda_next      <= '1';
			vpa_next      <= '1';
			vpb_n_next    <= '1';
			mlb_n_next    <= '1';
			int_type_next <= INT_NONE;

			-- Poll interrupts using pre-commit I flag (CLI/SEI/PLP/REP/SEP delay IRQ by 1 insn),
			-- except RTI which already pulled its new P (in eab_reg) on cycle 4.
			if state_reg = ST_INT_VEC_HI then
				i_poll := '1';
			elsif (state_reg = ST_RET_PBR and opc_info_reg.addr_mode = AM_RTI) or state_reg = ST_RTI_PCH then
				i_poll := eab_reg(2);
			else
				i_poll := p_reg(2);
			end if;

			if irq_n = '0' and i_poll = '0' then
				irq_latched_next <= '1';
			else
				irq_latched_next <= '0';
			end if;

			if nmi_pend_reg = '1' or (nmi_prev_reg = '1' and nmi_n = '0') then
				nmi_latched_next <= '1';
			else
				nmi_latched_next <= '0';
			end if;
		end procedure;

		procedure goto_data_lo(bank : unsigned(7 downto 0); ofs : unsigned(15 downto 0)) is
		begin
			eab_next   <= bank;
			ea_next    <= ofs;
			addr_next  <= bank & ofs;
			vda_next   <= '1';
			vpa_next   <= '0';
			vpb_n_next <= '1';
			if opc_info_reg.mem_op = MEM_WRITE then
				rwb_next   <= '0';
				q_next     <= src_val(7 downto 0);
				mlb_n_next <= '1';
			elsif opc_info_reg.mem_op = MEM_RMW then
				rwb_next   <= '1';
				mlb_n_next <= '0';
			else
				rwb_next   <= '1';
				mlb_n_next <= '1';
			end if;
			state_next <= ST_DATA_LO;
		end procedure;

		procedure commit_alu8_lo is
		begin
			alu_c_mid_next <= alu8_c;
			alu_z_lo_next  <= alu8_z_byte;
			case opc_info_reg.dst_reg is
				when DST_A => a_next(7 downto 0) <= alu8_res;
				when DST_X => x_next(7 downto 0) <= alu8_res;
				when DST_Y => y_next(7 downto 0) <= alu8_res;
				when DST_D => d_next(7 downto 0) <= alu8_res;
				when DST_DBR => dbr_next <= alu8_res;
				when DST_P =>
					if e_reg = '1' then
						p_next <= alu8_res(7 downto 6) & "11" & alu8_res(3 downto 0);
					else
						p_next <= alu8_res;
						if alu8_res(4) = '1' then
							x_next(15 downto 8) <= X"00";
							y_next(15 downto 8) <= X"00";
						end if;
					end if;
				when others => null;
			end case;

			if is_16bit = '0' then
				if opc_info_reg.update_nz = '1' then
					p_next(7) <= alu8_n;
					p_next(1) <= alu8_z_byte;
				end if;
				case opc_info_reg.alu_op is
					when ALU_ADC | ALU_SBC =>
						p_next(0) <= alu8_c;
						p_next(6) <= alu8_v;
					when ALU_CMP =>
						p_next(0) <= alu8_c;
					when ALU_BIT =>
						p_next(7) <= d_u(7);
						p_next(6) <= d_u(6);
						p_next(1) <= alu8_z_byte;
					when ALU_BIT_IMM =>
						p_next(1) <= alu8_z_byte;
					when others => null;
				end case;
			end if;
		end procedure;

		procedure commit_alu8_hi is
		begin
			z_comb := alu_z_lo_reg and alu8_z_byte;
			case opc_info_reg.dst_reg is
				when DST_A => a_next(15 downto 8) <= alu8_res;
				when DST_X => x_next(15 downto 8) <= alu8_res;
				when DST_Y => y_next(15 downto 8) <= alu8_res;
				when DST_D => d_next(15 downto 8) <= alu8_res;
				when others => null;
			end case;

			if opc_info_reg.update_nz = '1' then
				p_next(7) <= alu8_n;
				p_next(1) <= z_comb;
			end if;
			case opc_info_reg.alu_op is
				when ALU_ADC | ALU_SBC =>
					p_next(0) <= alu8_c;
					p_next(6) <= alu8_v;
				when ALU_CMP =>
					p_next(0) <= alu8_c;
				when ALU_BIT =>
					p_next(7) <= d_u(7);
					p_next(6) <= d_u(6);
					p_next(1) <= z_comb;
				when ALU_BIT_IMM =>
					p_next(1) <= z_comb;
				when others => null;
			end case;
		end procedure;

	begin
		-- Default hold assignments (Pong Chu zero-latch discipline)
		state_next       <= state_reg;
		opcode_next      <= opcode_reg;
		opc_info_next    <= opc_info_reg;
		int_type_next    <= int_type_reg;
		pc_next          <= pc_reg;
		pbr_next         <= pbr_reg;
		dbr_next         <= dbr_reg;
		a_next           <= a_reg;
		x_next           <= x_reg;
		y_next           <= y_reg;
		s_next           <= s_reg;
		d_next           <= d_reg;
		p_next           <= p_reg;
		e_next           <= e_reg;
		tl_next          <= tl_reg;
		th_next          <= th_reg;
		ea_next          <= ea_reg;
		eab_next         <= eab_reg;
		alu_c_mid_next   <= alu_c_mid_reg;
		alu_z_lo_next    <= alu_z_lo_reg;
		alu_hi_next      <= '0';
		addr_next        <= addr_reg;
		q_next           <= q_reg;
		rwb_next         <= rwb_reg;
		vda_next         <= vda_reg;
		vpa_next         <= vpa_reg;
		vpb_n_next       <= vpb_n_reg;
		mlb_n_next       <= mlb_n_reg;
		wait_n_next      <= wait_n_reg;
		stopped_next     <= stopped_reg;

		nmi_prev_next    <= nmi_n;
		nmi_pend_next    <= nmi_pend_reg;
		nmi_latched_next <= nmi_latched_reg;
		irq_latched_next <= irq_latched_reg;
		if nmi_prev_reg = '1' and nmi_n = '0' then
			nmi_pend_next <= '1';
		end if;

		abort_prev_next  <= abort_n;
		abort_pend_next  <= abort_pend_reg;
		abort_armed_next <= abort_armed_reg;
		if enable_abort then
			if abort_prev_reg = '1' and abort_n = '0' then
				abort_pend_next <= '1';
			end if;
		end if;

		sh_pc_next  <= sh_pc_reg;
		sh_pbr_next <= sh_pbr_reg;
		sh_dbr_next <= sh_dbr_reg;
		sh_a_next   <= sh_a_reg;
		sh_x_next   <= sh_x_reg;
		sh_y_next   <= sh_y_reg;
		sh_s_next   <= sh_s_reg;
		sh_d_next   <= sh_d_reg;
		sh_p_next   <= sh_p_reg;
		sh_e_next   <= sh_e_reg;

		case state_reg is

			-- ---------------------------------------------------------------
			-- Reset startup: Table 5-7 22a (RESB vector 00FFFC/D, RWB=1)
			-- ---------------------------------------------------------------
			when ST_RESET_HOLD =>
				int_type_next <= INT_RESET;
				state_next    <= ST_INT_IO;
				addr_next     <= X"000000";
				rwb_next      <= '1';
				vda_next      <= '0';
				vpa_next      <= '0';
				vpb_n_next    <= '1';
				mlb_n_next    <= '1';

			-- ---------------------------------------------------------------
			-- Cycle 1: Opcode Fetch (or HW interrupt start)
			-- ---------------------------------------------------------------
			when ST_FETCH =>
				nmi_latched_next <= '0';
				irq_latched_next <= '0';
				if enable_abort and abort_pend_reg = '1' then
					pc_next          <= sh_pc_reg;
					pbr_next         <= sh_pbr_reg;
					dbr_next         <= sh_dbr_reg;
					a_next           <= sh_a_reg;
					x_next           <= sh_x_reg;
					y_next           <= sh_y_reg;
					s_next           <= sh_s_reg;
					d_next           <= sh_d_reg;
					p_next           <= sh_p_reg;
					e_next           <= sh_e_reg;
					abort_pend_next  <= '0';
					abort_armed_next <= '0';
					int_type_next    <= INT_ABORT;
					state_next       <= ST_INT_IO;
					addr_next        <= sh_pbr_reg & sh_pc_reg;
					vda_next         <= '0';
					vpa_next         <= '0';
					rwb_next         <= '1';
				elsif nmi_latched_reg = '1' or irq_latched_reg = '1' then
					if nmi_latched_reg = '1' then
						int_type_next <= INT_NMI;
						nmi_pend_next <= '0';
					else
						int_type_next <= INT_IRQ;
					end if;
					state_next <= ST_INT_IO;
					addr_next  <= pbr_reg & pc_reg;
					vda_next   <= '0';
					vpa_next   <= '0';
					rwb_next   <= '1';
				else
					opcode_next   <= d_u;
					opc_info_next <= decoded_opc;
					int_type_next <= INT_NONE;
					pc_next       <= pc_p1;
					addr_next     <= pbr_reg & pc_p1;
					vda_next      <= '0';
					vpa_next      <= decoded_opc.c2_vpa;
					vpb_n_next    <= '1';
					mlb_n_next    <= '1';
					rwb_next      <= '1';
					state_next    <= ST_CYCLE2;

					if enable_abort then
						sh_pc_next       <= pc_reg;
						sh_pbr_next      <= pbr_reg;
						sh_dbr_next      <= dbr_reg;
						sh_a_next        <= a_reg;
						sh_x_next        <= x_reg;
						sh_y_next        <= y_reg;
						sh_s_next        <= s_reg;
						sh_d_next        <= d_reg;
						sh_p_next        <= p_reg;
						sh_e_next        <= e_reg;
						abort_armed_next <= '1';
					end if;
				end if;

			-- ---------------------------------------------------------------
			-- Cycle 2: Decode dispatch from registered opc_info_reg
			-- ---------------------------------------------------------------
			when ST_CYCLE2 =>
				case opc_info_reg.addr_mode is

					when AM_IMP =>
						case opc_info_reg.dst_reg is
							when DST_A =>
								if is_16bit = '1' then
									a_next <= alu16_res;
								else
									a_next(7 downto 0) <= alu16_res(7 downto 0);
								end if;
							when DST_C16 =>
								a_next <= alu16_res;
							when DST_X =>
								if is_16bit = '1' then
									x_next <= alu16_res;
								else
									x_next <= X"00" & alu16_res(7 downto 0);
								end if;
							when DST_Y =>
								if is_16bit = '1' then
									y_next <= alu16_res;
								else
									y_next <= X"00" & alu16_res(7 downto 0);
								end if;
							when DST_S =>
								if e_reg = '1' then
									s_next <= X"01" & alu16_res(7 downto 0);
								else
									s_next <= alu16_res;
								end if;
							when DST_D =>
								d_next <= alu16_res;
							when DST_XCE =>
								new_e     := p_reg(0);
								e_next    <= new_e;
								p_next(0) <= e_reg;
								if new_e = '1' then
									p_next(5)           <= '1';
									p_next(4)           <= '1';
									s_next(15 downto 8) <= X"01";
									x_next(15 downto 8) <= X"00";
									y_next(15 downto 8) <= X"00";
								end if;
							when others => null;
						end case;

						if opc_info_reg.update_nz = '1' then
							p_next(7) <= alu16_n;
							p_next(1) <= alu16_z;
						end if;
						case opc_info_reg.alu_op is
							when ALU_ASL | ALU_LSR | ALU_ROL | ALU_ROR => p_next(0) <= alu16_c;
							when ALU_CLC => p_next(0) <= '0';
							when ALU_SEC => p_next(0) <= '1';
							when ALU_CLI => p_next(2) <= '0';
							when ALU_SEI => p_next(2) <= '1';
							when ALU_CLV => p_next(6) <= '0';
							when ALU_CLD => p_next(3) <= '0';
							when ALU_SED => p_next(3) <= '1';
							when others  => null;
						end case;
						goto_fetch(pbr_reg, pc_reg);

					when AM_XBA =>
						state_next <= ST_XBA_IO;
						vda_next   <= '0';
						vpa_next   <= '0';

					when AM_WDM =>
						pc_next <= pc_p1;
						goto_fetch(pbr_reg, pc_p1);

					when AM_WAI =>
						state_next <= ST_WAI_IO;
						vda_next   <= '0';
						vpa_next   <= '0';

					when AM_STP =>
						state_next <= ST_STP_IO;
						vda_next   <= '0';
						vpa_next   <= '0';

					when AM_IMM =>
						pc_next <= pc_p1;
						commit_alu8_lo;
						if is_16bit = '1' then
							addr_next  <= pbr_reg & pc_p1;
							vda_next   <= '0';
							vpa_next   <= '1';
							rwb_next    <= '1';
							alu_hi_next <= '1';
							state_next  <= ST_IMM_HI;
						else
							goto_fetch(pbr_reg, pc_p1);
						end if;

					when AM_IMM_P =>
						tl_next    <= d_u;
						pc_next    <= pc_p1;
						vda_next   <= '0';
						vpa_next   <= '0';
						rwb_next   <= '1';
						state_next <= ST_IMM_P_IO;

					when AM_REL8 =>
						tl_next <= d_u;
						pc_next <= pc_p1;
						if branch_taken = '1' then
							vda_next   <= '0';
							vpa_next   <= '0';
							rwb_next   <= '1';
							state_next <= ST_BRANCH_TAKEN;
						else
							goto_fetch(pbr_reg, pc_p1);
						end if;

					when AM_REL16 | AM_PER =>
						tl_next    <= d_u;
						pc_next    <= pc_p1;
						addr_next  <= pbr_reg & pc_p1;
						vda_next   <= '0';
						vpa_next   <= '1';
						rwb_next   <= '1';
						state_next <= ST_REL16_HI;

					when AM_DP | AM_DP_X | AM_DP_Y | AM_DP_IND | AM_DP_IND_L |
					     AM_DP_X_IND | AM_DP_IND_Y | AM_DP_IND_LY | AM_PEI =>
						tl_next <= d_u;
						pc_next <= pc_p1;
						if dl_nz = '1' then
							vda_next   <= '0';
							vpa_next   <= '0';
							rwb_next   <= '1';
							state_next <= ST_DP_IO;
						else
							dp_sum   := d_reg(15 downto 8) & d_u;
							ea_next  <= dp_sum;
							eab_next <= X"00";
							if opc_info_reg.addr_mode = AM_DP_X or
							   opc_info_reg.addr_mode = AM_DP_Y or
							   opc_info_reg.addr_mode = AM_DP_X_IND then
								vda_next   <= '0';
								vpa_next   <= '0';
								rwb_next   <= '1';
								state_next <= ST_DP_IDX_IO;
							elsif opc_info_reg.addr_mode = AM_DP then
								goto_data_lo(X"00", dp_sum);
							else
								addr_next  <= X"00" & dp_sum;
								vda_next   <= '1';
								vpa_next   <= '0';
								rwb_next   <= '1';
								state_next <= ST_IND_LO;
							end if;
						end if;

					when AM_SR | AM_SR_IND_Y =>
						tl_next    <= d_u;
						pc_next    <= pc_p1;
						vda_next   <= '0';
						vpa_next   <= '0';
						rwb_next   <= '1';
						state_next <= ST_SR_IO;

					when AM_ABS | AM_ABS_X | AM_ABS_Y | AM_ABS_L | AM_ABS_LX |
					     AM_PEA | AM_JMP_ABS | AM_JMP_L | AM_JMP_IND | AM_JML_IND |
					     AM_JMP_IND_X | AM_JSR_ABS | AM_JSL =>
						tl_next    <= d_u;
						pc_next    <= pc_p1;
						addr_next  <= pbr_reg & pc_p1;
						vda_next   <= '0';
						vpa_next   <= '1';
						rwb_next   <= '1';
						state_next <= ST_ABS_HI;

					when AM_JSR_IND_X =>
						tl_next    <= d_u;
						pc_next    <= pc_p1;
						addr_next  <= X"00" & s_reg;
						q_next     <= pc_p1(15 downto 8);
						vda_next   <= '1';
						vpa_next   <= '0';
						rwb_next   <= '0';
						state_next <= ST_JSRX_PUSH_H;

					when AM_PUSH =>
						addr_next <= X"00" & s_reg;
						vda_next  <= '1';
						vpa_next  <= '0';
						rwb_next  <= '0';
						if is_16bit = '1' then
							q_next     <= src_val(15 downto 8);
							state_next <= ST_PUSH_HI;
						else
							q_next     <= src_val(7 downto 0);
							state_next <= ST_PUSH_LO;
						end if;

					when AM_PULL | AM_RTS | AM_RTL | AM_RTI =>
						vda_next   <= '0';
						vpa_next   <= '0';
						rwb_next   <= '1';
						state_next <= ST_PULL_IO;

					when AM_BRK | AM_COP =>
						pc_next <= pc_p1;
						if opc_info_reg.addr_mode = AM_BRK then
							int_type_next <= INT_BRK;
						else
							int_type_next <= INT_COP;
						end if;
						addr_next <= X"00" & s_reg;
						vda_next  <= '1';
						vpa_next  <= '0';
						rwb_next  <= '0';
						if e_reg = '0' then
							q_next     <= pbr_reg;
							state_next <= ST_INT_PUSH_PBR;
						else
							q_next     <= pc_p1(15 downto 8);
							state_next <= ST_INT_PUSH_PCH;
						end if;

					when AM_MVN | AM_MVP =>
						dbr_next   <= d_u;
						pc_next    <= pc_p1;
						addr_next  <= pbr_reg & pc_p1;
						vda_next   <= '0';
						vpa_next   <= '1';
						rwb_next   <= '1';
						state_next <= ST_BLK_SBA;

				end case;

			-- ---------------------------------------------------------------
			-- Immediate high byte & REP/SEP IO & XBA/WAI/STP
			-- ---------------------------------------------------------------
			when ST_IMM_HI =>
				pc_next <= pc_p1;
				commit_alu8_hi;
				goto_fetch(pbr_reg, pc_p1);

			when ST_IMM_P_IO =>
				if opc_info_reg.alu_op = ALU_REP then
					next_p := p_reg and (not tl_reg);
				else
					next_p := p_reg or tl_reg;
				end if;
				if e_reg = '1' then
					p_next <= next_p(7 downto 6) & "11" & next_p(3 downto 0);
				else
					p_next <= next_p;
					if next_p(4) = '1' then
						x_next(15 downto 8) <= X"00";
						y_next(15 downto 8) <= X"00";
					end if;
				end if;
				goto_fetch(pbr_reg, pc_reg);

			when ST_XBA_IO =>
				a_next    <= a_reg(7 downto 0) & a_reg(15 downto 8);
				p_next(7) <= a_reg(15);
				if a_reg(15 downto 8) = X"00" then
					p_next(1) <= '1';
				else
					p_next(1) <= '0';
				end if;
				goto_fetch(pbr_reg, pc_reg);

			when ST_WAI_IO =>
				wait_n_next <= '0';
				state_next  <= ST_WAI_WAIT;
				vda_next    <= '0';
				vpa_next    <= '0';
				rwb_next    <= '1';

			when ST_WAI_WAIT =>
				if irq_n = '0' or nmi_pend_reg = '1' or (enable_abort and abort_pend_reg = '1') then
					wait_n_next <= '1';
					goto_fetch(pbr_reg, pc_reg);
				end if;

			when ST_STP_IO =>
				stopped_next <= '1';
				state_next   <= ST_STP_HALT;
				vda_next     <= '0';
				vpa_next     <= '0';
				rwb_next     <= '1';

			when ST_STP_HALT =>
				null;

			-- ---------------------------------------------------------------
			-- Branches (8-bit and 16-bit BRL / PER) using pc_rel_sum
			-- ---------------------------------------------------------------
			when ST_BRANCH_TAKEN =>
				pc_next <= pc_rel_sum;
				if e_reg = '1' and branch_pg_x = '1' then
					vda_next   <= '0';
					vpa_next   <= '0';
					rwb_next   <= '1';
					state_next <= ST_BRANCH_PAGE;
				else
					goto_fetch(pbr_reg, pc_rel_sum);
				end if;

			when ST_BRANCH_PAGE =>
				goto_fetch(pbr_reg, pc_reg);

			when ST_REL16_HI =>
				th_next    <= d_u;
				pc_next    <= pc_p1;
				vda_next   <= '0';
				vpa_next   <= '0';
				rwb_next   <= '1';
				state_next <= ST_REL16_IO;

			when ST_REL16_IO =>
				if opc_info_reg.addr_mode = AM_REL16 then
					pc_next <= pc_rel_sum;
					goto_fetch(pbr_reg, pc_rel_sum);
				else
					tl_next    <= pc_rel_sum(7 downto 0);
					th_next    <= pc_rel_sum(15 downto 8);
					addr_next  <= X"00" & s_reg;
					q_next     <= pc_rel_sum(15 downto 8);
					vda_next   <= '1';
					vpa_next   <= '0';
					rwb_next   <= '0';
					state_next <= ST_PUSH_HI;
				end if;

			-- ---------------------------------------------------------------
			-- Direct Page & Stack Relative (using dp_add_sum)
			-- ---------------------------------------------------------------
			when ST_DP_IO =>
				ea_next  <= dp_add_sum;
				eab_next <= X"00";
				if opc_info_reg.addr_mode = AM_DP_X or
				   opc_info_reg.addr_mode = AM_DP_Y or
				   opc_info_reg.addr_mode = AM_DP_X_IND then
					vda_next   <= '0';
					vpa_next   <= '0';
					rwb_next   <= '1';
					state_next <= ST_DP_IDX_IO;
				elsif opc_info_reg.addr_mode = AM_DP then
					goto_data_lo(X"00", dp_add_sum);
				else
					addr_next  <= X"00" & dp_add_sum;
					vda_next   <= '1';
					vpa_next   <= '0';
					rwb_next   <= '1';
					state_next <= ST_IND_LO;
				end if;

			when ST_DP_IDX_IO =>
				if e_dp_wrap = '1' then
					dp_sum := ea_reg(15 downto 8) & dp_add_sum(7 downto 0);
				else
					dp_sum := dp_add_sum;
				end if;
				if opc_info_reg.addr_mode = AM_DP_X_IND then
					ea_next    <= dp_sum;
					eab_next   <= X"00";
					addr_next  <= X"00" & dp_sum;
					vda_next   <= '1';
					vpa_next   <= '0';
					rwb_next   <= '1';
					state_next <= ST_IND_LO;
				else
					goto_data_lo(X"00", dp_sum);
				end if;

			when ST_SR_IO =>
				ea_next  <= dp_add_sum;
				eab_next <= X"00";
				if opc_info_reg.addr_mode = AM_SR then
					goto_data_lo(X"00", dp_add_sum);
				else
					addr_next  <= X"00" & dp_add_sum;
					vda_next   <= '1';
					vpa_next   <= '0';
					rwb_next   <= '1';
					state_next <= ST_IND_LO;
				end if;

			-- ---------------------------------------------------------------
			-- Indirect pointer fetches (using ea_p1 and t16_idx)
			-- ---------------------------------------------------------------
			when ST_IND_LO =>
				tl_next <= d_u;
				if (e_dp_wrap = '1' and opc_info_reg.dp_wrap = '1') or
				   (e_reg = '1' and opc_info_reg.addr_mode = AM_DP_X_IND) then
					dp_sum := ea_reg(15 downto 8) & ea_p1(7 downto 0);
				else
					dp_sum := ea_p1(15 downto 0);
				end if;
				ea_next    <= dp_sum;
				addr_next  <= eab_reg & dp_sum;
				vda_next   <= '1';
				vpa_next   <= '0';
				rwb_next   <= '1';
				state_next <= ST_IND_HI;

			when ST_IND_HI =>
				th_next <= d_u;
				case opc_info_reg.addr_mode is
					when AM_JMP_IND | AM_JMP_IND_X =>
						pc_next <= d_u & tl_reg;
						goto_fetch(pbr_reg, d_u & tl_reg);

					when AM_JSR_IND_X =>
						pc_next <= d_u & tl_reg;
						if e_reg = '1' then
							s_next(15 downto 8) <= X"01";
						end if;
						goto_fetch(pbr_reg, d_u & tl_reg);

					when AM_PEI =>
						addr_next  <= X"00" & s_reg;
						q_next     <= d_u;
						vda_next   <= '1';
						vpa_next   <= '0';
						rwb_next   <= '0';
						state_next <= ST_PUSH_HI;

					when AM_DP_IND_L | AM_DP_IND_LY | AM_JML_IND =>
						ea_next    <= ea_p1(15 downto 0);
						addr_next  <= X"00" & ea_p1(15 downto 0);
						vda_next   <= '1';
						vpa_next   <= '0';
						rwb_next   <= '1';
						state_next <= ST_IND_BANK;

					when AM_DP_IND | AM_DP_X_IND =>
						goto_data_lo(dbr_reg, d_u & tl_reg);

					when AM_SR_IND_Y =>
						vda_next   <= '0';
						vpa_next   <= '0';
						rwb_next   <= '1';
						state_next <= ST_IDX_IO;

					when AM_DP_IND_Y =>
						if opc_info_reg.mem_op /= MEM_READ or x_eff = '0' or lo_idx_sum(8) = '1' then
							addr_next  <= dbr_reg & d_u & lo_idx_sum(7 downto 0);
							vda_next   <= '0';
							vpa_next   <= '0';
							rwb_next   <= '1';
							state_next <= ST_IDX_IO;
						else
							goto_data_lo(dbr_reg, d_u & lo_idx_sum(7 downto 0));
						end if;

					when others =>
						goto_fetch(pbr_reg, pc_reg);
				end case;

			when ST_IND_BANK =>
				if opc_info_reg.addr_mode = AM_JML_IND then
					pbr_next <= d_u;
					pc_next  <= th_reg & tl_reg;
					goto_fetch(d_u, th_reg & tl_reg);
				elsif opc_info_reg.addr_mode = AM_DP_IND_L then
					goto_data_lo(d_u, th_reg & tl_reg);
				else
					goto_data_lo(t16_bank_du, t16_idx(15 downto 0));
				end if;

			-- ---------------------------------------------------------------
			-- Absolute & Absolute Long high/bank fetches
			-- ---------------------------------------------------------------
			when ST_ABS_HI =>
				th_next <= d_u;
				case opc_info_reg.addr_mode is
					when AM_JMP_ABS =>
						pc_next <= d_u & tl_reg;
						goto_fetch(pbr_reg, d_u & tl_reg);

					when AM_JSR_ABS =>
						vda_next   <= '0';
						vpa_next   <= '0';
						rwb_next   <= '1';
						state_next <= ST_JSR_IO;

					when AM_JSL =>
						pc_next    <= pc_p1;
						addr_next  <= X"00" & s_reg;
						q_next     <= pbr_reg;
						vda_next   <= '1';
						vpa_next   <= '0';
						rwb_next   <= '0';
						state_next <= ST_JSL_PUSH_PBR;

					when AM_PEA =>
						pc_next    <= pc_p1;
						addr_next  <= X"00" & s_reg;
						q_next     <= d_u;
						vda_next   <= '1';
						vpa_next   <= '0';
						rwb_next   <= '0';
						state_next <= ST_PUSH_HI;

					when AM_JMP_IND | AM_JML_IND =>
						pc_next    <= pc_p1;
						eab_next   <= X"00";
						ea_next    <= d_u & tl_reg;
						addr_next  <= X"00" & d_u & tl_reg;
						vda_next   <= '1';
						vpa_next   <= '0';
						rwb_next   <= '1';
						state_next <= ST_IND_LO;

					when AM_JMP_IND_X =>
						pc_next    <= pc_p1;
						vda_next   <= '0';
						vpa_next   <= '0';
						rwb_next   <= '1';
						state_next <= ST_JMPX_IO;

					when AM_ABS_L | AM_ABS_LX | AM_JMP_L =>
						pc_next    <= pc_p1;
						addr_next  <= pbr_reg & pc_p1;
						vda_next   <= '0';
						vpa_next   <= '1';
						rwb_next   <= '1';
						state_next <= ST_ABS_BANK;

					when AM_ABS =>
						pc_next <= pc_p1;
						goto_data_lo(dbr_reg, d_u & tl_reg);

					when AM_ABS_X | AM_ABS_Y =>
						pc_next <= pc_p1;
						if opc_info_reg.mem_op /= MEM_READ or x_eff = '0' or lo_idx_sum(8) = '1' then
							addr_next  <= dbr_reg & d_u & lo_idx_sum(7 downto 0);
							vda_next   <= '0';
							vpa_next   <= '0';
							rwb_next   <= '1';
							state_next <= ST_IDX_IO;
						else
							goto_data_lo(dbr_reg, d_u & lo_idx_sum(7 downto 0));
						end if;

					when others =>
						pc_next <= pc_p1;
						goto_fetch(pbr_reg, pc_p1);
				end case;

			when ST_ABS_BANK =>
				pc_next <= pc_p1;
				if opc_info_reg.addr_mode = AM_JMP_L then
					pbr_next <= d_u;
					pc_next  <= th_reg & tl_reg;
					goto_fetch(d_u, th_reg & tl_reg);
				elsif opc_info_reg.addr_mode = AM_ABS_L then
					goto_data_lo(d_u, th_reg & tl_reg);
				else
					goto_data_lo(t16_bank_du, t16_idx(15 downto 0));
				end if;

			when ST_IDX_IO =>
				goto_data_lo(t16_bank_dbr, t16_idx(15 downto 0));

			-- ---------------------------------------------------------------
			-- Data Read / Write / RMW cycles (using ea_p1 & data_bank_hi)
			-- ---------------------------------------------------------------
			when ST_DATA_LO =>
				if opc_info_reg.mem_op = MEM_READ then
					commit_alu8_lo;
					if is_16bit = '1' then
						addr_next   <= data_bank_hi & ea_p1(15 downto 0);
						vda_next    <= '1';
						vpa_next    <= '0';
						rwb_next    <= '1';
						alu_hi_next <= '1';
						state_next  <= ST_DATA_HI;
					else
						goto_fetch(pbr_reg, pc_reg);
					end if;
				elsif opc_info_reg.mem_op = MEM_WRITE then
					if is_16bit = '1' then
						addr_next   <= data_bank_hi & ea_p1(15 downto 0);
						q_next      <= src_val(15 downto 8);
						vda_next    <= '1';
						vpa_next    <= '0';
						rwb_next    <= '0';
						alu_hi_next <= '1';
						state_next  <= ST_DATA_HI;
					else
						goto_fetch(pbr_reg, pc_reg);
					end if;
				else
					tl_next <= d_u;
					if is_16bit = '1' then
						addr_next  <= data_bank_hi & ea_p1(15 downto 0);
						vda_next   <= '1';
						vpa_next   <= '0';
						rwb_next   <= '1';
						mlb_n_next <= '0';
						state_next <= ST_RMW_RD_HI;
					else
						vda_next   <= '0';
						vpa_next   <= '0';
						rwb_next   <= not e_reg;
						q_next     <= d_u;
						mlb_n_next <= '0';
						state_next <= ST_RMW_MOD;
					end if;
				end if;

			when ST_DATA_HI =>
				if opc_info_reg.mem_op = MEM_READ then
					commit_alu8_hi;
				end if;
				goto_fetch(pbr_reg, pc_reg);

			when ST_RMW_RD_HI =>
				th_next    <= d_u;
				vda_next   <= '0';
				vpa_next   <= '0';
				rwb_next   <= '1';
				mlb_n_next <= '0';
				state_next <= ST_RMW_MOD;

			when ST_RMW_MOD =>
				tl_next <= alu16_res(7 downto 0);
				th_next <= alu16_res(15 downto 8);
				if opc_info_reg.alu_op = ALU_TSB or opc_info_reg.alu_op = ALU_TRB then
					p_next(1) <= alu16_z;
				else
					p_next(7) <= alu16_n;
					p_next(1) <= alu16_z;
					if opc_info_reg.alu_op = ALU_ASL or opc_info_reg.alu_op = ALU_LSR or
					   opc_info_reg.alu_op = ALU_ROL or opc_info_reg.alu_op = ALU_ROR then
						p_next(0) <= alu16_c;
					end if;
				end if;
				vda_next   <= '1';
				vpa_next   <= '0';
				rwb_next   <= '0';
				mlb_n_next <= '0';
				if is_16bit = '1' then
					q_next     <= alu16_res(15 downto 8);
					state_next <= ST_RMW_WR_HI;
				else
					q_next     <= alu16_res(7 downto 0);
					state_next <= ST_RMW_WR_LO;
				end if;

			when ST_RMW_WR_HI =>
				addr_next  <= eab_reg & ea_reg;
				q_next     <= tl_reg;
				vda_next   <= '1';
				vpa_next   <= '0';
				rwb_next   <= '0';
				mlb_n_next <= '0';
				state_next <= ST_RMW_WR_LO;

			when ST_RMW_WR_LO =>
				goto_fetch(pbr_reg, pc_reg);

			-- ---------------------------------------------------------------
			-- Stack Push & Pull (using shared s_step)
			-- ---------------------------------------------------------------
			when ST_PUSH_HI =>
				s_next    <= s_step;
				addr_next <= X"00" & s_step;
				if opc_info_reg.addr_mode = AM_PEA or opc_info_reg.addr_mode = AM_PEI or
				   opc_info_reg.addr_mode = AM_PER then
					q_next <= tl_reg;
				else
					q_next <= src_val(7 downto 0);
				end if;
				vda_next   <= '1';
				vpa_next   <= '0';
				rwb_next   <= '0';
				state_next <= ST_PUSH_LO;

			when ST_PUSH_LO =>
				if e_reg = '1' then
					s_next <= X"01" & s_step(7 downto 0);
				else
					s_next <= s_step;
				end if;
				goto_fetch(pbr_reg, pc_reg);

			when ST_PULL_IO =>
				s_next    <= s_step;
				addr_next <= X"00" & s_step;
				vda_next  <= '1';
				vpa_next  <= '0';
				rwb_next  <= '1';
				if opc_info_reg.addr_mode = AM_PULL then
					state_next <= ST_PULL_LO;
				elsif opc_info_reg.addr_mode = AM_RTI then
					state_next <= ST_RTI_P;
				else
					state_next <= ST_RET_PCL;
				end if;

			when ST_PULL_LO =>
				commit_alu8_lo;
				if is_16bit = '1' then
					s_next     <= s_step;
					addr_next  <= X"00" & s_step;
					vda_next   <= '1';
					vpa_next   <= '0';
					rwb_next    <= '1';
					alu_hi_next <= '1';
					state_next  <= ST_PULL_HI;
				else
					if e_reg = '1' then
						s_next(15 downto 8) <= X"01";
					end if;
					goto_fetch(pbr_reg, pc_reg);
				end if;

			when ST_PULL_HI =>
				commit_alu8_hi;
				if e_reg = '1' then
					s_next(15 downto 8) <= X"01";
				end if;
				goto_fetch(pbr_reg, pc_reg);

			-- ---------------------------------------------------------------
			-- JSR / JSL / JSR (a,x) / JMP (a,x) / RTS / RTL / RTI
			-- ---------------------------------------------------------------
			when ST_JSR_IO =>
				addr_next  <= X"00" & s_reg;
				q_next     <= pc_reg(15 downto 8);
				vda_next   <= '1';
				vpa_next   <= '0';
				rwb_next   <= '0';
				state_next <= ST_JSR_PUSH_H;

			when ST_JSR_PUSH_H =>
				s_next     <= s_step;
				addr_next  <= X"00" & s_step;
				q_next     <= pc_reg(7 downto 0);
				vda_next   <= '1';
				vpa_next   <= '0';
				rwb_next   <= '0';
				state_next <= ST_JSR_PUSH_L;

			when ST_JSR_PUSH_L =>
				if e_reg = '1' then
					s_next <= X"01" & s_step(7 downto 0);
				else
					s_next <= s_step;
				end if;
				pc_next <= th_reg & tl_reg;
				goto_fetch(pbr_reg, th_reg & tl_reg);

			when ST_JSL_PUSH_PBR =>
				vda_next   <= '0';
				vpa_next   <= '0';
				rwb_next   <= '1';
				state_next <= ST_JSL_IO;

			when ST_JSL_IO =>
				s_next     <= s_step;
				addr_next  <= pbr_reg & pc_reg;
				vda_next   <= '0';
				vpa_next   <= '1';
				rwb_next   <= '1';
				state_next <= ST_JSL_BANK;

			when ST_JSL_BANK =>
				pbr_next   <= d_u;
				addr_next  <= X"00" & s_reg;
				q_next     <= pc_reg(15 downto 8);
				vda_next   <= '1';
				vpa_next   <= '0';
				rwb_next   <= '0';
				state_next <= ST_JSR_PUSH_H;

			when ST_JSRX_PUSH_H =>
				s_next     <= s_step;
				addr_next  <= X"00" & s_step;
				q_next     <= pc_reg(7 downto 0);
				vda_next   <= '1';
				vpa_next   <= '0';
				rwb_next   <= '0';
				state_next <= ST_JSRX_PUSH_L;

			when ST_JSRX_PUSH_L =>
				s_next     <= s_step;
				addr_next  <= pbr_reg & pc_reg;
				vda_next   <= '0';
				vpa_next   <= '1';
				rwb_next   <= '1';
				state_next <= ST_JSRX_AAH;

			when ST_JSRX_AAH =>
				th_next    <= d_u;
				vda_next   <= '0';
				vpa_next   <= '0';
				rwb_next   <= '1';
				state_next <= ST_JMPX_IO;

			when ST_JMPX_IO =>
				eab_next   <= pbr_reg;
				ea_next    <= t16_idx(15 downto 0);
				addr_next  <= pbr_reg & t16_idx(15 downto 0);
				vda_next   <= '1';
				vpa_next   <= '0';
				rwb_next   <= '1';
				state_next <= ST_IND_LO;

			when ST_RET_PCL =>
				tl_next    <= d_u;
				s_next     <= s_step;
				addr_next  <= X"00" & s_step;
				vda_next   <= '1';
				vpa_next   <= '0';
				rwb_next   <= '1';
				state_next <= ST_RET_PCH;

			when ST_RET_PCH =>
				th_next <= d_u;
				if opc_info_reg.addr_mode = AM_RTS then
					vda_next   <= '0';
					vpa_next   <= '0';
					rwb_next   <= '1';
					state_next <= ST_RTS_IO;
				else
					s_next     <= s_step;
					addr_next  <= X"00" & s_step;
					vda_next   <= '1';
					vpa_next   <= '0';
					rwb_next   <= '1';
					state_next <= ST_RET_PBR;
				end if;

			when ST_RTS_IO =>
				pc_next <= t16_p1;
				goto_fetch(pbr_reg, t16_p1);

			when ST_RET_PBR =>
				pbr_next <= d_u;
				if opc_info_reg.addr_mode = AM_RTL then
					pc_next <= t16_p1;
					if e_reg = '1' then
						s_next(15 downto 8) <= X"01";
					end if;
					goto_fetch(d_u, t16_p1);
				else
					p_next <= eab_reg;
					if eab_reg(4) = '1' then
						x_next(15 downto 8) <= X"00";
						y_next(15 downto 8) <= X"00";
					end if;
					pc_next <= th_reg & tl_reg;
					goto_fetch(d_u, th_reg & tl_reg);
				end if;

			when ST_RTI_P =>
				eab_next   <= d_u;
				s_next     <= s_step;
				addr_next  <= X"00" & s_step;
				vda_next   <= '1';
				vpa_next   <= '0';
				rwb_next   <= '1';
				state_next <= ST_RTI_PCL;

			when ST_RTI_PCL =>
				tl_next    <= d_u;
				s_next     <= s_step;
				addr_next  <= X"00" & s_step;
				vda_next   <= '1';
				vpa_next   <= '0';
				rwb_next   <= '1';
				state_next <= ST_RTI_PCH;

			when ST_RTI_PCH =>
				th_next <= d_u;
				if e_reg = '0' then
					s_next     <= s_step;
					addr_next  <= X"00" & s_step;
					vda_next   <= '1';
					vpa_next   <= '0';
					rwb_next   <= '1';
					state_next <= ST_RET_PBR;
				else
					p_next  <= eab_reg(7 downto 6) & "11" & eab_reg(3 downto 0);
					pc_next <= d_u & tl_reg;
					goto_fetch(pbr_reg, d_u & tl_reg);
				end if;

			-- ---------------------------------------------------------------
			-- Hardware & Software Interrupts
			-- ---------------------------------------------------------------
			when ST_INT_IO =>
				addr_next <= X"00" & s_reg;
				vda_next  <= '1';
				vpa_next  <= '0';
				if int_type_reg = INT_RESET then
					rwb_next <= '1';
				else
					rwb_next <= '0';
				end if;
				if e_reg = '0' then
					q_next     <= pbr_reg;
					state_next <= ST_INT_PUSH_PBR;
				else
					q_next     <= pc_reg(15 downto 8);
					state_next <= ST_INT_PUSH_PCH;
				end if;

			when ST_INT_PUSH_PBR =>
				s_next     <= s_step;
				addr_next  <= X"00" & s_step;
				q_next     <= pc_reg(15 downto 8);
				vda_next   <= '1';
				vpa_next   <= '0';
				if int_type_reg = INT_RESET then rwb_next <= '1'; else rwb_next <= '0'; end if;
				state_next <= ST_INT_PUSH_PCH;

			when ST_INT_PUSH_PCH =>
				s_next     <= s_step;
				addr_next  <= X"00" & s_step;
				q_next     <= pc_reg(7 downto 0);
				vda_next   <= '1';
				vpa_next   <= '0';
				if int_type_reg = INT_RESET then rwb_next <= '1'; else rwb_next <= '0'; end if;
				state_next <= ST_INT_PUSH_PCL;

			when ST_INT_PUSH_PCL =>
				s_next     <= s_step;
				addr_next  <= X"00" & s_step;
				q_next     <= p_push_val;
				vda_next   <= '1';
				vpa_next   <= '0';
				if int_type_reg = INT_RESET then rwb_next <= '1'; else rwb_next <= '0'; end if;
				state_next <= ST_INT_PUSH_P;

			when ST_INT_PUSH_P =>
				s_next <= s_step;
				if e_reg = '1' then
					case int_type_reg is
						when INT_COP   => vec_lo := X"FFF4";
						when INT_ABORT => vec_lo := X"FFF8";
						when INT_NMI   => vec_lo := X"FFFA";
						when INT_RESET => vec_lo := X"FFFC";
						when others    => vec_lo := X"FFFE";
					end case;
				else
					case int_type_reg is
						when INT_COP   => vec_lo := X"FFE4";
						when INT_BRK   => vec_lo := X"FFE6";
						when INT_ABORT => vec_lo := X"FFE8";
						when INT_NMI   => vec_lo := X"FFEA";
						when INT_RESET => vec_lo := X"FFFC";
						when others    => vec_lo := X"FFEE";
					end case;
				end if;
				p_next(2)  <= '1';
				p_next(3)  <= '0';
				pbr_next   <= X"00";
				ea_next    <= vec_lo;
				addr_next  <= X"00" & vec_lo;
				vda_next   <= '1';
				vpa_next   <= '0';
				vpb_n_next <= '0';
				rwb_next   <= '1';
				state_next <= ST_INT_VEC_LO;

			when ST_INT_VEC_LO =>
				tl_next    <= d_u;
				addr_next  <= X"00" & ea_p1(15 downto 0);
				vda_next   <= '1';
				vpa_next   <= '0';
				vpb_n_next <= '0';
				rwb_next   <= '1';
				state_next <= ST_INT_VEC_HI;

			when ST_INT_VEC_HI =>
				pc_next <= d_u & tl_reg;
				goto_fetch(X"00", d_u & tl_reg);

			-- ---------------------------------------------------------------
			-- Block Move (MVN / MVP)
			-- ---------------------------------------------------------------
			when ST_BLK_SBA =>
				eab_next   <= d_u;
				addr_next  <= d_u & x_reg;
				vda_next   <= '1';
				vpa_next   <= '0';
				rwb_next   <= '1';
				state_next <= ST_BLK_RD;

			when ST_BLK_RD =>
				tl_next    <= d_u;
				addr_next  <= dbr_reg & y_reg;
				q_next     <= d_u;
				vda_next   <= '1';
				vpa_next   <= '0';
				rwb_next   <= '0';
				state_next <= ST_BLK_WR;

			when ST_BLK_WR =>
				if opc_info_reg.addr_mode = AM_MVN then
					blk_delta := X"0001";
				else
					blk_delta := X"FFFF";
				end if;
				blk_x := x_reg + blk_delta;
				blk_y := y_reg + blk_delta;
				if x_eff = '1' then
					x_next <= X"00" & blk_x(7 downto 0);
					y_next <= X"00" & blk_y(7 downto 0);
				else
					x_next <= blk_x;
					y_next <= blk_y;
				end if;
				a_next     <= a_reg - 1;
				vda_next   <= '0';
				vpa_next   <= '0';
				rwb_next   <= '1';
				state_next <= ST_BLK_IO1;

			when ST_BLK_IO1 =>
				vda_next   <= '0';
				vpa_next   <= '0';
				rwb_next   <= '1';
				state_next <= ST_BLK_IO2;

			when ST_BLK_IO2 =>
				if a_reg = X"FFFF" then
					pc_next <= pc_p1;
					goto_fetch(pbr_reg, pc_p1);
				else
					pc_next <= pc_rel_sum;
					goto_fetch(pbr_reg, pc_rel_sum);
				end if;

		end case;

		-- Suppress external memory writes on remaining cycles of an aborted instruction
		if enable_abort and abort_armed_reg = '1' and (abort_pend_reg = '1' or (abort_prev_reg = '1' and abort_n = '0')) then
			rwb_next <= '1';
		end if;
	end process;

	-- =======================================================================
	-- Pong Chu single sequential register process
	-- =======================================================================
	regs_proc : process(clk, reset_n)
	begin
		if reset_n = '0' then
			state_reg       <= ST_RESET_HOLD;
			opcode_reg      <= X"EA";
			opc_info_reg    <= OPCODE_TABLE(16#EA#);
			int_type_reg    <= INT_RESET;
			pc_reg          <= X"0000";
			pbr_reg         <= X"00";
			dbr_reg         <= X"00";
			a_reg           <= X"0000";
			x_reg           <= X"0000";
			y_reg           <= X"0000";
			s_reg           <= X"01FF";
			d_reg           <= X"0000";
			p_reg           <= "00110100"; -- M=1, X=1, D=0, I=1
			e_reg           <= '1';
			tl_reg          <= X"00";
			th_reg          <= X"00";
			ea_reg          <= X"0000";
			eab_reg         <= X"00";
			alu_c_mid_reg   <= '0';
			alu_z_lo_reg    <= '0';
			alu_hi_reg      <= '0';
			addr_reg        <= X"000000";
			q_reg           <= X"00";
			rwb_reg         <= '1';
			vda_reg         <= '0';
			vpa_reg         <= '0';
			vpb_n_reg       <= '1';
			mlb_n_reg       <= '1';
			wait_n_reg      <= '1';
			stopped_reg     <= '0';
			nmi_prev_reg    <= '1';
			nmi_pend_reg    <= '0';
			nmi_latched_reg <= '0';
			irq_latched_reg <= '0';
			if enable_abort then
				abort_prev_reg  <= '1';
				abort_pend_reg  <= '0';
				abort_armed_reg <= '0';
				sh_pc_reg       <= X"0000";
				sh_pbr_reg      <= X"00";
				sh_dbr_reg      <= X"00";
				sh_a_reg        <= X"0000";
				sh_x_reg        <= X"0000";
				sh_y_reg        <= X"0000";
				sh_s_reg        <= X"01FF";
				sh_d_reg        <= X"0000";
				sh_p_reg        <= "00110100";
				sh_e_reg        <= '1';
			end if;
		elsif rising_edge(clk) then
			if enable_test_load and test_load = '1' then
				state_reg       <= ST_FETCH;
				opcode_reg      <= X"EA";
				opc_info_reg    <= OPCODE_TABLE(16#EA#);
				int_type_reg    <= INT_NONE;
				pc_reg          <= unsigned(test_pc);
				pbr_reg         <= unsigned(test_pbr);
				dbr_reg         <= unsigned(test_dbr);
				a_reg           <= unsigned(test_a);
				if test_e = '1' or test_p(4) = '1' then
					x_reg <= X"00" & unsigned(test_x(7 downto 0));
					y_reg <= X"00" & unsigned(test_y(7 downto 0));
				else
					x_reg <= unsigned(test_x);
					y_reg <= unsigned(test_y);
				end if;
				if test_e = '1' then
					s_reg <= X"01" & unsigned(test_s(7 downto 0));
					p_reg <= unsigned(test_p(7 downto 6)) & "11" & unsigned(test_p(3 downto 0));
				else
					s_reg <= unsigned(test_s);
					p_reg <= unsigned(test_p);
				end if;
				d_reg           <= unsigned(test_d);
				e_reg           <= test_e;
				tl_reg          <= X"00";
				th_reg          <= X"00";
				ea_reg          <= X"0000";
				eab_reg         <= X"00";
				alu_c_mid_reg   <= '0';
				alu_z_lo_reg    <= '0';
				alu_hi_reg      <= '0';
				addr_reg        <= unsigned(test_pbr) & unsigned(test_pc);
				q_reg           <= X"00";
				rwb_reg         <= '1';
				vda_reg         <= '1';
				vpa_reg         <= '1';
				vpb_n_reg       <= '1';
				mlb_n_reg       <= '1';
				wait_n_reg      <= '1';
				stopped_reg     <= '0';
				nmi_prev_reg    <= '1';
				nmi_pend_reg    <= '0';
				nmi_latched_reg <= '0';
				irq_latched_reg <= '0';
				if enable_abort then
					abort_prev_reg  <= '1';
					abort_pend_reg  <= '0';
					abort_armed_reg <= '0';
				end if;
			elsif enable = '1' then
				nmi_prev_reg <= nmi_prev_next;
				if nmi_prev_reg = '1' and nmi_n = '0' then
					nmi_pend_reg <= '1';
				elsif rdy_in = '1' then
					nmi_pend_reg <= nmi_pend_next;
				end if;

				if enable_abort then
					abort_prev_reg <= abort_prev_next;
					if abort_prev_reg = '1' and abort_n = '0' then
						abort_pend_reg <= '1';
					elsif rdy_in = '1' then
						abort_pend_reg <= abort_pend_next;
					end if;
				end if;

				if rdy_in = '1' then
					state_reg       <= state_next;
					opcode_reg      <= opcode_next;
					opc_info_reg    <= opc_info_next;
					int_type_reg    <= int_type_next;
					pc_reg          <= pc_next;
					pbr_reg         <= pbr_next;
					dbr_reg         <= dbr_next;
					a_reg           <= a_next;
					x_reg           <= x_next;
					y_reg           <= y_next;
					s_reg           <= s_next;
					d_reg           <= d_next;
					p_reg           <= p_next;
					e_reg           <= e_next;
					tl_reg          <= tl_next;
					th_reg          <= th_next;
					ea_reg          <= ea_next;
					eab_reg         <= eab_next;
					alu_c_mid_reg   <= alu_c_mid_next;
					alu_z_lo_reg    <= alu_z_lo_next;
					alu_hi_reg      <= alu_hi_next;
					addr_reg        <= addr_next;
					q_reg           <= q_next;
					rwb_reg         <= rwb_next;
					vda_reg         <= vda_next;
					vpa_reg         <= vpa_next;
					vpb_n_reg       <= vpb_n_next;
					mlb_n_reg       <= mlb_n_next;
					wait_n_reg      <= wait_n_next;
					stopped_reg     <= stopped_next;
					nmi_latched_reg <= nmi_latched_next;
					irq_latched_reg <= irq_latched_next;

					if enable_abort then
						abort_armed_reg <= abort_armed_next;
						sh_pc_reg       <= sh_pc_next;
						sh_pbr_reg      <= sh_pbr_next;
						sh_dbr_reg      <= sh_dbr_next;
						sh_a_reg        <= sh_a_next;
						sh_x_reg        <= sh_x_next;
						sh_y_reg        <= sh_y_next;
						sh_s_reg        <= sh_s_next;
						sh_d_reg        <= sh_d_next;
						sh_p_reg        <= sh_p_next;
						sh_e_reg        <= sh_e_next;
					end if;
				end if;
			end if;
		end if;
	end process;

	-- Registered output assignments
	addr    <= std_logic_vector(addr_reg);
	addr_next_out <= std_logic_vector(addr_next);  -- lets a cache's block RAM register the address together with addr
	q       <= std_logic_vector(q_reg);
	rwb     <= rwb_reg;
	vda     <= vda_reg;
	vpa     <= vpa_reg;
	vpb_n   <= vpb_n_reg;
	mlb_n   <= mlb_n_reg;
	e_out   <= e_reg;
	m_out   <= m_eff;
	x_out   <= x_eff;
	wait_n  <= wait_n_reg;
	stopped <= stopped_reg;

	-- Debug outputs
	debug_pc     <= std_logic_vector(pc_reg);
	debug_pbr    <= std_logic_vector(pbr_reg);
	debug_dbr    <= std_logic_vector(dbr_reg);
	debug_a      <= std_logic_vector(a_reg);
	debug_x      <= std_logic_vector(x_reg);
	debug_y      <= std_logic_vector(y_reg);
	debug_s      <= std_logic_vector(s_reg);
	debug_d      <= std_logic_vector(d_reg);
	debug_p      <= std_logic_vector(p_reg);
	debug_e      <= e_reg;
	debug_opcode <= std_logic_vector(opcode_reg);

end architecture rtl;
