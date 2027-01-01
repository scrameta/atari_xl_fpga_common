---------------------------------------------------------------------------
-- (c) 2013-2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- PBI and cartridge only in their regions, see pbi_area: when does an access of the 6502 or ANTIC need a cycle on the
-- real bus? Without PBI_REGIONS only PBI_TAKEOVER counts.
LIBRARY ieee;
USE ieee.std_logic_1164.all;

ENTITY pbi_cycles IS
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	PBI_REGIONS : IN STD_LOGIC;
	PBI_TAKEOVER : IN STD_LOGIC;
	CPU_FREEZER_TAKE : IN STD_LOGIC; -- but not from the freezer. With PBI_REGIONS pbi_area knows
	ANTIC_FREEZER_TAKE : IN STD_LOGIC;
	PBI_WINDOW : IN STD_LOGIC; -- a bus cycle can start now
	PBI_RELEASE : IN STD_LOGIC; -- nothing answered
	PBI_REQUEST_COMPLETE : IN STD_LOGIC;

	PBI_BUS_8000 : IN STD_LOGIC; -- these may be external
	PBI_BUS_A000 : IN STD_LOGIC;
	PBI_BUS_D800 : IN STD_LOGIC;
	EMU_CART_ENABLE : IN STD_LOGIC;
	FREEZER_ACTIVE : IN STD_LOGIC;
	VBXE_SWITCH : IN STD_LOGIC;
	VBXE_REG_BASE : IN STD_LOGIC;

	CPU_ADDR : IN STD_LOGIC_VECTOR(15 downto 0);
	ANTIC_ADDR : IN STD_LOGIC_VECTOR(15 downto 0);
	ANTIC_FETCH : IN STD_LOGIC;

	-- from the arbiter
	PBI_CYCLE : IN STD_LOGIC; -- the access in progress is on the bus
	CPU_WAITING : IN STD_LOGIC; -- the access in progress is the 6502's
	CPU_READY : IN STD_LOGIC;
	ANTIC_READY : IN STD_LOGIC;

	CPU_TAKEOVER : OUT STD_LOGIC; -- the 6502's access is on the bus
	CPU_WAIT : OUT STD_LOGIC; -- but can't start yet
	ANTIC_TAKEOVER : OUT STD_LOGIC;
	ANTIC_START : OUT STD_LOGIC -- start the bus cycle for ANTIC, whatever the arbiter does
);
END pbi_cycles;

ARCHITECTURE vhdl OF pbi_cycles IS
	signal cpu_on_bus : std_logic;
	signal cpu_wanted : std_logic;
	signal cpu_done_next : std_logic; -- its bus cycle found nothing there, so now it is the core's
	signal cpu_done_reg : std_logic;

	signal antic_on_bus : std_logic;
	signal antic_start_int : std_logic;
	signal antic_end : std_logic;
	signal antic_cycle : std_logic;
	signal antic_bus_next : std_logic; -- a bus cycle for ANTIC is in progress
	signal antic_bus_reg : std_logic;
	signal antic_done_next : std_logic;
	signal antic_done_reg : std_logic;
BEGIN
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			cpu_done_reg <= '0';
			antic_bus_reg <= '0';
			antic_done_reg <= '0';
		elsif (CLK'event and CLK='1') then
			cpu_done_reg <= cpu_done_next;
			antic_bus_reg <= antic_bus_next;
			antic_done_reg <= antic_done_next;
		end if;
	end process;

	cpu_area : entity work.pbi_area
	port map (ADDR=>CPU_ADDR, BUS_8000=>PBI_BUS_8000, BUS_A000=>PBI_BUS_A000, BUS_D800=>PBI_BUS_D800,
		EMU_CART_ENABLE=>EMU_CART_ENABLE, FREEZER_ACTIVE=>FREEZER_ACTIVE, VBXE_SWITCH=>VBXE_SWITCH, VBXE_REG_BASE=>VBXE_REG_BASE,
		ON_BUS=>cpu_on_bus);
	antic_area : entity work.pbi_area
	port map (ADDR=>ANTIC_ADDR, BUS_8000=>PBI_BUS_8000, BUS_A000=>PBI_BUS_A000, BUS_D800=>PBI_BUS_D800,
		EMU_CART_ENABLE=>EMU_CART_ENABLE, FREEZER_ACTIVE=>FREEZER_ACTIVE, VBXE_SWITCH=>VBXE_SWITCH, VBXE_REG_BASE=>VBXE_REG_BASE,
		ON_BUS=>antic_on_bus);

	-- The 6502 waits here until a bus cycle can start, so the memory stays free for the others. After a bus cycle
	-- that nothing answered (or a write, which the core does too) the same access is done in the core.
	cpu_wanted <= PBI_REGIONS and cpu_on_bus and not(cpu_done_reg);
	CPU_WAIT <= cpu_wanted and not(PBI_WINDOW);
	CPU_TAKEOVER <= cpu_wanted when PBI_REGIONS='1' else PBI_TAKEOVER and not(CPU_FREEZER_TAKE);

	process(cpu_done_reg, PBI_REGIONS, CPU_WAITING, PBI_CYCLE, PBI_RELEASE, CPU_READY)
	begin
		cpu_done_next <= cpu_done_reg;
		if (PBI_REGIONS='0' or CPU_READY='1') then
			cpu_done_next <= '0';
		elsif (CPU_WAITING='1' and PBI_CYCLE='1' and PBI_RELEASE='1') then
			cpu_done_next <= '1';
		end if;
	end process;

	-- ANTIC can't wait for the next bus cycle. Its cycle starts at once, even when the memory is still busy with an
	-- access of the 6502 (faster than 1x) or DMA. The arbiter joins it when that is finished.
	antic_start_int <= PBI_REGIONS and ANTIC_FETCH and antic_on_bus and PBI_WINDOW and not(antic_bus_reg) and not(antic_done_reg)
		and not(PBI_CYCLE);
	antic_end <= antic_bus_reg and (PBI_RELEASE or PBI_REQUEST_COMPLETE);
	antic_cycle <= antic_start_int or (antic_bus_reg and not(antic_end));
	antic_bus_next <= antic_cycle;
	antic_done_next <= (antic_done_reg or (antic_bus_reg and PBI_RELEASE)) and not(ANTIC_READY) and PBI_REGIONS;
	ANTIC_TAKEOVER <= antic_cycle when PBI_REGIONS='1' else PBI_TAKEOVER and not(ANTIC_FREEZER_TAKE);
	ANTIC_START <= antic_start_int;
END vhdl;
