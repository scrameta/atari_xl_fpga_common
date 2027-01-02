---------------------------------------------------------------------------
-- (c) 2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- Flat std_logic_vector wrapper around cpu_cache so atari800core and its
-- bridges can instantiate cpu_cache via a component declaration without
-- requiring sdram_pkg on small boards where enable_65816_cache=0.
LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE work.sdram_pkg.all;

ENTITY cpu_cache_flat IS
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	ADDR_NEXT : IN STD_LOGIC_VECTOR(23 downto 0);
	ADDR : IN STD_LOGIC_VECTOR(23 downto 0);
	VALID : IN STD_LOGIC;
	WRITE_N : IN STD_LOGIC;
	DATA_IN : IN STD_LOGIC_VECTOR(7 downto 0);
	DATA_OUT : OUT STD_LOGIC_VECTOR(7 downto 0);
	READY : OUT STD_LOGIC;

	HOLD : IN STD_LOGIC := '0';
	CLEAR : IN STD_LOGIC := '0';

	CACHED : IN STD_LOGIC;
	MEMORY_ADDR : IN STD_LOGIC_VECTOR(24 downto 13);

	SLOW_REQUEST : OUT STD_LOGIC;
	SLOW_READY : IN STD_LOGIC;
	SLOW_DATA : IN STD_LOGIC_VECTOR(7 downto 0);

	REQ_VALID : OUT STD_LOGIC;
	REQ_WRITE : OUT STD_LOGIC;
	REQ_ADDR : OUT STD_LOGIC_VECTOR(24 downto 2);
	REQ_LEN : OUT STD_LOGIC_VECTOR(2 downto 0);
	REQ_DATA : OUT STD_LOGIC_VECTOR(31 downto 0);
	REQ_BE : OUT STD_LOGIC_VECTOR(3 downto 0);
	RSP_READY : IN STD_LOGIC;
	RSP_RVALID : IN STD_LOGIC;
	RSP_RDATA : IN STD_LOGIC_VECTOR(31 downto 0)
);
END cpu_cache_flat;

ARCHITECTURE vhdl OF cpu_cache_flat IS
	signal req : sdram_request_t;
	signal rsp : sdram_response_t;
BEGIN
	cache1 : entity work.cpu_cache
	PORT MAP
	(
		CLK => CLK,
		RESET_N => RESET_N,
		ADDR_NEXT => ADDR_NEXT,
		ADDR => ADDR,
		VALID => VALID,
		WRITE_N => WRITE_N,
		DATA_IN => DATA_IN,
		DATA_OUT => DATA_OUT,
		READY => READY,
		HOLD => HOLD,
		CLEAR => CLEAR,
		CACHED => CACHED,
		MEMORY_ADDR => MEMORY_ADDR,
		SLOW_REQUEST => SLOW_REQUEST,
		SLOW_READY => SLOW_READY,
		SLOW_DATA => SLOW_DATA,
		REQ => req,
		RSP => rsp
	);

	REQ_VALID <= req.valid;
	REQ_WRITE <= req.write;
	REQ_ADDR <= req.addr;
	REQ_LEN <= req.len;
	REQ_DATA <= req.data;
	REQ_BE <= req.be;

	rsp.ready <= RSP_READY;
	rsp.rvalid <= RSP_RVALID;
	rsp.rdata <= RSP_RDATA;
END vhdl;
