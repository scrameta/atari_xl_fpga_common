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

	-- the first 16K bank that is not in RAM but in SDRAM
	function first_sdram_bank(internal_ram : integer) return integer;
	function sdram_basic_base(low_memory : integer) return std_logic_vector; -- 22 downto 13
	function sdram_os_base(low_memory : integer) return std_logic_vector; -- 22 downto 14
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

	function first_sdram_bank(internal_ram : integer) return integer is
		variable bank : integer := 0;
		variable size : integer := 16384;
	begin
		while (size < internal_ram) loop
			size := size*2;
			bank := bank+1;
		end loop;
		return bank;
	end first_sdram_bank;

	function sdram_basic_base(low_memory : integer) return std_logic_vector is
	begin
		case low_memory is
			when 0 => return "1110000000"; -- $700000
			when 1 => return "0000110100"; -- $068000
			when others => return "0000011100"; -- $038000
		end case;
	end sdram_basic_base;

	function sdram_os_base(low_memory : integer) return std_logic_vector is
	begin
		case low_memory is
			when 0 => return "111000001"; -- $704000
			when 1 => return "000011011"; -- $06C000
			when others => return "000001111"; -- $03C000
		end case;
	end sdram_os_base;
END address_decoder_pkg;
