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

-- VBXE's 512KB in SDRAM, for atari800core with vbxe_split_memory=1. Each of the three has its own port, or shares one:
-- * display: read ahead, see vbxe_sdram_display. It has to be in time for the beam, so give it a port before the others
-- * MEMAC, the accesses of the 6502 and ANTIC: straight to the SDRAM. Use sdram_share to put it on the Atari's port
-- * blitter: through a 4KB cache. It can use the last port
--
-- The memory is in banks 2 and 3 (single_bank=0), the first 1KB in bank 2, the next in bank 3 and so on. So a stream finds
-- its next row open or opening, and two that are in different banks don't close each other's rows.
-- With single_bank=1 all 512KB stays in bank 3, leaving banks 1 and 2 free for 65816 fast RAM without bank conflicts.
--
-- MEMAC's writes are seen by the blitter, and the blitter's by MEMAC, but the last few of the blitter's may still wait for
-- their turn: they are done before the SDRAM is free, not before the next access of the 6502.
ENTITY vbxe_sdram IS
GENERIC
(
	single_bank : integer := 0 -- 0: interleave banks 2 and 3; 1: bank 3 only (512KB)
);
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	-- to atari800core, see there
	DISPLAY_REQUEST : IN STD_LOGIC;
	DISPLAY_STREAM : IN STD_LOGIC_VECTOR(1 downto 0);
	DISPLAY_ADDR : IN STD_LOGIC_VECTOR(18 downto 0);
	DISPLAY_COMPLETE : OUT STD_LOGIC;
	DISPLAY_DATA : OUT STD_LOGIC_VECTOR(7 downto 0);
	OVERLAY_NEXT : IN STD_LOGIC_VECTOR(18 downto 0);
	XDL_NEXT : IN STD_LOGIC_VECTOR(18 downto 0);
	MAP_NEXT : IN STD_LOGIC_VECTOR(18 downto 0);
	READ_AHEAD : IN STD_LOGIC_VECTOR(2 downto 0);
	DROP : IN STD_LOGIC_VECTOR(2 downto 0);

	MEMAC_REQUEST : IN STD_LOGIC;
	MEMAC_WRITE_ENABLE : IN STD_LOGIC;
	MEMAC_ADDR : IN STD_LOGIC_VECTOR(18 downto 0);
	MEMAC_WRITE_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	MEMAC_COMPLETE : OUT STD_LOGIC;
	MEMAC_READ_DATA : OUT STD_LOGIC_VECTOR(7 downto 0);

	BLITTER_REQUEST : IN STD_LOGIC;
	BLITTER_WRITE_ENABLE : IN STD_LOGIC;
	BLITTER_ADDR : IN STD_LOGIC_VECTOR(18 downto 0);
	BLITTER_WRITE_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	BLITTER_COMPLETE : OUT STD_LOGIC;
	BLITTER_READ_DATA : OUT STD_LOGIC_VECTOR(7 downto 0);

	-- to sdram_multiport
	DISPLAY_REQ : OUT sdram_request_t;
	DISPLAY_RSP : IN sdram_response_t;
	MEMAC_REQ : OUT sdram_request_t;
	MEMAC_RSP : IN sdram_response_t;
	BLITTER_REQ : OUT sdram_request_t;
	BLITTER_RSP : IN sdram_response_t
);
END vbxe_sdram;

ARCHITECTURE vhdl OF vbxe_sdram IS
	signal display_plain, memac_plain, blitter_plain : sdram_request_t;
	signal memac_ready : std_logic;
	signal memac_written : std_logic;
	signal memac_line : std_logic_vector(22 downto 0);

	signal blitter_address : std_logic_vector(22 downto 0);
	signal blitter_line : std_logic_vector(18 downto 0);  -- what the cache asks for, not mixed
	signal blitter_data_in, blitter_data_out : std_logic_vector(31 downto 0);
	signal blitter_read_enable, blitter_write_now : std_logic;

	-- a byte address of VBXE to where that is in the SDRAM. For 9 column bits: 1KB rows
	function place(a : std_logic_vector(18 downto 2)) return std_logic_vector is
		variable r : std_logic_vector(24 downto 2);
	begin
		if (single_bank = 1) then
			r := "11"&"0000"&a(18 downto 10)&a(9 downto 2);
		else
			r := '1'&a(10)&"00000"&a(18 downto 11)&a(9 downto 2);
		end if;
		return r;
	end;

	-- Which line of the blitter's cache. Source and destination are often a multiple of 4KB apart, and would then always need
	-- the same line, so the high bits change it. Done twice this gives the address again
	function mix(a : std_logic_vector(18 downto 0)) return std_logic_vector is
		variable r : std_logic_vector(18 downto 0);
	begin
		r := a(18 downto 12)&(a(11 downto 5) xor a(18 downto 12))&a(4 downto 0);
		return r;
	end;
BEGIN
	display : entity work.vbxe_sdram_display
	PORT MAP
	(
		CLK => CLK,
		RESET_N => RESET_N,
		REQUEST => DISPLAY_REQUEST,
		STREAM => DISPLAY_STREAM,
		ADDR => DISPLAY_ADDR,
		COMPLETE => DISPLAY_COMPLETE,
		DATA => DISPLAY_DATA,
		OVERLAY_NEXT => OVERLAY_NEXT,
		XDL_NEXT => XDL_NEXT,
		MAP_NEXT => MAP_NEXT,
		READ_AHEAD => READ_AHEAD,
		DROP => DROP,
		REQ => display_plain,
		RSP => DISPLAY_RSP
	);

	memac : entity work.sdram_byte_port
	GENERIC MAP
	(
		address_width => 19
	)
	PORT MAP
	(
		CLK => CLK,
		RESET_N => RESET_N,
		REQUEST => MEMAC_REQUEST,
		WRITE_ENABLE => MEMAC_WRITE_ENABLE,
		ADDR => MEMAC_ADDR,
		WRITE_DATA => MEMAC_WRITE_DATA,
		READY => memac_ready,
		READ_DATA => MEMAC_READ_DATA,
		REQ => memac_plain,
		RSP => MEMAC_RSP
	);

	MEMAC_COMPLETE <= memac_ready;
	memac_written <= memac_ready and MEMAC_WRITE_ENABLE;
	memac_line <= "0000"&mix(MEMAC_ADDR);

	blitter_address <= "0000"&mix(BLITTER_ADDR);
	blitter_data_in <= x"000000"&BLITTER_WRITE_DATA;
	blitter_read_enable <= BLITTER_REQUEST and not(BLITTER_WRITE_ENABLE);
	blitter_write_now <= BLITTER_REQUEST and BLITTER_WRITE_ENABLE;

	blitter_cache : entity work.sdram_cache
	GENERIC MAP
	(
		size_bits => 12
	)
	PORT MAP
	(
		CLK => CLK,
		RESET_N => RESET_N,
		DATA_IN => blitter_data_in,
		ADDRESS_IN => blitter_address,
		READ_EN => blitter_read_enable,
		WRITE_EN => blitter_write_now,
		REQUEST => BLITTER_REQUEST,
		BYTE_ACCESS => '1',
		WORD_ACCESS => '0',
		LONGWORD_ACCESS => '0',
		COMPLETE => BLITTER_COMPLETE,
		DATA_OUT => blitter_data_out,
		FORGET => memac_written,
		FORGET_ADDR => memac_line,
		REQ => blitter_plain,
		RSP => BLITTER_RSP
	);

	BLITTER_READ_DATA <= blitter_data_out(7 downto 0);

	-- where it is in the SDRAM
	blitter_line <= mix(blitter_plain.addr(18 downto 2)&"00");

	process(display_plain,memac_plain,blitter_plain,blitter_line)
	begin
		DISPLAY_REQ <= display_plain;
		DISPLAY_REQ.addr <= place(display_plain.addr(18 downto 2));
		MEMAC_REQ <= memac_plain;
		MEMAC_REQ.addr <= place(memac_plain.addr(18 downto 2));
		BLITTER_REQ <= blitter_plain;
		BLITTER_REQ.addr <= place(blitter_line(18 downto 2));
	end process;
END vhdl;
