---------------------------------------------------------------------------
-- (c) 2020 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------

LIBRARY ieee;
USE ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- In the place of pokeymax.vhd's flash, for systems without one: it answers pokeymax_core's
-- requests for the settings (from SETTINGS), the ADPCM steps, the PSG volumes, the SID's filter tables and
-- AMY's load image. The SID's combined waves aren't here: use sid_wave_logic for those. The
-- tables are the ones that pokeyv2/init.c puts in the flash.
-- Tables in logic, and settings from a port at each reset, are how Wojciech Mostowski did it in his
-- PokeyMAX for the Atari core.
--
-- One request at a time: ready one clock after the request, together with the data.
ENTITY pokeymax_tables IS
GENERIC
(
	enable_sid : integer := 0;                            -- 1=the SID's filter tables, 6 block RAMs
	enable_amy : integer := 0;
	tables_in_ram : integer := 0                          -- 1=the ADPCM steps and PSG volumes in one block RAM, 0=in logic
);
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	SETTINGS : IN STD_LOGIC_VECTOR(63 downto 0);          -- the two words of config_regs, word 0 in the low half

	CONFIG_REQUEST : IN STD_LOGIC;
	CONFIG_READY : OUT STD_LOGIC;
	CONFIG_ADDR : IN STD_LOGIC_VECTOR(0 downto 0);

	-- the CPU's flash registers, with just the settings behind them. All else reads as erased, and the control
	-- area as not busy
	CPU_REQUEST : IN STD_LOGIC := '0';
	CPU_READY : OUT STD_LOGIC;
	CPU_ADDR : IN STD_LOGIC_VECTOR(15 downto 0) := (others=>'0');
	CPU_CFG : IN STD_LOGIC := '0';
	CPU_SETTINGS : IN STD_LOGIC_VECTOR(63 downto 0) := (others=>'0'); -- as they were stored

	ADPCM_STEP_REQUEST : IN STD_LOGIC;
	ADPCM_STEP_READY : OUT STD_LOGIC;
	ADPCM_STEP_ADDR : IN STD_LOGIC_VECTOR(6 downto 0);

	PSG_PROFILE_REQUEST : IN STD_LOGIC;
	PSG_PROFILE_READY : OUT STD_LOGIC;
	PSG_PROFILE_ADDR : IN STD_LOGIC_VECTOR(6 downto 0);   -- profile(1:0), volume(4:0)

	SID_ROM_REQUEST : IN STD_LOGIC_VECTOR(1 downto 0) := "00";
	SID_ROM_READY : OUT STD_LOGIC_VECTOR(1 downto 0);
	SID_ROM_ADDR1 : IN STD_LOGIC_VECTOR(16 downto 0) := (others=>'0');
	SID_ROM_ADDR2 : IN STD_LOGIC_VECTOR(16 downto 0) := (others=>'0');

	AMY_ROM_REQUEST : IN STD_LOGIC := '0';
	AMY_ROM_READY : OUT STD_LOGIC;
	AMY_ROM_ADDR : IN STD_LOGIC_VECTOR(10 downto 0) := (others=>'0');

	DATA_OUT : OUT STD_LOGIC_VECTOR(31 downto 0)          -- for the one that is ready
);
END pokeymax_tables;

ARCHITECTURE vhdl OF pokeymax_tables IS
	type TABLE_TYPE is array(natural range <>) of std_logic_vector(15 downto 0);

	constant adpcm_steps : TABLE_TYPE(0 to 88) :=
	(
		x"0007", x"0008", x"0009", x"000A", x"000B", x"000C", x"000D", x"000E",
		x"0010", x"0011", x"0013", x"0015", x"0017", x"0019", x"001C", x"001F",
		x"0022", x"0025", x"0029", x"002D", x"0032", x"0037", x"003C", x"0042",
		x"0049", x"0050", x"0058", x"0061", x"006B", x"0076", x"0082", x"008F",
		x"009D", x"00AD", x"00BE", x"00D1", x"00E6", x"00FD", x"0117", x"0133",
		x"0151", x"0173", x"0198", x"01C1", x"01EE", x"0220", x"0256", x"0292",
		x"02D4", x"031C", x"036C", x"03C3", x"0424", x"048E", x"0502", x"0583",
		x"0610", x"06AB", x"0756", x"0812", x"08E0", x"09C3", x"0ABD", x"0BD0",
		x"0CFF", x"0E4C", x"0FBA", x"114C", x"1307", x"14EE", x"1706", x"1954",
		x"1BDC", x"1EA5", x"21B6", x"2515", x"28CA", x"2CDF", x"315B", x"364B",
		x"3BB9", x"41B2", x"4844", x"4F7E", x"5771", x"602F", x"69CE", x"7462",
		x"7FFF"
	);

	-- ym2149 as measured
	constant psg_measured : TABLE_TYPE(0 to 31) :=
	(
		x"0000", x"001C", x"003D", x"0066", x"0099", x"00D7", x"0123", x"0180",
		x"01F1", x"027D", x"0327", x"03F8", x"04F8", x"0631", x"07B1", x"0987",
		x"0BC7", x"0E88", x"11E8", x"160A", x"1B19", x"214C", x"28E3", x"322F",
		x"3D92", x"4B84", x"5C98", x"7183", x"8B21", x"AA81", x"D0EF", x"FFFF"
	);

	-- ym2149 from its datasheet
	constant psg_datasheet : TABLE_TYPE(0 to 31) :=
	(
		x"0000", x"0000", x"0001", x"0002", x"0004", x"0006", x"000A", x"000E",
		x"0015", x"001E", x"002C", x"003E", x"0059", x"007E", x"00B4", x"00FF",
		x"0169", x"01FF", x"02D3", x"03FF", x"05A7", x"07FF", x"0B4F", x"0FFF",
		x"169F", x"1FFF", x"2D40", x"3FFF", x"5A81", x"7FFF", x"B503", x"FFFF"
	);

	function adpcm_step(x : std_logic_vector(6 downto 0)) return std_logic_vector is
	begin
		if (unsigned(x)>88) then
			return x"0000";
		end if;
		return adpcm_steps(to_integer(unsigned(x)));
	end function adpcm_step;

	function psg_volume(profile : std_logic_vector(1 downto 0); x : std_logic_vector(4 downto 0)) return std_logic_vector is
	begin
		case profile is
			when "00"|"01" =>
				return psg_measured(to_integer(unsigned(x)));
			when "10" =>
				return psg_datasheet(to_integer(unsigned(x)));
			when others =>
				return x & "00000000000"; -- linear
		end case;
	end function psg_volume;

	-- both tables: 0-127 ADPCM steps, 128-255 PSG volumes
	function small_table return TABLE_TYPE is
		variable res : TABLE_TYPE(0 to 255);
		variable x : std_logic_vector(6 downto 0);
	begin
		for i in 0 to 127 loop
			x := std_logic_vector(to_unsigned(i,7));
			res(i) := adpcm_step(x);
			res(i+128) := psg_volume(x(6 downto 5),x(4 downto 0));
		end loop;
		return res;
	end function small_table;

	-- one bit per request, in order of priority but the CPU's, bit 6: that is the last
	signal request : std_logic_vector(6 downto 0);
	signal ready_reg : std_logic_vector(6 downto 0);
	signal ready_next : std_logic_vector(6 downto 0);

	signal cpu_data : std_logic_vector(31 downto 0);

	signal small_ready : std_logic;                       -- small_data is what was asked for
	signal small_data : std_logic_vector(15 downto 0);
	signal adpcm_data : std_logic_vector(15 downto 0);
	signal psg_data : std_logic_vector(15 downto 0);

	signal data_reg : std_logic_vector(31 downto 0);
	signal data_next : std_logic_vector(31 downto 0);

	signal sid_addr : std_logic_vector(16 downto 0);
	signal sid_data : std_logic_vector(31 downto 0);
	signal amy_data : std_logic_vector(31 downto 0);
BEGIN
	-- register
	process(clk,reset_n)
	begin
		if (reset_n='0') then
			ready_reg <= (others=>'0');
			data_reg <= (others=>'0');
		elsif (clk'event and clk='1') then
			ready_reg <= ready_next;
			data_reg <= data_next;
		end if;
	end process;

	-- a request is still up in the clock of its ready
	request <= (CPU_REQUEST & CONFIG_REQUEST & ADPCM_STEP_REQUEST & PSG_PROFILE_REQUEST & SID_ROM_REQUEST & AMY_ROM_REQUEST) and not(ready_reg);

	-- next state
	process(request,data_reg,SETTINGS,CONFIG_ADDR,adpcm_data,psg_data,cpu_data)
	begin
		ready_next <= (others=>'0');
		data_next <= data_reg;

		if (request(5)='1') then
			ready_next(5) <= '1';
			if (CONFIG_ADDR="0") then
				data_next <= SETTINGS(31 downto 0);
			else
				data_next <= SETTINGS(63 downto 32);
			end if;
		elsif (request(4)='1') then
			ready_next(4) <= '1';
			data_next <= x"0000" & adpcm_data;
		elsif (request(3)='1') then
			ready_next(3) <= '1';
			data_next <= x"0000" & psg_data;
		elsif (request(2)='1') then
			ready_next(2) <= '1'; -- sid_data
		elsif (request(1)='1') then
			ready_next(1) <= '1'; -- sid_data
		elsif (request(0)='1') then
			ready_next(0) <= '1'; -- amy_data
		elsif (request(6)='1') then
			ready_next(6) <= '1';
			data_next <= cpu_data;
		end if;
	end process;

	process(CPU_CFG,CPU_ADDR,CPU_SETTINGS)
	begin
		cpu_data <= (others=>'1');

		if (CPU_CFG='1') then
			cpu_data <= (others=>'0');
		elsif (CPU_ADDR=x"0000") then
			cpu_data <= CPU_SETTINGS(31 downto 0);
		elsif (CPU_ADDR=x"0001") then
			cpu_data <= CPU_SETTINGS(63 downto 32);
		end if;
	end process;

	tables_logic : if tables_in_ram=0 generate
		adpcm_data <= adpcm_step(ADPCM_STEP_ADDR);
		psg_data <= psg_volume(PSG_PROFILE_ADDR(6 downto 5),PSG_PROFILE_ADDR(4 downto 0));
		small_ready <= '0'; -- they are in data_reg
		small_data <= (others=>'0');
	end generate tables_logic;

	tables_ram : if tables_in_ram=1 generate
		constant rom : TABLE_TYPE(0 to 255) := small_table;
		signal rom_addr : std_logic_vector(7 downto 0);
		signal rom_data_reg : std_logic_vector(15 downto 0);
	begin
		rom_addr <= '0' & ADPCM_STEP_ADDR when request(4)='1' else '1' & PSG_PROFILE_ADDR;

		process(clk)
		begin
			if (clk'event and clk='1') then
				rom_data_reg <= rom(to_integer(to_01(unsigned(rom_addr))));
			end if;
		end process;

		adpcm_data <= (others=>'0');
		psg_data <= (others=>'0');
		small_ready <= ready_reg(4) or ready_reg(3);
		small_data <= rom_data_reg;
	end generate tables_ram;

	-- the first SID's turn is after the second's
	sid_addr <= SID_ROM_ADDR2 when request(2)='1' else SID_ROM_ADDR1;

	sid_on : if enable_sid=1 generate
		sid_tables : entity work.SID_filter_tables
		PORT MAP
		(
			CLK => CLK,
			ADDR => sid_addr(11 downto 0),
			DATA => sid_data
		);
	end generate sid_on;

	sid_off : if enable_sid=0 generate
		sid_data <= (others=>'0');
	end generate sid_off;

	amy_on : if enable_amy=1 generate
		amy_image : entity work.amy1_image
		PORT MAP
		(
			CLK => CLK,
			ADDR => AMY_ROM_ADDR,
			DATA => amy_data
		);
	end generate amy_on;

	amy_off : if enable_amy=0 generate
		amy_data <= (others=>'0');
	end generate amy_off;

	-- output
	CPU_READY <= ready_reg(6);
	CONFIG_READY <= ready_reg(5);
	ADPCM_STEP_READY <= ready_reg(4);
	PSG_PROFILE_READY <= ready_reg(3);
	SID_ROM_READY <= ready_reg(2 downto 1);
	AMY_ROM_READY <= ready_reg(0);
	DATA_OUT <=
		amy_data when ready_reg(0)='1' else
		sid_data when ready_reg(2 downto 1)/="00" else
		x"0000" & small_data when small_ready='1' else
		data_reg;
END vhdl;
