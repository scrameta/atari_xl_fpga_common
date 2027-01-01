---------------------------------------------------------------------------
-- (c) 2013-2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- Memory expansions: which 16K bank is at $4000-$7FFF. It depends only on settings and on what was written before,
-- so it is ready before the address is. The address, which is late, only selects between this bank and the base 64K.
LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE ieee.numeric_std.all;
USE work.address_decoder_pkg.all;

ENTITY ram_banks IS
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	ATARI800MODE : IN STD_LOGIC;
	RAM_SELECT : IN STD_LOGIC_VECTOR(2 downto 0);
	PORTB : IN STD_LOGIC_VECTOR(7 downto 0);

	-- the access that is complete now, for the Axlon bank register
	ADDR : IN STD_LOGIC_VECTOR(15 downto 0);
	WRITE_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	WRITE_COMPLETE : IN STD_LOGIC;

	BANK : OUT STD_LOGIC_VECTOR(8 downto 0); -- "000000100" is the first after the base 64K
	BANK_ANTIC : OUT STD_LOGIC; -- switched in for ANTIC
	BANK_CPU : OUT STD_LOGIC; -- and for the 6502
	SELF_TEST_IN_BANK : OUT STD_LOGIC; -- the self test can still be seen over a bank

	BASIC : OUT STD_LOGIC
);
END ram_banks;

ARCHITECTURE vhdl OF ram_banks IS
	signal axlon_bank_reg : std_logic_vector(7 downto 0);
	signal axlon_bank_next : std_logic_vector(7 downto 0);
	signal axlon_write : std_logic;
	signal axlon_bank : std_logic_vector(8 downto 0);

	signal basic_reg : std_logic;
	signal basic_next : std_logic;
	signal basic_bit_is_bank : std_logic;
BEGIN
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			axlon_bank_reg <= (others=>'0');
			basic_reg <= '0';
		elsif (CLK'event and CLK='1') then
			axlon_bank_reg <= axlon_bank_next;
			basic_reg <= basic_next;
		end if;
	end process;

	-- Axlon: $0FC0-$0FFF on the 800 (and where that is seen again above $C000), $CFFF on the XL/XE if RAM is there
	axlon_write <= WRITE_COMPLETE when ATARI800MODE='1' and ADDR(15)=ADDR(14) and ADDR(13 downto 6)="00111111" else
		WRITE_COMPLETE and PORTB(0) when ATARI800MODE='0' and ADDR=x"CFFF" else
		'0';
	axlon_bank_next <= WRITE_DATA when axlon_write='1' else axlon_bank_reg;
	axlon_bank <= std_logic_vector(unsigned('0'&axlon_bank_reg) + 4);

	process(RAM_SELECT,PORTB,ATARI800MODE,axlon_bank)
	begin
		BANK <= (others=>'0');
		BANK_ANTIC <= '0';
		BANK_CPU <= '0';
		SELF_TEST_IN_BANK <= '1';
		basic_bit_is_bank <= '0';

		if (ATARI800MODE='1') then
			SELF_TEST_IN_BANK <= '0';
			if (RAM_SELECT=ram_800_4mb_axlon) then
				BANK <= axlon_bank;
				BANK_ANTIC <= '1';
				BANK_CPU <= '1';
			end if;
		else
			BANK_ANTIC <= not(PORTB(4));
			BANK_CPU <= not(PORTB(4));
			case RAM_SELECT is
				when ram_xl_128k =>
					BANK(2 downto 0) <= '1'&PORTB(3 downto 2);
					BANK_ANTIC <= not(PORTB(5));
				when ram_xl_320k_compy =>
					BANK(4 downto 0) <= '1'&PORTB(7 downto 6)&PORTB(3 downto 2);
					BANK_ANTIC <= not(PORTB(5));
					SELF_TEST_IN_BANK <= '0';
				when ram_xl_320k_rambo =>
					BANK(4 downto 0) <= '1'&PORTB(6 downto 5)&PORTB(3 downto 2);
				when ram_xl_576k_compy =>
					BANK(5 downto 0) <= '1'&PORTB(7 downto 6)&PORTB(3 downto 1);
					BANK_ANTIC <= not(PORTB(5));
					SELF_TEST_IN_BANK <= '0';
					basic_bit_is_bank <= '1';
				when ram_xl_576k_rambo =>
					BANK(5 downto 0) <= '1'&PORTB(6 downto 5)&PORTB(3 downto 1);
					basic_bit_is_bank <= '1';
				when ram_xl_1088k_rambo => -- the first 4 banks would be the base 64K, so those come last
					BANK(5 downto 0) <= PORTB(7 downto 5)&PORTB(3 downto 1);
					BANK(6) <= not(PORTB(7) or PORTB(6) or PORTB(5) or PORTB(3));
					SELF_TEST_IN_BANK <= '0';
					basic_bit_is_bank <= '1';
				when ram_xl_4mb_axlon =>
					BANK <= axlon_bank;
					BANK_ANTIC <= '1';
					BANK_CPU <= '1';
				when others => -- 64k
					BANK_ANTIC <= '0';
					BANK_CPU <= '0';
			end case;
		end if;
	end process;

	-- Where portb(1) is also a bank bit, hold the last basic setting while the CPU has extended ram switched in
	process(basic_reg,basic_bit_is_bank,PORTB)
	begin
		basic_next <= basic_reg;
		if (PORTB(4) = '1' or basic_bit_is_bank = '0') then
			basic_next <= not(PORTB(1));
		end if;
	end process;
	BASIC <= basic_next;
END vhdl;
