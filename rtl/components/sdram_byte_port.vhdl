---------------------------------------------------------------------------
-- (c) 2026 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use work.sdram_pkg.all;

-- Reads and writes single bytes through a port of sdram_multiport: for PokeyMAX's sample RAM.
-- One access at a time. A write is ready as soon as the port takes it: what is read later through this port
-- comes after it.
ENTITY sdram_byte_port IS
GENERIC
(
	address_width : natural := 16;           -- 3 to 24
	base : std_logic_vector(24 downto 0) := (others=>'0') -- where byte 0 is in the SDRAM
);
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	-- Request, address and data held until ready. Then the request goes off for at least one clock
	REQUEST : IN STD_LOGIC;
	WRITE_ENABLE : IN STD_LOGIC;
	ADDR : IN STD_LOGIC_VECTOR(address_width-1 downto 0);
	WRITE_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	READY : OUT STD_LOGIC;                   -- one clock, with READ_DATA
	READ_DATA : OUT STD_LOGIC_VECTOR(7 downto 0);

	-- to sdram_multiport
	REQ : OUT sdram_request_t;
	RSP : IN sdram_response_t
);
END sdram_byte_port;

ARCHITECTURE vhdl OF sdram_byte_port IS
	signal reading_reg, reading_next : std_logic;    -- the port has taken a read, its data still has to come
	signal ask : std_logic;
	signal taken : std_logic;
	signal lane : std_logic_vector(1 downto 0);
BEGIN
	-- register
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			reading_reg <= '0';
		elsif (CLK'event and CLK='1') then
			reading_reg <= reading_next;
		end if;
	end process;

	lane <= ADDR(1 downto 0);

	-- next state
	ask <= REQUEST and not(reading_reg);
	taken <= ask and RSP.ready;
	reading_next <= (taken and not(WRITE_ENABLE)) or (reading_reg and not(RSP.rvalid));

	-- to the SDRAM
	REQ.valid <= ask;
	REQ.write <= WRITE_ENABLE;
	REQ.addr(24 downto address_width) <= base(24 downto address_width);
	REQ.addr(address_width-1 downto 2) <= ADDR(address_width-1 downto 2);
	REQ.len <= "000";
	REQ.data <= WRITE_DATA&WRITE_DATA&WRITE_DATA&WRITE_DATA;

	with lane select REQ.be <=
		"0001" when "00",
		"0010" when "01",
		"0100" when "10",
		"1000" when others;

	-- output
	READY <= (taken and WRITE_ENABLE) or (reading_reg and RSP.rvalid);

	with lane select READ_DATA <=
		RSP.rdata(7 downto 0) when "00",
		RSP.rdata(15 downto 8) when "01",
		RSP.rdata(23 downto 16) when "10",
		RSP.rdata(31 downto 24) when others;
END vhdl;
