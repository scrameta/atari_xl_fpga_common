---------------------------------------------------------------------------
-- (c) 2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- Direct-mapped sectored cache between the 6502 and address_decoder.
--
-- * 2**size_bits bytes (default 4KB: 256 lines of 16-byte sectors, 4 data + 1 tag block RAM)
-- * Each sector has 16 byte-valid bits and a 12-bit physical 2KB page tag from cpu6502_map_table,
--   so a miss fetches only the single missing byte from address_decoder without holding up ANTIC,
--   and PORTB/Axlon bank switches need no cache clear.
-- * A read hit completes in 2 clocks (16x at cycle_length=32), even when address_decoder is
--   pipelined to 4 clocks (8x).
-- * Writes are write-through to address_decoder and update the cache on a tag match (for writable
--   RAM slots only; writes to ROM do not modify cached ROM bytes).
-- * When BYPASS=1 (e.g. 1x mode, PBI_REGIONS=0, or FREEZER_ENABLE=1), accesses pass directly to
--   address_decoder with zero added latency, and completed writes invalidate their cache line so
--   switching between 1x and turbo (including VBLANK-only turbo) needs no full clear.
-- * CLEAR sweeps all tag entries in 2**(size_bits-4) clocks without stalling the CPU (accesses
--   pass through uncached while clearing).
LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE ieee.numeric_std.all;

ENTITY cpu6502_cache IS
GENERIC
(
	size_bits : integer := 12 -- 12 = 4KB (256 x 16B sectors, 5 BRAMs), 13 = 8KB
);
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	-- CPU side
	CPU_FETCH : IN STD_LOGIC;
	CPU_ADDR : IN STD_LOGIC_VECTOR(15 downto 0);
	CPU_WRITE_N : IN STD_LOGIC;
	CPU_WRITE_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	CPU_READY : OUT STD_LOGIC;
	CPU_READ_DATA : OUT STD_LOGIC_VECTOR(7 downto 0);

	-- Map table for CPU_ADDR(15 downto 11)
	CACHED : IN STD_LOGIC;
	WRITABLE : IN STD_LOGIC;
	PHYS_PAGE : IN STD_LOGIC_VECTOR(11 downto 0);

	-- Control
	BYPASS : IN STD_LOGIC := '0'; -- pass through directly to decoder (1x, PBI_REGIONS=0, freezer)
	CLEAR : IN STD_LOGIC := '0';  -- invalidate all tags (after firmware writes)

	-- address_decoder CPU port
	DECODER_FETCH : OUT STD_LOGIC;
	DECODER_READY : IN STD_LOGIC;
	DECODER_DATA : IN STD_LOGIC_VECTOR(7 downto 0)
);
END cpu6502_cache;

ARCHITECTURE vhdl OF cpu6502_cache IS
	constant line_bits : integer := size_bits - 4;
	constant tag_width : integer := 16 + 12; -- valid(15 downto 0) & phys_page(11 downto 0)

	constant st_idle   : std_logic_vector(1 downto 0) := "00";
	constant st_check  : std_logic_vector(1 downto 0) := "01";
	constant st_wait   : std_logic_vector(1 downto 0) := "10";
	constant st_bypass : std_logic_vector(1 downto 0) := "11";

	signal state_reg, state_next : std_logic_vector(1 downto 0);

	-- Background clear counter (starts active on reset)
	signal clearing_reg, clearing_next : std_logic;
	signal clear_line_reg, clear_line_next : unsigned(line_bits-1 downto 0);

	-- Address fields
	signal line_idx : std_logic_vector(line_bits-1 downto 0);
	signal byte_off : integer range 0 to 15;
	signal byte_mask : std_logic_vector(15 downto 0);

	-- Block RAM signals
	signal ram_read_en : std_logic;
	signal tag_read : std_logic_vector(tag_width-1 downto 0);
	signal data_read : std_logic_vector(7 downto 0);

	signal tag_valid_read : std_logic_vector(15 downto 0);
	signal tag_page_read : std_logic_vector(11 downto 0);
	signal tag_match : std_logic;
	signal byte_valid : std_logic;
	signal read_hit : std_logic;

	signal tag_write_en : std_logic;
	signal tag_write_addr : std_logic_vector(line_bits-1 downto 0);
	signal tag_write_data : std_logic_vector(tag_width-1 downto 0);

	signal data_write_en : std_logic;
	signal data_write_data : std_logic_vector(7 downto 0);

	signal fill_read : std_logic;
	signal update_write : std_logic;
	signal bypass_write_inv : std_logic;
	signal new_valid : std_logic_vector(15 downto 0);
BEGIN
	process(CLK, RESET_N)
	begin
		if (RESET_N = '0') then
			state_reg <= st_idle;
			clearing_reg <= '1';
			clear_line_reg <= (others => '0');
		elsif (CLK'event and CLK = '1') then
			state_reg <= state_next;
			clearing_reg <= clearing_next;
			clear_line_reg <= clear_line_next;
		end if;
	end process;

	line_idx <= CPU_ADDR(size_bits-1 downto 4);
	byte_off <= to_integer(unsigned(CPU_ADDR(3 downto 0)));

	process(byte_off)
	begin
		byte_mask <= (others => '0');
		byte_mask(byte_off) <= '1';
	end process;

	-- Clear sweep: restarts on any CLEAR pulse so every line is wiped after the last write
	process(clearing_reg, clear_line_reg, CLEAR)
		variable all_ones : unsigned(line_bits-1 downto 0);
	begin
		all_ones := (others => '1');
		clearing_next <= clearing_reg;
		clear_line_next <= clear_line_reg;
		if (CLEAR = '1') then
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

	-- Tag comparison
	tag_valid_read <= tag_read(tag_width-1 downto 12);
	tag_page_read <= tag_read(11 downto 0);
	tag_match <= '1' when tag_page_read = PHYS_PAGE else '0';
	byte_valid <= tag_valid_read(byte_off);
	read_hit <= '1' when (CPU_WRITE_N = '1' and CACHED = '1' and clearing_reg = '0' and CLEAR = '0'
		and tag_match = '1' and byte_valid = '1') else '0';

	-- FSM and datapath control
	process(state_reg, CPU_FETCH, CPU_ADDR, CPU_WRITE_N, BYPASS, clearing_reg, CLEAR, CACHED, WRITABLE,
		read_hit, tag_match, DECODER_READY, DECODER_DATA, data_read)
		variable dec_done : std_logic;
	begin
		state_next <= state_reg;
		ram_read_en <= '0';
		DECODER_FETCH <= '0';
		CPU_READY <= '0';
		CPU_READ_DATA <= DECODER_DATA;
		fill_read <= '0';
		update_write <= '0';
		bypass_write_inv <= '0';

		case state_reg is
			when st_idle =>
				if (CPU_FETCH = '1') then
					if (BYPASS = '1' or clearing_reg = '1' or CLEAR = '1') then
						DECODER_FETCH <= '1';
						if (DECODER_READY = '1') then
							CPU_READY <= '1';
							if (CPU_WRITE_N = '0' and clearing_reg = '0' and CLEAR = '0') then
								bypass_write_inv <= '1';
							end if;
						else
							state_next <= st_bypass;
						end if;
					else
						ram_read_en <= '1';
						state_next <= st_check;
					end if;
				end if;

			when st_check =>
				if (CPU_FETCH = '0') then
					state_next <= st_idle;
				elsif (read_hit = '1') then
					CPU_READY <= '1';
					CPU_READ_DATA <= data_read;
					state_next <= st_idle;
				else
					DECODER_FETCH <= '1';
					if (DECODER_READY = '1') then
						CPU_READY <= '1';
						state_next <= st_idle;
						if (clearing_reg = '0' and CLEAR = '0') then
							if (CACHED = '1') then
								if (CPU_WRITE_N = '1') then
									fill_read <= '1';
								elsif (WRITABLE = '1' and tag_match = '1') then
									update_write <= '1';
								end if;
							elsif (CPU_WRITE_N = '0' and CPU_ADDR(15 downto 11) /= "11010") then
								bypass_write_inv <= '1';
							end if;
						end if;
					else
						state_next <= st_wait;
					end if;
				end if;

			when st_wait =>
				if (CPU_FETCH = '0') then
					state_next <= st_idle;
				else
					DECODER_FETCH <= '1';
					dec_done := DECODER_READY;
					if (dec_done = '1') then
						CPU_READY <= '1';
						state_next <= st_idle;
						if (clearing_reg = '0' and CLEAR = '0') then
							if (CACHED = '1') then
								if (CPU_WRITE_N = '1') then
									fill_read <= '1';
								elsif (WRITABLE = '1' and tag_match = '1') then
									update_write <= '1';
								end if;
							elsif (CPU_WRITE_N = '0' and CPU_ADDR(15 downto 11) /= "11010") then
								bypass_write_inv <= '1';
							end if;
						end if;
					end if;
				end if;

			when others => -- st_bypass
				if (CPU_FETCH = '0') then
					state_next <= st_idle;
				else
					DECODER_FETCH <= '1';
					if (DECODER_READY = '1') then
						CPU_READY <= '1';
						state_next <= st_idle;
						if (CPU_WRITE_N = '0' and clearing_reg = '0' and CLEAR = '0') then
							bypass_write_inv <= '1';
						end if;
					end if;
				end if;
		end case;
	end process;

	-- Tag and data RAM writes
	new_valid <= (tag_valid_read or byte_mask) when tag_match = '1' else byte_mask;

	process(clearing_reg, clear_line_reg, bypass_write_inv, fill_read, update_write,
		line_idx, new_valid, PHYS_PAGE)
	begin
		tag_write_en <= '0';
		tag_write_addr <= line_idx;
		tag_write_data <= (others => '0');

		if (clearing_reg = '1') then
			tag_write_en <= '1';
			tag_write_addr <= std_logic_vector(clear_line_reg);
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
	data_write_data <= DECODER_DATA when fill_read = '1' else CPU_WRITE_DATA;

	tags : entity work.cpu6502_cache_ram
	GENERIC MAP (address_width => line_bits, data_width => tag_width)
	PORT MAP (
		CLK => CLK,
		WRITE_ENABLE => tag_write_en,
		WRITE_ADDR => tag_write_addr,
		WRITE_DATA => tag_write_data,
		READ_ENABLE => ram_read_en,
		READ_ADDR => line_idx,
		READ_DATA => tag_read
	);

	data_ram : entity work.cpu6502_cache_ram
	GENERIC MAP (address_width => size_bits, data_width => 8)
	PORT MAP (
		CLK => CLK,
		WRITE_ENABLE => data_write_en,
		WRITE_ADDR => CPU_ADDR(size_bits-1 downto 0),
		WRITE_DATA => data_write_data,
		READ_ENABLE => ram_read_en,
		READ_ADDR => CPU_ADDR(size_bits-1 downto 0),
		READ_DATA => data_read
	);
END vhdl;
