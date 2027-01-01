-- One decoder with its masters and devices. The new one together with memory_masters, as the old one did that work too. The devices answer with data made from the address, after a delay made from the
-- address, so two sides agree if their decoders ask for the same.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.tb_pkg.all;
use work.firmware_address_pkg.all;

entity side is
  generic (is_old : boolean; low_memory, system, internal_ram, covox, ram_address_width : integer);
  port (
    clk, reset_n : in std_logic;
    settings : in settings_t;
    bundle : in bundle_t; -- accesses to do
    go : in std_logic;
    done : out std_logic;
    result : out result_t;
    hide : out std_logic);
end side;

architecture tb of side is
  signal CPU_ADDR : STD_LOGIC_VECTOR(15 DOWNTO 0);
  signal CPU_FETCH : std_logic;
  signal CPU_WRITE_N : STD_LOGIC;
  signal CPU_WRITE_DATA : std_logic_vector(7 downto 0);
  signal ANTIC_ADDR : STD_LOGIC_VECTOR(15 DOWNTO 0);
  signal ANTIC_FETCH : STD_LOGIC;
  signal DMA_ADDR : std_logic_vector(23 downto 0);
  signal DMA_FETCH : std_logic;
  signal DMA_READ_ENABLE : std_logic;
  signal DMA_32BIT_WRITE_ENABLE : std_logic;
  signal DMA_16BIT_WRITE_ENABLE : std_logic;
  signal DMA_8BIT_WRITE_ENABLE : std_logic;
  signal DMA_WRITE_DATA : std_logic_vector(31 downto 0);
  signal SAMPLE_RAM_REQUEST : std_logic;
  signal SAMPLE_RAM_URGENT : std_logic;
  signal SAMPLE_RAM_WRITE_ENABLE : std_logic;
  signal SAMPLE_RAM_ADDR : std_logic_vector(15 downto 0);
  signal SAMPLE_RAM_WRITE_DATA : std_logic_vector(7 downto 0);
  signal SAMPLE_RAM_READY : std_logic;
  signal VBXE_DATA : std_logic_vector(7 downto 0);
  signal CACHE_VBXE_DATA : std_logic_vector(7 downto 0);
  signal VBXE_WRITE_ENABLE : std_logic;
  signal VBXE_SOFT_RESET : std_logic;
  signal VBXE_HIDE : std_logic;
  signal memac_address : std_logic_vector(15 downto 0);
  signal memac_write_enable : std_logic;
  signal memac_cpu_access : std_logic;
  signal memac_antic_access : std_logic;
  signal memac_check : std_logic;
  signal memac_data_write : std_logic_vector(7 downto 0);
  signal memac_data_read : std_logic_vector(7 downto 0);
  signal memac_request : std_logic;
  signal memac_request_complete : std_logic;
  signal ROM_DATA : STD_LOGIC_VECTOR(7 downto 0);
  signal GTIA_DATA : STD_LOGIC_VECTOR(7 downto 0);
  signal CACHE_GTIA_DATA : STD_LOGIC_VECTOR(7 downto 0);
  signal POKEY_DATA : STD_LOGIC_VECTOR(7 downto 0);
  signal CACHE_POKEY_DATA : STD_LOGIC_VECTOR(7 downto 0);
  signal ANTIC_DATA : STD_LOGIC_VECTOR(7 downto 0);
  signal CACHE_ANTIC_DATA : STD_LOGIC_VECTOR(7 downto 0);
  signal PIA_DATA : STD_LOGIC_VECTOR(7 downto 0);
  signal RAM_DATA : STD_LOGIC_VECTOR(15 downto 0);
  signal PBI_DATA : std_logic_Vector(7 downto 0);
  signal PBI_RELEASE : std_logic;
  signal PBI_WINDOW : std_logic;
  signal RAM_REQUEST_COMPLETE : STD_LOGIC;
  signal ROM_REQUEST_COMPLETE : STD_LOGIC;
  signal PBI_REQUEST_COMPLETE : STD_LOGIC;
  signal POKEY_REQUEST_COMPLETE : STD_LOGIC;
  signal MEMORY_DATA : STD_LOGIC_VECTOR(7 downto 0);
  signal dma_data, sdram_wdata : std_logic_vector(31 downto 0);
  signal ram_wdata : std_logic_vector(15 downto 0);
  signal rom_wdata : std_logic_vector(7 downto 0);
  signal ram_width_16 : std_logic;
  signal atari_writes : std_logic;
  signal MEMORY_READY_ANTIC : STD_LOGIC;
  signal MEMORY_READY_DMA : STD_LOGIC;
  signal MEMORY_READY_CPU : std_logic;
  signal GTIA_WR_ENABLE : STD_LOGIC;
  signal ANTIC_WR_ENABLE : STD_LOGIC;
  signal PIA_WR_ENABLE : STD_LOGIC;
  signal PIA_RD_ENABLE : STD_LOGIC;
  signal RAM_WR_ENABLE : STD_LOGIC;
  signal ROM_WR_ENABLE : STD_LOGIC;
  signal PBI_WR_ENABLE : STD_LOGIC;
  signal ROM_ADDR : STD_LOGIC_VECTOR(21 downto 0);
  signal PBI_ADDR : std_logic_vector(15 downto 0);
  signal PBI_BUS_ADDR : std_logic_vector(15 downto 0);
  signal PBI_CPU_WAIT : std_logic;
  signal RAM_REQUEST : std_logic;
  signal ROM_REQUEST : std_logic;
  signal PBI_REQUEST : std_logic;
  signal POKEY_REQUEST : std_logic;
  signal POKEY_ADDR : std_logic_vector(7 downto 0);
  signal POKEY_WRITE_N : std_logic;
  signal CART_TRIG3_OUT : std_logic;
  signal WIDTH_8bit_ACCESS : std_logic;
  signal WIDTH_16bit_ACCESS : std_logic;
  signal WIDTH_32bit_ACCESS : std_logic;
  signal SDRAM_ADDR : std_logic_vector(22 downto 0);
  signal SDRAM_READ_EN : std_logic;
  signal SDRAM_WRITE_EN : std_logic;
  signal SDRAM_REQUEST : std_logic;
  signal SDRAM_REQUEST_COMPLETE : std_logic;
  signal SDRAM_DATA : std_logic_vector(31 downto 0);
  signal WRITE_DATA : std_logic_vector(7 downto 0);
  signal freezer_state_out : std_logic_vector(2 downto 0);
  signal state_reg_out : std_logic_vector(1 downto 0);
  signal ram_addr : std_logic_vector(20 downto 0) := (others=>'0');
  signal ram_addr_19 : std_logic_vector(18 downto 0);
  signal now_clock : integer := 0; -- since go
  signal res : result_t := result_none;
  signal busy : std_logic_vector(3 downto 0) := "0000"; -- sample, cpu, dma, antic
  signal go_reg : std_logic := '0';
  signal left_ram, left_rom, left_sdram, left_pokey, left_memac, left_pbi : integer := 0;
  signal pbi_answers : std_logic := '0';
  signal memac_hit : std_logic;
  signal takeover : std_logic;
  signal halt : std_logic := '0'; -- changes in the middle of the accesses
  signal covox_switch : std_logic;
  signal first_clock_ready, ram_wanted, rom_wanted, sdram_wanted : std_logic;
  signal released : std_logic := '0'; -- nothing there, so the same access comes again without takeover
  signal antic_seen, cpu_seen, dma_seen, sample_seen : std_logic;
  alias s : settings_t is settings;
begin
  old_one : if is_old generate
    dut : entity work.address_decoder_old
    generic map (low_memory=>low_memory, system=>system, internal_ram=>internal_ram, covox=>covox)
    port map (CLK=>clk, reset_n=>reset_n, RAM_ADDR=>ram_addr_19,
      CPU_ADDR=>CPU_ADDR, CPU_FETCH=>CPU_FETCH, CPU_WRITE_N=>CPU_WRITE_N, CPU_WRITE_DATA=>CPU_WRITE_DATA,
      ANTIC_ADDR=>ANTIC_ADDR, ANTIC_FETCH=>ANTIC_FETCH, DMA_ADDR=>DMA_ADDR, DMA_FETCH=>DMA_FETCH,
      DMA_READ_ENABLE=>DMA_READ_ENABLE, DMA_32BIT_WRITE_ENABLE=>DMA_32BIT_WRITE_ENABLE,
      DMA_16BIT_WRITE_ENABLE=>DMA_16BIT_WRITE_ENABLE, DMA_8BIT_WRITE_ENABLE=>DMA_8BIT_WRITE_ENABLE,
      DMA_WRITE_DATA=>DMA_WRITE_DATA, SAMPLE_RAM_REQUEST=>SAMPLE_RAM_REQUEST, SAMPLE_RAM_URGENT=>SAMPLE_RAM_URGENT,
      SAMPLE_RAM_WRITE_ENABLE=>SAMPLE_RAM_WRITE_ENABLE, SAMPLE_RAM_ADDR=>SAMPLE_RAM_ADDR,
      SAMPLE_RAM_WRITE_DATA=>SAMPLE_RAM_WRITE_DATA, SAMPLE_RAM_READY=>SAMPLE_RAM_READY, VBXE_SWITCH=>s.vbxe_switch,
      VBXE_REG_BASE=>s.vbxe_reg_base, VBXE_DATA=>VBXE_DATA, CACHE_VBXE_DATA=>CACHE_VBXE_DATA,
      VBXE_WRITE_ENABLE=>VBXE_WRITE_ENABLE, VBXE_SOFT_RESET=>VBXE_SOFT_RESET, HALT=>halt, VBXE_HIDE=>VBXE_HIDE,
      memac_address=>memac_address, memac_write_enable=>memac_write_enable, memac_cpu_access=>memac_cpu_access,
      memac_antic_access=>memac_antic_access, memac_check=>memac_check, memac_data_write=>memac_data_write,
      memac_data_read=>memac_data_read, memac_request=>memac_request, memac_request_complete=>memac_request_complete,
      ROM_DATA=>ROM_DATA, GTIA_DATA=>GTIA_DATA, CACHE_GTIA_DATA=>CACHE_GTIA_DATA, POKEY_DATA=>POKEY_DATA,
      CACHE_POKEY_DATA=>CACHE_POKEY_DATA, ANTIC_DATA=>ANTIC_DATA, CACHE_ANTIC_DATA=>CACHE_ANTIC_DATA, PIA_DATA=>PIA_DATA,
      RAM_DATA=>RAM_DATA, PBI_DATA=>PBI_DATA, PBI_TAKEOVER=>takeover, PBI_RELEASE=>PBI_RELEASE,
      PBI_REGIONS=>s.pbi_regions, PBI_WINDOW=>PBI_WINDOW, PBI_BUS_8000=>s.pbi_bus_8000, PBI_BUS_A000=>s.pbi_bus_a000,
      PBI_BUS_D800=>s.pbi_bus_d800, RAM_REQUEST_COMPLETE=>RAM_REQUEST_COMPLETE, ROM_REQUEST_COMPLETE=>ROM_REQUEST_COMPLETE,
      PBI_REQUEST_COMPLETE=>PBI_REQUEST_COMPLETE, POKEY_REQUEST_COMPLETE=>POKEY_REQUEST_COMPLETE,
      COVOX_SWITCH=>s.covox_switch, PORTB=>s.portb, rom_in_ram=>s.rom_in_ram, atari800mode=>s.atari800mode,
      cart_select=>s.cart_select, ram_select=>s.ram_select, CART_RD5=>s.cart_rd5, PBI_MPD_N=>s.pbi_mpd_n,
      MEMORY_DATA=>dma_data, MEMORY_READY_ANTIC=>MEMORY_READY_ANTIC, MEMORY_READY_DMA=>MEMORY_READY_DMA,
      MEMORY_READY_CPU=>MEMORY_READY_CPU, GTIA_WR_ENABLE=>GTIA_WR_ENABLE, ANTIC_WR_ENABLE=>ANTIC_WR_ENABLE,
      PIA_WR_ENABLE=>PIA_WR_ENABLE, PIA_RD_ENABLE=>PIA_RD_ENABLE, RAM_WR_ENABLE=>RAM_WR_ENABLE,
      ROM_WR_ENABLE=>ROM_WR_ENABLE, PBI_WR_ENABLE=>PBI_WR_ENABLE, ROM_ADDR=>ROM_ADDR, PBI_ADDR=>PBI_ADDR,
      PBI_BUS_ADDR=>PBI_BUS_ADDR, PBI_CPU_WAIT=>PBI_CPU_WAIT, RAM_REQUEST=>RAM_REQUEST, ROM_REQUEST=>ROM_REQUEST,
      PBI_REQUEST=>PBI_REQUEST, POKEY_REQUEST=>POKEY_REQUEST, POKEY_ADDR=>POKEY_ADDR, POKEY_WRITE_N=>POKEY_WRITE_N,
      CART_TRIG3_OUT=>CART_TRIG3_OUT, WIDTH_8bit_ACCESS=>WIDTH_8bit_ACCESS, WIDTH_16bit_ACCESS=>WIDTH_16bit_ACCESS,
      WIDTH_32bit_ACCESS=>WIDTH_32bit_ACCESS, SDRAM_ADDR=>SDRAM_ADDR, SDRAM_READ_EN=>SDRAM_READ_EN,
      SDRAM_WRITE_EN=>SDRAM_WRITE_EN, SDRAM_REQUEST=>SDRAM_REQUEST, SDRAM_REQUEST_COMPLETE=>SDRAM_REQUEST_COMPLETE,
      SDRAM_DATA=>SDRAM_DATA, WRITE_DATA=>sdram_wdata, freezer_enable=>s.freezer_enable, freezer_activate=>s.freezer_activate,
      freezer_state_out=>freezer_state_out, state_reg_out=>state_reg_out);
    ram_wdata <= sdram_wdata(15 downto 0);
    rom_wdata <= sdram_wdata(7 downto 0);
    WRITE_DATA <= sdram_wdata(7 downto 0);
    MEMORY_DATA <= dma_data(7 downto 0);
    ram_width_16 <= WIDTH_16bit_ACCESS;
    atari_writes <= SDRAM_WRITE_EN;
    -- its RAM_ADDR stops at 512K, but the same address is on SDRAM_ADDR
    ram_addr(18 downto 0) <= ram_addr_19;
    above_512k : if ram_address_width=21 generate
      ram_addr(20 downto 19) <= SDRAM_ADDR(20 downto 19);
    end generate;
  end generate;
  covox_switch <= s.covox_switch when covox=1 else '0';
  new_one : if not is_old generate
    signal a_dma_addr : std_logic_vector(15 downto 0);
    signal a_wdata, a_data, a_cache, a_dma_wdata : std_logic_vector(7 downto 0);
    signal a_ram_addr : std_logic_vector(ram_address_width-1 downto 0);
    signal a_rom_addr : std_logic_vector(21 downto 0);
    signal a_sdram_addr : std_logic_vector(22 downto 0);
    signal a_dma_fetch, a_dma_write, a_dma_ready, a_ram_request, a_ram_write, a_ram_complete, a_rom_request, a_rom_write, a_rom_complete,
      a_sdram_request, a_sdram_write, a_sdram_complete : std_logic;
    signal window : firmware_address_t;
    signal width : std_logic_vector(2 downto 0);
  begin
    window <= zpu_address(DMA_ADDR);
    masters : entity work.memory_masters
    generic map (ram_address_width=>ram_address_width)
    port map (CLK=>clk, RESET_N=>reset_n, DMA_FETCH=>DMA_FETCH, DMA_ADDR=>window, DMA_READ_ENABLE=>DMA_READ_ENABLE,
      DMA_32BIT_WRITE_ENABLE=>DMA_32BIT_WRITE_ENABLE, DMA_16BIT_WRITE_ENABLE=>DMA_16BIT_WRITE_ENABLE, DMA_8BIT_WRITE_ENABLE=>DMA_8BIT_WRITE_ENABLE,
      DMA_WRITE_DATA=>DMA_WRITE_DATA, MEMORY_READY_DMA=>MEMORY_READY_DMA, DMA_MEMORY_DATA=>dma_data,
      ATARI_WRITE_DATA=>a_wdata, ATARI_SDRAM_REQUEST=>a_sdram_request, ATARI_SDRAM_WRITE_ENABLE=>a_sdram_write, ATARI_SDRAM_ADDR=>a_sdram_addr,
      ATARI_SDRAM_COMPLETE=>a_sdram_complete, ATARI_RAM_REQUEST=>a_ram_request, ATARI_RAM_WRITE_ENABLE=>a_ram_write, ATARI_RAM_ADDR=>a_ram_addr,
      ATARI_RAM_COMPLETE=>a_ram_complete, ATARI_ROM_REQUEST=>a_rom_request, ATARI_ROM_WRITE_ENABLE=>a_rom_write, ATARI_ROM_ADDR=>a_rom_addr,
      ATARI_ROM_COMPLETE=>a_rom_complete, ATARI_DMA_FETCH=>a_dma_fetch, ATARI_DMA_ADDR=>a_dma_addr, ATARI_DMA_WRITE_ENABLE=>a_dma_write,
      ATARI_DMA_WRITE_DATA=>a_dma_wdata, ATARI_DMA_READY=>a_dma_ready, ATARI_DATA=>a_data, ATARI_CACHE_DATA=>a_cache,
      SDRAM_REQUEST=>SDRAM_REQUEST, SDRAM_REQUEST_COMPLETE=>SDRAM_REQUEST_COMPLETE, SDRAM_READ_ENABLE=>SDRAM_READ_EN, SDRAM_WRITE_ENABLE=>SDRAM_WRITE_EN,
      SDRAM_ADDR=>SDRAM_ADDR, SDRAM_WRITE_DATA=>sdram_wdata, SDRAM_WIDTH=>width, SDRAM_DATA=>SDRAM_DATA,
      RAM_REQUEST=>RAM_REQUEST, RAM_REQUEST_COMPLETE=>RAM_REQUEST_COMPLETE, RAM_WRITE_ENABLE=>RAM_WR_ENABLE, RAM_ADDR=>ram_addr(ram_address_width-1 downto 0),
      RAM_WRITE_DATA=>ram_wdata, RAM_WIDTH_16BIT=>ram_width_16, RAM_DATA=>RAM_DATA,
      ROM_REQUEST=>ROM_REQUEST, ROM_REQUEST_COMPLETE=>ROM_REQUEST_COMPLETE, ROM_WRITE_ENABLE=>ROM_WR_ENABLE, ROM_ADDR=>ROM_ADDR, ROM_WRITE_DATA=>rom_wdata,
      ROM_DATA=>ROM_DATA);
    (WIDTH_32bit_ACCESS, WIDTH_16bit_ACCESS, WIDTH_8bit_ACCESS) <= width;
    WRITE_DATA <= a_wdata;
    MEMORY_DATA <= a_data;
    atari_writes <= a_sdram_write;

    -- it must not ask a memory and be ready without waiting for it
    -- (a memory can be ready from before, if a release for ANTIC's bus cycle ended the 6502's access too early. Both do that)
    process(clk)
    begin
      if rising_edge(clk) then
        assert (MEMORY_READY_CPU or MEMORY_READY_ANTIC or a_dma_ready)='0' or ((a_ram_request='0' or a_ram_complete='1') and (a_rom_request='0' or a_rom_complete='1')
          and (a_sdram_request='0' or a_sdram_complete='1')) report "request without waiting for it" severity error;
      end if;
    end process;

    dut : entity work.address_decoder
    generic map (low_memory=>low_memory, system=>system, internal_ram=>internal_ram, ram_address_width=>ram_address_width)
    port map (CLK=>clk, reset_n=>reset_n, RAM_ADDR=>a_ram_addr,
      CPU_ADDR=>CPU_ADDR, CPU_FETCH=>CPU_FETCH, CPU_WRITE_N=>CPU_WRITE_N, CPU_WRITE_DATA=>CPU_WRITE_DATA,
      ANTIC_ADDR=>ANTIC_ADDR, ANTIC_FETCH=>ANTIC_FETCH, DMA_ADDR=>a_dma_addr, DMA_FETCH=>a_dma_fetch,
      DMA_WRITE_ENABLE=>a_dma_write, DMA_WRITE_DATA=>a_dma_wdata, SAMPLE_RAM_REQUEST=>SAMPLE_RAM_REQUEST, SAMPLE_RAM_URGENT=>SAMPLE_RAM_URGENT,
      SAMPLE_RAM_WRITE_ENABLE=>SAMPLE_RAM_WRITE_ENABLE, SAMPLE_RAM_ADDR=>SAMPLE_RAM_ADDR,
      SAMPLE_RAM_WRITE_DATA=>SAMPLE_RAM_WRITE_DATA, SAMPLE_RAM_READY=>SAMPLE_RAM_READY, VBXE_SWITCH=>s.vbxe_switch,
      VBXE_REG_BASE=>s.vbxe_reg_base, VBXE_DATA=>VBXE_DATA, CACHE_VBXE_DATA=>CACHE_VBXE_DATA,
      VBXE_WRITE_ENABLE=>VBXE_WRITE_ENABLE, VBXE_SOFT_RESET=>VBXE_SOFT_RESET, HALT=>halt, VBXE_HIDE=>VBXE_HIDE,
      memac_address=>memac_address, memac_write_enable=>memac_write_enable, memac_cpu_access=>memac_cpu_access,
      memac_antic_access=>memac_antic_access, memac_check=>memac_check, memac_data_write=>memac_data_write,
      memac_data_read=>memac_data_read, memac_request=>memac_request, memac_request_complete=>memac_request_complete,
      ROM_DATA=>ROM_DATA, GTIA_DATA=>GTIA_DATA, CACHE_GTIA_DATA=>CACHE_GTIA_DATA, POKEY_DATA=>POKEY_DATA,
      CACHE_POKEY_DATA=>CACHE_POKEY_DATA, ANTIC_DATA=>ANTIC_DATA, CACHE_ANTIC_DATA=>CACHE_ANTIC_DATA, PIA_DATA=>PIA_DATA,
      RAM_DATA=>RAM_DATA(7 downto 0), PBI_DATA=>PBI_DATA, PBI_TAKEOVER=>takeover, PBI_RELEASE=>PBI_RELEASE,
      PBI_REGIONS=>s.pbi_regions, PBI_WINDOW=>PBI_WINDOW, PBI_BUS_8000=>s.pbi_bus_8000, PBI_BUS_A000=>s.pbi_bus_a000,
      PBI_BUS_D800=>s.pbi_bus_d800, RAM_REQUEST_COMPLETE=>a_ram_complete, ROM_REQUEST_COMPLETE=>a_rom_complete,
      PBI_REQUEST_COMPLETE=>PBI_REQUEST_COMPLETE, POKEY_REQUEST_COMPLETE=>POKEY_REQUEST_COMPLETE,
      COVOX_SWITCH=>covox_switch, PORTB=>s.portb, rom_in_ram=>s.rom_in_ram, atari800mode=>s.atari800mode,
      cart_select=>s.cart_select, ram_select=>s.ram_select, CART_RD5=>s.cart_rd5, PBI_MPD_N=>s.pbi_mpd_n,
      MEMORY_DATA=>a_data, MEMORY_CACHE_DATA=>a_cache, MEMORY_READY_ANTIC=>MEMORY_READY_ANTIC, MEMORY_READY_DMA=>a_dma_ready,
      MEMORY_READY_CPU=>MEMORY_READY_CPU, GTIA_WR_ENABLE=>GTIA_WR_ENABLE, ANTIC_WR_ENABLE=>ANTIC_WR_ENABLE,
      PIA_WR_ENABLE=>PIA_WR_ENABLE, PIA_RD_ENABLE=>PIA_RD_ENABLE, RAM_WR_ENABLE=>a_ram_write,
      ROM_WR_ENABLE=>a_rom_write, PBI_WR_ENABLE=>PBI_WR_ENABLE, ROM_ADDR=>a_rom_addr, PBI_ADDR=>PBI_ADDR,
      PBI_BUS_ADDR=>PBI_BUS_ADDR, PBI_CPU_WAIT=>PBI_CPU_WAIT, RAM_REQUEST=>a_ram_request, ROM_REQUEST=>a_rom_request,
      PBI_REQUEST=>PBI_REQUEST, POKEY_REQUEST=>POKEY_REQUEST, POKEY_ADDR=>POKEY_ADDR, POKEY_WRITE_N=>POKEY_WRITE_N,
      CART_TRIG3_OUT=>CART_TRIG3_OUT, SDRAM_ADDR=>a_sdram_addr,
      SDRAM_WRITE_EN=>a_sdram_write, SDRAM_REQUEST=>a_sdram_request, SDRAM_REQUEST_COMPLETE=>a_sdram_complete,
      SDRAM_DATA=>SDRAM_DATA(7 downto 0), WRITE_DATA=>a_wdata, freezer_enable=>s.freezer_enable, freezer_activate=>s.freezer_activate,
      freezer_state_out=>freezer_state_out, state_reg_out=>state_reg_out);
  end generate;

  antic_seen <= busy(0) when now_clock >= bundle.antic_delay else '0';
  dma_seen <= busy(1) when now_clock >= bundle.dma_delay else '0';
  cpu_seen <= busy(2) when now_clock >= bundle.cpu_delay else '0';
  sample_seen <= busy(3) when now_clock >= bundle.sample_delay else '0';

  ANTIC_FETCH <= antic_seen;
  ANTIC_ADDR <= bundle.antic_addr;
  DMA_FETCH <= dma_seen;
  DMA_ADDR <= bundle.dma_addr;
  DMA_READ_ENABLE <= not bundle.dma_write;
  DMA_32BIT_WRITE_ENABLE <= bundle.dma_width(2);
  DMA_16BIT_WRITE_ENABLE <= bundle.dma_width(1);
  DMA_8BIT_WRITE_ENABLE <= bundle.dma_width(0);
  DMA_WRITE_DATA <= bundle.dma_data;
  CPU_FETCH <= cpu_seen;
  CPU_ADDR <= bundle.cpu_addr;
  CPU_WRITE_N <= not bundle.cpu_write;
  CPU_WRITE_DATA <= bundle.cpu_data;
  SAMPLE_RAM_REQUEST <= sample_seen;
  SAMPLE_RAM_URGENT <= sample_seen and bundle.sample_urgent;
  SAMPLE_RAM_WRITE_ENABLE <= bundle.sample_write;
  SAMPLE_RAM_ADDR <= bundle.sample_addr;
  SAMPLE_RAM_WRITE_DATA <= bundle.sample_data;

  -- chips answer at once
  GTIA_DATA <= PBI_ADDR(7 downto 0) xor x"1F";
  CACHE_GTIA_DATA <= PBI_ADDR(7 downto 0) xor x"2E";
  CACHE_POKEY_DATA <= PBI_ADDR(7 downto 0) xor x"3D";
  ANTIC_DATA <= PBI_ADDR(7 downto 0) xor x"4C";
  CACHE_ANTIC_DATA <= PBI_ADDR(7 downto 0) xor x"5B";
  PIA_DATA <= PBI_ADDR(7 downto 0) xor x"6A";
  VBXE_DATA <= PBI_ADDR(7 downto 0) xor x"79";
  CACHE_VBXE_DATA <= PBI_ADDR(7 downto 0) xor x"88";

  -- MEMAC: a 4K window for the 6502 and a 16K one for ANTIC, say
  memac_hit <= '1' when (memac_cpu_access='1' and memac_address(15 downto 12)=s.memac_cpu_window)
    or (memac_antic_access='1' and memac_address(15 downto 14)=s.memac_antic_window) else '0';
  memac_check <= memac_hit and s.memac_enable;

  PBI_WINDOW <= '1' when left_pbi=0 and PBI_REQUEST_COMPLETE='0' and PBI_RELEASE='0' and (bundle.dma='1' or bundle.window(now_clock mod 16)='1') else '0';

  takeover <= bundle.takeover and not released;
  -- The old one also asked a memory in two cases where it then didn't wait for it: the ROM when the freezer gave the data
  -- itself, and the RAM for the 5200's addresses with no device. That is not seen here, and the new one must not do it, see above
  first_clock_ready <= MEMORY_READY_CPU or MEMORY_READY_ANTIC or MEMORY_READY_DMA when is_old else '0';
  ram_wanted <= RAM_REQUEST and not first_clock_ready;
  rom_wanted <= ROM_REQUEST and not first_clock_ready;
  sdram_wanted <= SDRAM_REQUEST and not first_clock_ready;
  hide <= VBXE_HIDE;
  done <= '1' when busy="0000" and go='0' and go_reg='0' and left_pbi=0 and PBI_REQUEST_COMPLETE='0' and PBI_RELEASE='0' else '0';
  result <= res;

  process(clk)
    variable r : result_t;
    procedure event(kind : integer; addr, data : std_logic_vector) is
      variable e : event_t := (others=>'0');
    begin
      e(75 downto 72) := std_logic_vector(to_unsigned(kind,4));
      e(addr'length+39 downto 40) := addr;
      e(data'length-1 downto 0) := data;
      if r.count < events then
        r.log(r.count) := e;
        r.count := r.count+1;
      end if;
    end;
    procedure device(signal request, wr : in std_logic; signal left : inout integer; signal complete : out std_logic; kind : integer; addr, data : std_logic_vector) is
      variable a : std_logic_vector(23 downto 0) := (others=>'0');
    begin
      complete <= '0';
      a(addr'length-1 downto 0) := addr;
      if left=1 then complete <= '1'; end if;
      if left>0 then left <= left-1; end if;
      if request='1' then
        left <= to_integer(unsigned(hash(kind+16,a)(2 downto 1)));
        if hash(kind+16,a)(2 downto 1)="00" then complete <= '1'; end if;
        if wr='1' then
          event(kind, a, data);
        else
          event(kind, a, x"00000000");
        end if;
      end if;
    end;
  begin
    if rising_edge(clk) then
      r := res;
      go_reg <= go;
      now_clock <= now_clock+1;
      if now_clock=2 then halt <= s.halt; end if;
      if go='1' then
        r := result_none;
        now_clock <= 0;
        released <= '0';
        busy <= bundle.sample&bundle.cpu&bundle.dma&bundle.antic;
      end if;

      device(ram_wanted, RAM_WR_ENABLE, left_ram, RAM_REQUEST_COMPLETE, 1, ram_addr, ram_wdata);
      if ram_wanted='1' then RAM_DATA <= hash(17, "000"&ram_addr)(15 downto 0); event(11, ram_width_16&'0', x"0"); end if;
      device(rom_wanted, ROM_WR_ENABLE, left_rom, ROM_REQUEST_COMPLETE, 2, ROM_ADDR, rom_wdata);
      if rom_wanted='1' then ROM_DATA <= hash(18, "00"&ROM_ADDR)(7 downto 0); end if;
      device(sdram_wanted, SDRAM_WRITE_EN, left_sdram, SDRAM_REQUEST_COMPLETE, 3, SDRAM_ADDR, sdram_wdata);
      if sdram_wanted='1' then SDRAM_DATA <= hash(19, '0'&SDRAM_ADDR); event(12, WIDTH_32BIT_ACCESS&WIDTH_16BIT_ACCESS&WIDTH_8BIT_ACCESS&SDRAM_READ_EN, x"0"); end if;
      device(POKEY_REQUEST, atari_writes, left_pokey, POKEY_REQUEST_COMPLETE, 4, POKEY_WRITE_N&POKEY_ADDR, WRITE_DATA);
      if POKEY_REQUEST='1' then POKEY_DATA <= hash(20, x"0000"&POKEY_ADDR)(7 downto 0); end if;
      device(memac_request, memac_write_enable, left_memac, memac_request_complete, 5, memac_data_write&memac_address, WRITE_DATA);
      if memac_request='1' then memac_data_read <= hash(21, x"00"&memac_address)(7 downto 0); end if;

      PBI_REQUEST_COMPLETE <= '0';
      PBI_RELEASE <= '0';
      if left_pbi=1 then PBI_REQUEST_COMPLETE <= pbi_answers; PBI_RELEASE <= not pbi_answers; end if;
      if PBI_RELEASE='1' then released <= '1'; end if;
      if MEMORY_READY_ANTIC='1' or MEMORY_READY_CPU='1' then released <= '0'; end if;
      if left_pbi>0 then left_pbi <= left_pbi-1; end if;
      if PBI_REQUEST='1' then
        event(6, PBI_BUS_ADDR, "000"&PBI_WR_ENABLE);
        left_pbi <= 2+to_integer(unsigned(hash(22, x"00"&PBI_BUS_ADDR)(5 downto 4)));
        pbi_answers <= hash(22, x"00"&PBI_BUS_ADDR)(0) and not PBI_WR_ENABLE;
        PBI_DATA <= hash(23, x"00"&PBI_BUS_ADDR)(7 downto 0);
      end if;

      if GTIA_WR_ENABLE='1' then event(7, VBXE_SOFT_RESET&PBI_ADDR, WRITE_DATA); end if;
      if ANTIC_WR_ENABLE='1' then event(8, PBI_ADDR, WRITE_DATA); end if;
      if PIA_WR_ENABLE='1' then event(9, PBI_ADDR, WRITE_DATA); end if;
      if VBXE_WRITE_ENABLE='1' then event(10, PBI_ADDR, WRITE_DATA); end if;
      if PIA_RD_ENABLE='1' and (MEMORY_READY_CPU='1' or MEMORY_READY_ANTIC='1' or MEMORY_READY_DMA='1') then event(13, PBI_ADDR, x"0"); end if;

      if MEMORY_READY_ANTIC='1' then
        assert antic_seen='1' report "ready without antic" severity error;
        busy(0) <= '0'; r.antic_data := MEMORY_DATA; r.antic_clock := now_clock;
      end if;
      if MEMORY_READY_DMA='1' then
        assert dma_seen='1' report "ready without dma" severity error;
        busy(1) <= '0'; r.dma_data := dma_data; r.dma_clock := now_clock;
        if bundle.dma_write='1' then r.dma_data := (others=>'0'); end if;
      end if;
      if MEMORY_READY_CPU='1' then
        assert cpu_seen='1' report "ready without cpu" severity error;
        busy(2) <= '0'; r.cpu_data := MEMORY_DATA; r.cpu_clock := now_clock;
        if bundle.cpu_write='1' then r.cpu_data := (others=>'0'); end if;
      end if;
      if SAMPLE_RAM_READY='1' then
        assert sample_seen='1' report "ready without sample" severity error;
        busy(3) <= '0'; r.sample_data := SDRAM_DATA(7 downto 0); r.sample_clock := now_clock;
      end if;
      r.trig3 := CART_TRIG3_OUT;
      r.freezer_state := freezer_state_out;
      res <= r;
    end if;
  end process;
end tb;
