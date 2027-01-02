---------------------------------------------------------------------------
-- (c) 2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- Bridge between the cycle-exact W65C816S core (rtl/cpu_65816) and the Atari
-- memory/throttle/ANTIC interface.
--
--   * Instantiates cpu_65816 via a component declaration so boards with
--     enable_65816=0 do not need rtl/cpu_65816 in their project files.
--   * Skips address_decoder fetches on 65816 internal cycles (vda=0 and vpa=0)
--     so invalid bus addresses never touch Atari I/O or memory.
--   * Respects ANTIC RDY (WSYNC / DMA) cleanly while still clocking NMI edge
--     detection inside cpu_65816, and holds any already-started bus access
--     until MEM_READY='1' so writes/side-effecting reads are never aborted.
--   * Exports full 24-bit ADDR/ADDR_NEXT and VDA/VPA/E/VPB_N for Step 5+
--     (cpu_cache + Rapidus memory map).
LIBRARY ieee;
USE ieee.std_logic_1164.all;

ENTITY cpu65816_bridge IS
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	-- Atari control / interrupts / throttling
	ENABLE_CPU : IN STD_LOGIC; -- 1: 65816 active, 0: held in reset and idle
	THROTTLE : IN STD_LOGIC;   -- from shared_enable (1.79 MHz or turbo)
	RDY : IN STD_LOGIC;        -- ANTIC_RDY (0 during WSYNC)
	ANTIC_FETCH : IN STD_LOGIC; -- 1 while ANTIC DMA owns the bus
	ANTIC_READY : IN STD_LOGIC; -- 1 on the final clock of an ANTIC DMA cycle
	IRQ_N : IN STD_LOGIC;
	NMI_N : IN STD_LOGIC;
	CPU_READY_OUT : OUT STD_LOGIC; -- to shared_enable when 65816 is active

	-- Atari 16-bit bus side (to cpu_decoder_arbiter CPU1 port)
	MEM_FETCH : OUT STD_LOGIC;
	MEM_ADDR : OUT STD_LOGIC_VECTOR(15 downto 0);
	MEM_WRITE_N : OUT STD_LOGIC;
	MEM_WRITE_DATA : OUT STD_LOGIC_VECTOR(7 downto 0);
	MEM_READY : IN STD_LOGIC;
	MEM_DATA : IN STD_LOGIC_VECTOR(7 downto 0);

	-- Full 65816 status/address outputs for Step 5+ (cpu_cache & Rapidus)
	ADDR_FULL : OUT STD_LOGIC_VECTOR(23 downto 0);
	ADDR_NEXT_FULL : OUT STD_LOGIC_VECTOR(23 downto 0);
	VDA_OUT : OUT STD_LOGIC;
	VPA_OUT : OUT STD_LOGIC;
	VPB_N_OUT : OUT STD_LOGIC;
	E_OUT : OUT STD_LOGIC
);
END cpu65816_bridge;

ARCHITECTURE vhdl OF cpu65816_bridge IS
	component cpu_65816 is
		generic (
			enable_abort     : boolean := false;
			enable_test_load : boolean := false
		);
		port (
			clk           : in  std_logic;
			reset_n       : in  std_logic;
			enable        : in  std_logic := '1';
			rdy_in        : in  std_logic := '1';
			irq_n         : in  std_logic := '1';
			nmi_n         : in  std_logic := '1';
			abort_n       : in  std_logic := '1';

			d             : in  std_logic_vector(7 downto 0);
			q             : out std_logic_vector(7 downto 0);
			addr          : out std_logic_vector(23 downto 0);
			addr_next_out : out std_logic_vector(23 downto 0);
			rwb           : out std_logic;
			vda           : out std_logic;
			vpa           : out std_logic;
			vpb_n         : out std_logic;
			mlb_n         : out std_logic;
			e_out         : out std_logic;
			m_out         : out std_logic;
			x_out         : out std_logic;
			wait_n        : out std_logic;
			stopped       : out std_logic;

			debug_pc      : out std_logic_vector(15 downto 0);
			debug_pbr     : out std_logic_vector(7 downto 0);
			debug_dbr     : out std_logic_vector(7 downto 0);
			debug_a       : out std_logic_vector(15 downto 0);
			debug_x       : out std_logic_vector(15 downto 0);
			debug_y       : out std_logic_vector(15 downto 0);
			debug_s       : out std_logic_vector(15 downto 0);
			debug_d       : out std_logic_vector(15 downto 0);
			debug_p       : out std_logic_vector(7 downto 0);
			debug_e       : out std_logic;
			debug_opcode  : out std_logic_vector(7 downto 0);

			test_load     : in  std_logic := '0';
			test_pc       : in  std_logic_vector(15 downto 0) := (others => '0');
			test_pbr      : in  std_logic_vector(7 downto 0)  := (others => '0');
			test_dbr      : in  std_logic_vector(7 downto 0)  := (others => '0');
			test_a        : in  std_logic_vector(15 downto 0) := (others => '0');
			test_x        : in  std_logic_vector(15 downto 0) := (others => '0');
			test_y        : in  std_logic_vector(15 downto 0) := (others => '0');
			test_s        : in  std_logic_vector(15 downto 0) := (others => '0');
			test_d        : in  std_logic_vector(15 downto 0) := (others => '0');
			test_p        : in  std_logic_vector(7 downto 0)  := (others => '0');
			test_e        : in  std_logic := '1'
		);
	end component;

	signal in_flight_reg, in_flight_next : std_logic;
	signal irq_n_reg, irq_n_next : std_logic;
	signal nmi_n_reg, nmi_n_next : std_logic;

	signal cpu_reset_n : std_logic;
	signal cpu_en : std_logic;
	signal cpu_rdy : std_logic;
	signal cpu_q : std_logic_vector(7 downto 0);
	signal cpu_addr : std_logic_vector(23 downto 0);
	signal cpu_addr_next : std_logic_vector(23 downto 0);
	signal cpu_rwb : std_logic;
	signal cpu_vda : std_logic;
	signal cpu_vpa : std_logic;
	signal cpu_vpb_n : std_logic;
	signal cpu_e : std_logic;
	signal valid_bus : std_logic;
BEGIN
	cpu_reset_n <= RESET_N and ENABLE_CPU;
	-- Include not(cpu_rwb): in Emulation mode (E=1), W65C816S RMW instructions
	-- issue a dummy write with VDA=0, VPA=0, RWB=0 (e.g. INC WSYNC on Atari).
	valid_bus <= cpu_vda or cpu_vpa or not(cpu_rwb);

	process(CLK, RESET_N)
	begin
		if (RESET_N = '0') then
			in_flight_reg <= '0';
			irq_n_reg <= '1';
			nmi_n_reg <= '1';
		elsif (CLK'event and CLK = '1') then
			in_flight_reg <= in_flight_next;
			irq_n_reg <= irq_n_next;
			nmi_n_reg <= nmi_n_next;
		end if;
	end process;

	-- Sample IRQ_N / NMI_N once per CPU cycle (matching real Atari PHI2 / cpu_65xx
	-- irqReg/nmiReg latency so a write to IRQEN/NMIEN never fires on the same cycle).
	irq_n_next <= '1' when ENABLE_CPU = '0' else
	              IRQ_N when cpu_en = '1' else
	              irq_n_reg;
	nmi_n_next <= '1' when ENABLE_CPU = '0' else
	              NMI_N when cpu_en = '1' else
	              nmi_n_reg;

	process(in_flight_reg, ENABLE_CPU, THROTTLE, RDY, ANTIC_FETCH, ANTIC_READY, valid_bus, cpu_rwb, MEM_READY)
	begin
		in_flight_next <= in_flight_reg;
		MEM_FETCH <= '0';
		cpu_en <= '0';
		cpu_rdy <= '0';
		CPU_READY_OUT <= '0';

		if (ENABLE_CPU = '0') then
			in_flight_next <= '0';
		elsif (in_flight_reg = '1') then
			-- Hold started access steady until MEM_READY='1'
			MEM_FETCH <= '1';
			if (MEM_READY = '1') then
				cpu_en <= '1';
				cpu_rdy <= '1';
				CPU_READY_OUT <= '1';
				in_flight_next <= '0';
			end if;
		elsif (THROTTLE = '1') then
			if (ANTIC_FETCH = '1') then
				-- ANTIC DMA steals this 1.79 MHz cycle: stay off address_decoder,
				-- let shared_enable wait for MEMORY_READY_ANTIC, and pulse cpu_en once
				-- at ANTIC_READY='1' to keep IRQ/NMI sampling at 1-cycle cadence.
				cpu_en <= ANTIC_READY;
				cpu_rdy <= '0';
			elsif (RDY = '0' and cpu_rwb = '1') then
				-- Halted by ANTIC WSYNC (reads/internal only, matching 6502 SALLY so
				-- INC WSYNC spanning a refresh/DMA cycle completes its second write on
				-- the same scanline instead of re-triggering WSYNC at cycle 105)
				cpu_en <= '1';
				cpu_rdy <= '0';
				CPU_READY_OUT <= '1';
			elsif (valid_bus = '0') then
				-- Internal 65816 cycle: advance without touching address_decoder
				cpu_en <= '1';
				cpu_rdy <= '1';
				CPU_READY_OUT <= '1';
			else
				-- Valid read/write cycle: issue request to address_decoder
				MEM_FETCH <= '1';
				if (MEM_READY = '1') then
					cpu_en <= '1';
					cpu_rdy <= '1';
					CPU_READY_OUT <= '1';
				else
					in_flight_next <= '1';
				end if;
			end if;
		end if;
	end process;

	u_cpu816 : cpu_65816
	generic map (
		enable_abort     => false,
		enable_test_load => false
	)
	port map (
		clk           => CLK,
		reset_n       => cpu_reset_n,
		enable        => cpu_en,
		rdy_in        => cpu_rdy,
		irq_n         => irq_n_reg,
		nmi_n         => nmi_n_reg,
		abort_n       => '1',
		d             => MEM_DATA,
		q             => cpu_q,
		addr          => cpu_addr,
		addr_next_out => cpu_addr_next,
		rwb           => cpu_rwb,
		vda           => cpu_vda,
		vpa           => cpu_vpa,
		vpb_n         => cpu_vpb_n,
		mlb_n         => open,
		e_out         => cpu_e,
		m_out         => open,
		x_out         => open,
		wait_n        => open,
		stopped       => open,
		debug_pc      => open,
		debug_pbr     => open,
		debug_dbr     => open,
		debug_a       => open,
		debug_x       => open,
		debug_y       => open,
		debug_s       => open,
		debug_d       => open,
		debug_p       => open,
		debug_e       => open,
		debug_opcode  => open
	);

	MEM_ADDR <= cpu_addr(15 downto 0);
	MEM_WRITE_N <= cpu_rwb;
	MEM_WRITE_DATA <= cpu_q;

	ADDR_FULL <= cpu_addr;
	ADDR_NEXT_FULL <= cpu_addr_next;
	VDA_OUT <= cpu_vda;
	VPA_OUT <= cpu_vpa;
	VPB_N_OUT <= cpu_vpb_n;
	E_OUT <= cpu_e;
END vhdl;
