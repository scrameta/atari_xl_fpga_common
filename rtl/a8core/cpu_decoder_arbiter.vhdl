---------------------------------------------------------------------------
-- (c) 2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- 2-to-1 arbiter in front of address_decoder's CPU port so a secondary CPU
-- (e.g. the 65816's slow/Atari port) can share the Atari bus with the 6502
-- without adding logic depth to address_decoder.
--
--   * CPU0 (6502 / cpu6502_cache) has strict priority when idle so 1x 6502
--     and ANTIC timing stays exact.
--   * An in-flight access is held until DECODER_READY='1' (or FETCH drops).
--   * CPU1_ALLOW='0' prevents new CPU1 accesses from starting (e.g. when
--     running single-CPU mode or guarding a 1x deadline).
--   * Whenever CPU1 completes a write outside $D000-$D7FF, SNOOP_WRITE pulses
--     for one clock with SNOOP_ADDR so cpu6502_cache invalidates that line.
LIBRARY ieee;
USE ieee.std_logic_1164.all;

ENTITY cpu_decoder_arbiter IS
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	-- Primary CPU (6502 / cpu6502_cache)
	CPU0_FETCH : IN STD_LOGIC;
	CPU0_ADDR : IN STD_LOGIC_VECTOR(15 downto 0);
	CPU0_WRITE_N : IN STD_LOGIC;
	CPU0_WRITE_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	CPU0_READY : OUT STD_LOGIC;
	CPU0_DATA : OUT STD_LOGIC_VECTOR(7 downto 0);

	-- Secondary CPU (65816 slow/Atari port)
	CPU1_ALLOW : IN STD_LOGIC := '1';
	CPU1_FETCH : IN STD_LOGIC := '0';
	CPU1_ADDR : IN STD_LOGIC_VECTOR(15 downto 0) := (others => '0');
	CPU1_WRITE_N : IN STD_LOGIC := '1';
	CPU1_WRITE_DATA : IN STD_LOGIC_VECTOR(7 downto 0) := (others => '0');
	CPU1_READY : OUT STD_LOGIC;
	CPU1_DATA : OUT STD_LOGIC_VECTOR(7 downto 0);

	-- To address_decoder CPU port
	DECODER_FETCH : OUT STD_LOGIC;
	DECODER_ADDR : OUT STD_LOGIC_VECTOR(15 downto 0);
	DECODER_WRITE_N : OUT STD_LOGIC;
	DECODER_WRITE_DATA : OUT STD_LOGIC_VECTOR(7 downto 0);
	DECODER_READY : IN STD_LOGIC;
	DECODER_DATA : IN STD_LOGIC_VECTOR(7 downto 0);

	-- Single-line snoop invalidation to cpu6502_cache on CPU1 RAM writes
	SNOOP_WRITE : OUT STD_LOGIC;
	SNOOP_ADDR : OUT STD_LOGIC_VECTOR(15 downto 0)
);
END cpu_decoder_arbiter;

ARCHITECTURE vhdl OF cpu_decoder_arbiter IS
	constant owner_idle : std_logic_vector(1 downto 0) := "00";
	constant owner_cpu0 : std_logic_vector(1 downto 0) := "01";
	constant owner_cpu1 : std_logic_vector(1 downto 0) := "10";

	signal owner_reg, owner_next : std_logic_vector(1 downto 0);
	signal cpu1_done : std_logic;
BEGIN
	process(CLK, RESET_N)
	begin
		if (RESET_N = '0') then
			owner_reg <= owner_idle;
		elsif (CLK'event and CLK = '1') then
			owner_reg <= owner_next;
		end if;
	end process;

	CPU0_DATA <= DECODER_DATA;
	CPU1_DATA <= DECODER_DATA;

	process(owner_reg, CPU0_FETCH, CPU0_ADDR, CPU0_WRITE_N, CPU0_WRITE_DATA,
		CPU1_ALLOW, CPU1_FETCH, CPU1_ADDR, CPU1_WRITE_N, CPU1_WRITE_DATA,
		DECODER_READY)
	begin
		owner_next <= owner_reg;

		DECODER_FETCH <= '0';
		DECODER_ADDR <= CPU0_ADDR;
		DECODER_WRITE_N <= CPU0_WRITE_N;
		DECODER_WRITE_DATA <= CPU0_WRITE_DATA;

		CPU0_READY <= '0';
		CPU1_READY <= '0';
		cpu1_done <= '0';

		case owner_reg is
			when owner_idle =>
				if (CPU0_FETCH = '1') then
					DECODER_FETCH <= '1';
					DECODER_ADDR <= CPU0_ADDR;
					DECODER_WRITE_N <= CPU0_WRITE_N;
					DECODER_WRITE_DATA <= CPU0_WRITE_DATA;
					if (DECODER_READY = '1') then
						CPU0_READY <= '1';
					else
						owner_next <= owner_cpu0;
					end if;
				elsif (CPU1_FETCH = '1' and CPU1_ALLOW = '1') then
					DECODER_FETCH <= '1';
					DECODER_ADDR <= CPU1_ADDR;
					DECODER_WRITE_N <= CPU1_WRITE_N;
					DECODER_WRITE_DATA <= CPU1_WRITE_DATA;
					if (DECODER_READY = '1') then
						CPU1_READY <= '1';
						cpu1_done <= '1';
					else
						owner_next <= owner_cpu1;
					end if;
				end if;

			when owner_cpu0 =>
				if (CPU0_FETCH = '0') then
					owner_next <= owner_idle;
				else
					DECODER_FETCH <= '1';
					DECODER_ADDR <= CPU0_ADDR;
					DECODER_WRITE_N <= CPU0_WRITE_N;
					DECODER_WRITE_DATA <= CPU0_WRITE_DATA;
					if (DECODER_READY = '1') then
						CPU0_READY <= '1';
						owner_next <= owner_idle;
					end if;
				end if;

			when others => -- owner_cpu1
				if (CPU1_FETCH = '0') then
					owner_next <= owner_idle;
				else
					DECODER_FETCH <= '1';
					DECODER_ADDR <= CPU1_ADDR;
					DECODER_WRITE_N <= CPU1_WRITE_N;
					DECODER_WRITE_DATA <= CPU1_WRITE_DATA;
					if (DECODER_READY = '1') then
						CPU1_READY <= '1';
						cpu1_done <= '1';
						owner_next <= owner_idle;
					end if;
				end if;
		end case;
	end process;

	-- Hardware registers ($D000-$D7FF) are never cached; all other CPU1 writes invalidate 6502 cache
	SNOOP_WRITE <= '1' when (cpu1_done = '1' and CPU1_WRITE_N = '0' and CPU1_ADDR(15 downto 11) /= "11010") else '0';
	SNOOP_ADDR <= CPU1_ADDR;
END vhdl;
