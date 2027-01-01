---------------------------------------------------------------------------
-- Cycle-exact W65C816S CPU package and 256-entry opcode decode table
-- Table-driven style inspired by Peter Wendrich's cpu_65xx,
-- designed for Pong Chu _next/_reg architecture on Cyclone 10 LP (>50 MHz).
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package cpu_65816_pkg is

	-- Addressing / bus-cycle execution mode (fits in 6 bits)
	type addr_mode_t is (
		AM_IMP,       -- 2-cycle implied / accumulator
		AM_XBA,       -- 3-cycle XBA
		AM_WDM,       -- 2-cycle WDM (2-byte NOP, VDA=0 VPA=0 on cycle 2)
		AM_WAI,       -- 3-cycle WAI + wait state
		AM_STP,       -- 3-cycle STP + stop state
		AM_IMM,       -- 2/3-cycle immediate (#)
		AM_IMM_P,     -- 3-cycle REP / SEP (#)
		AM_REL8,      -- 2/3/4-cycle relative branch (r)
		AM_REL16,     -- 4-cycle BRL (rl)
		AM_DP,        -- Direct page (d)
		AM_DP_X,      -- Direct page indexed X (d,x)
		AM_DP_Y,      -- Direct page indexed Y (d,y)
		AM_DP_IND,    -- Direct indirect (d)
		AM_DP_IND_L,  -- Direct indirect long [d]
		AM_DP_X_IND,  -- Direct indexed indirect (d,x)
		AM_DP_IND_Y,  -- Direct indirect indexed (d),y
		AM_DP_IND_LY, -- Direct indirect long indexed [d],y
		AM_ABS,       -- Absolute (a)
		AM_ABS_X,     -- Absolute indexed X (a,x)
		AM_ABS_Y,     -- Absolute indexed Y (a,y)
		AM_ABS_L,     -- Absolute long (al)
		AM_ABS_LX,    -- Absolute long indexed X (al,x)
		AM_SR,        -- Stack relative (d,s)
		AM_SR_IND_Y,  -- Stack relative indirect indexed (d,s),y
		AM_PUSH,      -- PHA/PHX/PHY/PHP/PHB/PHK/PHD
		AM_PULL,      -- PLA/PLX/PLY/PLP/PLB/PLD
		AM_PEA,       -- Push effective absolute address
		AM_PEI,       -- Push effective indirect address
		AM_PER,       -- Push effective PC-relative address
		AM_JMP_ABS,   -- JMP a
		AM_JMP_L,     -- JMP al
		AM_JMP_IND,   -- JMP (a)
		AM_JML_IND,   -- JML [a]
		AM_JMP_IND_X, -- JMP (a,x)
		AM_JSR_ABS,   -- JSR a
		AM_JSL,       -- JSL al
		AM_JSR_IND_X, -- JSR (a,x)
		AM_RTS,       -- RTS
		AM_RTL,       -- RTL
		AM_RTI,       -- RTI
		AM_BRK,       -- BRK
		AM_COP,       -- COP
		AM_MVN,       -- MVN (block move negative, X++/Y++)
		AM_MVP        -- MVP (block move positive, X--/Y--)
	);

	-- Operand / register width selection
	type size_mode_t is (
		SZ_8,   -- Always 8-bit
		SZ_M,   -- 8-bit when M=1 (or E=1), 16-bit when M=0
		SZ_X,   -- 8-bit when X=1 (or E=1), 16-bit when X=0
		SZ_16   -- Always 16-bit
	);

	-- Memory access direction
	type mem_op_t is (
		MEM_NONE,
		MEM_READ,
		MEM_WRITE,
		MEM_RMW
	);

	-- Register source (feeds store data, push data, register transfers, or compare left-hand side)
	type src_reg_t is (
		SRC_T,    -- Memory/immediate operand latched in T (TH:TL)
		SRC_A,    -- Accumulator (C = B:A)
		SRC_X,    -- Index X
		SRC_Y,    -- Index Y
		SRC_S,    -- Stack pointer S
		SRC_D,    -- Direct page D
		SRC_P,    -- Status register P
		SRC_DBR,  -- Data bank register DBR
		SRC_PBR,  -- Program bank register PBR
		SRC_ZERO  -- Constant 0 (for STZ)
	);

	-- Destination register written at instruction commit
	type dst_reg_t is (
		DST_NONE,
		DST_A,    -- Accumulator (8-bit A if M=1, 16-bit C if M=0)
		DST_C16,  -- Full 16-bit accumulator C regardless of M (TDC, TSC)
		DST_X,    -- Index X (8-bit XL if X=1, 16-bit X if X=0)
		DST_Y,    -- Index Y (8-bit YL if X=1, 16-bit Y if X=0)
		DST_S,    -- Stack pointer S (SH forced to 01 in E=1)
		DST_D,    -- Direct page D (always 16-bit)
		DST_DBR,  -- Data bank register (8-bit)
		DST_P,    -- Status register P (PLP/RTI/REP/SEP)
		DST_XBA,  -- Swap A and B, set N/Z from new A(7 downto 0)
		DST_XCE   -- Exchange C and E
	);

	-- ALU operation
	type alu_op_t is (
		ALU_PASS,    -- Pass operand through (LDA/LDX/LDY/transfers/pulls/stores)
		ALU_ORA,     -- A or T
		ALU_AND,     -- A and T
		ALU_EOR,     -- A xor T
		ALU_ADC,     -- A + T + C (supports 8-bit & two-step 16-bit BCD)
		ALU_SBC,     -- A - T - !C (supports 8-bit & two-step 16-bit BCD)
		ALU_CMP,     -- reg - T (A/X/Y selected by src_reg)
		ALU_BIT,     -- A and T -> Z; T(msb/msb-1) -> N/V
		ALU_BIT_IMM, -- A and T -> Z only
		ALU_ASL,     -- Shift left
		ALU_LSR,     -- Shift right
		ALU_ROL,     -- Rotate left through C
		ALU_ROR,     -- Rotate right through C
		ALU_INC,     -- +1
		ALU_DEC,     -- -1
		ALU_TSB,     -- Z = (A & T == 0), result = T or A
		ALU_TRB,     -- Z = (A & T == 0), result = T and (not A)
		ALU_REP,     -- P and (not T)
		ALU_SEP,     -- P or T
		ALU_CLC,
		ALU_SEC,
		ALU_CLI,
		ALU_SEI,
		ALU_CLV,
		ALU_CLD,
		ALU_SED
	);

	type opcode_info_t is record
		addr_mode : addr_mode_t;
		size_mode : size_mode_t;
		mem_op    : mem_op_t;
		src_reg   : src_reg_t;
		dst_reg   : dst_reg_t;
		alu_op    : alu_op_t;
		update_nz : std_logic;
		c2_vpa    : std_logic; -- VPA value on cycle 2 (precomputed in ROM for shallow ST_FETCH)
		new_stack : std_logic; -- '1' for new 65816 stack ops that don't wrap within page 1 mid-instruction
		dp_wrap   : std_logic; -- '1' for classic DP modes that wrap page when E=1 and DL=0
		use_y     : std_logic; -- '1' for Y-indexed addressing modes (precomputed in ROM for shallow idx16 mux)
	end record;

	type opcode_table_t is array (0 to 255) of opcode_info_t;

	-- Helper function to keep the 256-entry table compact and aligned
	function op(
		am  : addr_mode_t;
		sz  : size_mode_t;
		mem : mem_op_t;
		src : src_reg_t;
		dst : dst_reg_t;
		alu : alu_op_t;
		nz  : std_logic
	) return opcode_info_t;

	constant OPCODE_TABLE : opcode_table_t;

end package cpu_65816_pkg;

package body cpu_65816_pkg is

	function op(
		am  : addr_mode_t;
		sz  : size_mode_t;
		mem : mem_op_t;
		src : src_reg_t;
		dst : dst_reg_t;
		alu : alu_op_t;
		nz  : std_logic
	) return opcode_info_t is
		variable res : opcode_info_t;
	begin
		res.addr_mode := am;
		res.size_mode := sz;
		res.mem_op    := mem;
		res.src_reg   := src;
		res.dst_reg   := dst;
		res.alu_op    := alu;
		res.update_nz := nz;

		-- Cycle 2 VPA: '0' for 1-byte implied/stack/return/WDM/WAI/STP/XBA, '1' for operand fetches
		case am is
			when AM_IMP | AM_XBA | AM_WDM | AM_WAI | AM_STP |
			     AM_PUSH | AM_PULL | AM_RTS | AM_RTL | AM_RTI =>
				res.c2_vpa := '0';
			when others =>
				res.c2_vpa := '1';
		end case;

		-- New 65816 stack ops that step 16-bit S during execution even in E=1,
		-- then force SH <= 0x01 at instruction completion
		if am = AM_PEA or am = AM_PEI or am = AM_PER or
		   am = AM_JSL or am = AM_RTL or am = AM_JSR_IND_X or
		   dst = DST_DBR or
		   ((am = AM_PUSH or am = AM_PULL) and sz = SZ_16) then
			res.new_stack := '1';
		else
			res.new_stack := '0';
		end if;

		-- Classic DP modes wrap within DH page when E=1 and DL=0
		case am is
			when AM_DP | AM_DP_X | AM_DP_Y | AM_DP_IND | AM_DP_X_IND | AM_DP_IND_Y =>
				res.dp_wrap := '1';
			when others =>
				res.dp_wrap := '0';
		end case;

		-- Y-indexed addressing modes (avoids 5-way addr_mode compare on idx16/lo_idx_sum path)
		case am is
			when AM_ABS_Y | AM_DP_Y | AM_DP_IND_Y | AM_DP_IND_LY | AM_SR_IND_Y =>
				res.use_y := '1';
			when others =>
				res.use_y := '0';
		end case;

		return res;
	end function;


	constant OPCODE_TABLE : opcode_table_t := (
		-- 0x00 .. 0x0F
		16#00# => op(AM_BRK,       SZ_8,  MEM_NONE,  SRC_P,    DST_NONE, ALU_PASS, '0'), -- 00 BRK s
		16#01# => op(AM_DP_X_IND,  SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ORA,  '1'), -- 01 ORA (d,x)
		16#02# => op(AM_COP,       SZ_8,  MEM_NONE,  SRC_P,    DST_NONE, ALU_PASS, '0'), -- 02 COP s
		16#03# => op(AM_SR,        SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ORA,  '1'), -- 03 ORA d,s
		16#04# => op(AM_DP,        SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_TSB,  '0'), -- 04 TSB d
		16#05# => op(AM_DP,        SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ORA,  '1'), -- 05 ORA d
		16#06# => op(AM_DP,        SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_ASL,  '1'), -- 06 ASL d
		16#07# => op(AM_DP_IND_L,  SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ORA,  '1'), -- 07 ORA [d]
		16#08# => op(AM_PUSH,      SZ_8,  MEM_WRITE, SRC_P,    DST_NONE, ALU_PASS, '0'), -- 08 PHP s
		16#09# => op(AM_IMM,       SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ORA,  '1'), -- 09 ORA #
		16#0A# => op(AM_IMP,       SZ_M,  MEM_NONE,  SRC_A,    DST_A,    ALU_ASL,  '1'), -- 0A ASL A
		16#0B# => op(AM_PUSH,      SZ_16, MEM_WRITE, SRC_D,    DST_NONE, ALU_PASS, '0'), -- 0B PHD s
		16#0C# => op(AM_ABS,       SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_TSB,  '0'), -- 0C TSB a
		16#0D# => op(AM_ABS,       SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ORA,  '1'), -- 0D ORA a
		16#0E# => op(AM_ABS,       SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_ASL,  '1'), -- 0E ASL a
		16#0F# => op(AM_ABS_L,     SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ORA,  '1'), -- 0F ORA al

		-- 0x10 .. 0x1F
		16#10# => op(AM_REL8,      SZ_8,  MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- 10 BPL r
		16#11# => op(AM_DP_IND_Y,  SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ORA,  '1'), -- 11 ORA (d),y
		16#12# => op(AM_DP_IND,    SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ORA,  '1'), -- 12 ORA (d)
		16#13# => op(AM_SR_IND_Y,  SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ORA,  '1'), -- 13 ORA (d,s),y
		16#14# => op(AM_DP,        SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_TRB,  '0'), -- 14 TRB d
		16#15# => op(AM_DP_X,      SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ORA,  '1'), -- 15 ORA d,x
		16#16# => op(AM_DP_X,      SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_ASL,  '1'), -- 16 ASL d,x
		16#17# => op(AM_DP_IND_LY, SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ORA,  '1'), -- 17 ORA [d],y
		16#18# => op(AM_IMP,       SZ_8,  MEM_NONE,  SRC_P,    DST_NONE, ALU_CLC,  '0'), -- 18 CLC i
		16#19# => op(AM_ABS_Y,     SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ORA,  '1'), -- 19 ORA a,y
		16#1A# => op(AM_IMP,       SZ_M,  MEM_NONE,  SRC_A,    DST_A,    ALU_INC,  '1'), -- 1A INC A
		16#1B# => op(AM_IMP,       SZ_16, MEM_NONE,  SRC_A,    DST_S,    ALU_PASS, '0'), -- 1B TCS i
		16#1C# => op(AM_ABS,       SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_TRB,  '0'), -- 1C TRB a
		16#1D# => op(AM_ABS_X,     SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ORA,  '1'), -- 1D ORA a,x
		16#1E# => op(AM_ABS_X,     SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_ASL,  '1'), -- 1E ASL a,x
		16#1F# => op(AM_ABS_LX,    SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ORA,  '1'), -- 1F ORA al,x

		-- 0x20 .. 0x2F
		16#20# => op(AM_JSR_ABS,   SZ_8,  MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- 20 JSR a
		16#21# => op(AM_DP_X_IND,  SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_AND,  '1'), -- 21 AND (d,x)
		16#22# => op(AM_JSL,       SZ_8,  MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- 22 JSL al
		16#23# => op(AM_SR,        SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_AND,  '1'), -- 23 AND d,s
		16#24# => op(AM_DP,        SZ_M,  MEM_READ,  SRC_T,    DST_NONE, ALU_BIT,  '0'), -- 24 BIT d
		16#25# => op(AM_DP,        SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_AND,  '1'), -- 25 AND d
		16#26# => op(AM_DP,        SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_ROL,  '1'), -- 26 ROL d
		16#27# => op(AM_DP_IND_L,  SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_AND,  '1'), -- 27 AND [d]
		16#28# => op(AM_PULL,      SZ_8,  MEM_READ,  SRC_T,    DST_P,    ALU_PASS, '0'), -- 28 PLP s
		16#29# => op(AM_IMM,       SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_AND,  '1'), -- 29 AND #
		16#2A# => op(AM_IMP,       SZ_M,  MEM_NONE,  SRC_A,    DST_A,    ALU_ROL,  '1'), -- 2A ROL A
		16#2B# => op(AM_PULL,      SZ_16, MEM_READ,  SRC_T,    DST_D,    ALU_PASS, '1'), -- 2B PLD s
		16#2C# => op(AM_ABS,       SZ_M,  MEM_READ,  SRC_T,    DST_NONE, ALU_BIT,  '0'), -- 2C BIT a
		16#2D# => op(AM_ABS,       SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_AND,  '1'), -- 2D AND a
		16#2E# => op(AM_ABS,       SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_ROL,  '1'), -- 2E ROL a
		16#2F# => op(AM_ABS_L,     SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_AND,  '1'), -- 2F AND al

		-- 0x30 .. 0x3F
		16#30# => op(AM_REL8,      SZ_8,  MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- 30 BMI r
		16#31# => op(AM_DP_IND_Y,  SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_AND,  '1'), -- 31 AND (d),y
		16#32# => op(AM_DP_IND,    SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_AND,  '1'), -- 32 AND (d)
		16#33# => op(AM_SR_IND_Y,  SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_AND,  '1'), -- 33 AND (d,s),y
		16#34# => op(AM_DP_X,      SZ_M,  MEM_READ,  SRC_T,    DST_NONE, ALU_BIT,  '0'), -- 34 BIT d,x
		16#35# => op(AM_DP_X,      SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_AND,  '1'), -- 35 AND d,x
		16#36# => op(AM_DP_X,      SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_ROL,  '1'), -- 36 ROL d,x
		16#37# => op(AM_DP_IND_LY, SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_AND,  '1'), -- 37 AND [d],y
		16#38# => op(AM_IMP,       SZ_8,  MEM_NONE,  SRC_P,    DST_NONE, ALU_SEC,  '0'), -- 38 SEC i
		16#39# => op(AM_ABS_Y,     SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_AND,  '1'), -- 39 AND a,y
		16#3A# => op(AM_IMP,       SZ_M,  MEM_NONE,  SRC_A,    DST_A,    ALU_DEC,  '1'), -- 3A DEC A
		16#3B# => op(AM_IMP,       SZ_16, MEM_NONE,  SRC_S,    DST_C16,  ALU_PASS, '1'), -- 3B TSC i
		16#3C# => op(AM_ABS_X,     SZ_M,  MEM_READ,  SRC_T,    DST_NONE, ALU_BIT,  '0'), -- 3C BIT a,x
		16#3D# => op(AM_ABS_X,     SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_AND,  '1'), -- 3D AND a,x
		16#3E# => op(AM_ABS_X,     SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_ROL,  '1'), -- 3E ROL a,x
		16#3F# => op(AM_ABS_LX,    SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_AND,  '1'), -- 3F AND al,x

		-- 0x40 .. 0x4F
		16#40# => op(AM_RTI,       SZ_8,  MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- 40 RTI s
		16#41# => op(AM_DP_X_IND,  SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_EOR,  '1'), -- 41 EOR (d,x)
		16#42# => op(AM_WDM,       SZ_8,  MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- 42 WDM i
		16#43# => op(AM_SR,        SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_EOR,  '1'), -- 43 EOR d,s
		16#44# => op(AM_MVP,       SZ_8,  MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- 44 MVP xyc
		16#45# => op(AM_DP,        SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_EOR,  '1'), -- 45 EOR d
		16#46# => op(AM_DP,        SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_LSR,  '1'), -- 46 LSR d
		16#47# => op(AM_DP_IND_L,  SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_EOR,  '1'), -- 47 EOR [d]
		16#48# => op(AM_PUSH,      SZ_M,  MEM_WRITE, SRC_A,    DST_NONE, ALU_PASS, '0'), -- 48 PHA s
		16#49# => op(AM_IMM,       SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_EOR,  '1'), -- 49 EOR #
		16#4A# => op(AM_IMP,       SZ_M,  MEM_NONE,  SRC_A,    DST_A,    ALU_LSR,  '1'), -- 4A LSR A
		16#4B# => op(AM_PUSH,      SZ_8,  MEM_WRITE, SRC_PBR,  DST_NONE, ALU_PASS, '0'), -- 4B PHK s
		16#4C# => op(AM_JMP_ABS,   SZ_8,  MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- 4C JMP a
		16#4D# => op(AM_ABS,       SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_EOR,  '1'), -- 4D EOR a
		16#4E# => op(AM_ABS,       SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_LSR,  '1'), -- 4E LSR a
		16#4F# => op(AM_ABS_L,     SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_EOR,  '1'), -- 4F EOR al

		-- 0x50 .. 0x5F
		16#50# => op(AM_REL8,      SZ_8,  MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- 50 BVC r
		16#51# => op(AM_DP_IND_Y,  SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_EOR,  '1'), -- 51 EOR (d),y
		16#52# => op(AM_DP_IND,    SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_EOR,  '1'), -- 52 EOR (d)
		16#53# => op(AM_SR_IND_Y,  SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_EOR,  '1'), -- 53 EOR (d,s),y
		16#54# => op(AM_MVN,       SZ_8,  MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- 54 MVN xyc
		16#55# => op(AM_DP_X,      SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_EOR,  '1'), -- 55 EOR d,x
		16#56# => op(AM_DP_X,      SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_LSR,  '1'), -- 56 LSR d,x
		16#57# => op(AM_DP_IND_LY, SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_EOR,  '1'), -- 57 EOR [d],y
		16#58# => op(AM_IMP,       SZ_8,  MEM_NONE,  SRC_P,    DST_NONE, ALU_CLI,  '0'), -- 58 CLI i
		16#59# => op(AM_ABS_Y,     SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_EOR,  '1'), -- 59 EOR a,y
		16#5A# => op(AM_PUSH,      SZ_X,  MEM_WRITE, SRC_Y,    DST_NONE, ALU_PASS, '0'), -- 5A PHY s
		16#5B# => op(AM_IMP,       SZ_16, MEM_NONE,  SRC_A,    DST_D,    ALU_PASS, '1'), -- 5B TCD i
		16#5C# => op(AM_JMP_L,     SZ_8,  MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- 5C JMP al
		16#5D# => op(AM_ABS_X,     SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_EOR,  '1'), -- 5D EOR a,x
		16#5E# => op(AM_ABS_X,     SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_LSR,  '1'), -- 5E LSR a,x
		16#5F# => op(AM_ABS_LX,    SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_EOR,  '1'), -- 5F EOR al,x

		-- 0x60 .. 0x6F
		16#60# => op(AM_RTS,       SZ_8,  MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- 60 RTS s
		16#61# => op(AM_DP_X_IND,  SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ADC,  '1'), -- 61 ADC (d,x)
		16#62# => op(AM_PER,       SZ_16, MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- 62 PER s
		16#63# => op(AM_SR,        SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ADC,  '1'), -- 63 ADC d,s
		16#64# => op(AM_DP,        SZ_M,  MEM_WRITE, SRC_ZERO, DST_NONE, ALU_PASS, '0'), -- 64 STZ d
		16#65# => op(AM_DP,        SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ADC,  '1'), -- 65 ADC d
		16#66# => op(AM_DP,        SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_ROR,  '1'), -- 66 ROR d
		16#67# => op(AM_DP_IND_L,  SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ADC,  '1'), -- 67 ADC [d]
		16#68# => op(AM_PULL,      SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_PASS, '1'), -- 68 PLA s
		16#69# => op(AM_IMM,       SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ADC,  '1'), -- 69 ADC #
		16#6A# => op(AM_IMP,       SZ_M,  MEM_NONE,  SRC_A,    DST_A,    ALU_ROR,  '1'), -- 6A ROR A
		16#6B# => op(AM_RTL,       SZ_8,  MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- 6B RTL s
		16#6C# => op(AM_JMP_IND,   SZ_8,  MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- 6C JMP (a)
		16#6D# => op(AM_ABS,       SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ADC,  '1'), -- 6D ADC a
		16#6E# => op(AM_ABS,       SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_ROR,  '1'), -- 6E ROR a
		16#6F# => op(AM_ABS_L,     SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ADC,  '1'), -- 6F ADC al

		-- 0x70 .. 0x7F
		16#70# => op(AM_REL8,      SZ_8,  MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- 70 BVS r
		16#71# => op(AM_DP_IND_Y,  SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ADC,  '1'), -- 71 ADC (d),y
		16#72# => op(AM_DP_IND,    SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ADC,  '1'), -- 72 ADC (d)
		16#73# => op(AM_SR_IND_Y,  SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ADC,  '1'), -- 73 ADC (d,s),y
		16#74# => op(AM_DP_X,      SZ_M,  MEM_WRITE, SRC_ZERO, DST_NONE, ALU_PASS, '0'), -- 74 STZ d,x
		16#75# => op(AM_DP_X,      SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ADC,  '1'), -- 75 ADC d,x
		16#76# => op(AM_DP_X,      SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_ROR,  '1'), -- 76 ROR d,x
		16#77# => op(AM_DP_IND_LY, SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ADC,  '1'), -- 77 ADC [d],y
		16#78# => op(AM_IMP,       SZ_8,  MEM_NONE,  SRC_P,    DST_NONE, ALU_SEI,  '0'), -- 78 SEI i
		16#79# => op(AM_ABS_Y,     SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ADC,  '1'), -- 79 ADC a,y
		16#7A# => op(AM_PULL,      SZ_X,  MEM_READ,  SRC_T,    DST_Y,    ALU_PASS, '1'), -- 7A PLY s
		16#7B# => op(AM_IMP,       SZ_16, MEM_NONE,  SRC_D,    DST_C16,  ALU_PASS, '1'), -- 7B TDC i
		16#7C# => op(AM_JMP_IND_X, SZ_8,  MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- 7C JMP (a,x)
		16#7D# => op(AM_ABS_X,     SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ADC,  '1'), -- 7D ADC a,x
		16#7E# => op(AM_ABS_X,     SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_ROR,  '1'), -- 7E ROR a,x
		16#7F# => op(AM_ABS_LX,    SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_ADC,  '1'), -- 7F ADC al,x

		-- 0x80 .. 0x8F
		16#80# => op(AM_REL8,      SZ_8,  MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- 80 BRA r
		16#81# => op(AM_DP_X_IND,  SZ_M,  MEM_WRITE, SRC_A,    DST_NONE, ALU_PASS, '0'), -- 81 STA (d,x)
		16#82# => op(AM_REL16,     SZ_8,  MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- 82 BRL rl
		16#83# => op(AM_SR,        SZ_M,  MEM_WRITE, SRC_A,    DST_NONE, ALU_PASS, '0'), -- 83 STA d,s
		16#84# => op(AM_DP,        SZ_X,  MEM_WRITE, SRC_Y,    DST_NONE, ALU_PASS, '0'), -- 84 STY d
		16#85# => op(AM_DP,        SZ_M,  MEM_WRITE, SRC_A,    DST_NONE, ALU_PASS, '0'), -- 85 STA d
		16#86# => op(AM_DP,        SZ_X,  MEM_WRITE, SRC_X,    DST_NONE, ALU_PASS, '0'), -- 86 STX d
		16#87# => op(AM_DP_IND_L,  SZ_M,  MEM_WRITE, SRC_A,    DST_NONE, ALU_PASS, '0'), -- 87 STA [d]
		16#88# => op(AM_IMP,       SZ_X,  MEM_NONE,  SRC_Y,    DST_Y,    ALU_DEC,  '1'), -- 88 DEY i
		16#89# => op(AM_IMM,       SZ_M,  MEM_READ,  SRC_T,    DST_NONE, ALU_BIT_IMM, '0'), -- 89 BIT #
		16#8A# => op(AM_IMP,       SZ_M,  MEM_NONE,  SRC_X,    DST_A,    ALU_PASS, '1'), -- 8A TXA i
		16#8B# => op(AM_PUSH,      SZ_8,  MEM_WRITE, SRC_DBR,  DST_NONE, ALU_PASS, '0'), -- 8B PHB s
		16#8C# => op(AM_ABS,       SZ_X,  MEM_WRITE, SRC_Y,    DST_NONE, ALU_PASS, '0'), -- 8C STY a
		16#8D# => op(AM_ABS,       SZ_M,  MEM_WRITE, SRC_A,    DST_NONE, ALU_PASS, '0'), -- 8D STA a
		16#8E# => op(AM_ABS,       SZ_X,  MEM_WRITE, SRC_X,    DST_NONE, ALU_PASS, '0'), -- 8E STX a
		16#8F# => op(AM_ABS_L,     SZ_M,  MEM_WRITE, SRC_A,    DST_NONE, ALU_PASS, '0'), -- 8F STA al

		-- 0x90 .. 0x9F
		16#90# => op(AM_REL8,      SZ_8,  MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- 90 BCC r
		16#91# => op(AM_DP_IND_Y,  SZ_M,  MEM_WRITE, SRC_A,    DST_NONE, ALU_PASS, '0'), -- 91 STA (d),y
		16#92# => op(AM_DP_IND,    SZ_M,  MEM_WRITE, SRC_A,    DST_NONE, ALU_PASS, '0'), -- 92 STA (d)
		16#93# => op(AM_SR_IND_Y,  SZ_M,  MEM_WRITE, SRC_A,    DST_NONE, ALU_PASS, '0'), -- 93 STA (d,s),y
		16#94# => op(AM_DP_X,      SZ_X,  MEM_WRITE, SRC_Y,    DST_NONE, ALU_PASS, '0'), -- 94 STY d,x
		16#95# => op(AM_DP_X,      SZ_M,  MEM_WRITE, SRC_A,    DST_NONE, ALU_PASS, '0'), -- 95 STA d,x
		16#96# => op(AM_DP_Y,      SZ_X,  MEM_WRITE, SRC_X,    DST_NONE, ALU_PASS, '0'), -- 96 STX d,y
		16#97# => op(AM_DP_IND_LY, SZ_M,  MEM_WRITE, SRC_A,    DST_NONE, ALU_PASS, '0'), -- 97 STA [d],y
		16#98# => op(AM_IMP,       SZ_M,  MEM_NONE,  SRC_Y,    DST_A,    ALU_PASS, '1'), -- 98 TYA i
		16#99# => op(AM_ABS_Y,     SZ_M,  MEM_WRITE, SRC_A,    DST_NONE, ALU_PASS, '0'), -- 99 STA a,y
		16#9A# => op(AM_IMP,       SZ_16, MEM_NONE,  SRC_X,    DST_S,    ALU_PASS, '0'), -- 9A TXS i
		16#9B# => op(AM_IMP,       SZ_X,  MEM_NONE,  SRC_X,    DST_Y,    ALU_PASS, '1'), -- 9B TXY i
		16#9C# => op(AM_ABS,       SZ_M,  MEM_WRITE, SRC_ZERO, DST_NONE, ALU_PASS, '0'), -- 9C STZ a
		16#9D# => op(AM_ABS_X,     SZ_M,  MEM_WRITE, SRC_A,    DST_NONE, ALU_PASS, '0'), -- 9D STA a,x
		16#9E# => op(AM_ABS_X,     SZ_M,  MEM_WRITE, SRC_ZERO, DST_NONE, ALU_PASS, '0'), -- 9E STZ a,x
		16#9F# => op(AM_ABS_LX,    SZ_M,  MEM_WRITE, SRC_A,    DST_NONE, ALU_PASS, '0'), -- 9F STA al,x

		-- 0xA0 .. 0xAF
		16#A0# => op(AM_IMM,       SZ_X,  MEM_READ,  SRC_T,    DST_Y,    ALU_PASS, '1'), -- A0 LDY #
		16#A1# => op(AM_DP_X_IND,  SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_PASS, '1'), -- A1 LDA (d,x)
		16#A2# => op(AM_IMM,       SZ_X,  MEM_READ,  SRC_T,    DST_X,    ALU_PASS, '1'), -- A2 LDX #
		16#A3# => op(AM_SR,        SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_PASS, '1'), -- A3 LDA d,s
		16#A4# => op(AM_DP,        SZ_X,  MEM_READ,  SRC_T,    DST_Y,    ALU_PASS, '1'), -- A4 LDY d
		16#A5# => op(AM_DP,        SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_PASS, '1'), -- A5 LDA d
		16#A6# => op(AM_DP,        SZ_X,  MEM_READ,  SRC_T,    DST_X,    ALU_PASS, '1'), -- A6 LDX d
		16#A7# => op(AM_DP_IND_L,  SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_PASS, '1'), -- A7 LDA [d]
		16#A8# => op(AM_IMP,       SZ_X,  MEM_NONE,  SRC_A,    DST_Y,    ALU_PASS, '1'), -- A8 TAY i
		16#A9# => op(AM_IMM,       SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_PASS, '1'), -- A9 LDA #
		16#AA# => op(AM_IMP,       SZ_X,  MEM_NONE,  SRC_A,    DST_X,    ALU_PASS, '1'), -- AA TAX i
		16#AB# => op(AM_PULL,      SZ_8,  MEM_READ,  SRC_T,    DST_DBR,  ALU_PASS, '1'), -- AB PLB s
		16#AC# => op(AM_ABS,       SZ_X,  MEM_READ,  SRC_T,    DST_Y,    ALU_PASS, '1'), -- AC LDY a
		16#AD# => op(AM_ABS,       SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_PASS, '1'), -- AD LDA a
		16#AE# => op(AM_ABS,       SZ_X,  MEM_READ,  SRC_T,    DST_X,    ALU_PASS, '1'), -- AE LDX a
		16#AF# => op(AM_ABS_L,     SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_PASS, '1'), -- AF LDA al

		-- 0xB0 .. 0xBF
		16#B0# => op(AM_REL8,      SZ_8,  MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- B0 BCS r
		16#B1# => op(AM_DP_IND_Y,  SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_PASS, '1'), -- B1 LDA (d),y
		16#B2# => op(AM_DP_IND,    SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_PASS, '1'), -- B2 LDA (d)
		16#B3# => op(AM_SR_IND_Y,  SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_PASS, '1'), -- B3 LDA (d,s),y
		16#B4# => op(AM_DP_X,      SZ_X,  MEM_READ,  SRC_T,    DST_Y,    ALU_PASS, '1'), -- B4 LDY d,x
		16#B5# => op(AM_DP_X,      SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_PASS, '1'), -- B5 LDA d,x
		16#B6# => op(AM_DP_Y,      SZ_X,  MEM_READ,  SRC_T,    DST_X,    ALU_PASS, '1'), -- B6 LDX d,y
		16#B7# => op(AM_DP_IND_LY, SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_PASS, '1'), -- B7 LDA [d],y
		16#B8# => op(AM_IMP,       SZ_8,  MEM_NONE,  SRC_P,    DST_NONE, ALU_CLV,  '0'), -- B8 CLV i
		16#B9# => op(AM_ABS_Y,     SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_PASS, '1'), -- B9 LDA a,y
		16#BA# => op(AM_IMP,       SZ_X,  MEM_NONE,  SRC_S,    DST_X,    ALU_PASS, '1'), -- BA TSX i
		16#BB# => op(AM_IMP,       SZ_X,  MEM_NONE,  SRC_Y,    DST_X,    ALU_PASS, '1'), -- BB TYX i
		16#BC# => op(AM_ABS_X,     SZ_X,  MEM_READ,  SRC_T,    DST_Y,    ALU_PASS, '1'), -- BC LDY a,x
		16#BD# => op(AM_ABS_X,     SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_PASS, '1'), -- BD LDA a,x
		16#BE# => op(AM_ABS_Y,     SZ_X,  MEM_READ,  SRC_T,    DST_X,    ALU_PASS, '1'), -- BE LDX a,y
		16#BF# => op(AM_ABS_LX,    SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_PASS, '1'), -- BF LDA al,x

		-- 0xC0 .. 0xCF
		16#C0# => op(AM_IMM,       SZ_X,  MEM_READ,  SRC_Y,    DST_NONE, ALU_CMP,  '1'), -- C0 CPY #
		16#C1# => op(AM_DP_X_IND,  SZ_M,  MEM_READ,  SRC_A,    DST_NONE, ALU_CMP,  '1'), -- C1 CMP (d,x)
		16#C2# => op(AM_IMM_P,     SZ_8,  MEM_READ,  SRC_T,    DST_P,    ALU_REP,  '0'), -- C2 REP #
		16#C3# => op(AM_SR,        SZ_M,  MEM_READ,  SRC_A,    DST_NONE, ALU_CMP,  '1'), -- C3 CMP d,s
		16#C4# => op(AM_DP,        SZ_X,  MEM_READ,  SRC_Y,    DST_NONE, ALU_CMP,  '1'), -- C4 CPY d
		16#C5# => op(AM_DP,        SZ_M,  MEM_READ,  SRC_A,    DST_NONE, ALU_CMP,  '1'), -- C5 CMP d
		16#C6# => op(AM_DP,        SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_DEC,  '1'), -- C6 DEC d
		16#C7# => op(AM_DP_IND_L,  SZ_M,  MEM_READ,  SRC_A,    DST_NONE, ALU_CMP,  '1'), -- C7 CMP [d]
		16#C8# => op(AM_IMP,       SZ_X,  MEM_NONE,  SRC_Y,    DST_Y,    ALU_INC,  '1'), -- C8 INY i
		16#C9# => op(AM_IMM,       SZ_M,  MEM_READ,  SRC_A,    DST_NONE, ALU_CMP,  '1'), -- C9 CMP #
		16#CA# => op(AM_IMP,       SZ_X,  MEM_NONE,  SRC_X,    DST_X,    ALU_DEC,  '1'), -- CA DEX i
		16#CB# => op(AM_WAI,       SZ_8,  MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- CB WAI i
		16#CC# => op(AM_ABS,       SZ_X,  MEM_READ,  SRC_Y,    DST_NONE, ALU_CMP,  '1'), -- CC CPY a
		16#CD# => op(AM_ABS,       SZ_M,  MEM_READ,  SRC_A,    DST_NONE, ALU_CMP,  '1'), -- CD CMP a
		16#CE# => op(AM_ABS,       SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_DEC,  '1'), -- CE DEC a
		16#CF# => op(AM_ABS_L,     SZ_M,  MEM_READ,  SRC_A,    DST_NONE, ALU_CMP,  '1'), -- CF CMP al

		-- 0xD0 .. 0xDF
		16#D0# => op(AM_REL8,      SZ_8,  MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- D0 BNE r
		16#D1# => op(AM_DP_IND_Y,  SZ_M,  MEM_READ,  SRC_A,    DST_NONE, ALU_CMP,  '1'), -- D1 CMP (d),y
		16#D2# => op(AM_DP_IND,    SZ_M,  MEM_READ,  SRC_A,    DST_NONE, ALU_CMP,  '1'), -- D2 CMP (d)
		16#D3# => op(AM_SR_IND_Y,  SZ_M,  MEM_READ,  SRC_A,    DST_NONE, ALU_CMP,  '1'), -- D3 CMP (d,s),y
		16#D4# => op(AM_PEI,       SZ_16, MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- D4 PEI s
		16#D5# => op(AM_DP_X,      SZ_M,  MEM_READ,  SRC_A,    DST_NONE, ALU_CMP,  '1'), -- D5 CMP d,x
		16#D6# => op(AM_DP_X,      SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_DEC,  '1'), -- D6 DEC d,x
		16#D7# => op(AM_DP_IND_LY, SZ_M,  MEM_READ,  SRC_A,    DST_NONE, ALU_CMP,  '1'), -- D7 CMP [d],y
		16#D8# => op(AM_IMP,       SZ_8,  MEM_NONE,  SRC_P,    DST_NONE, ALU_CLD,  '0'), -- D8 CLD i
		16#D9# => op(AM_ABS_Y,     SZ_M,  MEM_READ,  SRC_A,    DST_NONE, ALU_CMP,  '1'), -- D9 CMP a,y
		16#DA# => op(AM_PUSH,      SZ_X,  MEM_WRITE, SRC_X,    DST_NONE, ALU_PASS, '0'), -- DA PHX s
		16#DB# => op(AM_STP,       SZ_8,  MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- DB STP i
		16#DC# => op(AM_JML_IND,   SZ_8,  MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- DC JML [a]
		16#DD# => op(AM_ABS_X,     SZ_M,  MEM_READ,  SRC_A,    DST_NONE, ALU_CMP,  '1'), -- DD CMP a,x
		16#DE# => op(AM_ABS_X,     SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_DEC,  '1'), -- DE DEC a,x
		16#DF# => op(AM_ABS_LX,    SZ_M,  MEM_READ,  SRC_A,    DST_NONE, ALU_CMP,  '1'), -- DF CMP al,x

		-- 0xE0 .. 0xEF
		16#E0# => op(AM_IMM,       SZ_X,  MEM_READ,  SRC_X,    DST_NONE, ALU_CMP,  '1'), -- E0 CPX #
		16#E1# => op(AM_DP_X_IND,  SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_SBC,  '1'), -- E1 SBC (d,x)
		16#E2# => op(AM_IMM_P,     SZ_8,  MEM_READ,  SRC_T,    DST_P,    ALU_SEP,  '0'), -- E2 SEP #
		16#E3# => op(AM_SR,        SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_SBC,  '1'), -- E3 SBC d,s
		16#E4# => op(AM_DP,        SZ_X,  MEM_READ,  SRC_X,    DST_NONE, ALU_CMP,  '1'), -- E4 CPX d
		16#E5# => op(AM_DP,        SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_SBC,  '1'), -- E5 SBC d
		16#E6# => op(AM_DP,        SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_INC,  '1'), -- E6 INC d
		16#E7# => op(AM_DP_IND_L,  SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_SBC,  '1'), -- E7 SBC [d]
		16#E8# => op(AM_IMP,       SZ_X,  MEM_NONE,  SRC_X,    DST_X,    ALU_INC,  '1'), -- E8 INX i
		16#E9# => op(AM_IMM,       SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_SBC,  '1'), -- E9 SBC #
		16#EA# => op(AM_IMP,       SZ_8,  MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- EA NOP i
		16#EB# => op(AM_XBA,       SZ_8,  MEM_NONE,  SRC_A,    DST_XBA,  ALU_PASS, '1'), -- EB XBA i
		16#EC# => op(AM_ABS,       SZ_X,  MEM_READ,  SRC_X,    DST_NONE, ALU_CMP,  '1'), -- EC CPX a
		16#ED# => op(AM_ABS,       SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_SBC,  '1'), -- ED SBC a
		16#EE# => op(AM_ABS,       SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_INC,  '1'), -- EE INC a
		16#EF# => op(AM_ABS_L,     SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_SBC,  '1'), -- EF SBC al

		-- 0xF0 .. 0xFF
		16#F0# => op(AM_REL8,      SZ_8,  MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- F0 BEQ r
		16#F1# => op(AM_DP_IND_Y,  SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_SBC,  '1'), -- F1 SBC (d),y
		16#F2# => op(AM_DP_IND,    SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_SBC,  '1'), -- F2 SBC (d)
		16#F3# => op(AM_SR_IND_Y,  SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_SBC,  '1'), -- F3 SBC (d,s),y
		16#F4# => op(AM_PEA,       SZ_16, MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- F4 PEA s
		16#F5# => op(AM_DP_X,      SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_SBC,  '1'), -- F5 SBC d,x
		16#F6# => op(AM_DP_X,      SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_INC,  '1'), -- F6 INC d,x
		16#F7# => op(AM_DP_IND_LY, SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_SBC,  '1'), -- F7 SBC [d],y
		16#F8# => op(AM_IMP,       SZ_8,  MEM_NONE,  SRC_P,    DST_NONE, ALU_SED,  '0'), -- F8 SED i
		16#F9# => op(AM_ABS_Y,     SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_SBC,  '1'), -- F9 SBC a,y
		16#FA# => op(AM_PULL,      SZ_X,  MEM_READ,  SRC_T,    DST_X,    ALU_PASS, '1'), -- FA PLX s
		16#FB# => op(AM_IMP,       SZ_8,  MEM_NONE,  SRC_P,    DST_XCE,  ALU_PASS, '0'), -- FB XCE i
		16#FC# => op(AM_JSR_IND_X, SZ_8,  MEM_NONE,  SRC_T,    DST_NONE, ALU_PASS, '0'), -- FC JSR (a,x)
		16#FD# => op(AM_ABS_X,     SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_SBC,  '1'), -- FD SBC a,x
		16#FE# => op(AM_ABS_X,     SZ_M,  MEM_RMW,   SRC_T,    DST_NONE, ALU_INC,  '1'), -- FE INC a,x
		16#FF# => op(AM_ABS_LX,    SZ_M,  MEM_READ,  SRC_T,    DST_A,    ALU_SBC,  '1')  -- FF SBC al,x
	);


end package body cpu_65816_pkg;
