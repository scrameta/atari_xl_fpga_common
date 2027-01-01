---------------------------------------------------------------------------
-- (c) 2013-2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- The firmware's accesses go through registers, so they are decoded before the arbiter sees them and its timing does not
-- include them. This costs the firmware one clock if the memory is free, and nothing if it has to wait anyway.
LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE work.address_decoder_pkg.all;

ENTITY dma_request IS
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	-- from the firmware. All held until it is ready
	FETCH : IN STD_LOGIC;
	ADDR : IN STD_LOGIC_VECTOR(23 downto 0);
	READ_ENABLE : IN STD_LOGIC;
	WRITE_32BIT_ENABLE : IN STD_LOGIC;
	WRITE_16BIT_ENABLE : IN STD_LOGIC;
	WRITE_8BIT_ENABLE : IN STD_LOGIC;
	WRITE_DATA : IN STD_LOGIC_VECTOR(31 downto 0);
	READY : IN STD_LOGIC;

	-- to the arbiter
	FETCH_REG : OUT STD_LOGIC;
	ADDR_REG : OUT STD_LOGIC_VECTOR(15 downto 0);
	WRITE_DATA_REG : OUT STD_LOGIC_VECTOR(31 downto 0);
	WRITE_ENABLE_REG : OUT STD_LOGIC;
	WIDTH_REG : OUT STD_LOGIC_VECTOR(2 downto 0); -- 32,16,8 bits
	MAP_REG : OUT memory_map_t
);
END dma_request;

ARCHITECTURE vhdl OF dma_request IS
	signal request_reg : std_logic;
	signal request_next : std_logic;
	signal address_reg : std_logic_vector(15 downto 0);
	signal address_next : std_logic_vector(15 downto 0);
	signal data_reg : std_logic_vector(31 downto 0);
	signal data_next : std_logic_vector(31 downto 0);
	signal write_reg : std_logic;
	signal write_next : std_logic;
	signal size_reg : std_logic_vector(2 downto 0);
	signal size_next : std_logic_vector(2 downto 0);
	signal place_reg : memory_map_t;
	signal place_next : memory_map_t;

	signal width_given : std_logic;
	signal aligned : std_logic;
BEGIN
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			request_reg <= '0';
			address_reg <= (others=>'0');
			data_reg <= (others=>'0');
			write_reg <= '0';
			size_reg <= (others=>'0');
			place_reg <= memory_map_none;
		elsif (CLK'event and CLK='1') then
			request_reg <= request_next;
			address_reg <= address_next;
			data_reg <= data_next;
			write_reg <= write_next;
			size_reg <= size_next;
			place_reg <= place_next;
		end if;
	end process;

	map1 : entity work.firmware_map
	port map (ADDR=>ADDR, MAP_OUT=>place_next);

	request_next <= FETCH and not(READY); -- when ready it is still the old request
	address_next <= ADDR(15 downto 0);
	data_next <= WRITE_DATA;
	write_next <= not(READ_ENABLE);

	-- Honour explicit DMA width enables on reads (e.g. STM32 FSMC 8/16-bit);
	-- fall back to address-based 8/32-bit inference when all width enables are '0' (ZPU reads).
	-- Narrower devices just return 8 bits on read.
	width_given <= WRITE_8BIT_ENABLE or WRITE_16BIT_ENABLE or WRITE_32BIT_ENABLE;
	aligned <= not(ADDR(0) or ADDR(1));
	size_next(2) <= WRITE_32BIT_ENABLE or (READ_ENABLE and not(width_given) and aligned);
	size_next(1) <= WRITE_16BIT_ENABLE;
	size_next(0) <= WRITE_8BIT_ENABLE or (READ_ENABLE and not(width_given) and not(aligned));

	-- output
	FETCH_REG <= request_reg;
	ADDR_REG <= address_reg;
	WRITE_DATA_REG <= data_reg;
	WRITE_ENABLE_REG <= write_reg;
	WIDTH_REG <= size_reg;
	MAP_REG <= place_reg;
END vhdl;
