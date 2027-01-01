---------------------------------------------------------------------------
-- (c) 2013-2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- What the parts of the address decoder tell each other, see address_decoder
LIBRARY ieee;
USE ieee.std_logic_1164.all;

PACKAGE address_decoder_pkg IS
	-- The generic system
	constant system_atari : integer := 0; -- 400/800/XL/XE
	constant system_5200 : integer := 10;

	-- RAM_SELECT on the XL/XE
	constant ram_xl_64k : std_logic_vector(2 downto 0) := "000";
	constant ram_xl_128k : std_logic_vector(2 downto 0) := "001";
	constant ram_xl_320k_compy : std_logic_vector(2 downto 0) := "010";
	constant ram_xl_320k_rambo : std_logic_vector(2 downto 0) := "011";
	constant ram_xl_576k_compy : std_logic_vector(2 downto 0) := "100";
	constant ram_xl_576k_rambo : std_logic_vector(2 downto 0) := "101";
	constant ram_xl_1088k_rambo : std_logic_vector(2 downto 0) := "110";
	constant ram_xl_4mb_axlon : std_logic_vector(2 downto 0) := "111";

	-- RAM_SELECT on the 400/800
	constant ram_800_8k : std_logic_vector(2 downto 0) := "000";
	constant ram_800_16k : std_logic_vector(2 downto 0) := "001";
	constant ram_800_32k : std_logic_vector(2 downto 0) := "010";
	constant ram_800_48k : std_logic_vector(2 downto 0) := "011";
	constant ram_800_52k : std_logic_vector(2 downto 0) := "100";
	constant ram_800_4mb_axlon : std_logic_vector(2 downto 0) := "101"; -- with 48k of base RAM

	-- Where an access goes, from one of the maps: atari_map, atari5200_map or firmware_map. One bit for each place and no
	-- encoding, so the choice between the masters is the only logic between a map and the devices.
	type memory_map_t is record
		atari : std_logic; -- in the 6502's 64K, so the emulated cartridge, the freezer and the PBI see it

		freezer : std_logic; -- the freezer takes it, so none of the memories below

		-- memory, at most one of these. A write to ROM has none
		ram : std_logic;
		sdram : std_logic;
		cart : std_logic; -- with sdram: at the emulated cartridge's address, not the one in high
		rom : std_logic;
		memac : std_logic; -- VBXE's MEMAC may take it instead. With none of the above there is no RAM

		-- chips
		gtia : std_logic;
		antic : std_logic;
		pokey : std_logic;
		covox : std_logic; -- pokey, but at its covox address
		pia : std_logic;
		vbxe : std_logic;
		cart_control : std_logic; -- $D5xx of the emulated cartridge

		-- no device
		last_bus : std_logic; -- reads what was last on the bus
		zero : std_logic; -- reads 0

		instant : std_logic; -- complete in the first clock

		high : std_logic_vector(22 downto 12); -- of the address in ram, sdram or rom. The rest is from the address itself
	end record;

	constant memory_map_none : memory_map_t := (high=>(others=>'0'), others=>'0');

	-- all of data if enable is 1, else 0. For one hot multiplexers
	function gate(enable : std_logic; data : std_logic_vector) return std_logic_vector;

	-- An access by one of the masters
	type access_t is record
		-- one of these
		by_antic : std_logic;
		by_dma : std_logic;
		by_cpu : std_logic;
		by_sample : std_logic;

		addr : std_logic_vector(15 downto 0);
		place : memory_map_t;
		write_data : std_logic_vector(31 downto 0);
		write_enable : std_logic;
		write_enable_freezer : std_logic; -- also for a write that goes to the PBI instead
		width : std_logic_vector(2 downto 0); -- 32,16,8 bits
	end record;
	constant width_8 : std_logic_vector(2 downto 0) := "001";
	constant access_none : access_t := (place=>memory_map_none, addr=>(others=>'0'), write_data=>(others=>'0'), width=>width_8, others=>'0');

	-- Where all but the RAM banks is in SDRAM. From 0 there is RAM: the base 64K, then the banks. Those in internal_ram are not used.
	type sdram_layout_t is record
		basic : std_logic_vector(22 downto 0); -- 8K
		os : std_logic_vector(22 downto 0); -- 16K
		cart : std_logic_vector(22 downto 0);
		cart_bits : integer; -- it has 2**cart_bits bytes
		freezer_ram : std_logic_vector(22 downto 0); -- 128K
		freezer_rom : std_logic_vector(22 downto 0); -- 64K
		sample : std_logic_vector(22 downto 0); -- 64K
	end record;
	function sdram_layout(low_memory : integer) return sdram_layout_t;

	-- is this 16K bank above internal_ram?
	function bank_in_sdram(bank : std_logic_vector; internal_ram : integer) return std_logic;
END address_decoder_pkg;

PACKAGE BODY address_decoder_pkg IS
	function gate(enable : std_logic; data : std_logic_vector) return std_logic_vector is
		variable res : std_logic_vector(data'range);
	begin
		for i in data'range loop
			res(i) := data(i) and enable;
		end loop;
		return res;
	end gate;

	function sdram_layout(low_memory : integer) return sdram_layout_t is
		variable res : sdram_layout_t;
	begin
		case low_memory is
			when 0 => -- 8MB. RAM up to 40FFFF, 410000-47FFFF is free for the firmware
				res.freezer_ram := "100"&x"80000";
				res.freezer_rom := "100"&x"A0000";
				res.cart        := "101"&x"00000";
				res.cart_bits   := 21;
				res.basic       := "111"&x"00000";
				res.os          := "111"&x"04000";
				res.sample      := "111"&x"80000";
			when 1 => -- 1MB. RAM up to 01FFFF, no room for the sample RAM
				res.freezer_ram := "000"&x"20000";
				res.cart        := "000"&x"40000"; -- up to 067FFF
				res.cart_bits   := 18;
				res.basic       := "000"&x"68000";
				res.os          := "000"&x"6C000";
				res.freezer_rom := "000"&x"70000";
				res.sample      := (others=>'0');
			when others => -- 512K. RAM up to 01FFFF, no room for the freezer and the sample RAM
				res.cart        := "000"&x"20000"; -- up to 037FFF
				res.cart_bits   := 17;
				res.basic       := "000"&x"38000";
				res.os          := "000"&x"3C000";
				res.freezer_ram := (others=>'0');
				res.freezer_rom := (others=>'0');
				res.sample      := (others=>'0');
		end case;
		return res;
	end sdram_layout;

	function bank_in_sdram(bank : std_logic_vector; internal_ram : integer) return std_logic is
		variable size : integer := 16384;
		variable res : std_logic := '0';
	begin
		if (internal_ram=0) then
			return '1';
		end if;
		-- a power of 2, so any bit from there up
		for i in bank'reverse_range loop
			if (size >= internal_ram) then
				res := res or bank(i);
			else
				size := size*2;
			end if;
		end loop;
		return res;
	end bank_in_sdram;
END address_decoder_pkg;
