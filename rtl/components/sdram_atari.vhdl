---------------------------------------------------------------------------
-- (c) 2026 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use work.sdram_pkg.all;

-- All the SDRAM that atari800core_simple_sdram wants, for boards with one 32MB chip: 13 row bits, 9 column bits, 16 bit.
-- * the core's memory, 8MB in bank 0, through a cache
-- * with sample_port=1, PokeyMAX's sample RAM, 64KB in bank 1, on a port of its own
-- * with firmware_port=1, the same 8MB for the firmware, on a port of its own. Without the cache, but the cache knows what it writes
--
-- multiport=0 is sdram_statemachine instead: no cache and only the core's port, so the core needs sample_ram_port=0 and
-- firmware_sdram_port=0
ENTITY sdram_atari IS
GENERIC
(
	multiport : natural := 1;
	sample_port : natural range 0 to 1 := 1; -- 0 for a core without samples: less logic
	firmware_port : natural range 0 to 1 := 0; -- 1 with the core's firmware_sdram_port=1
	cache_bits : natural := 12;              -- 2**n bytes, see sdram_cache
	cache_registered : natural := 1          -- see sdram_cache
);
PORT
(
	CLK_SYSTEM : IN STD_LOGIC;
	CLK_SDRAM : IN STD_LOGIC;                -- twice CLK_SYSTEM, from the same PLL
	RESET_N : IN STD_LOGIC;

	-- the core
	DATA_IN : IN STD_LOGIC_VECTOR(31 downto 0);
	ADDRESS_IN : IN STD_LOGIC_VECTOR(22 downto 0);
	READ_EN : IN STD_LOGIC;
	WRITE_EN : IN STD_LOGIC;
	REQUEST : IN STD_LOGIC;
	BYTE_ACCESS : IN STD_LOGIC;
	WORD_ACCESS : IN STD_LOGIC;
	LONGWORD_ACCESS : IN STD_LOGIC;
	REFRESH : IN STD_LOGIC;
	COMPLETE : OUT STD_LOGIC;
	DATA_OUT : OUT STD_LOGIC_VECTOR(31 downto 0);

	-- its samples
	SAMPLE_RAM_REQUEST : IN STD_LOGIC;
	SAMPLE_RAM_WRITE_ENABLE : IN STD_LOGIC;
	SAMPLE_RAM_ADDR : IN STD_LOGIC_VECTOR(15 downto 0);
	SAMPLE_RAM_WRITE_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	SAMPLE_RAM_READY : OUT STD_LOGIC;
	SAMPLE_RAM_READ_DATA : OUT STD_LOGIC_VECTOR(7 downto 0);

	-- its firmware, as sdram_firmware_port
	FIRMWARE_SDRAM_REQUEST : IN STD_LOGIC := '0';
	FIRMWARE_SDRAM_WRITE_ENABLE : IN STD_LOGIC := '0';
	FIRMWARE_SDRAM_ADDR : IN STD_LOGIC_VECTOR(22 downto 0) := (others=>'0');
	FIRMWARE_SDRAM_WRITE_DATA : IN STD_LOGIC_VECTOR(31 downto 0) := (others=>'0');
	FIRMWARE_SDRAM_WIDTH : IN STD_LOGIC_VECTOR(2 downto 0) := "001";
	FIRMWARE_SDRAM_READY : OUT STD_LOGIC;
	FIRMWARE_SDRAM_READ_DATA : OUT STD_LOGIC_VECTOR(31 downto 0);

	reset_client_n : OUT STD_LOGIC;          -- the SDRAM is initialised

	SDRAM_ADDR : OUT STD_LOGIC_VECTOR(12 downto 0);
	SDRAM_DQ : INOUT STD_LOGIC_VECTOR(15 downto 0);
	SDRAM_BA0 : OUT STD_LOGIC;
	SDRAM_BA1 : OUT STD_LOGIC;
	SDRAM_CKE : OUT STD_LOGIC;
	SDRAM_CS_N : OUT STD_LOGIC;
	SDRAM_RAS_N : OUT STD_LOGIC;
	SDRAM_CAS_N : OUT STD_LOGIC;
	SDRAM_WE_N : OUT STD_LOGIC;
	SDRAM_ldqm : OUT STD_LOGIC;
	SDRAM_udqm : OUT STD_LOGIC
);
END sdram_atari;

ARCHITECTURE vhdl OF sdram_atari IS
	-- the cache, the samples, the firmware: the first ones go first
	constant ports : natural := 1+sample_port+firmware_port;
	signal req : sdram_request_array(0 to ports-1);
	signal rsp : sdram_response_array(0 to ports-1);
	signal forget : std_logic;
	signal forget_addr : std_logic_vector(22 downto 0);
BEGIN
	multiport_on : if multiport/=0 generate
		cache : entity work.sdram_cache
		GENERIC MAP
		(
			size_bits => cache_bits,
			base => "00",
			registered => cache_registered
		)
		PORT MAP
		(
			CLK => CLK_SYSTEM,
			RESET_N => RESET_N,
			DATA_IN => DATA_IN,
			ADDRESS_IN => ADDRESS_IN,
			READ_EN => READ_EN,
			WRITE_EN => WRITE_EN,
			REQUEST => REQUEST,
			BYTE_ACCESS => BYTE_ACCESS,
			WORD_ACCESS => WORD_ACCESS,
			LONGWORD_ACCESS => LONGWORD_ACCESS,
			COMPLETE => COMPLETE,
			DATA_OUT => DATA_OUT,
			FORGET => forget,
			FORGET_ADDR => forget_addr,
			REQ => req(0),
			RSP => rsp(0)
		);

		samples_on : if sample_port/=0 generate
			samples : entity work.sdram_byte_port
			GENERIC MAP
			(
				address_width => 16,
				base => "01"&"000"&x"00000"
			)
			PORT MAP
			(
				CLK => CLK_SYSTEM,
				RESET_N => RESET_N,
				REQUEST => SAMPLE_RAM_REQUEST,
				WRITE_ENABLE => SAMPLE_RAM_WRITE_ENABLE,
				ADDR => SAMPLE_RAM_ADDR,
				WRITE_DATA => SAMPLE_RAM_WRITE_DATA,
				READY => SAMPLE_RAM_READY,
				READ_DATA => SAMPLE_RAM_READ_DATA,
				REQ => req(1),
				RSP => rsp(1)
			);
		end generate;

		samples_off : if sample_port=0 generate
			SAMPLE_RAM_READY <= '0';
			SAMPLE_RAM_READ_DATA <= (others=>'0');
		end generate;

		firmware_on : if firmware_port/=0 generate
			firmware : entity work.sdram_firmware_port
			GENERIC MAP
			(
				base => "00"
			)
			PORT MAP
			(
				CLK => CLK_SYSTEM,
				RESET_N => RESET_N,
				REQUEST => FIRMWARE_SDRAM_REQUEST,
				WRITE_ENABLE => FIRMWARE_SDRAM_WRITE_ENABLE,
				ADDR => FIRMWARE_SDRAM_ADDR,
				WRITE_DATA => FIRMWARE_SDRAM_WRITE_DATA,
				WIDTH => FIRMWARE_SDRAM_WIDTH,
				READY => FIRMWARE_SDRAM_READY,
				READ_DATA => FIRMWARE_SDRAM_READ_DATA,
				FORGET => forget,
				FORGET_ADDR => forget_addr,
				REQ => req(ports-1),
				RSP => rsp(ports-1)
			);
		end generate;

		firmware_off : if firmware_port=0 generate
			forget <= '0';
			forget_addr <= (others=>'0');
			FIRMWARE_SDRAM_READY <= '0';
			FIRMWARE_SDRAM_READ_DATA <= (others=>'0');
		end generate;

		controller : entity work.sdram_multiport
		GENERIC MAP
		(
			ports => ports,
			row_width => 13,
			column_width => 9,
			fast_command => 0            -- 1 needs sdram_multiport.sdc
		)
		PORT MAP
		(
			CLK_SYSTEM => CLK_SYSTEM,
			CLK_SDRAM => CLK_SDRAM,
			RESET_N => RESET_N,
			REQ => req,
			RSP => rsp,
			REFRESH => REFRESH,
			READY => reset_client_n,
			SDRAM_ADDR => SDRAM_ADDR,
			SDRAM_DQ => SDRAM_DQ,
			SDRAM_BA0 => SDRAM_BA0,
			SDRAM_BA1 => SDRAM_BA1,
			SDRAM_CKE => SDRAM_CKE,
			SDRAM_CS_N => SDRAM_CS_N,
			SDRAM_RAS_N => SDRAM_RAS_N,
			SDRAM_CAS_N => SDRAM_CAS_N,
			SDRAM_WE_N => SDRAM_WE_N,
			SDRAM_ldqm => SDRAM_ldqm,
			SDRAM_udqm => SDRAM_udqm
		);
	end generate;

	multiport_off : if multiport=0 generate
		controller : entity work.sdram_statemachine
		GENERIC MAP
		(
			ADDRESS_WIDTH => 22,
			AP_BIT => 10,
			COLUMN_WIDTH => 8,
			ROW_WIDTH => 12
		)
		PORT MAP
		(
			CLK_SYSTEM => CLK_SYSTEM,
			CLK_SDRAM => CLK_SDRAM,
			RESET_N => RESET_N,
			READ_EN => READ_EN,
			WRITE_EN => WRITE_EN,
			REQUEST => REQUEST,
			BYTE_ACCESS => BYTE_ACCESS,
			WORD_ACCESS => WORD_ACCESS,
			LONGWORD_ACCESS => LONGWORD_ACCESS,
			REFRESH => REFRESH,
			ADDRESS_IN => ADDRESS_IN,
			DATA_IN => DATA_IN,
			COMPLETE => COMPLETE,
			DATA_OUT => DATA_OUT,
			reset_client_n => reset_client_n,
			SDRAM_ADDR => SDRAM_ADDR(11 downto 0),
			SDRAM_DQ => SDRAM_DQ,
			SDRAM_BA0 => SDRAM_BA0,
			SDRAM_BA1 => SDRAM_BA1,
			SDRAM_CKE => SDRAM_CKE,
			SDRAM_CS_N => SDRAM_CS_N,
			SDRAM_RAS_N => SDRAM_RAS_N,
			SDRAM_CAS_N => SDRAM_CAS_N,
			SDRAM_WE_N => SDRAM_WE_N,
			SDRAM_ldqm => SDRAM_ldqm,
			SDRAM_udqm => SDRAM_udqm
		);
		SDRAM_ADDR(12) <= '0';
		SAMPLE_RAM_READY <= '0';
		SAMPLE_RAM_READ_DATA <= (others=>'0');
		FIRMWARE_SDRAM_READY <= '0';
		FIRMWARE_SDRAM_READ_DATA <= (others=>'0');
	end generate;
END vhdl;
