---------------------------------------------------------------------------
-- (c) 2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- Cached 65816 bridge: connects the cycle-exact W65C816S (rtl/cpu_65816) to
-- cpu_cache (rtl/cpu_cache), Atari Bank 0 (via cpu_decoder_arbiter), and a
-- dedicated SDRAM Port 5 (15MB linear fast RAM in SDRAM Banks 2 & 1).
--
--   * Instantiates cpu_65816 and cpu_cache_flat via component declarations so
--     boards with enable_65816_cache=0 need neither rtl/cpu_65816 nor
--     rtl/cpu_cache nor sdram_pkg.
--   * 1-clock cache hits and posted writes (~57MHz at 32x) across Bank 0
--     (Base RAM, PORTB/Axlon extended RAM, OS ROM, BASIC ROM) and Banks
--     $01-$EF (15MB linear fast RAM on SDRAM Port 5).
--   * Bank 0 cached writes go through cpu_cache's 4-entry write buffer to
--     address_decoder so ANTIC always sees screen/display-list updates.
--   * Bank 0 read misses fill 16-byte lines through address_decoder one byte
--     at a time so ANTIC always retains strict priority and is never held up.
--   * In 1x mode (BYPASS_BANK0='1'), Bank 0 goes uncached to the slow Atari
--     bus for exact Acid800 / ANTIC / POKEY timing; a sticky dirty flag clears
--     the cache once upon returning to turbo so 1x<->32x switching and
--     TURBO_VBLANK_ONLY stay coherent with zero 1x stall.
--   * Banks $F0-$FF return $FF (open bus) without aliasing Bank 0 until Step 6
--     adds Rapidus flash and control registers.
LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE ieee.numeric_std.all;
USE work.address_decoder_pkg.all;

ENTITY cpu65816_cache_bridge IS
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	-- Atari control / interrupts / throttling
	ENABLE_CPU : IN STD_LOGIC;    -- 1: 65816 active, 0: held in reset and idle
	THROTTLE : IN STD_LOGIC;      -- from shared_enable (1.79 MHz or turbo)
	BYPASS_BANK0 : IN STD_LOGIC;  -- 1: 1x mode / legacy PBI / freezer (Bank 0 uncached)
	CLEAR_CACHE : IN STD_LOGIC;   -- pulse: invalidate cache (e.g. ZPU DMA write)
	RDY : IN STD_LOGIC;           -- ANTIC_RDY (0 during WSYNC)
	ANTIC_FETCH : IN STD_LOGIC;   -- 1 while ANTIC DMA owns the bus
	ANTIC_READY : IN STD_LOGIC;   -- 1 on the final clock of an ANTIC DMA cycle
	IRQ_N : IN STD_LOGIC;
	NMI_N : IN STD_LOGIC;
	CPU_READY_OUT : OUT STD_LOGIC; -- to shared_enable when 65816 is active

	-- Bank 0 2KB-slot map from cpu6502_map_table (indexed by ADDR_FULL(15 downto 11))
	MAP_CACHED : IN STD_LOGIC;
	MAP_WRITABLE : IN STD_LOGIC;
	MAP_BANK_RAM : IN STD_LOGIC;
	MAP_PHYS_PAGE : IN STD_LOGIC_VECTOR(11 downto 0);
	ATARI800MODE : IN STD_LOGIC;
	RAM_SELECT : IN STD_LOGIC_VECTOR(2 downto 0);

	-- Atari 16-bit bus side (to cpu_decoder_arbiter CPU1 port)
	MEM_FETCH : OUT STD_LOGIC;
	MEM_ADDR : OUT STD_LOGIC_VECTOR(15 downto 0);
	MEM_WRITE_N : OUT STD_LOGIC;
	MEM_WRITE_DATA : OUT STD_LOGIC_VECTOR(7 downto 0);
	MEM_READY : IN STD_LOGIC;
	MEM_DATA : IN STD_LOGIC_VECTOR(7 downto 0);

	-- SDRAM Port 5 side (flat sdram_multiport port for $01-$EF linear fast RAM)
	SDRAM_VALID : OUT STD_LOGIC;
	SDRAM_WRITE : OUT STD_LOGIC;
	SDRAM_ADDR : OUT STD_LOGIC_VECTOR(24 downto 2);
	SDRAM_LEN : OUT STD_LOGIC_VECTOR(2 downto 0);
	SDRAM_DATA : OUT STD_LOGIC_VECTOR(31 downto 0);
	SDRAM_BE : OUT STD_LOGIC_VECTOR(3 downto 0);
	SDRAM_READY : IN STD_LOGIC;
	SDRAM_RVALID : IN STD_LOGIC;
	SDRAM_RDATA : IN STD_LOGIC_VECTOR(31 downto 0);

	-- Full 24-bit address (feeds cpu6502_map_table and future Step 6 Rapidus decode)
	ADDR_FULL : OUT STD_LOGIC_VECTOR(23 downto 0)
);
END cpu65816_cache_bridge;

ARCHITECTURE vhdl OF cpu65816_cache_bridge IS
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

	component cpu_cache_flat is
		port (
			CLK          : in  std_logic;
			RESET_N      : in  std_logic;
			ADDR_NEXT    : in  std_logic_vector(23 downto 0);
			ADDR         : in  std_logic_vector(23 downto 0);
			VALID        : in  std_logic;
			WRITE_N      : in  std_logic;
			DATA_IN      : in  std_logic_vector(7 downto 0);
			DATA_OUT     : out std_logic_vector(7 downto 0);
			READY        : out std_logic;
			HOLD         : in  std_logic := '0';
			CLEAR        : in  std_logic := '0';
			CACHED       : in  std_logic;
			MEMORY_ADDR  : in  std_logic_vector(24 downto 13);
			SLOW_REQUEST : out std_logic;
			SLOW_READY   : in  std_logic;
			SLOW_DATA    : in  std_logic_vector(7 downto 0);
			REQ_VALID    : out std_logic;
			REQ_WRITE    : out std_logic;
			REQ_ADDR     : out std_logic_vector(24 downto 2);
			REQ_LEN      : out std_logic_vector(2 downto 0);
			REQ_DATA     : out std_logic_vector(31 downto 0);
			REQ_BE       : out std_logic_vector(3 downto 0);
			RSP_READY    : in  std_logic;
			RSP_RVALID   : in  std_logic;
			RSP_RDATA    : in  std_logic_vector(31 downto 0)
		);
	end component;

	-- CPU control and interrupt sampling registers
	signal in_flight_reg, in_flight_next : std_logic;
	signal irq_n_reg, irq_n_next : std_logic;
	signal nmi_n_reg, nmi_n_next : std_logic;
	signal bank0_dirty_reg, bank0_dirty_next : std_logic;

	-- Router & Bank 0 16-byte line-fill registers
	signal read_owner_reg, read_owner_next : std_logic; -- '0': SDRAM Port 5, '1': Atari Bank 0
	signal fill_active_reg, fill_active_next : std_logic;
	signal fill_base_reg, fill_base_next : std_logic_vector(15 downto 4);
	signal fill_word_reg, fill_word_next : unsigned(1 downto 0);
	signal fill_words_left_reg, fill_words_left_next : unsigned(1 downto 0);
	signal fill_byte_reg, fill_byte_next : unsigned(1 downto 0);
	signal fill_buf_reg, fill_buf_next : std_logic_vector(23 downto 0);

	-- CPU signals
	signal cpu_reset_n : std_logic;
	signal cpu_en : std_logic;
	signal cpu_rdy : std_logic;
	signal cpu_q : std_logic_vector(7 downto 0);
	signal cpu_addr : std_logic_vector(23 downto 0);
	signal cpu_addr_next : std_logic_vector(23 downto 0);
	signal cpu_rwb : std_logic;
	signal cpu_vda : std_logic;
	signal cpu_vpa : std_logic;
	signal valid_bus : std_logic;

	-- Address classification & cache map
	signal is_bank0 : std_logic;
	signal is_high_f : std_logic;
	signal axlon_write : std_logic;
	signal cache_cached : std_logic;
	signal cache_mem_addr : std_logic_vector(24 downto 13);

	-- Cache interface signals
	signal cache_valid : std_logic;
	signal cache_hold : std_logic;
	signal cache_clear : std_logic;
	signal cache_data_out : std_logic_vector(7 downto 0);
	signal cache_ready : std_logic;
	signal slow_request : std_logic;
	signal slow_ready : std_logic;
	signal slow_data : std_logic_vector(7 downto 0);
	signal slow_bank0_done : std_logic;

	-- Cache REQ/RSP split between SDRAM Port 5 ("01"/"10") and Atari Bank 0 ("00"/"11")
	signal req_valid : std_logic;
	signal req_write : std_logic;
	signal req_addr : std_logic_vector(24 downto 2);
	signal req_len : std_logic_vector(2 downto 0);
	signal req_data : std_logic_vector(31 downto 0);
	signal req_be : std_logic_vector(3 downto 0);
	signal req_is_atari : std_logic;
	signal cache_rsp_ready : std_logic;
	signal cache_rsp_rvalid : std_logic;
	signal cache_rsp_rdata : std_logic_vector(31 downto 0);

	signal atari_rsp_ready : std_logic;
	signal atari_rsp_rvalid : std_logic;
	signal atari_rsp_rdata : std_logic_vector(31 downto 0);
	signal atari_wr_low2 : std_logic_vector(1 downto 0);
	signal atari_wr_addr : std_logic_vector(15 downto 0);
BEGIN
	cpu_reset_n <= RESET_N and ENABLE_CPU;
	-- Include not(cpu_rwb): in Emulation mode (E=1), W65C816S RMW instructions
	-- issue a dummy write with VDA=0, VPA=0, RWB=0 (e.g. INC WSYNC on Atari).
	valid_bus <= cpu_vda or cpu_vpa or not(cpu_rwb);
	ADDR_FULL <= cpu_addr;

	process(CLK, RESET_N)
	begin
		if (RESET_N = '0') then
			in_flight_reg <= '0';
			irq_n_reg <= '1';
			nmi_n_reg <= '1';
			bank0_dirty_reg <= '0';
			read_owner_reg <= '0';
			fill_active_reg <= '0';
			fill_base_reg <= (others => '0');
			fill_word_reg <= (others => '0');
			fill_words_left_reg <= (others => '0');
			fill_byte_reg <= (others => '0');
			fill_buf_reg <= (others => '0');
		elsif (CLK'event and CLK = '1') then
			in_flight_reg <= in_flight_next;
			irq_n_reg <= irq_n_next;
			nmi_n_reg <= nmi_n_next;
			bank0_dirty_reg <= bank0_dirty_next;
			read_owner_reg <= read_owner_next;
			fill_active_reg <= fill_active_next;
			fill_base_reg <= fill_base_next;
			fill_word_reg <= fill_word_next;
			fill_words_left_reg <= fill_words_left_next;
			fill_byte_reg <= fill_byte_next;
			fill_buf_reg <= fill_buf_next;
		end if;
	end process;

	-- Sample IRQ_N / NMI_N once per CPU cycle (matching real Atari PHI2 / cpu_65xx).
	irq_n_next <= '1' when ENABLE_CPU = '0' else
	              IRQ_N when cpu_en = '1' else
	              irq_n_reg;
	nmi_n_next <= '1' when ENABLE_CPU = '0' else
	              NMI_N when cpu_en = '1' else
	              nmi_n_reg;

	-------------------------------------------------------------------------
	-- 24-bit Address Map
	--   $00:0000-$00:FFFF : Atari Bank 0 (cached via cpu6502_map_table unless BYPASS_BANK0='1')
	--     tag "00" + PHYS_PAGE(11 downto 2) : Base RAM, OS ROM, BASIC ROM
	--     tag "11" + PHYS_PAGE(11 downto 2) : PORTB/Axlon extended RAM ($4000-$7FFF)
	--   $01:0000-$7F:FFFF : Linear fast RAM (~8MB) in SDRAM Bank 2 ("10")
	--   $80:0000-$EF:FFFF : Linear fast RAM (7MB)  in SDRAM Bank 1 ("01", offset +1MB)
	--   $F0:0000-$FF:FFFF : Open bus ($FF) until Step 6 adds Rapidus flash & registers
	-------------------------------------------------------------------------
	is_bank0 <= '1' when cpu_addr(23 downto 16) = x"00" else '0';
	is_high_f <= '1' when cpu_addr(23 downto 20) = x"F" else '0';
	axlon_write <= '1' when (ATARI800MODE = '1' and RAM_SELECT = ram_800_4mb_axlon
		and cpu_rwb = '0' and cpu_addr(13 downto 6) = "00111111") else '0';

	process(is_bank0, is_high_f, BYPASS_BANK0, MAP_CACHED, MAP_WRITABLE, MAP_BANK_RAM,
		MAP_PHYS_PAGE, axlon_write, cpu_rwb, cpu_addr)
		variable bank1_hi : unsigned(2 downto 0);
	begin
		cache_cached <= '0';
		cache_mem_addr <= (others => '0');

		if (is_bank0 = '1') then
			if (BYPASS_BANK0 = '0') then
				-- Writes to read-only ROM or Axlon bank regs go uncached to SLOW
				cache_cached <= MAP_CACHED and (cpu_rwb or (MAP_WRITABLE and not(axlon_write)));
			end if;
			if (MAP_BANK_RAM = '1') then
				cache_mem_addr <= "11" & MAP_PHYS_PAGE(11 downto 2);
			else
				cache_mem_addr <= "00" & MAP_PHYS_PAGE(11 downto 2);
			end if;
		elsif (is_high_f = '0') then
			-- $01:0000 - $EF:FFFF linear fast RAM on SDRAM Port 5
			cache_cached <= '1';
			if (cpu_addr(23) = '0') then
				cache_mem_addr <= "10" & cpu_addr(22 downto 13);
			else
				bank1_hi := unsigned(cpu_addr(22 downto 20)) + 1;
				cache_mem_addr <= "01" & std_logic_vector(bank1_hi) & cpu_addr(19 downto 13);
			end if;
		end if;
	end process;

	-- Track uncached Bank 0 writes (e.g. during 1x or TURBO_VBLANK_ONLY active display)
	-- and clear the cache once upon returning to turbo so 1x mode never stalls for 512 clocks.
	process(ENABLE_CPU, bank0_dirty_reg, BYPASS_BANK0, slow_bank0_done, cpu_rwb, cpu_addr, CLEAR_CACHE)
	begin
		bank0_dirty_next <= bank0_dirty_reg;
		cache_clear <= CLEAR_CACHE;

		if (ENABLE_CPU = '0') then
			bank0_dirty_next <= '0';
			cache_clear <= '0';
		else
			if (BYPASS_BANK0 = '1' and slow_bank0_done = '1' and cpu_rwb = '0' and cpu_addr(15 downto 11) /= "11010") then
				bank0_dirty_next <= '1';
			elsif (BYPASS_BANK0 = '0' and bank0_dirty_reg = '1') then
				cache_clear <= '1';
				bank0_dirty_next <= '0';
			end if;
		end if;
	end process;

	-------------------------------------------------------------------------
	-- CPU <-> cpu_cache Handshake (respects THROTTLE, ANTIC_FETCH, WSYNC RDY)
	-------------------------------------------------------------------------
	process(in_flight_reg, ENABLE_CPU, THROTTLE, RDY, ANTIC_FETCH, ANTIC_READY, valid_bus, cpu_rwb, cache_ready, cache_clear)
	begin
		in_flight_next <= in_flight_reg;
		cache_hold <= '1';
		cache_valid <= '0';
		cpu_en <= '0';
		cpu_rdy <= '0';
		CPU_READY_OUT <= '0';

		if (ENABLE_CPU = '0') then
			in_flight_next <= '0';
		elsif (in_flight_reg = '1') then
			-- Multi-clock miss, slow access, full write buffer, or cache clear in progress
			cache_hold <= '0';
			cache_valid <= valid_bus;
			if (cache_ready = '1') then
				cpu_en <= '1';
				cpu_rdy <= '1';
				CPU_READY_OUT <= '1';
				in_flight_next <= '0';
			end if;
		elsif (cache_clear = '1') then
			-- Wait 1 clock for cpu_cache to register clear_reg before servicing a Bank 0 read
			cache_hold <= '1';
			cache_valid <= '0';
		elsif (THROTTLE = '1') then
			if (ANTIC_FETCH = '1') then
				-- ANTIC DMA steals this 1.79 MHz cycle: stay off bus and pulse cpu_en
				-- once at ANTIC_READY='1' for exact 1-cycle IRQ/NMI cadence.
				cpu_en <= ANTIC_READY;
				cpu_rdy <= '0';
			elsif (RDY = '0' and cpu_rwb = '1') then
				-- Halted by ANTIC WSYNC (reads/internal only, matching 6502 SALLY)
				cpu_en <= '1';
				cpu_rdy <= '0';
				CPU_READY_OUT <= '1';
			else
				-- Active CPU cycle (including internal cycles valid_bus='0' so cpu_cache
				-- still registers ADDR_NEXT into its BRAMs when READY='1').
				cache_hold <= '0';
				cache_valid <= valid_bus;
				if (cache_ready = '1') then
					cpu_en <= '1';
					cpu_rdy <= '1';
					CPU_READY_OUT <= '1';
				else
					in_flight_next <= '1';
				end if;
			end if;
		end if;
	end process;

	-------------------------------------------------------------------------
	-- REQ/RSP Router & Bank 0 Adapter (SDRAM Port 5 vs Atari address_decoder)
	-------------------------------------------------------------------------
	-- "00" (Base RAM / OS / BASIC) and "11" (Extended RAM) go to Atari address_decoder;
	-- "01" (Bank 1, $80-$EF) and "10" (Bank 2, $01-$7F) go to SDRAM Port 5.
	req_is_atari <= '1' when req_addr(24) = req_addr(23) else '0';

	process(req_be)
	begin
		if (req_be(0) = '1') then
			atari_wr_low2 <= "00";
		elsif (req_be(1) = '1') then
			atari_wr_low2 <= "01";
		elsif (req_be(2) = '1') then
			atari_wr_low2 <= "10";
		else
			atari_wr_low2 <= "11";
		end if;
	end process;

	atari_wr_addr <= ("01" & req_addr(13 downto 2) & atari_wr_low2) when req_addr(24) = '1'
	                 else (req_addr(15 downto 2) & atari_wr_low2);

	-- SDRAM Port 5 direct connection for $01-$EF
	SDRAM_VALID <= req_valid and not(req_is_atari) and ENABLE_CPU;
	SDRAM_WRITE <= req_write;
	SDRAM_ADDR <= req_addr;
	SDRAM_LEN <= req_len;
	SDRAM_DATA <= req_data;
	SDRAM_BE <= req_be;

	cache_rsp_ready <= atari_rsp_ready when req_is_atari = '1' else SDRAM_READY;
	cache_rsp_rvalid <= atari_rsp_rvalid when read_owner_reg = '1' else SDRAM_RVALID;
	cache_rsp_rdata <= atari_rsp_rdata when read_owner_reg = '1' else SDRAM_RDATA;

	-- Track which backend owns the current cache line read burst (SDRAM vs Bank 0)
	process(ENABLE_CPU, read_owner_reg, req_valid, req_write, req_is_atari, cache_rsp_ready)
	begin
		read_owner_next <= read_owner_reg;
		if (ENABLE_CPU = '0') then
			read_owner_next <= '0';
		elsif (req_valid = '1' and req_write = '0' and cache_rsp_ready = '1') then
			read_owner_next <= req_is_atari;
		end if;
	end process;

	-- Atari Bank 0 bus mux:
	--   1. Active 16-byte Bank 0 cache-line read fill (one byte at a time so ANTIC keeps priority)
	--   2. Buffered Bank 0 cache write-through (draining cpu_write_buffer)
	--   3. Slow (uncached) access: Bank 0 -> address_decoder; $F0-$FF -> instant open bus ($FF)
	-- Note: cpu_cache guarantees SLOW_REQUEST and req_valid are mutually exclusive.
	process(ENABLE_CPU, fill_active_reg, fill_base_reg, fill_word_reg, fill_words_left_reg,
		fill_byte_reg, fill_buf_reg, req_valid, req_write, req_is_atari, req_addr, req_data,
		atari_wr_addr, slow_request, is_bank0, cpu_addr, cpu_rwb, cpu_q, MEM_READY, MEM_DATA)
	begin
		fill_active_next <= fill_active_reg;
		fill_base_next <= fill_base_reg;
		fill_word_next <= fill_word_reg;
		fill_words_left_next <= fill_words_left_reg;
		fill_byte_next <= fill_byte_reg;
		fill_buf_next <= fill_buf_reg;

		MEM_FETCH <= '0';
		MEM_ADDR <= cpu_addr(15 downto 0);
		MEM_WRITE_N <= '1';
		MEM_WRITE_DATA <= cpu_q;

		atari_rsp_ready <= '0';
		atari_rsp_rvalid <= '0';
		atari_rsp_rdata <= (others => '0');

		slow_ready <= '0';
		slow_data <= x"FF";
		slow_bank0_done <= '0';

		if (ENABLE_CPU = '0') then
			fill_active_next <= '0';
		elsif (fill_active_reg = '1') then
			-- Fetch 16 bytes (4 words wrapping within the line starting at fill_word_reg)
			MEM_FETCH <= '1';
			MEM_ADDR <= fill_base_reg & std_logic_vector(fill_word_reg) & std_logic_vector(fill_byte_reg);
			MEM_WRITE_N <= '1';
			if (MEM_READY = '1') then
				case fill_byte_reg is
					when "00" =>
						fill_buf_next(7 downto 0) <= MEM_DATA;
						fill_byte_next <= "01";
					when "01" =>
						fill_buf_next(15 downto 8) <= MEM_DATA;
						fill_byte_next <= "10";
					when "10" =>
						fill_buf_next(23 downto 16) <= MEM_DATA;
						fill_byte_next <= "11";
					when others => -- "11": emit completed 32-bit word to cpu_cache
						atari_rsp_rvalid <= '1';
						atari_rsp_rdata <= MEM_DATA & fill_buf_reg;
						fill_byte_next <= "00";
						fill_word_next <= fill_word_reg + 1;
						if (fill_words_left_reg = "00") then
							fill_active_next <= '0';
						else
							fill_words_left_next <= fill_words_left_reg - 1;
						end if;
				end case;
			end if;
		elsif (req_valid = '1' and req_is_atari = '1') then
			if (req_write = '1') then
				-- Cached Bank 0 write-through from cpu_write_buffer
				MEM_FETCH <= '1';
				MEM_ADDR <= atari_wr_addr;
				MEM_WRITE_N <= '0';
				MEM_WRITE_DATA <= req_data(7 downto 0);
				if (MEM_READY = '1') then
					atari_rsp_ready <= '1';
				end if;
			else
				-- Start 16-byte Bank 0 cache-line read fill
				atari_rsp_ready <= '1';
				fill_active_next <= '1';
				fill_base_next <= cpu_addr(15 downto 4);
				fill_word_next <= unsigned(req_addr(3 downto 2));
				fill_words_left_next <= "11";
				fill_byte_next <= "00";
			end if;
		elsif (slow_request = '1') then
			if (is_bank0 = '1') then
				-- Uncached Bank 0 access (I/O, Cart, PBI, MEMAC, Freezer, ROM write, or 1x mode)
				MEM_FETCH <= '1';
				MEM_ADDR <= cpu_addr(15 downto 0);
				MEM_WRITE_N <= cpu_rwb;
				MEM_WRITE_DATA <= cpu_q;
				slow_data <= MEM_DATA;
				if (MEM_READY = '1') then
					slow_ready <= '1';
					slow_bank0_done <= '1';
				end if;
			else
				-- $F0:0000-$FF:FFFF open bus (returns $FF, ignores writes, never touches Bank 0)
				slow_ready <= '1';
				slow_data <= x"FF";
			end if;
		end if;
	end process;

	-------------------------------------------------------------------------
	-- Core & Cache Instances
	-------------------------------------------------------------------------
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
		d             => cache_data_out,
		q             => cpu_q,
		addr          => cpu_addr,
		addr_next_out => cpu_addr_next,
		rwb           => cpu_rwb,
		vda           => cpu_vda,
		vpa           => cpu_vpa,
		vpb_n         => open,
		mlb_n         => open,
		e_out         => open,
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

	u_cache : cpu_cache_flat
	port map (
		CLK          => CLK,
		RESET_N      => cpu_reset_n,
		ADDR_NEXT    => cpu_addr_next,
		ADDR         => cpu_addr,
		VALID        => cache_valid,
		WRITE_N      => cpu_rwb,
		DATA_IN      => cpu_q,
		DATA_OUT     => cache_data_out,
		READY        => cache_ready,
		HOLD         => cache_hold,
		CLEAR        => cache_clear,
		CACHED       => cache_cached,
		MEMORY_ADDR  => cache_mem_addr,
		SLOW_REQUEST => slow_request,
		SLOW_READY   => slow_ready,
		SLOW_DATA    => slow_data,
		REQ_VALID    => req_valid,
		REQ_WRITE    => req_write,
		REQ_ADDR     => req_addr,
		REQ_LEN      => req_len,
		REQ_DATA     => req_data,
		REQ_BE       => req_be,
		RSP_READY    => cache_rsp_ready,
		RSP_RVALID   => cache_rsp_rvalid,
		RSP_RDATA    => cache_rsp_rdata
	);
END vhdl;
