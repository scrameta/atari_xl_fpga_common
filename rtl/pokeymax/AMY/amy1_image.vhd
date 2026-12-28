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

-- AMY's load image (pokeyv2/amy1_mem.bin, laid out as in amy1_mem_pkg), for systems without PokeyMAX's
-- flash. amy1_top reads it once after each reset. The data is there one clock after the address.
--
-- The four ROM tables are 512 words of 22 bits: SROMINT above SROMBS, XROMBS and XROMINT, which come
-- after it in the image. That is two block RAMs.
-- OCTSPL (words 1152 to 1183) reads 0 here: the core doesn't use it.
ENTITY amy1_image IS
PORT
(
	CLK : IN STD_LOGIC;
	ADDR : IN STD_LOGIC_VECTOR(10 downto 0);
	DATA : OUT STD_LOGIC_VECTOR(31 downto 0)
);
END amy1_image;

ARCHITECTURE vhdl OF amy1_image IS
	type ROM_TYPE is array(0 to 511) of std_logic_vector(23 downto 0);
	type VOICE_TYPE is array(0 to 15) of std_logic_vector(19 downto 0);

	-- 21-17:SROMINT, 16-0:the others
	constant rom : ROM_TYPE :=
	(
		x"00003E", x"00035E", x"00067E", x"00099E", x"000CBF", x"000FDF", x"0012FF", x"00163D",
		x"00195E", x"001C7E", x"001F9E", x"0022BE", x"0025DE", x"0028FE", x"002C1E", x"002F3E",
		x"00325E", x"00357E", x"00389E", x"003BBE", x"003EDE", x"0041FE", x"00451E", x"00483E",
		x"004B5D", x"004E5E", x"02517E", x"02549E", x"0257BE", x"025ADD", x"025DDE", x"0260FE",
		x"00641D", x"00671E", x"006A3D", x"006D3E", x"00705D", x"02735E", x"02767D", x"02797E",
		x"027C9D", x"027F9D", x"02829E", x"0285BD", x"0288BD", x"028BBD", x"028EBD", x"0491BD",
		x"0094BD", x"0097BD", x"009ABD", x"009DBD", x"02A0BD", x"02A3BD", x"02A6BC", x"02A9BC",
		x"02AC9D", x"02AF9C", x"04B29B", x"04B57C", x"04B87B", x"04BB5C", x"04BE3C", x"04C13B",
		x"00C41C", x"00C6FC", x"00C9DC", x"02CCBC", x"02CF9C", x"02D27C", x"02D55B", x"02D83B",
		x"04DB1B", x"04DDDB", x"04E0BB", x"04E37C", x"06E65B", x"06E91B", x"06EBFA", x"06EEBA",
		x"00F17B", x"00F43B", x"02F6FB", x"02F9BB", x"02FC7A", x"02FF3A", x"0501FA", x"05049A",
		x"05075A", x"0509FB", x"070CB9", x"070F5A", x"0711FA", x"0714B9", x"091759", x"0919F9",
		x"011C99", x"011F38", x"0321B9", x"032459", x"0326F8", x"052979", x"052BF9", x"052E98",
		x"073118", x"073398", x"073618", x"073898", x"093B18", x"093D97", x"093FF8", x"0B4277",
		x"0144D8", x"014757", x"0349B7", x"034C17", x"034E77", x"0550D7", x"055337", x"075596",
		x"0757F6", x"075A36", x"095C96", x"095ED6", x"096116", x"0B6356", x"0B6596", x"0B67D6",
		x"016A15", x"016C55", x"036E76", x"0370B5", x"0572D5", x"057514", x"077734", x"077954",
		x"077B74", x"097D93", x"097F94", x"0B81B4", x"0B83B4", x"0B85D3", x"0D87D3", x"0D89D3",
		x"018BD3", x"018DD3", x"038FD2", x"0391B3", x"0593B2", x"059593", x"079773", x"079971",
		x"099B51", x"099D31", x"0B9EF2", x"0BA0D1", x"0DA292", x"0DA471", x"0FA631", x"0FA7F1",
		x"01A9B1", x"03AB71", x"03AD30", x"05AED1", x"05B090", x"07B230", x"07B3EF", x"09B58F",
		x"09B72F", x"0BB8CF", x"0BBA50", x"0DBBEF", x"0DBD6F", x"0FBF0E", x"0FC08E", x"11C20E",
		x"01C38E", x"03C50D", x"03C66E", x"05C7ED", x"05C94E", x"07CAAE", x"07CC0E", x"09CD6E",
		x"0BCECD", x"0BD02C", x"0DD16D", x"0DD2CC", x"0FD40C", x"0FD54C", x"11D68C", x"13D7CC",
		x"01D90B", x"03DA2B", x"03DB4C", x"05DC8B", x"07DDAB", x"07DECA", x"09DFEA", x"09E0EB",
		x"0BE20A", x"0DE30A", x"0DE429", x"0FE529", x"11E629", x"11E70A", x"13E809", x"13E908",
		x"01E9E9", x"03EAC9", x"03EBA9", x"05EC88", x"07ED68", x"07EE47", x"09EF08", x"0BEFC8",
		x"0BF088", x"0DF166", x"0FF207", x"0FF2C7", x"11F386", x"13F426", x"13F4C7", x"15F567",
		x"01F606", x"03F6A6", x"03F745", x"05F7C6", x"07F865", x"09F8E5", x"09F965", x"0BF9E5",
		x"0DFA64", x"0FFAC5", x"0FFB44", x"11FBA4", x"13FC04", x"13FC64", x"15FCC3", x"17FD23",
		x"01FD63", x"03FDC2", x"05FE02", x"05FE42", x"07FE82", x"09FEC1", x"0BFEE2", x"0BFF21",
		x"0DFF41", x"0FFF61", x"11FF81", x"13FFA1", x"13FFC0", x"15FFC1", x"17FFE0", x"19FFE0",
		x"000000", x"0200F0", x"0401E0", x"0602D0", x"0603C0", x"0804B1", x"0A05B0", x"0C06A1",
		x"0E07A1", x"1008A0", x"100991", x"120A91", x"140B92", x"160CA1", x"180DA1", x"1A0EA2",
		x"000FB1", x"0210B2", x"0411C2", x"0612D2", x"0813E2", x"0814F2", x"0A1612", x"0C1722",
		x"0E1833", x"101953", x"121A73", x"141B93", x"161CB3", x"181DD3", x"181EF3", x"1A2023",
		x"002144", x"022273", x"0423A3", x"0624D4", x"082604", x"0A2734", x"0C2874", x"0E29A4",
		x"102AE4", x"102C24", x"122D64", x"142EA4", x"162FE5", x"183125", x"1A3275", x"1C33B6",
		x"003506", x"023656", x"0437A6", x"063905", x"083A56", x"0A3BB6", x"0C3D16", x"0E3E67",
		x"103FD6", x"124136", x"144297", x"164407", x"184567", x"1A46D7", x"1C4848", x"1E49C7",
		x"004B38", x"024CB7", x"044E28", x"064FA8", x"085128", x"0A52B8", x"0C5438", x"0E55C8",
		x"105749", x"1258D9", x"145A6A", x"165C09", x"1A5D9A", x"1C5F3A", x"1E60DA", x"20627A",
		x"00641A", x"0265CA", x"04676B", x"06691B", x"086ACB", x"0A6C7B", x"0E6E3B", x"106FEC",
		x"1271AC", x"14736C", x"16752C", x"1876FC", x"1A78BD", x"1C7A8D", x"1E7C5D", x"207E3C",
		x"000000", x"020000", x"040000", x"060000", x"0A0000", x"0C0000", x"0E0000", x"100000",
		x"120000", x"140000", x"160000", x"1A0000", x"1C0000", x"1E0000", x"200000", x"220000",
		x"000000", x"020000", x"040000", x"080000", x"0A0000", x"0C0000", x"0E0000", x"100000",
		x"140000", x"160000", x"180000", x"1A0000", x"1C0000", x"200000", x"220000", x"240000",
		x"000000", x"020002", x"060004", x"080006", x"0A0007", x"0C0009", x"10000B", x"12000D",
		x"140000", x"160002", x"1A0004", x"1C0006", x"1E0008", x"20000A", x"24000C", x"26000E",
		x"000000", x"020002", x"060004", x"080006", x"0A0009", x"0E000B", x"10000D", x"12000F",
		x"140000", x"180002", x"1A0005", x"1C0007", x"200009", x"22000B", x"24000E", x"280010",
		x"000000", x"020002", x"060005", x"080007", x"0A000A", x"0E000C", x"10000F", x"120011",
		x"160000", x"180003", x"1C0005", x"1E0008", x"20000A", x"24000D", x"26000F", x"280012",
		x"000000", x"020003", x"060005", x"080008", x"0C000B", x"0E000E", x"100010", x"140013",
		x"160000", x"1A0003", x"1C0006", x"1E0009", x"22000B", x"24000E", x"280011", x"2A0014",
		x"000000", x"020003", x"060006", x"080009", x"0C000C", x"0E000F", x"120012", x"140015",
		x"180000", x"1A0003", x"1E0006", x"200009", x"24000D", x"260010", x"280013", x"2C0016",
		x"000000", x"040003", x"060007", x"0A000A", x"0C000D", x"100010", x"120014", x"160017",
		x"180000", x"1C0003", x"1E0007", x"22000A", x"24000E", x"280011", x"2A0015", x"2E0018",
		x"000000", x"040004", x"060007", x"0A000B", x"0C000E", x"100012", x"120015", x"160019",
		x"1A0000", x"1C0004", x"200007", x"22000B", x"26000F", x"280013", x"2C0016", x"2E001A",
		x"000000", x"040004", x"060008", x"0A000C", x"0C000F", x"100013", x"140017", x"16001B",
		x"1A0000", x"1E0004", x"200008", x"24000C", x"260010", x"2A0014", x"2E0018", x"30001C"
	);

	constant voice : VOICE_TYPE :=
	(
		x"19740", x"0174C", x"19380", x"0138C", x"00070", x"000E0", x"001C0", x"00380",
		x"00700", x"00E00", x"01C00", x"03800", x"07000", x"0E000", x"1C000", x"38000"
	);

	signal rom_reg : std_logic_vector(23 downto 0);
	signal addr_reg : std_logic_vector(10 downto 0);
BEGIN
	-- register
	process(clk)
	begin
		if (clk'event and clk='1') then
			rom_reg <= rom(to_integer(unsigned(ADDR(8 downto 0))));
			addr_reg <= ADDR;
		end if;
	end process;

	-- output
	process(rom_reg,addr_reg)
	begin
		DATA <= (others=>'0');

		if (addr_reg(10 downto 9)="00") then -- SROMINT
			DATA(4 downto 0) <= rom_reg(21 downto 17);
		elsif (addr_reg(10 downto 9)="01") then -- SROMBS, XROMBS, XROMINT
			DATA(16 downto 0) <= rom_reg(16 downto 0);
		elsif (addr_reg="10001000000") then -- 1088: the first word of NOISE
			DATA(2 downto 0) <= "111";
		elsif (addr_reg(10 downto 4)="1001010") then -- 1184: VOICE
			DATA(19 downto 0) <= voice(to_integer(unsigned(addr_reg(3 downto 0))));
		end if;
	end process;
END vhdl;
