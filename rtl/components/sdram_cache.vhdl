---------------------------------------------------------------------------
-- (c) 2026 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.sdram_pkg.all;

-- A cache between the address decoder and a port of sdram_multiport. The decoder's side is that of
-- sdram_statemachine: the same signals with the same meaning.
--
-- * direct mapped, lines of 16 bytes, 2**size_bits bytes in total
-- * a read that hits is complete in the clock after the request, like block RAM
-- * a read that misses is complete when its word comes, which is the first of the line. The rest of the line
--   follows behind it, and can be used as it comes.
-- * with registered=1 both of these are a clock later
-- * writes go to the SDRAM and into a line that is there already. The 6502 doesn't wait for them, unless the
--   write before is still here.
--
-- What is written to this memory by another port isn't seen here, so other ports must use other memory, or tell it with FORGET.
ENTITY sdram_cache IS
GENERIC
(
	size_bits : natural := 13;               -- 8KB. At most 13 is best: these are not changed by banking, so early
	base : std_logic_vector(24 downto 23) := "00"; -- which 8MB of the SDRAM
	registered : natural := 0                -- 1: COMPLETE and DATA_OUT are from registers, so all is a clock later. For slower FPGAs
);
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	-- as sdram_statemachine
	DATA_IN : IN STD_LOGIC_VECTOR(31 downto 0);
	ADDRESS_IN : IN STD_LOGIC_VECTOR(22 downto 0);
	READ_EN : IN STD_LOGIC;
	WRITE_EN : IN STD_LOGIC;
	REQUEST : IN STD_LOGIC;
	BYTE_ACCESS : IN STD_LOGIC;
	WORD_ACCESS : IN STD_LOGIC;
	LONGWORD_ACCESS : IN STD_LOGIC;
	COMPLETE : OUT STD_LOGIC;
	DATA_OUT : OUT STD_LOGIC_VECTOR(31 downto 0);

	-- Another port has written here, so read it again. One at a time: it takes effect when the tags are free, usually in the
	-- next clock, at the latest when the access that is being done is complete
	FORGET : IN STD_LOGIC := '0';
	FORGET_ADDR : IN STD_LOGIC_VECTOR(22 downto 0) := (others=>'0');

	-- to sdram_multiport
	REQ : OUT sdram_request_t;
	RSP : IN sdram_response_t
);
END sdram_cache;

ARCHITECTURE vhdl OF sdram_cache IS
	constant line_bits : natural := size_bits-4;
	constant tag_bits : natural := 23-size_bits;
	constant line_length : std_logic_vector(2 downto 0) := "011"; -- 4 words

	type access_t is record
		valid : std_logic;
		write : std_logic;
		posted : std_logic;                               -- the decoder was already told that it is complete
		addr : std_logic_vector(22 downto 0);
		data : std_logic_vector(31 downto 0);
		be : std_logic_vector(3 downto 0);
	end record;
	constant access_none : access_t :=
		(valid=>'0', write=>'0', posted=>'0', addr=>(others=>'0'), data=>(others=>'0'), be=>"0000");

	-- the access being done, and one that came while a posted write was still being done
	signal now_reg, now_next : access_t;
	signal then_reg, then_next : access_t;
	signal access_in : access_t;                          -- from the decoder
	signal advance : std_logic;                           -- now_reg is free in the next clock
	signal post : std_logic;                              -- a write now is complete at once
	signal first_reg, first_next : std_logic;             -- first clock of now_reg: the tag and data are there

	-- where is it?
	signal tag_match : std_logic;
	signal hit : std_logic;                               -- its line is in the RAM
	signal hit_reg, hit_next : std_logic;                 -- ... after the first clock
	signal in_line : std_logic;                           -- it is in the line that was read last
	signal word_here : std_logic;                         -- ... and this word has come, or comes now

	-- what happens in this clock
	signal active : std_logic;
	signal read_done : std_logic;
	signal write_ask, write_done : std_logic;
	signal fill_ask, fill_start : std_logic;
	signal done : std_logic;

	-- the last line that was read
	type line_t is array(0 to 3) of std_logic_vector(31 downto 0);
	signal line_reg, line_next : line_t;
	signal line_addr_reg, line_addr_next : std_logic_vector(22 downto 4);
	signal line_got_reg, line_got_next : std_logic_vector(3 downto 0);
	signal line_valid_reg, line_valid_next : std_logic;   -- it is that of line_addr_reg
	signal line_word_reg, line_word_next : std_logic_vector(1 downto 0); -- comes next
	signal line_come : std_logic_vector(3 downto 0);      -- comes in this clock
	signal filling : std_logic;

	-- the last write to the data RAM, if it was in the clock that now_reg was read
	signal last_write_reg, last_write_next : std_logic_vector(3 downto 0);
	signal last_addr_reg, last_addr_next : std_logic_vector(size_bits-1 downto 2);
	signal last_data_reg, last_data_next : std_logic_vector(31 downto 0);
	signal last_same : std_logic;

	-- after reset all tags are cleared
	signal clear_reg, clear_next : std_logic_vector(line_bits downto 0);
	signal clearing : std_logic;

	-- the line that another port has written
	signal forget_reg, forget_next : std_logic;
	signal forget_line_reg, forget_line_next : std_logic_vector(line_bits-1 downto 0);
	signal forget_now : std_logic;
	signal forget_last : std_logic;                       -- it may be the last line that was read

	-- RAM
	signal read_addr : std_logic_vector(22 downto 0);
	signal tag_read : std_logic_vector(tag_bits downto 0);
	signal tag_write : std_logic;
	signal tag_write_addr : std_logic_vector(line_bits-1 downto 0);
	signal tag_write_data : std_logic_vector(tag_bits downto 0);
	signal data_read : std_logic_vector(31 downto 0);
	signal data_write : std_logic_vector(3 downto 0);
	signal data_write_addr : std_logic_vector(size_bits-1 downto 2);
	signal data_write_data : std_logic_vector(31 downto 0);

	-- read data
	signal data_ram : std_logic_vector(31 downto 0);
	signal data_line : std_logic_vector(31 downto 0);
	signal data_aligned : std_logic_vector(31 downto 0);
	signal line_got_word : std_logic;

	-- to the decoder, straight or through a register
	signal complete_reg, complete_next : std_logic;
	signal data_out_reg, data_out_next : std_logic_vector(31 downto 0);
BEGIN
	-- register
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			now_reg <= access_none;
			then_reg <= access_none;
			first_reg <= '0';
			hit_reg <= '0';
			line_reg <= (others=>(others=>'0'));
			line_addr_reg <= (others=>'0');
			line_got_reg <= (others=>'1');
			line_valid_reg <= '0';
			line_word_reg <= (others=>'0');
			last_write_reg <= (others=>'0');
			last_addr_reg <= (others=>'0');
			last_data_reg <= (others=>'0');
			clear_reg <= (others=>'0');
			forget_reg <= '0';
			forget_line_reg <= (others=>'0');
			complete_reg <= '0';
			data_out_reg <= (others=>'0');
		elsif (CLK'event and CLK='1') then
			now_reg <= now_next;
			then_reg <= then_next;
			first_reg <= first_next;
			hit_reg <= hit_next;
			line_reg <= line_next;
			line_addr_reg <= line_addr_next;
			line_got_reg <= line_got_next;
			line_valid_reg <= line_valid_next;
			line_word_reg <= line_word_next;
			last_write_reg <= last_write_next;
			last_addr_reg <= last_addr_next;
			last_data_reg <= last_data_next;
			clear_reg <= clear_next;
			forget_reg <= forget_next;
			forget_line_reg <= forget_line_next;
			complete_reg <= complete_next;
			data_out_reg <= data_out_next;
		end if;
	end process;

	-- the decoder's access, with the data moved to its byte lanes
	access_in.valid <= REQUEST;
	access_in.write <= WRITE_EN;
	access_in.posted <= WRITE_EN and post;
	access_in.addr(22 downto 1) <= ADDRESS_IN(22 downto 1);
	access_in.addr(0) <= ADDRESS_IN(0) and (BYTE_ACCESS or WORD_ACCESS); -- ignored for a long, as in sdram_statemachine

	with access_in.addr(1 downto 0) select access_in.data <=
		DATA_IN when "00",
		DATA_IN(23 downto 0)&DATA_IN(31 downto 24) when "01",
		DATA_IN(15 downto 0)&DATA_IN(31 downto 16) when "10",
		DATA_IN(7 downto 0)&DATA_IN(31 downto 8) when others;

	process(ADDRESS_IN,BYTE_ACCESS,WORD_ACCESS)
	begin
		access_in.be <= "1111";
		if (BYTE_ACCESS='1') then
			case ADDRESS_IN(1 downto 0) is
				when "00" => access_in.be <= "0001";
				when "01" => access_in.be <= "0010";
				when "10" => access_in.be <= "0100";
				when others => access_in.be <= "1000";
			end case;
		elsif (WORD_ACCESS='1') then
			case ADDRESS_IN(1 downto 0) is
				when "00" => access_in.be <= "0011";
				when "01" => access_in.be <= "0110";
				when "10" => access_in.be <= "1100";
				when others => access_in.be <= "1001";
			end case;
		end if;
	end process;

	-- queue
	advance <= done or not(now_reg.valid);
	post <= not(now_reg.valid or then_reg.valid or clearing);
	first_next <= advance;

	process(now_reg,then_reg,advance,access_in)
	begin
		now_next <= now_reg;
		then_next <= then_reg;
		if (advance='1') then
			if (then_reg.valid='1') then
				now_next <= then_reg;
				then_next.valid <= '0';
			else
				now_next <= access_in;
			end if;
		elsif (access_in.valid='1') then
			then_next <= access_in;
		end if;
	end process;

	straight : if registered=0 generate
		complete_next <= (done and not(now_reg.posted)) or (WRITE_EN and post);
		COMPLETE <= complete_next;
		DATA_OUT <= data_out_next;
	end generate;
	-- WRITE_EN can stay on after the request, and a second COMPLETE would be taken for the next access
	through_register : if registered/=0 generate
		complete_next <= (done and not(now_reg.posted)) or (REQUEST and WRITE_EN and post);
		COMPLETE <= complete_reg;
		DATA_OUT <= data_out_reg;
	end generate;

	-- where is it?
	tag_match <= '1' when tag_read='1'&now_reg.addr(22 downto size_bits) else '0';
	hit <= not(clearing) and tag_match when first_reg='1' else not(clearing) and hit_reg;
	hit_next <= hit;
	in_line <= line_valid_reg when line_addr_reg=now_reg.addr(22 downto 4) else '0';
	line_got_word <= line_got_reg(to_integer(unsigned(now_reg.addr(3 downto 2))));
	word_here <= line_got_word or line_come(to_integer(unsigned(now_reg.addr(3 downto 2))));

	-- what happens in this clock
	active <= now_reg.valid and not(clearing);
	read_done <= active and not(now_reg.write) and ((in_line and word_here) or (not(in_line) and first_reg and hit));
	-- not into a line that is coming in, as the SDRAM gives the old data
	write_ask <= active and now_reg.write and not(RSP.rvalid) and not(in_line and filling);
	write_done <= write_ask and RSP.ready;
	fill_ask <= active and not(now_reg.write) and not(in_line) and not(first_reg and hit) and not(filling);
	fill_start <= fill_ask and RSP.ready;
	done <= read_done or write_done;

	-- to the SDRAM: a write, or a read of the line that starts with this word
	REQ.valid <= write_ask or fill_ask;
	REQ.write <= write_ask;
	REQ.addr <= base&now_reg.addr(22 downto 2);
	REQ.len <= line_length;
	REQ.data <= now_reg.data;
	REQ.be <= now_reg.be;

	-- the last line that was read
	filling <= '0' when line_got_reg="1111" else '1';

	process(line_word_reg,RSP)
	begin
		line_come <= "0000";
		line_come(to_integer(unsigned(line_word_reg))) <= RSP.rvalid;
	end process;

	line_words : for w in 0 to 3 generate
		signal line_write : std_logic;
	begin
		line_write <= write_done and in_line when unsigned(now_reg.addr(3 downto 2))=w else '0';
		line_lanes : for i in 0 to 3 generate
			line_next(w)(i*8+7 downto i*8) <=
				RSP.rdata(i*8+7 downto i*8) when line_come(w)='1' else
				now_reg.data(i*8+7 downto i*8) when (line_write and now_reg.be(i))='1' else
				line_reg(w)(i*8+7 downto i*8);
		end generate;
	end generate;

	process(line_addr_reg,line_got_reg,line_valid_reg,line_word_reg,line_come,fill_start,now_reg,RSP,forget_last)
	begin
		line_addr_next <= line_addr_reg;
		line_valid_next <= line_valid_reg and not(forget_last);
		line_got_next <= line_got_reg or line_come;
		line_word_next <= line_word_reg;
		if (fill_start='1') then
			line_addr_next <= now_reg.addr(22 downto 4);
			line_valid_next <= '1';
			line_got_next <= "0000";
			line_word_next <= now_reg.addr(3 downto 2);
		elsif (RSP.rvalid='1') then
			line_word_next <= std_logic_vector(unsigned(line_word_reg)+1);
		end if;
	end process;

	-- after reset all tags are cleared
	clearing <= not(clear_reg(line_bits));
	clear_next <= std_logic_vector(unsigned(clear_reg)+1) when clearing='1' else clear_reg;

	-- another port has written: clear the tag, whichever line it is for. Not in a clock that writes a tag, or that reads one
	-- for the next access
	forget_next <= FORGET or (forget_reg and not(forget_now));
	forget_line_next <= FORGET_ADDR(size_bits-1 downto 4) when FORGET='1' else forget_line_reg;
	forget_now <= forget_reg and not(clearing) and not(fill_start) and not(advance and (then_reg.valid or access_in.valid));
	forget_last <= forget_now when forget_line_reg=line_addr_reg(size_bits-1 downto 4) else '0';

	-- RAM
	read_addr <= then_reg.addr when then_reg.valid='1' else ADDRESS_IN;

	tag_write <= clearing or fill_start or forget_now;
	tag_write_addr <=
		clear_reg(line_bits-1 downto 0) when clearing='1' else
		forget_line_reg when forget_reg='1' and fill_start='0' else
		now_reg.addr(size_bits-1 downto 4);
	tag_write_data <= (others=>'0') when (clearing or not(fill_start))='1' else '1'&now_reg.addr(22 downto size_bits);

	process(RSP,line_addr_reg,line_word_reg,write_done,hit,now_reg)
	begin
		data_write <= "0000";
		data_write_addr <= now_reg.addr(size_bits-1 downto 2);
		data_write_data <= now_reg.data;
		if (RSP.rvalid='1') then
			data_write <= "1111";
			data_write_addr <= line_addr_reg(size_bits-1 downto 4)&line_word_reg;
			data_write_data <= RSP.rdata;
		elsif ((write_done and hit)='1') then
			data_write <= now_reg.be;
		end if;
	end process;

	tags : entity work.sdram_cache_ram
	GENERIC MAP
	(
		address_width => line_bits,
		data_width => tag_bits+1
	)
	PORT MAP
	(
		CLK => CLK,
		WRITE_ENABLE => tag_write,
		WRITE_ADDR => tag_write_addr,
		WRITE_DATA => tag_write_data,
		READ_ADDR => read_addr(size_bits-1 downto 4),
		READ_DATA => tag_read
	);

	lanes : for i in 0 to 3 generate
		data : entity work.sdram_cache_ram
		GENERIC MAP
		(
			address_width => size_bits-2,
			data_width => 8
		)
		PORT MAP
		(
			CLK => CLK,
			WRITE_ENABLE => data_write(i),
			WRITE_ADDR => data_write_addr,
			WRITE_DATA => data_write_data(i*8+7 downto i*8),
			READ_ADDR => read_addr(size_bits-1 downto 2),
			READ_DATA => data_read(i*8+7 downto i*8)
		);

		-- the RAM can't be read in the clock that it is written, so that data is kept here
		data_ram(i*8+7 downto i*8) <= last_data_reg(i*8+7 downto i*8) when (last_write_reg(i) and last_same)='1'
			else data_read(i*8+7 downto i*8);
	end generate;

	last_write_next <= now_reg.be when (write_done and hit)='1' else "0000";
	last_addr_next <= now_reg.addr(size_bits-1 downto 2);
	last_data_next <= now_reg.data;
	last_same <= '1' when last_addr_reg=now_reg.addr(size_bits-1 downto 2) else '0';

	-- read data: from the line, from the SDRAM now, or from the RAM
	data_line <= line_reg(to_integer(unsigned(now_reg.addr(3 downto 2)))) when line_got_word='1' else RSP.rdata;
	data_aligned <= data_line when in_line='1' else data_ram;

	with now_reg.addr(1 downto 0) select data_out_next <=
		data_aligned when "00",
		data_aligned(7 downto 0)&data_aligned(31 downto 8) when "01",
		data_aligned(15 downto 0)&data_aligned(31 downto 16) when "10",
		data_aligned(23 downto 0)&data_aligned(31 downto 24) when others;
END vhdl;
