---------------------------------------------------------------------------
-- (c) 2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE ieee.std_logic_misc.all;
USE ieee.numeric_std.all;
USE work.sdram_pkg.all;

-- A cache between the 65816 (or another 8 bit CPU with registered outputs) and its memory on a port of sdram_multiport.
--
-- * 8KB, direct mapped, lines of 16 bytes
-- * pages 0 and 1 have 512 bytes of their own, chosen by the address alone. So the direct page and the stack never lose their
--   place to something else
-- * a read that hits is answered in the same clock as its address: 1 clock for each access. For that the block RAMs register
--   ADDR_NEXT, together with the CPU
-- * a read that misses waits for the whole line
-- * writes go to the memory, and also into a line that is here already. The CPU only waits when 4 of them are queued. A read
--   that misses, and an access that isn't cached, let all of them go first
-- * what isn't cached goes to the SLOW side, such as the chips
--
-- It doesn't see what others write to this memory. After that, and after a change in the map, use CLEAR.
ENTITY cpu_cache IS
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	-- the CPU. It goes on in each clock with READY on
	ADDR_NEXT : IN STD_LOGIC_VECTOR(23 downto 0);      -- what ADDR will be after this clock, if it goes on
	ADDR : IN STD_LOGIC_VECTOR(23 downto 0);
	VALID : IN STD_LOGIC;                              -- an access, rather than an internal cycle. For the 65816 vda or vpa
	WRITE_N : IN STD_LOGIC;
	DATA_IN : IN STD_LOGIC_VECTOR(7 downto 0);
	DATA_OUT : OUT STD_LOGIC_VECTOR(7 downto 0);
	READY : OUT STD_LOGIC;

	HOLD : IN STD_LOGIC := '0';                        -- stop the CPU
	CLEAR : IN STD_LOGIC := '0';                       -- forget everything. This takes 512 clocks

	-- the map for ADDR, in the same clock. Changes only together with ADDR or with CLEAR
	CACHED : IN STD_LOGIC;                             -- 0: use the slow side
	MEMORY_ADDR : IN STD_LOGIC_VECTOR(24 downto 13);   -- where it is in the memory. 12-0 are those of ADDR. The memory of pages
	                                                   -- 0 and 1 must not be cached at a second place

	-- what isn't cached. All held until SLOW_READY, which is one clock
	SLOW_REQUEST : OUT STD_LOGIC;
	SLOW_READY : IN STD_LOGIC;
	SLOW_DATA : IN STD_LOGIC_VECTOR(7 downto 0);

	-- to sdram_multiport
	REQ : OUT sdram_request_t;
	RSP : IN sdram_response_t
);
END cpu_cache;

ARCHITECTURE vhdl OF cpu_cache IS
	constant state_look : std_logic_vector(2 downto 0) := "000";   -- what the block RAMs gave is for ADDR
	constant state_ask : std_logic_vector(2 downto 0) := "001";    -- a miss: ask for the line
	constant state_fill : std_logic_vector(2 downto 0) := "010";   -- it comes in
	constant state_slow : std_logic_vector(2 downto 0) := "011";
	constant state_answer : std_logic_vector(2 downto 0) := "100"; -- the data is in answer_reg
	constant state_clear : std_logic_vector(2 downto 0) := "101";
	signal state_reg, state_next : std_logic_vector(2 downto 0);

	-- the access
	signal low : std_logic;                                        -- in pages 0 and 1
	signal do_read, do_write, do_slow : std_logic;
	signal ready_look : std_logic;
	signal go : std_logic;                                         -- the CPU goes on

	-- is it here?
	signal tag_read : std_logic_vector(12 downto 0);               -- valid, and MEMORY_ADDR
	signal low_valid_reg, low_valid_next : std_logic_vector(31 downto 0);
	signal looked_reg, looked_next : std_logic;                    -- not after a clear, as the block RAMs still give the old data
	signal hit : std_logic;

	-- the write in the clock before: the block RAMs didn't see it yet
	signal written_reg, written_next : std_logic;
	signal written_addr_reg, written_addr_next : std_logic_vector(13 downto 0);
	signal written_data_reg, written_data_next : std_logic_vector(7 downto 0);
	signal just_written : std_logic;

	-- the line that comes in
	signal word_reg, word_next : unsigned(1 downto 0);             -- how many have come
	signal word_addr : std_logic_vector(3 downto 2);
	signal fill_word : std_logic;
	signal answer_reg, answer_next : std_logic_vector(7 downto 0);

	-- clear
	signal clear_reg, clear_next : std_logic;                      -- has to be done
	signal clear_line_reg, clear_line_next : unsigned(8 downto 0);
	signal clearing : std_logic;

	-- write buffer
	signal buffer_put : std_logic;
	signal buffer_put_addr : std_logic_vector(24 downto 0);
	signal buffer_full : std_logic;
	signal buffer_waiting : std_logic;
	signal buffer_addr : std_logic_vector(24 downto 0);
	signal buffer_data : std_logic_vector(7 downto 0);
	signal buffer_taken : std_logic;

	-- block RAM
	signal tag_write : std_logic;
	signal tag_write_addr : std_logic_vector(12 downto 4);
	signal tag_write_data : std_logic_vector(12 downto 0);
	signal write_hit : std_logic;
	signal lanes_write : std_logic_vector(3 downto 0);             -- each byte of the 32 bits
	signal lanes_write_cache : std_logic_vector(3 downto 0);
	signal lanes_write_low : std_logic_vector(3 downto 0);
	signal lanes_addr : std_logic_vector(12 downto 2);
	signal lanes_data : std_logic_vector(31 downto 0);
	signal cache_read : std_logic_vector(31 downto 0);
	signal low_read : std_logic_vector(31 downto 0);
	signal word_read : std_logic_vector(31 downto 0);

	function byte_of(word : std_logic_vector(31 downto 0); addr : std_logic_vector(1 downto 0)) return std_logic_vector is
	begin
		case addr is
			when "00" => return word(7 downto 0);
			when "01" => return word(15 downto 8);
			when "10" => return word(23 downto 16);
			when others => return word(31 downto 24);
		end case;
	end byte_of;

	function byte_enable(addr : std_logic_vector(1 downto 0)) return std_logic_vector is
	begin
		case addr is
			when "00" => return "0001";
			when "01" => return "0010";
			when "10" => return "0100";
			when others => return "1000";
		end case;
	end byte_enable;
BEGIN
	-- register
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			state_reg <= state_clear;
			low_valid_reg <= (others=>'0');
			looked_reg <= '0';
			written_reg <= '0';
			written_addr_reg <= (others=>'0');
			written_data_reg <= (others=>'0');
			word_reg <= (others=>'0');
			answer_reg <= (others=>'0');
			clear_reg <= '0';
			clear_line_reg <= (others=>'0');
		elsif (CLK'event and CLK='1') then
			state_reg <= state_next;
			low_valid_reg <= low_valid_next;
			looked_reg <= looked_next;
			written_reg <= written_next;
			written_addr_reg <= written_addr_next;
			written_data_reg <= written_data_next;
			word_reg <= word_next;
			answer_reg <= answer_next;
			clear_reg <= clear_next;
			clear_line_reg <= clear_line_next;
		end if;
	end process;

	-------------------------------------------------------------------------
	-- The access, and is it here?

	low <= not(or_reduce(ADDR(23 downto 9)));
	do_read <= VALID and CACHED and WRITE_N;
	do_write <= VALID and CACHED and not(WRITE_N);
	do_slow <= VALID and not(CACHED);

	process(low,looked_reg,low_valid_reg,tag_read,ADDR,MEMORY_ADDR)
	begin
		hit <= '0';
		if (low='1') then
			hit <= looked_reg and low_valid_reg(to_integer(unsigned(ADDR(8 downto 4))));
		elsif (tag_read='1'&MEMORY_ADDR) then
			hit <= looked_reg;
		end if;
	end process;

	just_written <= written_reg when written_addr_reg=low&ADDR(12 downto 0) else '0';

	ready_look <= not(do_slow) and not(do_read and (not(hit) or just_written)) and not(do_write and buffer_full);

	process(state_reg,ready_look,HOLD,clear_reg,CACHED)
	begin
		go <= '0';
		if (state_reg=state_look) then
			go <= ready_look and not(HOLD) and not(clear_reg);
		elsif (state_reg=state_answer) then
			go <= not(HOLD) and not(clear_reg and CACHED); -- what came from the memory before the clear may be old
		end if;
	end process;
	READY <= go;

	-------------------------------------------------------------------------
	-- Next state

	process(state_reg,clear_reg,CACHED,do_slow,do_read,hit,just_written,buffer_waiting,RSP,fill_word,word_reg,SLOW_READY,go,clear_line_reg)
	begin
		state_next <= state_reg;
		case state_reg is
			when state_look =>
				if (clear_reg='1') then
					state_next <= state_clear;
				elsif (do_slow='1') then
					state_next <= state_slow;
				elsif (do_read='1' and just_written='1' and hit='1') then
					state_next <= state_answer;
				elsif (do_read='1' and hit='0') then
					state_next <= state_ask;
				end if;
			when state_ask =>
				if (buffer_waiting='0' and RSP.ready='1') then
					state_next <= state_fill;
				end if;
			when state_fill =>
				if (fill_word='1' and word_reg="11") then
					state_next <= state_answer;
				end if;
			when state_slow =>
				if (SLOW_READY='1') then
					state_next <= state_answer;
				end if;
			when state_answer =>
				if (clear_reg='1' and CACHED='1') then
					state_next <= state_clear;
				elsif (go='1') then
					state_next <= state_look;
				end if;
			when others => -- clear
				if (and_reduce(std_logic_vector(clear_line_reg))='1') then
					state_next <= state_look;
				end if;
		end case;
	end process;

	SLOW_REQUEST <= not(buffer_waiting) when state_reg=state_slow else '0';

	-- the answer, when it isn't from the block RAMs
	process(state_reg,answer_reg,written_data_reg,fill_word,word_reg,RSP,ADDR,SLOW_READY,SLOW_DATA)
	begin
		answer_next <= answer_reg;
		if (state_reg=state_look) then
			answer_next <= written_data_reg;
		elsif (fill_word='1' and word_reg="00") then -- the word with ADDR comes first
			answer_next <= byte_of(RSP.rdata,ADDR(1 downto 0));
		elsif (SLOW_READY='1') then
			answer_next <= SLOW_DATA;
		end if;
	end process;

	-------------------------------------------------------------------------
	-- Clear

	clearing <= '1' when state_reg=state_clear else '0';
	clear_next <= CLEAR or (clear_reg and not(clearing));
	clear_line_next <= clear_line_reg+1 when clearing='1' else (others=>'0');
	looked_next <= (looked_reg or go) and not(clearing);

	-------------------------------------------------------------------------
	-- A line comes in, starting with the word of ADDR

	fill_word <= RSP.rvalid when state_reg=state_fill else '0';
	word_next <= word_reg+1 when fill_word='1' else word_reg; -- goes back to 0 by itself
	word_addr <= std_logic_vector(unsigned(ADDR(3 downto 2))+word_reg);

	process(low_valid_reg,clearing,state_reg,low,ADDR)
	begin
		low_valid_next <= low_valid_reg;
		if (clearing='1') then
			low_valid_next <= (others=>'0');
		elsif (state_reg=state_fill and low='1') then
			low_valid_next(to_integer(unsigned(ADDR(8 downto 4)))) <= '1';
		end if;
	end process;

	-------------------------------------------------------------------------
	-- Writes

	buffer_put <= go and do_write;
	buffer_put_addr <= MEMORY_ADDR&ADDR(12 downto 0);
	write_hit <= buffer_put and hit;

	written_next <= write_hit;
	written_addr_next <= low&ADDR(12 downto 0);
	written_data_next <= DATA_IN;

	writes : entity work.cpu_write_buffer
	PORT MAP
	(
		CLK => CLK,
		RESET_N => RESET_N,
		PUT => buffer_put,
		PUT_ADDR => buffer_put_addr,
		PUT_DATA => DATA_IN,
		FULL => buffer_full,
		WAITING => buffer_waiting,
		ADDR => buffer_addr,
		DATA => buffer_data,
		TAKEN => buffer_taken
	);
	buffer_taken <= buffer_waiting and RSP.ready;

	-- to the memory: a write, or a read of the line that starts with the word of ADDR
	REQ.valid <= '1' when buffer_waiting='1' or state_reg=state_ask else '0';
	REQ.write <= buffer_waiting;
	REQ.addr <= buffer_addr(24 downto 2) when buffer_waiting='1' else MEMORY_ADDR&ADDR(12 downto 2);
	REQ.len <= "011";
	REQ.data <= buffer_data&buffer_data&buffer_data&buffer_data;
	REQ.be <= byte_enable(buffer_addr(1 downto 0));

	-------------------------------------------------------------------------
	-- Block RAM

	tag_write <= clearing or (fill_word and not(low));
	tag_write_addr <= std_logic_vector(clear_line_reg) when clearing='1' else ADDR(12 downto 4);
	tag_write_data <= (others=>'0') when clearing='1' else '1'&MEMORY_ADDR;

	tags : entity work.cpu_cache_ram
	GENERIC MAP(address_width=>9, data_width=>13)
	PORT MAP(CLK=>CLK, WRITE_ENABLE=>tag_write, WRITE_ADDR=>tag_write_addr, WRITE_DATA=>tag_write_data,
		READ_ENABLE=>go, READ_ADDR=>ADDR_NEXT(12 downto 4), READ_DATA=>tag_read);

	process(fill_word,word_addr,RSP,write_hit,ADDR,DATA_IN)
	begin
		lanes_write <= "0000";
		lanes_addr <= ADDR(12 downto 2);
		lanes_data <= DATA_IN&DATA_IN&DATA_IN&DATA_IN;
		if (fill_word='1') then
			lanes_write <= "1111";
			lanes_addr(3 downto 2) <= word_addr;
			lanes_data <= RSP.rdata;
		elsif (write_hit='1') then
			lanes_write <= byte_enable(ADDR(1 downto 0));
		end if;
	end process;
	lanes_write_cache <= lanes_write when low='0' else "0000";
	lanes_write_low <= lanes_write when low='1' else "0000";

	lanes : for i in 0 to 3 generate
		cache : entity work.cpu_cache_ram
		GENERIC MAP(address_width=>11, data_width=>8)
		PORT MAP(CLK=>CLK, WRITE_ENABLE=>lanes_write_cache(i), WRITE_ADDR=>lanes_addr, WRITE_DATA=>lanes_data(i*8+7 downto i*8),
			READ_ENABLE=>go, READ_ADDR=>ADDR_NEXT(12 downto 2), READ_DATA=>cache_read(i*8+7 downto i*8));

		pages_0_1 : entity work.cpu_cache_ram
		GENERIC MAP(address_width=>7, data_width=>8)
		PORT MAP(CLK=>CLK, WRITE_ENABLE=>lanes_write_low(i), WRITE_ADDR=>lanes_addr(8 downto 2), WRITE_DATA=>lanes_data(i*8+7 downto i*8),
			READ_ENABLE=>go, READ_ADDR=>ADDR_NEXT(8 downto 2), READ_DATA=>low_read(i*8+7 downto i*8));
	end generate;

	word_read <= low_read when low='1' else cache_read;
	DATA_OUT <= answer_reg when state_reg=state_answer else byte_of(word_read,ADDR(1 downto 0));
END vhdl;
