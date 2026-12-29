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

-- Chooses the commands of this clock. No registers: it is two priority chains.
--
-- * column: which port does a read or write
-- * row: which bank opens or closes a row, for a port that can't use the row that is open now
--
-- Each chain has an input for each port in each group, highest priority first:
-- * group 0: port 0 and the ports that have waited too long
-- * group 1: the other ports
-- * group 2, only for rows: the requests after those being done
-- Along the chain go the banks that are claimed (a port before this one needs them) and stop (one was chosen).
ENTITY sdram_arbiter IS
GENERIC
(
	ports : positive := 4;
	row_width : natural := 13;
	column_width : natural := 9
);
PORT
(
	STOP : IN STD_LOGIC;                                       -- no commands in this clock

	-- ports
	HEAD : IN sdram_request_array(0 to ports-1);
	FOLLOWING : IN sdram_request_array(0 to ports-1);
	AGED : IN STD_LOGIC_VECTOR(ports-1 downto 0);

	-- banks
	ROW_OPEN : IN STD_LOGIC_VECTOR(3 downto 0);
	ROWS : IN sdram_row_array(0 to 3);
	COLUMN_READY : IN STD_LOGIC_VECTOR(3 downto 0);
	ROW_READY : IN STD_LOGIC_VECTOR(3 downto 0);
	WRITE_READY : IN STD_LOGIC;                                -- the data bus is free for a write

	-- a bit for each port and each bank, at most one on
	COLUMN_PORT : OUT STD_LOGIC_VECTOR(ports-1 downto 0);
	COLUMN_BANK : OUT STD_LOGIC_VECTOR(3 downto 0);
	ROW_BANK : OUT STD_LOGIC_VECTOR(3 downto 0);
	ROW_ADDR : OUT STD_LOGIC_VECTOR(12 downto 0)
);
END sdram_arbiter;

ARCHITECTURE vhdl OF sdram_arbiter IS
	constant row_low : natural := column_width+1;
	constant bank_low : natural := column_width+1+row_width;

	-- the inputs of the row chain. The first 2 groups are those of the column chain
	constant columns : natural := 2*ports;
	constant inputs : natural := 3*ports;
	signal valid : std_logic_vector(inputs-1 downto 0);
	signal bank : sdram_bank_array(0 to inputs-1);
	signal row : sdram_row_array(0 to inputs-1);
	signal hit : std_logic_vector(inputs-1 downto 0);          -- its row is open

	-- column chain
	signal is_write : std_logic_vector(columns-1 downto 0);
	signal col_free : std_logic_vector(columns-1 downto 0);    -- its row is open, and not claimed
	signal col_can : std_logic_vector(columns-1 downto 0);
	signal col_turn : std_logic_vector(columns-1 downto 0);    -- a write waits for the bus: reads after it would keep it waiting
	signal col_grant : std_logic_vector(columns-1 downto 0);
	signal col_claimed : sdram_bank_array(0 to columns);
	signal col_stop : std_logic_vector(columns downto 0);
	signal col_bank : sdram_bank_array(0 to columns);
	signal column_bank_int : std_logic_vector(3 downto 0);

	-- row chain
	signal row_can : std_logic_vector(inputs-1 downto 0);
	signal row_grant : std_logic_vector(inputs-1 downto 0);
	signal row_claimed : sdram_bank_array(0 to inputs);
	signal row_stop : std_logic_vector(inputs downto 0);
	signal row_bank_or : sdram_bank_array(0 to inputs);
	signal row_addr_or : sdram_row_array(0 to inputs);

	function decode(a : std_logic_vector(1 downto 0)) return std_logic_vector is
	begin
		case a is
			when "00" => return "0001";
			when "01" => return "0010";
			when "10" => return "0100";
			when others => return "1000";
		end case;
	end;
	function any(v : std_logic_vector(3 downto 0)) return std_logic is
	begin
		return v(3) or v(2) or v(1) or v(0);
	end;
	function gate(v : std_logic_vector; enable : std_logic) return std_logic_vector is
		variable mask : std_logic_vector(v'range);
	begin
		mask := (others=>enable);
		return v and mask;
	end;
BEGIN
	-- inputs of the chains
	inputs_of_port : for i in 0 to ports-1 generate
		first_port : if i=0 generate
			valid(0) <= HEAD(0).valid;
			valid(ports) <= '0';
		end generate;
		other_port : if i>0 generate
			valid(i) <= HEAD(i).valid and AGED(i);
			valid(ports+i) <= HEAD(i).valid and not(AGED(i));
		end generate;
		valid(2*ports+i) <= FOLLOWING(i).valid;

		bank(i) <= decode(HEAD(i).addr(bank_low+1 downto bank_low));
		bank(ports+i) <= bank(i);
		bank(2*ports+i) <= decode(FOLLOWING(i).addr(bank_low+1 downto bank_low));

		row(i) <= std_logic_vector(resize(unsigned(HEAD(i).addr(bank_low-1 downto row_low)),13));
		row(ports+i) <= row(i);
		row(2*ports+i) <= std_logic_vector(resize(unsigned(FOLLOWING(i).addr(bank_low-1 downto row_low)),13));

		is_write(i) <= HEAD(i).write;
		is_write(ports+i) <= HEAD(i).write;
	end generate;

	hits : for k in 0 to inputs-1 generate
		signal same_row : std_logic_vector(3 downto 0);
	begin
		banks : for b in 0 to 3 generate
			same_row(b) <= '1' when ROWS(b)=row(k) else '0';
		end generate;
		hit(k) <= any(bank(k) and ROW_OPEN and same_row);
	end generate;

	-- read or write
	col_claimed(0) <= "0000";
	col_stop(0) <= STOP;
	col_bank(0) <= "0000";
	column_chain : for k in 0 to columns-1 generate
		col_free(k) <= valid(k) and hit(k) and not(any(bank(k) and col_claimed(k)));
		col_can(k) <= col_free(k) and any(bank(k) and COLUMN_READY) and (WRITE_READY or not(is_write(k)));
		col_turn(k) <= col_free(k) and is_write(k) and not(WRITE_READY);
		col_grant(k) <= col_can(k) and not(col_stop(k));

		-- a port that needs another row in this bank: the ports after it must not keep this one open
		col_claimed(k+1) <= col_claimed(k) or gate(bank(k),valid(k) and not(hit(k)));
		col_stop(k+1) <= col_stop(k) or col_can(k) or col_turn(k);
		col_bank(k+1) <= col_bank(k) or gate(bank(k),col_grant(k));
	end generate;
	column_bank_int <= col_bank(columns);

	-- activate or precharge, in a bank that has no read or write in this clock
	row_claimed(0) <= "0000";
	row_stop(0) <= STOP;
	row_bank_or(0) <= "0000";
	row_addr_or(0) <= (others=>'0');
	row_chain : for k in 0 to inputs-1 generate
		row_can(k) <= valid(k) and not(hit(k)) and any(bank(k) and ROW_READY and not(row_claimed(k)) and not(column_bank_int));
		row_grant(k) <= row_can(k) and not(row_stop(k));

		-- the ports after this one must not close its row again
		row_claimed(k+1) <= row_claimed(k) or gate(bank(k),valid(k));
		row_stop(k+1) <= row_stop(k) or row_can(k);
		row_bank_or(k+1) <= row_bank_or(k) or gate(bank(k),row_grant(k));
		row_addr_or(k+1) <= row_addr_or(k) or gate(row(k),row_grant(k));
	end generate;

	-- output
	COLUMN_PORT <= col_grant(ports-1 downto 0) or col_grant(2*ports-1 downto ports);
	COLUMN_BANK <= column_bank_int;
	ROW_BANK <= row_bank_or(inputs);
	ROW_ADDR <= row_addr_or(inputs);
END vhdl;
