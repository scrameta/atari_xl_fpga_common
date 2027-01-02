---------------------------------------------------------------------------
-- (c) 2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE ieee.numeric_std.all;

-- The writes of the CPU on their way to the memory, in order. The CPU doesn't wait for them unless it is full.
ENTITY cpu_write_buffer IS
GENERIC
(
	size_bits : positive := 2 -- 2**size_bits writes
);
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	PUT : IN STD_LOGIC; -- not when full
	PUT_ADDR : IN STD_LOGIC_VECTOR(24 downto 0);
	PUT_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	FULL : OUT STD_LOGIC;

	-- the oldest one
	WAITING : OUT STD_LOGIC;
	ADDR : OUT STD_LOGIC_VECTOR(24 downto 0);
	DATA : OUT STD_LOGIC_VECTOR(7 downto 0);
	TAKEN : IN STD_LOGIC
);
END cpu_write_buffer;

ARCHITECTURE vhdl OF cpu_write_buffer IS
	type writes_t is array(natural range 0 to 2**size_bits-1) of std_logic_vector(32 downto 0);
	signal writes_reg, writes_next : writes_t;
	signal put_reg, put_next : unsigned(size_bits-1 downto 0);   -- where the next one goes
	signal take_reg, take_next : unsigned(size_bits-1 downto 0); -- where the oldest one is
	signal count_reg, count_next : unsigned(size_bits downto 0);
	signal oldest : std_logic_vector(32 downto 0);
BEGIN
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			writes_reg <= (others=>(others=>'0'));
			put_reg <= (others=>'0');
			take_reg <= (others=>'0');
			count_reg <= (others=>'0');
		elsif (CLK'event and CLK='1') then
			writes_reg <= writes_next;
			put_reg <= put_next;
			take_reg <= take_next;
			count_reg <= count_next;
		end if;
	end process;

	process(writes_reg,put_reg,take_reg,count_reg,PUT,PUT_ADDR,PUT_DATA,TAKEN)
	begin
		writes_next <= writes_reg;
		put_next <= put_reg;
		take_next <= take_reg;
		count_next <= count_reg;
		if (PUT='1') then
			writes_next(to_integer(put_reg)) <= PUT_DATA&PUT_ADDR;
			put_next <= put_reg+1;
		end if;
		if (TAKEN='1') then
			take_next <= take_reg+1;
		end if;
		if (PUT='1' and TAKEN='0') then
			count_next <= count_reg+1;
		elsif (PUT='0' and TAKEN='1') then
			count_next <= count_reg-1;
		end if;
	end process;

	FULL <= count_reg(size_bits);
	WAITING <= '0' when count_reg=0 else '1';
	oldest <= writes_reg(to_integer(take_reg));
	ADDR <= oldest(24 downto 0);
	DATA <= oldest(32 downto 25);
END vhdl;
