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
	WRITE_32BIT_ENABLE : IN STD_LOGIC; -- on a read these can say the width too
	WRITE_16BIT_ENABLE : IN STD_LOGIC;
	WRITE_8BIT_ENABLE : IN STD_LOGIC;
	WRITE_DATA : IN STD_LOGIC_VECTOR(31 downto 0);
	READY : IN STD_LOGIC;

	-- to the arbiter
	REQUEST : OUT STD_LOGIC;
	REQUEST_ACCESS : OUT access_t
);
END dma_request;

ARCHITECTURE vhdl OF dma_request IS
	signal request_reg : std_logic;
	signal request_next : std_logic;
	signal access_reg : access_t;
	signal access_next : access_t;

	signal place : memory_map_t;
	signal width_given : std_logic;
	signal aligned : std_logic;
BEGIN
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			request_reg <= '0';
			access_reg <= access_none;
		elsif (CLK'event and CLK='1') then
			request_reg <= request_next;
			access_reg <= access_next;
		end if;
	end process;

	map1 : entity work.firmware_map
	port map (ADDR=>ADDR, MAP_OUT=>place);

	request_next <= FETCH and not(READY); -- when ready it is still the old request

	width_given <= WRITE_8BIT_ENABLE or WRITE_16BIT_ENABLE or WRITE_32BIT_ENABLE;
	aligned <= not(ADDR(0) or ADDR(1));

	process(ADDR,place,WRITE_DATA,READ_ENABLE,WRITE_32BIT_ENABLE,WRITE_16BIT_ENABLE,WRITE_8BIT_ENABLE,width_given,aligned)
	begin
		access_next <= access_none;
		access_next.by_dma <= '1';
		access_next.addr <= ADDR(15 downto 0);
		access_next.place <= place;
		access_next.write_data <= WRITE_DATA;
		access_next.write_enable <= not(READ_ENABLE);
		access_next.write_enable_freezer <= not(READ_ENABLE);
		access_next.width <= WRITE_32BIT_ENABLE&WRITE_16BIT_ENABLE&WRITE_8BIT_ENABLE;
		if (READ_ENABLE='1' and width_given='0') then -- 32 bits, or 8 if the address is not for that
			access_next.width <= aligned&'0'&not(aligned);
		end if;
	end process;

	-- output
	REQUEST <= request_reg;
	REQUEST_ACCESS <= access_reg;
END vhdl;
