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

-- Chooses the commands of this clock. No registers: it is two priority encoders.
--
-- * column: which port does a read or write
-- * row: which bank opens or closes a row, for a port that can't use the row that is open now
--
-- Each has an input for each port in each group, highest priority first:
-- * group 0: the requests being done
-- * group 1, only for rows: the requests after those
-- Within a group port 0 is first, then 1, 2... If a port has waited too long then only port 0 and such ports are served.
-- An input can't use a bank that is claimed, which means that an input before it needs that bank. Of those that are
-- left the first is chosen. "Before" is done by sdram_or_before, so there are no long chains.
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
	COLUMN_REQUEST : OUT sdram_request_t;                      -- of that port. Not meant if there is none
	COLUMN_BANK : OUT STD_LOGIC_VECTOR(3 downto 0);
	ROW_BANK : OUT STD_LOGIC_VECTOR(3 downto 0);
	ROW_ADDR : OUT STD_LOGIC_VECTOR(12 downto 0)
);
END sdram_arbiter;

ARCHITECTURE vhdl OF sdram_arbiter IS
	constant row_low : natural := column_width+1;
	constant bank_low : natural := column_width+1+row_width;

	-- the inputs for the row. The first group is that for the column
	constant columns : natural := ports;
	constant inputs : natural := 2*ports;
	signal waiting : std_logic_vector(ports-1 downto 1);       -- too long
	signal served : std_logic_vector(ports-1 downto 0);
	signal valid : std_logic_vector(inputs-1 downto 0);
	signal bank : sdram_bank_array(0 to inputs-1);
	signal row : sdram_row_array(0 to inputs-1);
	signal hit : std_logic_vector(inputs-1 downto 0);          -- its row is open

	-- column
	signal is_write : std_logic_vector(columns-1 downto 0);
	signal col_miss : std_logic_vector(columns-1 downto 0);    -- needs another row, so claims its bank
	signal col_claimed : std_logic_vector(columns-1 downto 0);
	signal col_free : std_logic_vector(columns-1 downto 0);    -- its row is open, and not claimed
	signal col_can : std_logic_vector(columns-1 downto 0);
	signal col_turn : std_logic_vector(columns-1 downto 0);    -- a write waits for the bus: reads after it would keep it waiting
	signal col_ends : std_logic_vector(columns-1 downto 0);    -- the inputs after this one get nothing
	signal col_ended : std_logic_vector(columns-1 downto 0);
	signal col_grant : std_logic_vector(columns-1 downto 0);
	signal port_grant : std_logic_vector(ports-1 downto 0);
	signal col_bank : std_logic_vector(3 downto 0);

	-- row
	signal row_claimed : std_logic_vector(inputs-1 downto 0);
	signal row_can : std_logic_vector(inputs-1 downto 0);
	signal row_ended : std_logic_vector(inputs-1 downto 0);
	signal row_grant : std_logic_vector(inputs-1 downto 0);

	-- which inputs claim each bank, and if one before this input does
	type claim_t is array(0 to 3) of std_logic_vector(inputs-1 downto 0);
	signal col_claims, col_claims_before : claim_t;
	signal row_claims, row_claims_before : claim_t;

	-- the requests as vectors, for the multiplexers
	constant request_bits : natural := 1+23+32+4;
	type packed_t is array(0 to ports-1) of std_logic_vector(request_bits-1 downto 0);
	signal packed : packed_t;
	signal selected : std_logic_vector(request_bits-1 downto 0);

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
BEGIN
	-- inputs
	inputs_of_port : for i in 0 to ports-1 generate
		first_port : if i=0 generate
			served(0) <= '1';
		end generate;
		other_port : if i>0 generate
			waiting(i) <= AGED(i); -- only with a request
			served(i) <= AGED(i) when unsigned(waiting)/=0 else '1';
		end generate;
		valid(i) <= HEAD(i).valid and served(i);
		valid(ports+i) <= FOLLOWING(i).valid and served(i);

		bank(i) <= decode(HEAD(i).addr(bank_low+1 downto bank_low));
		bank(ports+i) <= decode(FOLLOWING(i).addr(bank_low+1 downto bank_low));

		row(i) <= std_logic_vector(resize(unsigned(HEAD(i).addr(bank_low-1 downto row_low)),13));
		row(ports+i) <= std_logic_vector(resize(unsigned(FOLLOWING(i).addr(bank_low-1 downto row_low)),13));

		is_write(i) <= HEAD(i).write;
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
	col_miss <= valid(columns-1 downto 0) and not(hit(columns-1 downto 0));

	column_inputs : for k in 0 to columns-1 generate
		col_claimed(k) <= any(bank(k) and
			(col_claims_before(3)(k)&col_claims_before(2)(k)&col_claims_before(1)(k)&col_claims_before(0)(k)));
		col_free(k) <= valid(k) and hit(k) and not(col_claimed(k));
		col_can(k) <= col_free(k) and any(bank(k) and COLUMN_READY) and (WRITE_READY or not(is_write(k)));
		col_turn(k) <= col_free(k) and is_write(k) and not(WRITE_READY);
		col_grant(k) <= col_can(k) and not(col_ended(k)) and not(STOP);
	end generate;

	col_ends <= col_can or col_turn;

	column_before : entity work.sdram_or_before
	GENERIC MAP(width=>columns)
	PORT MAP(D=>col_ends, Q=>col_ended);

	port_grant <= col_grant;

	-- activate or precharge. A bank that has a read or write in this clock is claimed by that port, as a port before it
	-- that needed another row would have kept it from the bank
	row_inputs : for k in 0 to inputs-1 generate
		row_claimed(k) <= any(bank(k) and
			(row_claims_before(3)(k)&row_claims_before(2)(k)&row_claims_before(1)(k)&row_claims_before(0)(k)));
		row_can(k) <= valid(k) and not(hit(k)) and not(row_claimed(k)) and any(bank(k) and ROW_READY);
		row_grant(k) <= row_can(k) and not(row_ended(k)) and not(STOP);
	end generate;

	row_before : entity work.sdram_or_before
	GENERIC MAP(width=>inputs)
	PORT MAP(D=>row_can, Q=>row_ended);

	-- for each bank: who claims it, and who has it
	each_bank : for b in 0 to 3 generate
		signal wants : std_logic_vector(inputs-1 downto 0);
		signal col_has : std_logic_vector(ports-1 downto 0);
		signal row_has : std_logic_vector(inputs-1 downto 0);
	begin
		each_input : for k in 0 to inputs-1 generate
			wants(k) <= valid(k) and bank(k)(b);
			row_has(k) <= row_grant(k) and bank(k)(b);
		end generate;
		each_port : for i in 0 to ports-1 generate
			col_has(i) <= port_grant(i) and bank(i)(b);
		end generate;

		-- column: a port that needs another row here. The ports after it must not keep this one open
		col_claims(b) <= wants and std_logic_vector(resize(unsigned(col_miss),inputs));
		-- row: any port that works here. The ports after it must not close its row
		row_claims(b) <= wants;

		col_claim_before : entity work.sdram_or_before
		GENERIC MAP(width=>inputs)
		PORT MAP(D=>col_claims(b), Q=>col_claims_before(b));

		row_claim_before : entity work.sdram_or_before
		GENERIC MAP(width=>inputs)
		PORT MAP(D=>row_claims(b), Q=>row_claims_before(b));

		col_bank(b) <= '1' when unsigned(col_has)/=0 else '0';
		ROW_BANK(b) <= '1' when unsigned(row_has)/=0 else '0';
	end generate;

	-- multiplexers, selected by a bit for each input
	pack : for i in 0 to ports-1 generate
		packed(i) <= HEAD(i).write&HEAD(i).addr&HEAD(i).data&HEAD(i).be;
	end generate;

	request_mux : for n in 0 to request_bits-1 generate
		signal on_bits : std_logic_vector(ports-1 downto 0);
	begin
		each_port : for i in 0 to ports-1 generate
			on_bits(i) <= packed(i)(n) and port_grant(i);
		end generate;
		selected(n) <= '1' when unsigned(on_bits)/=0 else '0';
	end generate;

	row_mux : for n in 0 to 12 generate
		signal on_bits : std_logic_vector(inputs-1 downto 0);
	begin
		each_input : for k in 0 to inputs-1 generate
			on_bits(k) <= row(k)(n) and row_grant(k);
		end generate;
		ROW_ADDR(n) <= '1' when unsigned(on_bits)/=0 else '0';
	end generate;

	-- output
	COLUMN_PORT <= port_grant;
	COLUMN_BANK <= col_bank;
	COLUMN_REQUEST.valid <= any(col_bank);
	-- the fields in the order of packed
	COLUMN_REQUEST.write <= selected(59);
	COLUMN_REQUEST.addr <= selected(58 downto 36);
	COLUMN_REQUEST.len <= "000"; -- not used, as a request is done one word at a time
	COLUMN_REQUEST.data <= selected(35 downto 4);
	COLUMN_REQUEST.be <= selected(3 downto 0);
END vhdl;
