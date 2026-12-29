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

-- The port of sdram_multiport. Everything is on the system clock.
--
-- A request is taken in each clock with valid and ready both on. Each port keeps its order.
-- * write: one 32-bit word, with an enable for each byte. A write burst is one request each clock.
-- * read:  1, 2, 4 or 8 words of 32 bits (len is that less 1). It starts at addr and wraps in the aligned
--          block of that length, so the word that is waited for comes first.
-- The words of a read come back with rvalid, in order. There is no way to refuse them.
PACKAGE sdram_pkg IS
	type sdram_request_t is record
		valid : std_logic;
		write : std_logic;
		addr  : std_logic_vector(24 downto 2);
		len   : std_logic_vector(2 downto 0);
		data  : std_logic_vector(31 downto 0);
		be    : std_logic_vector(3 downto 0);
	end record;

	type sdram_response_t is record
		ready  : std_logic;
		rvalid : std_logic;
		rdata  : std_logic_vector(31 downto 0);
	end record;

	type sdram_request_array is array(natural range <>) of sdram_request_t;
	type sdram_response_array is array(natural range <>) of sdram_response_t;
	type sdram_natural_array is array(natural range <>) of natural;

	constant sdram_request_none : sdram_request_t :=
		(valid=>'0', write=>'0', addr=>(others=>'0'), len=>(others=>'0'), data=>(others=>'0'), be=>(others=>'0'));

	-- The rest is for the parts of sdram_multiport.

	-- RAS_n,CAS_n,WE_n
	constant sdram_command_nop : std_logic_vector(2 downto 0) := "111";
	constant sdram_command_read : std_logic_vector(2 downto 0) := "101";
	constant sdram_command_write : std_logic_vector(2 downto 0) := "100";
	constant sdram_command_activate : std_logic_vector(2 downto 0) := "011";
	constant sdram_command_precharge : std_logic_vector(2 downto 0) := "010";
	constant sdram_command_refresh : std_logic_vector(2 downto 0) := "001";
	constant sdram_command_mode : std_logic_vector(2 downto 0) := "000";

	type sdram_command_t is record
		command : std_logic_vector(2 downto 0);
		ba : std_logic_vector(1 downto 0);
		addr : std_logic_vector(12 downto 0);
	end record;
	constant sdram_command_none : sdram_command_t := (command=>sdram_command_nop, ba=>"00", addr=>(others=>'0'));

	type sdram_write_t is record
		enable : std_logic;
		data : std_logic_vector(31 downto 0);
		be : std_logic_vector(3 downto 0);
	end record;
	constant sdram_write_none : sdram_write_t := (enable=>'0', data=>(others=>'0'), be=>"0000");

	type sdram_row_array is array(natural range <>) of std_logic_vector(12 downto 0);
	type sdram_bank_array is array(natural range <>) of std_logic_vector(3 downto 0); -- a bit for each bank

	-- Constants for the timers. These are in clocks of CLK_SDRAM and go down by 2 in each CLK_SYSTEM. A command in
	-- slot 0 or 1 of this clock, that needs t clocks, leaves this much at slot 0 of the next.
	function sdram_left(t : natural; slot : natural) return std_logic_vector;
END sdram_pkg;

PACKAGE BODY sdram_pkg IS
	function sdram_left(t : natural; slot : natural) return std_logic_vector is
	begin
		if (t+slot>2) then
			return std_logic_vector(to_unsigned(t+slot-2,4));
		end if;
		return "0000";
	end;
END sdram_pkg;
