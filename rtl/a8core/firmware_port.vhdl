---------------------------------------------------------------------------
-- (c) 2013-2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- The firmware's side of the memories and the Atari: finds the window of its address (see firmware_address_pkg), asks there, and
-- gives back the data. Its accesses go through registers, so the timing of the Atari and the memories doesn't include them.
-- This costs the firmware one clock.
LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE ieee.std_logic_misc.all;
USE work.firmware_address_pkg.all;
USE work.memory_access_pkg.all;

ENTITY firmware_port IS
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	-- from the firmware. All held until it is ready. A read without a width is 32 bits, or 8 if it isn't aligned
	FETCH : IN STD_LOGIC;
	ADDR : IN firmware_address_t;
	READ_ENABLE : IN STD_LOGIC;
	WRITE_32BIT_ENABLE : IN STD_LOGIC; -- on a read these can say the width too
	WRITE_16BIT_ENABLE : IN STD_LOGIC;
	WRITE_8BIT_ENABLE : IN STD_LOGIC;
	WRITE_DATA : IN STD_LOGIC_VECTOR(31 downto 0);
	READY : OUT STD_LOGIC;
	READ_DATA : OUT STD_LOGIC_VECTOR(31 downto 0);

	-- to the memories. All until complete
	SDRAM_REQUEST : OUT memory_request_t;
	SDRAM_COMPLETE : IN STD_LOGIC;
	SDRAM_DATA : IN STD_LOGIC_VECTOR(31 downto 0);

	RAM_REQUEST : OUT memory_request_t;
	RAM_COMPLETE : IN STD_LOGIC;
	RAM_DATA : IN STD_LOGIC_VECTOR(15 downto 0);

	ROM_REQUEST : OUT memory_request_t;
	ROM_COMPLETE : IN STD_LOGIC;
	ROM_DATA : IN STD_LOGIC_VECTOR(7 downto 0);

	-- to the Atari, where each access is a byte. Until ready
	ATARI_REQUEST : OUT STD_LOGIC;
	ATARI_ADDR : OUT STD_LOGIC_VECTOR(15 downto 0);
	ATARI_WRITE_ENABLE : OUT STD_LOGIC;
	ATARI_WRITE_DATA : OUT STD_LOGIC_VECTOR(7 downto 0);
	ATARI_READY : IN STD_LOGIC;
	ATARI_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	ATARI_CACHE_DATA : IN STD_LOGIC_VECTOR(7 downto 0)
);
END firmware_port;

ARCHITECTURE vhdl OF firmware_port IS
	type window_t is record -- one of these
		sdram : std_logic;
		ram : std_logic;
		rom : std_logic;
		atari : std_logic;
		nothing : std_logic;
	end record;
	constant window_none : window_t := (others=>'0');

	signal window : window_t;
	signal window_next : window_t; -- none without a request
	signal window_reg : window_t;
	signal access_next : memory_request_t;
	signal access_reg : memory_request_t;
	signal atari_addr_next : std_logic_vector(15 downto 0);
	signal atari_addr_reg : std_logic_vector(15 downto 0);

	signal block_number : std_logic_vector(5 downto 0);
	signal width_given : std_logic;
	signal aligned : std_logic;
	signal complete : std_logic;
BEGIN
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			window_reg <= window_none;
			access_reg <= memory_request_none;
			atari_addr_reg <= (others=>'0');
		elsif (CLK'event and CLK='1') then
			window_reg <= window_next;
			access_reg <= access_next;
			atari_addr_reg <= atari_addr_next;
		end if;
	end process;

	-------------------------------------------------------------------------
	-- Where

	block_number <= ADDR(30 downto 25);

	process(ADDR,block_number)
	begin
		window <= window_none;
		if (block_number="000000" and or_reduce(ADDR(24 downto 23))='0') then
			window.sdram <= '1';
		elsif (block_number=block_sram2 and or_reduce(ADDR(24 downto 21))='0') then
			window.ram <= '1';
		elsif (block_number=block_rom and or_reduce(ADDR(24 downto 22))='0') then
			window.rom <= '1';
		elsif (block_number=block_fixed and or_reduce(ADDR(24 downto 17))='0') then
			window.atari <= '1';
		else
			window.nothing <= '1';
		end if;
	end process;

	-- when complete it is still the old request
	window_next <= window when (FETCH and not(complete))='1' else window_none;

	-------------------------------------------------------------------------
	-- What

	width_given <= WRITE_8BIT_ENABLE or WRITE_16BIT_ENABLE or WRITE_32BIT_ENABLE;
	aligned <= not(ADDR(0) or ADDR(1));

	process(ADDR,WRITE_DATA,READ_ENABLE,WRITE_32BIT_ENABLE,WRITE_16BIT_ENABLE,WRITE_8BIT_ENABLE,width_given,aligned)
	begin
		access_next <= memory_request_none;
		access_next.addr <= ADDR(22 downto 0);
		access_next.write_data <= WRITE_DATA;
		access_next.write_enable <= not(READ_ENABLE);
		access_next.width <= WRITE_32BIT_ENABLE&WRITE_16BIT_ENABLE&WRITE_8BIT_ENABLE;
		if (READ_ENABLE='1' and width_given='0') then -- 32 bits, or 8 if the address is not for that
			access_next.width <= aligned&'0'&not(aligned);
		end if;
	end process;
	atari_addr_next <= ADDR(16 downto 1);

	-------------------------------------------------------------------------
	-- To each window

	process(access_reg,window_reg)
	begin
		SDRAM_REQUEST <= access_reg;
		SDRAM_REQUEST.request <= window_reg.sdram;
		RAM_REQUEST <= access_reg;
		RAM_REQUEST.request <= window_reg.ram;
		ROM_REQUEST <= access_reg;
		ROM_REQUEST.request <= window_reg.rom;
	end process;

	ATARI_REQUEST <= window_reg.atari;
	ATARI_ADDR <= atari_addr_reg;
	ATARI_WRITE_ENABLE <= access_reg.write_enable;
	ATARI_WRITE_DATA <= access_reg.write_data(7 downto 0);

	-------------------------------------------------------------------------
	-- And back. Bits that a window doesn't have are 1

	complete <= (window_reg.sdram and SDRAM_COMPLETE) or (window_reg.ram and RAM_COMPLETE) or (window_reg.rom and ROM_COMPLETE)
		or (window_reg.atari and ATARI_READY) or window_reg.nothing;
	READY <= complete;

	process(window_reg,SDRAM_DATA,RAM_DATA,ROM_DATA,ATARI_DATA,ATARI_CACHE_DATA)
	begin
		READ_DATA <= (others=>'1');
		if (window_reg.sdram='1') then
			READ_DATA <= SDRAM_DATA;
		elsif (window_reg.ram='1') then
			READ_DATA(15 downto 0) <= RAM_DATA;
		elsif (window_reg.rom='1') then
			READ_DATA(7 downto 0) <= ROM_DATA;
		else
			READ_DATA(15 downto 0) <= ATARI_CACHE_DATA&ATARI_DATA;
		end if;
	end process;
END vhdl;
