---------------------------------------------------------------------------
-- (c) 2013-2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- Chooses who has the memory: ANTIC, then DMA (the firmware), then the 6502 and PokeyMAX's sample RAM in turns.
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
	low_memory : integer := 0 -- only 0 has room for the sample RAM, so with others SAMPLE_REQUEST is not used
);
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	ANTIC_FETCH : IN STD_LOGIC;
	ANTIC_ADDR : IN STD_LOGIC_VECTOR(15 downto 0);
	ANTIC_MAP : IN memory_map_t;
	ANTIC_READY : OUT STD_LOGIC;

	-- see dma_request
	DMA_FETCH : IN STD_LOGIC;
	DMA_ADDR : IN STD_LOGIC_VECTOR(15 downto 0);
	DMA_WRITE_DATA : IN STD_LOGIC_VECTOR(31 downto 0);
	DMA_WRITE_ENABLE : IN STD_LOGIC;
	DMA_WIDTH : IN STD_LOGIC_VECTOR(2 downto 0);
	DMA_MAP : IN memory_map_t;
	DMA_READY : OUT STD_LOGIC;

	CPU_FETCH : IN STD_LOGIC;
	CPU_ADDR : IN STD_LOGIC_VECTOR(15 downto 0);
	CPU_WRITE_N : IN STD_LOGIC;
	CPU_WRITE_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	CPU_READY : OUT STD_LOGIC;

	SAMPLE_REQUEST : IN STD_LOGIC;
	SAMPLE_URGENT : IN STD_LOGIC; -- the 6502 waits until this is 0 again
	SAMPLE_WRITE_ENABLE : IN STD_LOGIC;
	SAMPLE_ADDR : IN STD_LOGIC_VECTOR(15 downto 0);
	SAMPLE_WRITE_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	SAMPLE_READY : OUT STD_LOGIC;

	-- the Atari's map for DMA or the 6502
	OTHER_ADDR : OUT STD_LOGIC_VECTOR(15 downto 0);
	OTHER_WRITE_ENABLE : OUT STD_LOGIC;
	OTHER_MAP : IN memory_map_t;

	-- see pbi_cycles
	PBI_REGIONS : IN STD_LOGIC;
	PBI_RELEASE : IN STD_LOGIC;
	CPU_TAKEOVER : IN STD_LOGIC;
	CPU_WAIT : IN STD_LOGIC;
	ANTIC_TAKEOVER : IN STD_LOGIC;
	PBI_REQUEST : OUT STD_LOGIC;
	PBI_WRITE_ENABLE : OUT STD_LOGIC;
	PBI_CPU_WAIT : OUT STD_LOGIC;
	PBI_CYCLE : OUT STD_LOGIC; -- the access in progress is on the bus
	CPU_WAITING : OUT STD_LOGIC; -- the access in progress is the 6502's

	-- the chosen access, from the clock of REQUEST until COMPLETE, which can be the same one
	REQUEST : OUT STD_LOGIC;
	COMPLETE : IN STD_LOGIC;
	ACTIVE : OUT STD_LOGIC; -- there is one
	ADDR : OUT STD_LOGIC_VECTOR(15 downto 0);
	MAP_OUT : OUT memory_map_t;
	WRITE_DATA : OUT STD_LOGIC_VECTOR(31 downto 0);
	WRITE_ENABLE : OUT STD_LOGIC;
	WRITE_ENABLE_FREEZER : OUT STD_LOGIC; -- also when it is on the bus
	WIDTH : OUT STD_LOGIC_VECTOR(2 downto 0);
	FOR_CPU : OUT STD_LOGIC; -- or by DMA in the 6502's place
	FOR_ANTIC : OUT STD_LOGIC;
	IDLE_NEXT : OUT STD_LOGIC;
	STATE_OUT : OUT STD_LOGIC_VECTOR(1 downto 0)
);
END memory_arbiter;

ARCHITECTURE vhdl OF memory_arbiter IS
	constant state_idle : std_logic_vector(2 downto 0) := "000";
	constant state_waiting_cpu : std_logic_vector(2 downto 0) := "001";
	constant state_waiting_DMA : std_logic_vector(2 downto 0) := "010";
	constant state_waiting_antic : std_logic_vector(2 downto 0) := "011";
	constant state_waiting_sample : std_logic_vector(2 downto 0) := "100";
	signal state_next : std_logic_vector(2 downto 0);
	signal state_reg : std_logic_vector(2 downto 0);

	-- the access in progress
	type access_t is record
		addr : std_logic_vector(15 downto 0);
		place : memory_map_t;
		write_data : std_logic_vector(31 downto 0);
		write_enable : std_logic;
		write_enable_freezer : std_logic;
		width : std_logic_vector(2 downto 0);
		for_cpu : std_logic;
		for_antic : std_logic;
	end record;
	constant access_none : access_t := (place=>memory_map_none, addr=>(others=>'0'), write_data=>(others=>'0'), width=>(others=>'0'), others=>'0');
	signal access_reg : access_t;
	signal access_next : access_t;
	signal antic_access : access_t;
	signal other_access : access_t;

	signal pbi_cycle_next : std_logic;
	signal pbi_cycle_reg : std_logic;
	signal sample_last_next : std_logic; -- the last access was the sample RAM's
	signal sample_last_reg : std_logic;

	constant width_8 : std_logic_vector(2 downto 0) := "001";
	constant place_sample : memory_map_t := (sdram=>'1', high=>"1111000"&"0000", others=>'0'); -- SDRAM 780000-78FFFF

	-- who is next if ANTIC isn't
	signal sample_turn : std_logic;
	signal take_dma : std_logic;
	signal take_sample : std_logic;
	signal take_cpu : std_logic;
	signal take_other : std_logic;

	signal idle : std_logic;
	signal other_address : std_logic_vector(15 downto 0);
	signal other_write : std_logic;
BEGIN
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			state_reg <= state_idle;
			access_reg <= access_none;
			pbi_cycle_reg <= '0';
			sample_last_reg <= '0';
		elsif (CLK'event and CLK='1') then
			state_reg <= state_next;
			access_reg <= access_next;
			pbi_cycle_reg <= pbi_cycle_next;
			sample_last_reg <= sample_last_next;
		end if;
	end process;

	idle <= '1' when state_reg=state_idle else '0';

	-- The sample RAM takes turns with the 6502. When urgent the 6502's last access isn't finished yet, so the next one waits.
	sample_turn <= SAMPLE_REQUEST and (SAMPLE_URGENT or not(sample_last_reg)) when low_memory=0 else '0';
	take_dma <= DMA_FETCH;
	take_sample <= sample_turn and not(DMA_FETCH);
	take_cpu <= CPU_FETCH and not(SAMPLE_URGENT) and not(sample_turn) and not(DMA_FETCH);
	take_other <= DMA_FETCH or sample_turn or take_cpu;

	other_address <= DMA_ADDR when DMA_FETCH='1' else SAMPLE_ADDR when sample_turn='1' else CPU_ADDR;
	other_write <= DMA_WRITE_ENABLE when DMA_FETCH='1' else SAMPLE_WRITE_ENABLE when sample_turn='1' else not(CPU_WRITE_N);
	OTHER_ADDR <= other_address;
	OTHER_WRITE_ENABLE <= other_write;

	-- ANTIC
	antic_access.addr <= ANTIC_ADDR;
	antic_access.place <= ANTIC_MAP;
	antic_access.write_data <= (others=>'0');
	antic_access.write_enable <= '0';
	antic_access.write_enable_freezer <= '0';
	antic_access.width <= width_8;
	antic_access.for_cpu <= '0';
	antic_access.for_antic <= '1';

	-- the others
	process(DMA_FETCH,DMA_WRITE_DATA,DMA_WIDTH,DMA_MAP,sample_turn,SAMPLE_ADDR,SAMPLE_WRITE_DATA,CPU_WRITE_DATA,CPU_TAKEOVER,
		OTHER_MAP,other_address,other_write,take_other,take_sample)
	begin
		other_access.addr <= other_address;
		other_access.place <= OTHER_MAP;
		other_access.write_data <= x"000000"&CPU_WRITE_DATA;
		other_access.width <= width_8;
		other_access.write_enable <= other_write and take_other and not(CPU_TAKEOVER);
		other_access.write_enable_freezer <= other_write and take_other and not(take_sample);
		other_access.for_cpu <= '1';
		other_access.for_antic <= '0';

		if (DMA_FETCH='1') then
			other_access.write_data <= DMA_WRITE_DATA;
			other_access.write_enable <= other_write;
			other_access.width <= DMA_WIDTH;
			if (DMA_MAP.atari='0') then
				other_access.place <= DMA_MAP;
				other_access.for_cpu <= '0';
			end if;
		elsif (sample_turn='1') then
			other_access.write_data <= x"000000"&SAMPLE_WRITE_DATA;
			other_access.write_enable <= other_write;
			other_access.place <= place_sample;
			other_access.place.high(15 downto 12) <= SAMPLE_ADDR(15 downto 12);
			other_access.for_cpu <= '0';
		end if;
	end process;

	-- The late choice
	access_next <= access_reg when idle='0' else antic_access when ANTIC_FETCH='1' else other_access;

	REQUEST <= idle and ((ANTIC_FETCH and not(ANTIC_TAKEOVER)) or (not(ANTIC_FETCH) and (take_dma or take_sample or (take_cpu and not(CPU_TAKEOVER)))));
	ACTIVE <= not(idle) or ANTIC_FETCH or take_other;

	process(state_reg, pbi_cycle_reg, sample_last_reg, COMPLETE, ANTIC_FETCH, take_dma, take_sample, take_cpu,
		PBI_REGIONS, PBI_RELEASE, CPU_TAKEOVER, CPU_WAIT, CPU_WRITE_N, ANTIC_TAKEOVER)
	begin
		PBI_REQUEST <= '0';
		PBI_WRITE_ENABLE <= '0';
		PBI_CPU_WAIT <= '0';
		ANTIC_READY <= '0';
		DMA_READY <= '0';
		CPU_READY <= '0';
		SAMPLE_READY <= '0';

		state_next <= state_reg;
		pbi_cycle_next <= pbi_cycle_reg;
		sample_last_next <= sample_last_reg;

		case state_reg is
			when state_idle =>
				sample_last_next <= '0';
				if (ANTIC_FETCH='1') then
					PBI_REQUEST <= ANTIC_TAKEOVER and not(PBI_REGIONS); -- else by ANTIC_START of pbi_cycles
					pbi_cycle_next <= ANTIC_TAKEOVER;
					ANTIC_READY <= COMPLETE and not(ANTIC_TAKEOVER);
					if (ANTIC_TAKEOVER='1' or COMPLETE='0') then
						state_next <= state_waiting_antic;
					end if;
				elsif (take_dma='1') then
					DMA_READY <= COMPLETE;
					if (COMPLETE='0') then
						state_next <= state_waiting_DMA;
					end if;
				elsif (take_sample='1') then
					SAMPLE_READY <= COMPLETE;
					sample_last_next <= '1';
					if (COMPLETE='0') then
						state_next <= state_waiting_sample;
					end if;
				elsif (take_cpu='1') then
					PBI_REQUEST <= CPU_TAKEOVER and not(CPU_WAIT);
					PBI_WRITE_ENABLE <= CPU_TAKEOVER and not(CPU_WRITE_N);
					PBI_CPU_WAIT <= CPU_WAIT;
					pbi_cycle_next <= CPU_TAKEOVER and not(CPU_WAIT);
					CPU_READY <= COMPLETE and not(CPU_TAKEOVER);
					if (CPU_WAIT='0' and (CPU_TAKEOVER='1' or COMPLETE='0')) then
						state_next <= state_waiting_cpu;
					end if;
				end if;
			when state_waiting_antic =>
				ANTIC_READY <= COMPLETE;
				if (PBI_RELEASE='1' or COMPLETE='1') then
					state_next <= state_idle;
					pbi_cycle_next <= '0';
				end if;
			when state_waiting_DMA =>
				DMA_READY <= COMPLETE;
				if (COMPLETE='1') then
					state_next <= state_idle;
				end if;
			when state_waiting_cpu =>
				CPU_READY <= COMPLETE;
				if (PBI_RELEASE='1' or COMPLETE='1') then
					state_next <= state_idle;
					pbi_cycle_next <= '0';
				end if;
			when state_waiting_sample =>
				SAMPLE_READY <= COMPLETE;
				if (COMPLETE='1') then
					state_next <= state_idle;
				end if;
			when others =>
				state_next <= state_idle;
		end case;
	end process;

	-- output
	PBI_CYCLE <= pbi_cycle_reg;
	CPU_WAITING <= '1' when state_reg=state_waiting_cpu else '0';
	ADDR <= access_next.addr;
	MAP_OUT <= access_next.place;
	WRITE_DATA <= access_next.write_data;
	WRITE_ENABLE <= access_next.write_enable;
	WRITE_ENABLE_FREEZER <= access_next.write_enable_freezer;
	WIDTH <= access_next.width;
	FOR_CPU <= access_next.for_cpu;
	FOR_ANTIC <= access_next.for_antic;
	IDLE_NEXT <= '1' when state_next=state_idle else '0';
	STATE_OUT <= state_reg(1 downto 0);
END vhdl;
