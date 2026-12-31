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

-- What VBXE reads for the picture, from a port of sdram_multiport. The overlay, the XDL and the colour map are read ahead of
-- the beam, in blocks of 16 bytes. A font is read when it is asked for, one word for each character.
--
-- A byte that is here takes 2 clocks. The blocks are dropped once a line, so that changes in memory are seen: a write to less
-- than 32 bytes after the beam may show one line later than on the original.
ENTITY vbxe_sdram_display IS
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	-- from VBXE: the request is on for one clock, the next one can be in the clock of complete
	REQUEST : IN STD_LOGIC;
	STREAM : IN STD_LOGIC_VECTOR(1 downto 0);          -- 0:overlay, 1:XDL, 2:colour map, 3:font
	ADDR : IN STD_LOGIC_VECTOR(18 downto 0);
	COMPLETE : OUT STD_LOGIC;
	DATA : OUT STD_LOGIC_VECTOR(7 downto 0);

	-- where the streams will read next, a bit for each to read ahead, and one to drop what is here
	OVERLAY_NEXT : IN STD_LOGIC_VECTOR(18 downto 0);
	XDL_NEXT : IN STD_LOGIC_VECTOR(18 downto 0);
	MAP_NEXT : IN STD_LOGIC_VECTOR(18 downto 0);
	READ_AHEAD : IN STD_LOGIC_VECTOR(2 downto 0);
	DROP : IN STD_LOGIC_VECTOR(2 downto 0);

	-- to the SDRAM. Only bits 18 to 2 of the address are used, the others are 0
	REQ : OUT sdram_request_t;
	RSP : IN sdram_response_t
);
END vbxe_sdram_display;

ARCHITECTURE vhdl OF vbxe_sdram_display IS
	constant stream_font : std_logic_vector(1 downto 0) := "11";

	-- the byte that is asked for
	signal ask_reg, ask_next : std_logic;
	signal stream_reg, stream_next : std_logic_vector(1 downto 0);
	signal addr_reg, addr_next : std_logic_vector(18 downto 0);
	signal here : std_logic_vector(3 downto 0);
	signal here_now : std_logic;
	signal complete_reg, complete_next : std_logic;

	-- streams
	type blocks_t is array(0 to 2) of std_logic_vector(18 downto 4);
	signal next_block, ask_block, load_block : blocks_t;
	signal load, load_first, load_taken : std_logic_vector(2 downto 0);

	-- font
	signal font_ask_reg, font_ask_next : std_logic;        -- to be read
	signal font_here_reg, font_here_next : std_logic;
	signal font_start, font_taken, font_loaded : std_logic;

	-- loads on their way: the stream and the block (0 or 1)
	signal taken : std_logic;
	signal any_load : std_logic;
	signal order_full : std_logic;
	signal order_in, order_out : std_logic_vector(2 downto 0);
	signal word_reg, word_next : std_logic_vector(1 downto 0);
	signal is_font, last_word : std_logic;

	-- RAM: 4 words for each of 2 blocks of 3 streams, and 1 for the font
	signal write_addr, read_addr : std_logic_vector(4 downto 0);
	signal read_data : std_logic_vector(31 downto 0);
BEGIN
	-- register
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			ask_reg <= '0';
			stream_reg <= "00";
			addr_reg <= (others=>'0');
			complete_reg <= '0';
			font_ask_reg <= '0';
			font_here_reg <= '0';
			word_reg <= "00";
		elsif (CLK'event and CLK='1') then
			ask_reg <= ask_next;
			stream_reg <= stream_next;
			addr_reg <= addr_next;
			complete_reg <= complete_next;
			font_ask_reg <= font_ask_next;
			font_here_reg <= font_here_next;
			word_reg <= word_next;
		end if;
	end process;

	-- the byte that is asked for
	ask_next <= REQUEST or (ask_reg and not(complete_reg));
	stream_next <= STREAM when REQUEST='1' else stream_reg;
	addr_next <= ADDR when REQUEST='1' else addr_reg;

	with stream_reg select here_now <=
		here(0) when "00",
		here(1) when "01",
		here(2) when "10",
		here(3) when others;

	complete_next <= ask_reg and here_now and not(complete_reg);

	-- streams. While a byte is asked for the stream stays at that one
	next_block(0) <= OVERLAY_NEXT(18 downto 4);
	next_block(1) <= XDL_NEXT(18 downto 4);
	next_block(2) <= MAP_NEXT(18 downto 4);

	streams : for i in 0 to 2 generate
		signal asked, loads, loaded : std_logic;
		signal loaded_blocks : std_logic_vector(1 downto 0);
	begin
		asked <= ask_reg when unsigned(stream_reg)=i else '0';
		ask_block(i) <= addr_reg(18 downto 4) when asked='1' else next_block(i);
		loads <= READ_AHEAD(i) or asked;

		loaded <= last_word when unsigned(order_out(2 downto 1))=i else '0';
		loaded_blocks <= (loaded and order_out(0))&(loaded and not(order_out(0)));

		stream_blocks : entity work.vbxe_sdram_stream
		PORT MAP
		(
			CLK => CLK,
			RESET_N => RESET_N,
			ENABLE => loads,
			DROP => DROP(i),
			NEXT_BLOCK => ask_block(i),
			CHECK_BLOCK => addr_reg(18 downto 4),
			CHECK_HERE => here(i),
			LOAD => load(i),
			LOAD_BLOCK => load_block(i),
			LOAD_TAKEN => load_taken(i),
			LOADED => loaded_blocks
		);
	end generate;

	-- font
	font_start <= REQUEST when STREAM=stream_font else '0';
	font_ask_next <= font_start or (font_ask_reg and not(font_taken));
	font_here_next <= font_loaded or (font_here_reg and not(complete_reg));
	here(3) <= font_here_reg;

	-- load: the font first, then overlay, map and XDL
	load_first(0) <= load(0) and not(font_ask_reg);
	load_first(2) <= load(2) and not(font_ask_reg or load(0));
	load_first(1) <= load(1) and not(font_ask_reg or load(0) or load(2));
	any_load <= font_ask_reg or load(0) or load(1) or load(2);
	taken <= any_load and not(order_full) and RSP.ready;
	font_taken <= taken and font_ask_reg;
	load_taken(0) <= taken and load_first(0);
	load_taken(1) <= taken and load_first(1);
	load_taken(2) <= taken and load_first(2);

	process(font_ask_reg,load_first,load_block,addr_reg)
	begin
		REQ.addr <= (others=>'0');
		REQ.addr(18 downto 4) <= load_block(0);
		REQ.len <= "011";
		order_in <= "00"&load_block(0)(4);
		if (font_ask_reg='1') then
			REQ.addr(18 downto 2) <= addr_reg(18 downto 2);
			REQ.len <= "000";
			order_in <= stream_font&'0';
		elsif (load_first(2)='1') then
			REQ.addr(18 downto 4) <= load_block(2);
			order_in <= "10"&load_block(2)(4);
		elsif (load_first(1)='1') then
			REQ.addr(18 downto 4) <= load_block(1);
			order_in <= "01"&load_block(1)(4);
		end if;
	end process;

	REQ.valid <= any_load and not(order_full);
	REQ.write <= '0';
	REQ.data <= (others=>'0');
	REQ.be <= "0000";

	order : entity work.vbxe_sdram_order
	GENERIC MAP
	(
		width => 3
	)
	PORT MAP
	(
		CLK => CLK,
		RESET_N => RESET_N,
		PUSH => taken,
		DATA_IN => order_in,
		POP => last_word,
		DATA_OUT => order_out,
		FULL => order_full
	);

	-- data from the SDRAM
	is_font <= '1' when order_out(2 downto 1)=stream_font else '0';
	last_word <= '1' when RSP.rvalid='1' and (is_font='1' or word_reg="11") else '0';
	font_loaded <= last_word and is_font;
	word_next <=
		"00" when last_word='1' else
		std_logic_vector(unsigned(word_reg)+1) when RSP.rvalid='1' else
		word_reg;

	-- RAM
	write_addr <= order_out&word_reg;
	read_addr <= "11000" when stream_reg=stream_font else stream_reg&addr_reg(4 downto 2);

	ram : entity work.sdram_cache_ram
	GENERIC MAP
	(
		address_width => 5,
		data_width => 32
	)
	PORT MAP
	(
		CLK => CLK,
		WRITE_ENABLE => RSP.rvalid,
		WRITE_ADDR => write_addr,
		WRITE_DATA => RSP.rdata,
		READ_ADDR => read_addr,
		READ_DATA => read_data
	);

	-- output
	COMPLETE <= complete_reg;

	with addr_reg(1 downto 0) select DATA <=
		read_data(7 downto 0) when "00",
		read_data(15 downto 8) when "01",
		read_data(23 downto 16) when "10",
		read_data(31 downto 24) when others;
END vhdl;
