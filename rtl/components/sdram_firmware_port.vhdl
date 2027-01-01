---------------------------------------------------------------------------
-- (c) 2013-2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use work.sdram_pkg.all;

-- The firmware's port of sdram_multiport, to the same 8MB that the Atari has through sdram_cache. Not cached.
--
-- After a write it reads the same word again. When that comes the write is in the SDRAM for sure, and only then is the cache told
-- to forget its line: otherwise it could read the old data in between, and keep it.
--
-- The other way the cache doesn't keep writes back, so what the Atari writes is here as soon as it has gone through its port.
ENTITY sdram_firmware_port IS
GENERIC
(
	base : std_logic_vector(24 downto 23) := "00" -- which 8MB of the SDRAM, as for sdram_cache
);
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	-- FIRMWARE_SDRAM_* of atari800core. All held until ready. Then the request goes off for at least one clock
	REQUEST : IN STD_LOGIC;
	WRITE_ENABLE : IN STD_LOGIC;
	ADDR : IN STD_LOGIC_VECTOR(22 downto 0);
	WRITE_DATA : IN STD_LOGIC_VECTOR(31 downto 0);
	WIDTH : IN STD_LOGIC_VECTOR(2 downto 0); -- 32,16,8 bits
	READY : OUT STD_LOGIC;                   -- one clock, with READ_DATA
	READ_DATA : OUT STD_LOGIC_VECTOR(31 downto 0);

	-- to sdram_cache
	FORGET : OUT STD_LOGIC;
	FORGET_ADDR : OUT STD_LOGIC_VECTOR(22 downto 0);

	-- to sdram_multiport
	REQ : OUT sdram_request_t;
	RSP : IN sdram_response_t
);
END sdram_firmware_port;

ARCHITECTURE vhdl OF sdram_firmware_port IS
	signal written_reg, written_next : std_logic;    -- the port has taken the write
	signal reading_reg, reading_next : std_logic;    -- the port has taken the read, its data still has to come
	signal write_now : std_logic;
	signal done : std_logic;
BEGIN
	-- register
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			written_reg <= '0';
			reading_reg <= '0';
		elsif (CLK'event and CLK='1') then
			written_reg <= written_next;
			reading_reg <= reading_next;
		end if;
	end process;

	-- next state
	write_now <= WRITE_ENABLE and not(written_reg);
	done <= reading_reg and RSP.rvalid;

	process(written_reg,reading_reg,REQUEST,write_now,done,RSP)
	begin
		written_next <= written_reg;
		reading_next <= reading_reg;
		if (done='1') then
			written_next <= '0';
			reading_next <= '0';
		elsif (REQUEST='1' and reading_reg='0' and RSP.ready='1') then
			written_next <= WRITE_ENABLE;
			reading_next <= not(write_now);
		end if;
	end process;

	-- to the SDRAM
	REQ.valid <= REQUEST and not(reading_reg);
	REQ.write <= write_now;
	REQ.addr <= base&ADDR(22 downto 2);
	REQ.len <= "000";

	process(ADDR,WRITE_DATA,WIDTH)
	begin
		REQ.data <= WRITE_DATA;
		REQ.be <= "1111";
		if (WIDTH(0)='1') then
			REQ.data <= WRITE_DATA(7 downto 0)&WRITE_DATA(7 downto 0)&WRITE_DATA(7 downto 0)&WRITE_DATA(7 downto 0);
			case ADDR(1 downto 0) is
				when "00" => REQ.be <= "0001";
				when "01" => REQ.be <= "0010";
				when "10" => REQ.be <= "0100";
				when others => REQ.be <= "1000";
			end case;
		elsif (WIDTH(1)='1') then
			REQ.data <= WRITE_DATA(15 downto 0)&WRITE_DATA(15 downto 0);
			REQ.be <= ADDR(1)&ADDR(1)&not(ADDR(1))&not(ADDR(1));
		end if;
	end process;

	-- output
	READY <= done;

	-- what was asked for is in the lowest bits
	process(ADDR,WIDTH,RSP)
	begin
		READ_DATA <= RSP.rdata;
		if (WIDTH(2)='0' and ADDR(1)='1') then
			READ_DATA(15 downto 0) <= RSP.rdata(31 downto 16);
		end if;
		if (WIDTH(0)='1' and ADDR(0)='1') then
			if (ADDR(1)='1') then
				READ_DATA(7 downto 0) <= RSP.rdata(31 downto 24);
			else
				READ_DATA(7 downto 0) <= RSP.rdata(15 downto 8);
			end if;
		end if;
	end process;

	FORGET <= done and WRITE_ENABLE;
	FORGET_ADDR <= ADDR;
END vhdl;
