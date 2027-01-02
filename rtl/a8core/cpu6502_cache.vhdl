---------------------------------------------------------------------------
-- (c) 2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- Direct-mapped sectored cache with a 4-entry posted write buffer for the
-- 6502, sitting in front of address_decoder.
--
--   * 16-byte sectors (256 lines = 4KB at size_bits=12, 512 lines = 8KB at 13)
--     with a 16-bit per-byte valid mask so misses fetch only the requested byte.
--   * Tags hold the 12-bit physical 2KB page from cpu6502_map_table, so PORTB
--     and Axlon bank switches need no cache clear.
--   * 1-clock read hits (32x at cycle_length=32): on every cache hit or posted
--     write the BRAMs prefetch CPU_ADDR_NEXT so tag and data are already ready
--     on the next clock when CPU_ADDR updates.
--   * 1-clock posted writes (32x) to cached writable RAM via a 4-entry FIFO
--     that drains to address_decoder in the background while the 6502 runs on.
--     Read misses, uncached/I/O accesses, ROM/Axlon writes, CLEAR, and BYPASS
--     drain the write buffer first so ordering and bank switches stay exact.
--   * BYPASS='1' (used at 1x, legacy PBI takeover, and freezer) drains any
--     pending writes and then passes through with 0 clocks added, while still
--     invalidating cache lines on completed writes.
--   * CLEAR restarts a non-blocking tag sweep; while sweeping, accesses bypass
--     to address_decoder.
LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE ieee.numeric_std.all;

ENTITY cpu6502_cache IS
GENERIC
(
	size_bits : integer := 12 -- 12: 4KB (4 data + 1 tag BRAM), 13: 8KB
);
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	-- 6502 side
	CPU_FETCH : IN STD_LOGIC;
	CPU_ADDR : IN STD_LOGIC_VECTOR(15 downto 0);
	CPU_ADDR_NEXT : IN STD_LOGIC_VECTOR(15 downto 0);
	CPU_WRITE_N : IN STD_LOGIC;
	CPU_WRITE_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	CPU_READY : OUT STD_LOGIC;
	CPU_READ_DATA : OUT STD_LOGIC_VECTOR(7 downto 0);

	-- From cpu6502_map_table (registered 2KB table for CPU_ADDR)
	CACHED : IN STD_LOGIC;
	WRITABLE : IN STD_LOGIC;
	PHYS_PAGE : IN STD_LOGIC_VECTOR(11 downto 0);

	-- Control
	BYPASS : IN STD_LOGIC; -- 1: pass straight through (after write buffer drains)
	CLEAR : IN STD_LOGIC;  -- pulse: invalidate all cache tags
	SNOOP_WRITE : IN STD_LOGIC := '0'; -- pulse: another CPU/master wrote Atari bank 0
	SNOOP_ADDR : IN STD_LOGIC_VECTOR(15 downto 0) := (others => '0');

	-- To address_decoder CPU port
	DECODER_FETCH : OUT STD_LOGIC;
	DECODER_ADDR : OUT STD_LOGIC_VECTOR(15 downto 0);
	DECODER_WRITE_N : OUT STD_LOGIC;
	DECODER_WRITE_DATA : OUT STD_LOGIC_VECTOR(7 downto 0);
	DECODER_READY : IN STD_LOGIC;
	DECODER_DATA : IN STD_LOGIC_VECTOR(7 downto 0)
);
END cpu6502_cache;

ARCHITECTURE vhdl OF cpu6502_cache IS
	constant line_bits : integer := size_bits - 4; -- 8 for 4KB (256 lines), 9 for 8KB
	constant tag_width : integer := 28;            -- [27:12] 16-bit byte valid mask, [11:0] PHYS_PAGE

	constant st_look   : std_logic_vector(1 downto 0) := "00";
	constant st_wait   : std_logic_vector(1 downto 0) := "01";
	constant st_bypass : std_logic_vector(1 downto 0) := "10";

	type wb_addr_array_t is array(0 to 3) of std_logic_vector(15 downto 0);
	type wb_data_array_t is array(0 to 3) of std_logic_vector(7 downto 0);

	signal state_reg, state_next : std_logic_vector(1 downto 0);
	signal looked_reg, looked_next : std_logic;
	signal clearing_reg, clearing_next : std_logic;
	signal clear_line_reg, clear_line_next : unsigned(line_bits-1 downto 0);
	signal snoop_pending_reg, snoop_pending_next : std_logic;
	signal snoop_line_reg, snoop_line_next : std_logic_vector(line_bits-1 downto 0);
	signal snoop_overflow : std_logic;
	signal snoop_inv : std_logic;

	-- 4-entry posted write FIFO
	signal wb_addr_reg, wb_addr_next : wb_addr_array_t;
	signal wb_data_reg, wb_data_next : wb_data_array_t;
	signal wb_head_reg, wb_head_next : unsigned(1 downto 0);
	signal wb_tail_reg, wb_tail_next : unsigned(1 downto 0);
	signal wb_count_reg, wb_count_next : unsigned(2 downto 0);
	signal wb_empty : std_logic;
	signal wb_full : std_logic;
	signal wb_push : std_logic;
	signal wb_pop : std_logic;

	-- Indexing
	signal line_idx : std_logic_vector(line_bits-1 downto 0);
	signal next_line_idx : std_logic_vector(line_bits-1 downto 0);
	signal same_line_next : std_logic;
	signal byte_off : integer range 0 to 15;
	signal byte_mask : std_logic_vector(15 downto 0);
	signal axlon_addr : std_logic;

	-- BRAM ports
	signal ram_read_en : std_logic;
	signal ram_read_addr : std_logic_vector(size_bits-1 downto 0);
	signal tag_read : std_logic_vector(tag_width-1 downto 0);
	signal data_read : std_logic_vector(7 downto 0);

	signal tag_write_en : std_logic;
	signal tag_write_addr : std_logic_vector(line_bits-1 downto 0);
	signal tag_write_data : std_logic_vector(tag_width-1 downto 0);
	signal data_write_en : std_logic;
	signal data_write_addr : std_logic_vector(size_bits-1 downto 0);
	signal data_write_data : std_logic_vector(7 downto 0);

	-- Tag comparison and hit/write decisions
	signal tag_valid_read : std_logic_vector(15 downto 0);
	signal tag_page_read : std_logic_vector(11 downto 0);
	signal tag_match : std_logic;
	signal byte_valid : std_logic;
	signal read_hit : std_logic;
	signal post_write : std_logic;
	signal use_cache_data : std_logic;

	-- Cache update strobes
	signal fill_read : std_logic;
	signal update_write : std_logic;
	signal bypass_write_inv : std_logic;
	signal new_valid : std_logic_vector(15 downto 0);
BEGIN
	process(CLK, RESET_N)
	begin
		if (RESET_N = '0') then
			state_reg <= st_look;
			looked_reg <= '0';
			clearing_reg <= '1';
			clear_line_reg <= (others => '0');
			snoop_pending_reg <= '0';
			snoop_line_reg <= (others => '0');
			wb_addr_reg <= (others => (others => '0'));
			wb_data_reg <= (others => (others => '0'));
			wb_head_reg <= (others => '0');
			wb_tail_reg <= (others => '0');
			wb_count_reg <= (others => '0');
		elsif (CLK'event and CLK = '1') then
			state_reg <= state_next;
			looked_reg <= looked_next;
			clearing_reg <= clearing_next;
			clear_line_reg <= clear_line_next;
			snoop_pending_reg <= snoop_pending_next;
			snoop_line_reg <= snoop_line_next;
			wb_addr_reg <= wb_addr_next;
			wb_data_reg <= wb_data_next;
			wb_head_reg <= wb_head_next;
			wb_tail_reg <= wb_tail_next;
			wb_count_reg <= wb_count_next;
		end if;
	end process;

	line_idx <= CPU_ADDR(size_bits-1 downto 4);
	next_line_idx <= CPU_ADDR_NEXT(size_bits-1 downto 4);
	same_line_next <= '1' when line_idx = next_line_idx else '0';
	byte_off <= to_integer(unsigned(CPU_ADDR(3 downto 0)));

	-- Do not post writes to Axlon bank register addresses ($0FC0-$0FFF, $CFC0-$CFFF)
	axlon_addr <= '1' when CPU_ADDR(13 downto 6) = "00111111" else '0';

	wb_empty <= '1' when wb_count_reg = 0 else '0';
	wb_full <= '1' when wb_count_reg = 4 else '0';

	process(byte_off)
	begin
		byte_mask <= (others => '0');
		byte_mask(byte_off) <= '1';
	end process;

	-- Clear sweep: restarts on any CLEAR pulse (or back-to-back snoop overflow)
	process(clearing_reg, clear_line_reg, CLEAR, snoop_overflow)
		variable all_ones : unsigned(line_bits-1 downto 0);
	begin
		all_ones := (others => '1');
		clearing_next <= clearing_reg;
		clear_line_next <= clear_line_reg;
		if (CLEAR = '1' or snoop_overflow = '1') then
			clearing_next <= '1';
			clear_line_next <= (others => '0');
		elsif (clearing_reg = '1') then
			if (clear_line_reg = all_ones) then
				clearing_next <= '0';
				clear_line_next <= (others => '0');
			else
				clear_line_next <= clear_line_reg + 1;
			end if;
		end if;
	end process;

	-- Single-line external snoop invalidation (registered input boundary; fires in st_look
	-- purely from state/control registers so it adds zero depth to the map/tag compare path)
	snoop_inv <= '1' when (snoop_pending_reg = '1' and state_reg = st_look
		and clearing_reg = '0' and CLEAR = '0' and (BYPASS = '0' or CPU_FETCH = '0')) else '0';
	snoop_overflow <= '1' when (snoop_pending_reg = '1' and snoop_inv = '0' and SNOOP_WRITE = '1') else '0';

	process(snoop_pending_reg, snoop_line_reg, clearing_reg, CLEAR, snoop_inv, SNOOP_WRITE, SNOOP_ADDR)
	begin
		snoop_pending_next <= snoop_pending_reg;
		snoop_line_next <= snoop_line_reg;
		if (CLEAR = '1' or clearing_reg = '1' or snoop_inv = '1') then
			snoop_pending_next <= '0';
		end if;
		if (SNOOP_WRITE = '1' and CLEAR = '0' and clearing_reg = '0'
			and not (snoop_pending_reg = '1' and snoop_inv = '0')) then
			snoop_pending_next <= '1';
			snoop_line_next <= SNOOP_ADDR(size_bits-1 downto 4);
		end if;
	end process;

	-- Write buffer FIFO next-state
	process(wb_addr_reg, wb_data_reg, wb_head_reg, wb_tail_reg, wb_count_reg, wb_push, wb_pop, CPU_ADDR, CPU_WRITE_DATA)
		variable tail_i : integer range 0 to 3;
	begin
		wb_addr_next <= wb_addr_reg;
		wb_data_next <= wb_data_reg;
		wb_head_next <= wb_head_reg;
		wb_tail_next <= wb_tail_reg;
		wb_count_next <= wb_count_reg;

		tail_i := to_integer(wb_tail_reg);
		if (wb_push = '1') then
			wb_addr_next(tail_i) <= CPU_ADDR;
			wb_data_next(tail_i) <= CPU_WRITE_DATA;
			wb_tail_next <= wb_tail_reg + 1;
		end if;
		if (wb_pop = '1') then
			wb_head_next <= wb_head_reg + 1;
		end if;
		if (wb_push = '1' and wb_pop = '0') then
			wb_count_next <= wb_count_reg + 1;
		elsif (wb_push = '0' and wb_pop = '1') then
			wb_count_next <= wb_count_reg - 1;
		end if;
	end process;

	-- Tag comparison (valid when looked_reg = '1')
	tag_valid_read <= tag_read(tag_width-1 downto 12);
	tag_page_read <= tag_read(11 downto 0);
	tag_match <= '1' when tag_page_read = PHYS_PAGE else '0';
	byte_valid <= tag_valid_read(byte_off);

	read_hit <= '1' when (looked_reg = '1' and CPU_WRITE_N = '1' and CACHED = '1'
		and BYPASS = '0' and clearing_reg = '0' and CLEAR = '0' and snoop_pending_reg = '0'
		and tag_match = '1' and byte_valid = '1') else '0';

	post_write <= '1' when (looked_reg = '1' and CPU_WRITE_N = '0' and CACHED = '1' and WRITABLE = '1'
		and axlon_addr = '0' and BYPASS = '0' and clearing_reg = '0' and CLEAR = '0'
		and snoop_pending_reg = '0' and wb_full = '0') else '0';

	-- Select cached data from state/control registers rather than tag_match so
	-- CPU_READ_DATA -> cpu_65xx.d -> CPU_ADDR_NEXT does not sit behind tag compare.
	-- In st_look with looked_reg='1', DECODER_DATA is only returned on a 0-wait miss/uncached
	-- read (wb_empty='1' and DECODER_READY='1'); during a read_hit either wb_empty='1' and
	-- DECODER_FETCH='0' (DECODER_READY='0') or wb_empty='0' (background write-buffer drain).
	use_cache_data <= '1' when (state_reg = st_look and looked_reg = '1'
		and BYPASS = '0' and clearing_reg = '0' and CLEAR = '0'
		and not (wb_empty = '1' and DECODER_READY = '1')) else '0';
	CPU_READ_DATA <= data_read when use_cache_data = '1' else DECODER_DATA;

	-- BRAM read address depends only on looked_reg (prefetch next when already looked up)
	ram_read_addr <= CPU_ADDR_NEXT(size_bits-1 downto 0) when looked_reg = '1' else CPU_ADDR(size_bits-1 downto 0);

	-- FSM and datapath control
	process(state_reg, looked_reg, CPU_FETCH, CPU_ADDR, CPU_WRITE_N, CPU_WRITE_DATA,
		BYPASS, clearing_reg, CLEAR, snoop_pending_reg, CACHED, WRITABLE, axlon_addr, same_line_next,
		read_hit, post_write, tag_match, wb_empty, wb_full, wb_addr_reg, wb_data_reg, wb_head_reg,
		DECODER_READY)
		variable head_i : integer range 0 to 3;
	begin
		head_i := to_integer(wb_head_reg);

		state_next <= state_reg;
		looked_next <= looked_reg;
		ram_read_en <= '0';

		DECODER_FETCH <= '0';
		DECODER_ADDR <= CPU_ADDR;
		DECODER_WRITE_N <= CPU_WRITE_N;
		DECODER_WRITE_DATA <= CPU_WRITE_DATA;

		CPU_READY <= '0';

		wb_push <= '0';
		wb_pop <= '0';
		fill_read <= '0';
		update_write <= '0';
		bypass_write_inv <= '0';

		case state_reg is
			when st_look =>
				-- Drain write buffer in background whenever non-empty
				if (wb_empty = '0') then
					DECODER_FETCH <= '1';
					DECODER_ADDR <= wb_addr_reg(head_i);
					DECODER_WRITE_N <= '0';
					DECODER_WRITE_DATA <= wb_data_reg(head_i);
					wb_pop <= DECODER_READY;
				end if;

				if (clearing_reg = '1' or CLEAR = '1' or BYPASS = '1' or snoop_pending_reg = '1') then
					looked_next <= '0';
				end if;

				if (CPU_FETCH = '1') then
					if (BYPASS = '1' or clearing_reg = '1' or CLEAR = '1') then
						-- Wait for write buffer to drain before passing bypass/clear access through
						if (wb_empty = '1') then
							DECODER_FETCH <= '1';
							if (DECODER_READY = '1') then
								CPU_READY <= '1';
								if (CPU_WRITE_N = '0' and clearing_reg = '0' and CLEAR = '0') then
									bypass_write_inv <= '1';
								end if;
							else
								state_next <= st_bypass;
							end if;
						end if;

					elsif (snoop_pending_reg = '1') then
						-- 1-clock pause while snoop_inv wipes the externally written line's tag
						null;

					elsif (read_hit = '1') then
						-- 1-clock read hit (32x): prefetch CPU_ADDR_NEXT for the next cycle
						CPU_READY <= '1';
						ram_read_en <= '1';
						looked_next <= '1';

					elsif (post_write = '1') then
						-- 1-clock posted write (32x): push to FIFO, update cache if line matches
						CPU_READY <= '1';
						wb_push <= '1';
						if (tag_match = '1') then
							update_write <= '1';
						end if;
						if (tag_match = '1' and same_line_next = '1') then
							-- Avoid same-clock BRAM write/read hazard on the same line
							looked_next <= '0';
						else
							ram_read_en <= '1';
							looked_next <= '1';
						end if;

					elsif (looked_reg = '0' and CACHED = '1'
						and (CPU_WRITE_N = '1' or (WRITABLE = '1' and axlon_addr = '0'))) then
						-- First access after reset/clear/miss/same-line write: 1-clock BRAM lookup
						ram_read_en <= '1';
						looked_next <= '1';

					elsif (CACHED = '1' and CPU_WRITE_N = '0' and WRITABLE = '1' and axlon_addr = '0' and wb_full = '1') then
						-- Write buffer full: stay in st_look while FIFO drains (looked_reg stays '1')
						null;

					else
						-- Read miss, uncached/I/O access, ROM write, or Axlon write:
						-- drain write buffer first, then send to address_decoder
						if (wb_empty = '1') then
							DECODER_FETCH <= '1';
							if (DECODER_READY = '1') then
								CPU_READY <= '1';
								looked_next <= '0';
								if (clearing_reg = '0' and CLEAR = '0') then
									if (CACHED = '1') then
										if (CPU_WRITE_N = '1') then
											fill_read <= '1';
										elsif (WRITABLE = '1' and looked_reg = '1' and tag_match = '1') then
											update_write <= '1';
										elsif (WRITABLE = '1') then
											bypass_write_inv <= '1';
										end if;
									elsif (CPU_WRITE_N = '0' and CPU_ADDR(15 downto 11) /= "11010") then
										bypass_write_inv <= '1';
									end if;
								end if;
							else
								state_next <= st_wait;
							end if;
						end if;
					end if;
				end if;

			when st_wait =>
				if (clearing_reg = '1' or CLEAR = '1' or BYPASS = '1') then
					looked_next <= '0';
				end if;

				if (CPU_FETCH = '0') then
					state_next <= st_look;
				else
					DECODER_FETCH <= '1';
					if (DECODER_READY = '1') then
						CPU_READY <= '1';
						state_next <= st_look;
						looked_next <= '0';
						if (clearing_reg = '0' and CLEAR = '0') then
							if (CACHED = '1') then
								if (CPU_WRITE_N = '1') then
									fill_read <= '1';
								elsif (WRITABLE = '1' and looked_reg = '1' and tag_match = '1') then
									update_write <= '1';
								elsif (WRITABLE = '1') then
									bypass_write_inv <= '1';
								end if;
							elsif (CPU_WRITE_N = '0' and CPU_ADDR(15 downto 11) /= "11010") then
								bypass_write_inv <= '1';
							end if;
						end if;
					end if;
				end if;

			when others => -- st_bypass
				looked_next <= '0';
				if (CPU_FETCH = '0') then
					state_next <= st_look;
				else
					DECODER_FETCH <= '1';
					if (DECODER_READY = '1') then
						CPU_READY <= '1';
						state_next <= st_look;
						if (CPU_WRITE_N = '0' and clearing_reg = '0' and CLEAR = '0') then
							bypass_write_inv <= '1';
						end if;
					end if;
				end if;
		end case;
	end process;

	-- Tag and data RAM writes
	new_valid <= (tag_valid_read or byte_mask) when (looked_reg = '1' and tag_match = '1') else byte_mask;

	process(clearing_reg, clear_line_reg, bypass_write_inv, fill_read, update_write,
		snoop_inv, snoop_line_reg, line_idx, new_valid, PHYS_PAGE)
	begin
		tag_write_en <= '0';
		tag_write_addr <= line_idx;
		tag_write_data <= new_valid & PHYS_PAGE;

		if (clearing_reg = '1') then
			tag_write_en <= '1';
			tag_write_addr <= std_logic_vector(clear_line_reg);
			tag_write_data <= (others => '0');
		elsif (snoop_inv = '1') then
			tag_write_en <= '1';
			tag_write_addr <= snoop_line_reg;
			tag_write_data <= (others => '0');
		elsif (bypass_write_inv = '1') then
			tag_write_en <= '1';
			tag_write_addr <= line_idx;
			tag_write_data <= (others => '0');
		elsif (fill_read = '1' or update_write = '1') then
			tag_write_en <= '1';
			tag_write_addr <= line_idx;
			tag_write_data <= new_valid & PHYS_PAGE;
		end if;
	end process;

	data_write_en <= fill_read or update_write;
	data_write_addr <= CPU_ADDR(size_bits-1 downto 0);
	data_write_data <= DECODER_DATA when fill_read = '1' else CPU_WRITE_DATA;

	tag_ram : entity work.cpu6502_cache_ram
	generic map (address_width => line_bits, data_width => tag_width)
	port map (
		CLK => CLK,
		WRITE_ENABLE => tag_write_en,
		WRITE_ADDR => tag_write_addr,
		WRITE_DATA => tag_write_data,
		READ_ENABLE => ram_read_en,
		READ_ADDR => ram_read_addr(size_bits-1 downto 4),
		READ_DATA => tag_read
	);

	data_ram : entity work.cpu6502_cache_ram
	generic map (address_width => size_bits, data_width => 8)
	port map (
		CLK => CLK,
		WRITE_ENABLE => data_write_en,
		WRITE_ADDR => data_write_addr,
		WRITE_DATA => data_write_data,
		READ_ENABLE => ram_read_en,
		READ_ADDR => ram_read_addr,
		READ_DATA => data_read
	);
END vhdl;
