---------------------------------------------------------------------------
-- (c) 2013-2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- Chooses who has the Atari: ANTIC, then DMA (the firmware, for the Atari's 64K), then the 6502 and PokeyMAX's sample RAM in turns.
-- Only one access at a time, to any device. It is held until COMPLETE, so nobody can interrupt it.
--
-- ANTIC's request is late, so it only drives the last multiplexer: between ANTIC, the others, and the access held here.
-- Which of the others is next is known early. They share one atari_map after that choice, and ANTIC has its own.
LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE work.address_decoder_pkg.all;

ENTITY memory_arbiter IS
GENERIC
(
	low_memory : integer := 0; -- only 0 has room for the sample RAM, so with others SAMPLE_REQUEST is not used
	registered : integer := 0  -- 1: register master+map before devices, and ready/data after (4 clocks for SRAM, ~9 LUT levels)
);
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	-- the masters
	ANTIC_REQUEST : IN STD_LOGIC;
	ANTIC_ADDR : IN STD_LOGIC_VECTOR(15 downto 0);
	ANTIC_READY : OUT STD_LOGIC;

	DMA_REQUEST : IN STD_LOGIC; -- from firmware_port, until ready
	DMA_ADDR : IN STD_LOGIC_VECTOR(15 downto 0);
	DMA_WRITE_ENABLE : IN STD_LOGIC;
	DMA_WRITE_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	DMA_READY : OUT STD_LOGIC;

	CPU_REQUEST : IN STD_LOGIC;
	CPU_ADDR : IN STD_LOGIC_VECTOR(15 downto 0);
	CPU_WRITE_ENABLE : IN STD_LOGIC;
	CPU_WRITE_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	CPU_READY : OUT STD_LOGIC;

	SAMPLE_REQUEST : IN STD_LOGIC;
	SAMPLE_URGENT : IN STD_LOGIC; -- the 6502 waits until this is 0 again
	SAMPLE_WRITE_ENABLE : IN STD_LOGIC;
	SAMPLE_ADDR : IN STD_LOGIC_VECTOR(15 downto 0);
	SAMPLE_WRITE_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	SAMPLE_READY : OUT STD_LOGIC;

	-- their maps: with registered=0 one for ANTIC and one for CPU/DMA; with registered=1 all share OTHER_MAP
	ANTIC_MAP : IN memory_map_t;
	OTHER_ADDR : OUT STD_LOGIC_VECTOR(15 downto 0);
	OTHER_WRITE_ENABLE : OUT STD_LOGIC;
	OTHER_IS_ANTIC : OUT STD_LOGIC;
	OTHER_MAP : IN memory_map_t;

	-- the PBI, see pbi_cycles
	ANTIC_TAKEOVER : IN STD_LOGIC;
	CPU_TAKEOVER : IN STD_LOGIC;
	CPU_WAIT : IN STD_LOGIC;
	PBI_RELEASE : IN STD_LOGIC;
	PBI_START_ANTIC : OUT STD_LOGIC; -- their access starts now, and it is on the bus
	PBI_START_CPU : OUT STD_LOGIC;
	PBI_CPU_WAIT : OUT STD_LOGIC; -- the 6502 is next, but it waits for the bus
	PBI_CYCLE : OUT STD_LOGIC; -- the access in progress is on the bus
	CPU_WAITING : OUT STD_LOGIC; -- the access in progress is the 6502's

	-- the chosen access, from the clock of START until COMPLETE, which can be the same one
	START : OUT STD_LOGIC;
	COMPLETE : IN STD_LOGIC;
	ACTIVE : OUT STD_LOGIC; -- there is one
	CHOSEN : OUT access_t;
	IDLE_NEXT : OUT STD_LOGIC;

	-- completion pulses aligned with CHOSEN/COMPLETE (same as *_READY when registered=0, 1 clock earlier when registered=1)
	DONE_EXEC : OUT STD_LOGIC;
	EXEC_ANTIC_COMPLETE : OUT STD_LOGIC;
	EXEC_DMA_COMPLETE : OUT STD_LOGIC;
	EXEC_CPU_COMPLETE : OUT STD_LOGIC;

	STATE_OUT : OUT STD_LOGIC_VECTOR(1 downto 0) -- for debugging. 0:idle or sample RAM, 1:6502, 2:DMA, 3:ANTIC
);
END memory_arbiter;

ARCHITECTURE vhdl OF memory_arbiter IS
	constant layout : sdram_layout_t := sdram_layout(low_memory);
BEGIN
gen_unregistered : if registered = 0 generate
	signal busy_next : std_logic;
	signal busy_reg : std_logic;
	signal access_next : access_t; -- the access in progress
	signal access_reg : access_t;
	signal pbi_cycle_next : std_logic;
	signal pbi_cycle_reg : std_logic;
	signal sample_last_next : std_logic; -- the last access was the sample RAM's
	signal sample_last_reg : std_logic;

	signal antic_access : access_t;
	signal other_access : access_t;

	-- who is next if ANTIC isn't. At most one
	signal sample_turn : std_logic;
	signal next_dma : std_logic;
	signal next_sample : std_logic;
	signal next_cpu : std_logic;

	-- who starts now. At most one
	signal start_antic : std_logic;
	signal start_dma : std_logic;
	signal start_sample : std_logic;
	signal start_cpu : std_logic; -- if it doesn't have to wait for the bus

	-- whose access COMPLETE is about. None in the clock in which a bus cycle starts
	signal running_antic : std_logic;
	signal running_dma : std_logic;
	signal running_sample : std_logic;
	signal running_cpu : std_logic;

	signal released : std_logic;
begin
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			busy_reg <= '0';
			access_reg <= access_none;
			pbi_cycle_reg <= '0';
			sample_last_reg <= '0';
		elsif (CLK'event and CLK='1') then
			busy_reg <= busy_next;
			access_reg <= access_next;
			pbi_cycle_reg <= pbi_cycle_next;
			sample_last_reg <= sample_last_next;
		end if;
	end process;

	-------------------------------------------------------------------------
	-- Who

	-- The sample RAM takes turns with the 6502. When urgent the 6502's last access isn't finished yet, so the next one waits.
	sample_turn <= SAMPLE_REQUEST and (SAMPLE_URGENT or not(sample_last_reg)) when low_memory=0 else '0';
	next_dma <= DMA_REQUEST;
	next_sample <= sample_turn and not(DMA_REQUEST);
	next_cpu <= CPU_REQUEST and not(SAMPLE_URGENT) and not(sample_turn) and not(DMA_REQUEST);

	start_antic <= ANTIC_REQUEST and not(busy_reg);
	start_dma <= next_dma and not(ANTIC_REQUEST) and not(busy_reg);
	start_sample <= next_sample and not(ANTIC_REQUEST) and not(busy_reg);
	start_cpu <= next_cpu and not(ANTIC_REQUEST) and not(busy_reg);

	sample_last_next <= sample_last_reg when busy_reg='1' else start_sample;

	-------------------------------------------------------------------------
	-- What

	process(ANTIC_ADDR,ANTIC_MAP)
	begin
		antic_access <= access_none;
		antic_access.by_antic <= '1';
		antic_access.addr <= ANTIC_ADDR;
		antic_access.place <= ANTIC_MAP;
	end process;

	OTHER_ADDR <= other_access.addr;
	OTHER_WRITE_ENABLE <= DMA_WRITE_ENABLE when DMA_REQUEST='1' else CPU_WRITE_ENABLE; -- the sample RAM doesn't use the map
	OTHER_IS_ANTIC <= '0';

	process(DMA_REQUEST,DMA_ADDR,DMA_WRITE_ENABLE,DMA_WRITE_DATA,OTHER_MAP,sample_turn,SAMPLE_ADDR,SAMPLE_WRITE_DATA,SAMPLE_WRITE_ENABLE,
		next_cpu,CPU_ADDR,CPU_WRITE_DATA,CPU_WRITE_ENABLE,CPU_TAKEOVER)
	begin
		other_access <= access_none;
		if (DMA_REQUEST='1') then
			other_access.by_dma <= '1';
			other_access.addr <= DMA_ADDR;
			other_access.place <= OTHER_MAP;
			other_access.write_data <= DMA_WRITE_DATA;
			other_access.write_enable <= DMA_WRITE_ENABLE;
			other_access.write_enable_freezer <= DMA_WRITE_ENABLE;
		elsif (sample_turn='1') then
			other_access.by_sample <= '1';
			other_access.addr <= SAMPLE_ADDR;
			other_access.place.sdram <= '1';
			other_access.place.high <= layout.sample(22 downto 16)&SAMPLE_ADDR(15 downto 12);
			other_access.write_data <= SAMPLE_WRITE_DATA;
			other_access.write_enable <= SAMPLE_WRITE_ENABLE;
		else
			other_access.by_cpu <= '1';
			other_access.addr <= CPU_ADDR;
			other_access.place <= OTHER_MAP;
			other_access.write_data <= CPU_WRITE_DATA;
			other_access.write_enable <= CPU_WRITE_ENABLE and next_cpu and not(CPU_TAKEOVER);
			other_access.write_enable_freezer <= CPU_WRITE_ENABLE and next_cpu;
		end if;
	end process;

	-- the late choice
	access_next <= access_reg when busy_reg='1' else antic_access when ANTIC_REQUEST='1' else other_access;

	-------------------------------------------------------------------------
	-- Until when

	running_antic <= access_reg.by_antic when busy_reg='1' else start_antic and not(ANTIC_TAKEOVER);
	running_dma <= access_reg.by_dma when busy_reg='1' else start_dma;
	running_sample <= access_reg.by_sample when busy_reg='1' else start_sample;
	running_cpu <= access_reg.by_cpu when busy_reg='1' else start_cpu and not(CPU_TAKEOVER);

	released <= PBI_RELEASE and (access_reg.by_antic or access_reg.by_cpu);
	busy_next <= not(COMPLETE or released) when busy_reg='1' else
		(start_antic and (ANTIC_TAKEOVER or not(COMPLETE))) or
		((start_dma or start_sample) and not(COMPLETE)) or
		(start_cpu and not(CPU_WAIT) and (CPU_TAKEOVER or not(COMPLETE)));
	pbi_cycle_next <= pbi_cycle_reg and busy_next when busy_reg='1' else
		(start_antic and ANTIC_TAKEOVER) or (start_cpu and CPU_TAKEOVER and not(CPU_WAIT));

	-- output
	ANTIC_READY <= running_antic and COMPLETE;
	DMA_READY <= running_dma and COMPLETE;
	CPU_READY <= running_cpu and COMPLETE;
	SAMPLE_READY <= running_sample and COMPLETE;

	DONE_EXEC <= (running_antic or running_dma or running_sample or running_cpu) and COMPLETE;
	EXEC_ANTIC_COMPLETE <= running_antic and COMPLETE;
	EXEC_DMA_COMPLETE <= running_dma and COMPLETE;
	EXEC_CPU_COMPLETE <= running_cpu and COMPLETE;

	PBI_START_ANTIC <= start_antic and ANTIC_TAKEOVER;
	PBI_START_CPU <= start_cpu and CPU_TAKEOVER and not(CPU_WAIT);
	PBI_CPU_WAIT <= start_cpu and CPU_WAIT;
	PBI_CYCLE <= pbi_cycle_reg;
	CPU_WAITING <= busy_reg and access_reg.by_cpu;

	START <= not(busy_reg) and (running_antic or running_dma or running_sample or running_cpu);
	ACTIVE <= busy_reg or ANTIC_REQUEST or next_dma or next_sample or next_cpu;
	CHOSEN <= access_next;
	IDLE_NEXT <= not(busy_next);

	STATE_OUT(1) <= busy_reg and (access_reg.by_antic or access_reg.by_dma);
	STATE_OUT(0) <= busy_reg and (access_reg.by_antic or access_reg.by_cpu);
end generate;

gen_registered : if registered /= 0 generate
	constant st_idle : std_logic_vector(1 downto 0) := "00";
	constant st_run  : std_logic_vector(1 downto 0) := "01";
	constant st_done : std_logic_vector(1 downto 0) := "10";

	signal state_reg, state_next : std_logic_vector(1 downto 0);
	signal access_reg, access_next : access_t;
	signal start_reg, start_next : std_logic;
	signal pbi_cycle_reg, pbi_cycle_next : std_logic;
	signal sample_last_reg, sample_last_next : std_logic;

	signal sample_turn : std_logic;
	signal next_dma : std_logic;
	signal next_sample : std_logic;
	signal next_cpu : std_logic;

	signal start_antic : std_logic;
	signal start_dma : std_logic;
	signal start_sample : std_logic;
	signal start_cpu : std_logic;
	signal cpu_can_start : std_logic;
	signal any_start : std_logic;

	signal winner_access : access_t;
	signal winner_pbi : std_logic;
	signal released : std_logic;
	signal done_exec_int : std_logic;
begin
	process(CLK, RESET_N)
	begin
		if (RESET_N = '0') then
			state_reg <= st_idle;
			access_reg <= access_none;
			start_reg <= '0';
			pbi_cycle_reg <= '0';
			sample_last_reg <= '0';
		elsif (CLK'event and CLK = '1') then
			state_reg <= state_next;
			access_reg <= access_next;
			start_reg <= start_next;
			pbi_cycle_reg <= pbi_cycle_next;
			sample_last_reg <= sample_last_next;
		end if;
	end process;

	-- Priority: ANTIC > DMA > SAMPLE/CPU alternating
	sample_turn <= SAMPLE_REQUEST and (SAMPLE_URGENT or not(sample_last_reg)) when low_memory = 0 else '0';
	next_dma <= DMA_REQUEST;
	next_sample <= sample_turn and not(DMA_REQUEST);
	next_cpu <= CPU_REQUEST and not(SAMPLE_URGENT) and not(sample_turn) and not(DMA_REQUEST);

	start_antic <= ANTIC_REQUEST when state_reg = st_idle else '0';
	start_dma <= next_dma and not(ANTIC_REQUEST) when state_reg = st_idle else '0';
	start_sample <= next_sample and not(ANTIC_REQUEST) when state_reg = st_idle else '0';
	start_cpu <= next_cpu and not(ANTIC_REQUEST) when state_reg = st_idle else '0';
	cpu_can_start <= start_cpu and not(CPU_WAIT);
	any_start <= start_antic or start_dma or start_sample or cpu_can_start;

	-- Shared map address selection (all masters share one atari_map before registering)
	OTHER_IS_ANTIC <= ANTIC_REQUEST;
	OTHER_ADDR <= ANTIC_ADDR when ANTIC_REQUEST = '1'
		else DMA_ADDR when DMA_REQUEST = '1'
		else CPU_ADDR;
	OTHER_WRITE_ENABLE <= '0' when ANTIC_REQUEST = '1'
		else DMA_WRITE_ENABLE when DMA_REQUEST = '1'
		else CPU_WRITE_ENABLE;

	process(ANTIC_REQUEST, ANTIC_ADDR, DMA_REQUEST, DMA_ADDR, DMA_WRITE_ENABLE, DMA_WRITE_DATA,
		sample_turn, SAMPLE_ADDR, SAMPLE_WRITE_DATA, SAMPLE_WRITE_ENABLE,
		next_cpu, CPU_ADDR, CPU_WRITE_DATA, CPU_WRITE_ENABLE, CPU_TAKEOVER, OTHER_MAP)
	begin
		winner_access <= access_none;
		if (ANTIC_REQUEST = '1') then
			winner_access.by_antic <= '1';
			winner_access.addr <= ANTIC_ADDR;
			winner_access.place <= OTHER_MAP;
		elsif (DMA_REQUEST = '1') then
			winner_access.by_dma <= '1';
			winner_access.addr <= DMA_ADDR;
			winner_access.place <= OTHER_MAP;
			winner_access.write_data <= DMA_WRITE_DATA;
			winner_access.write_enable <= DMA_WRITE_ENABLE;
			winner_access.write_enable_freezer <= DMA_WRITE_ENABLE;
		elsif (sample_turn = '1') then
			winner_access.by_sample <= '1';
			winner_access.addr <= SAMPLE_ADDR;
			winner_access.place.sdram <= '1';
			winner_access.place.high <= layout.sample(22 downto 16) & SAMPLE_ADDR(15 downto 12);
			winner_access.write_data <= SAMPLE_WRITE_DATA;
			winner_access.write_enable <= SAMPLE_WRITE_ENABLE;
		else
			winner_access.by_cpu <= '1';
			winner_access.addr <= CPU_ADDR;
			winner_access.place <= OTHER_MAP;
			winner_access.write_data <= CPU_WRITE_DATA;
			winner_access.write_enable <= CPU_WRITE_ENABLE and next_cpu and not(CPU_TAKEOVER);
			winner_access.write_enable_freezer <= CPU_WRITE_ENABLE and next_cpu;
		end if;
	end process;

	winner_pbi <= (start_antic and ANTIC_TAKEOVER) or (cpu_can_start and CPU_TAKEOVER);
	released <= PBI_RELEASE and pbi_cycle_reg and (access_reg.by_antic or access_reg.by_cpu);
	done_exec_int <= COMPLETE and not(released) when state_reg = st_run else '0';

	process(state_reg, any_start, winner_access, winner_pbi, start_sample, sample_last_reg,
		access_reg, pbi_cycle_reg, released, COMPLETE)
	begin
		state_next <= state_reg;
		access_next <= access_reg;
		start_next <= '0';
		pbi_cycle_next <= pbi_cycle_reg;
		sample_last_next <= sample_last_reg;

		case state_reg is
			when st_idle =>
				if (any_start = '1') then
					state_next <= st_run;
					access_next <= winner_access;
					start_next <= not(winner_pbi);
					pbi_cycle_next <= winner_pbi;
					sample_last_next <= start_sample;
				end if;

			when st_run =>
				if (released = '1') then
					state_next <= st_idle;
					pbi_cycle_next <= '0';
				elsif (COMPLETE = '1') then
					state_next <= st_done;
					pbi_cycle_next <= '0';
				end if;

			when others => -- st_done
				state_next <= st_idle;
				pbi_cycle_next <= '0';
		end case;
	end process;

	-- Registered outputs to masters (stage 2)
	ANTIC_READY <= access_reg.by_antic when state_reg = st_done else '0';
	DMA_READY <= access_reg.by_dma when state_reg = st_done else '0';
	CPU_READY <= access_reg.by_cpu when state_reg = st_done else '0';
	SAMPLE_READY <= access_reg.by_sample when state_reg = st_done else '0';

	-- Execution-clock completion pulses (capture data_reg, clock CartLogic/Freezer/ram_banks/last_bus)
	DONE_EXEC <= done_exec_int;
	EXEC_ANTIC_COMPLETE <= done_exec_int and access_reg.by_antic;
	EXEC_DMA_COMPLETE <= done_exec_int and access_reg.by_dma;
	EXEC_CPU_COMPLETE <= done_exec_int and access_reg.by_cpu;

	-- PBI starts immediately from st_idle (pbi6502 registers REQUEST/ADDR/DATA/WRITE on its inputs)
	PBI_START_ANTIC <= start_antic and ANTIC_TAKEOVER;
	PBI_START_CPU <= cpu_can_start and CPU_TAKEOVER;
	PBI_CPU_WAIT <= start_cpu and CPU_WAIT;
	PBI_CYCLE <= pbi_cycle_reg;
	CPU_WAITING <= access_reg.by_cpu when state_reg = st_run else '0';

	-- Registered outputs to memories/chips (stage 1)
	START <= start_reg;
	ACTIVE <= not(pbi_cycle_reg) when state_reg = st_run else '0';
	CHOSEN <= access_reg;
	IDLE_NEXT <= '1' when state_next = st_idle else '0';

	STATE_OUT(1) <= (access_reg.by_antic or access_reg.by_dma) when state_reg = st_run else '0';
	STATE_OUT(0) <= (access_reg.by_antic or access_reg.by_cpu) when state_reg = st_run else '0';
end generate;
END vhdl;
