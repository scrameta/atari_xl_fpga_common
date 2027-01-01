-- memory_masters with SRAM, ROM and a whole sdram_atari on sdram_model.
-- First the firmware alone: each window at its edges, and where there is nothing.
-- Then the Atari and the firmware at the same time, both with random reads and writes to all memories. They write different bytes, but
-- next to each other, so in the same lines of the cache. What each reads is compared with what both have written.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use std.env.all;
use work.firmware_address_pkg.all;

entity tb_memory_masters is
  generic (
    sdram : natural := 2;      -- 0:sdram_statemachine, 1:sdram_multiport with the cache for both, 2:the firmware with its own port
    registered : natural := 1; -- of the cache
    gap : natural := 0;        -- clocks between the accesses of the Atari, at most
    accesses : natural := 20000;
    seed : positive := 1);
end tb_memory_masters;

architecture tb of tb_memory_masters is
  constant half : time := 4.348 ns;
  constant out_delay : time := 3 ns;
  function choose(a, b : natural) return natural is begin if sdram=0 then return a; end if; return b; end;
  function choose(a, b : time) return time is begin if sdram=0 then return a; end if; return b; end;
  constant own_port : natural := sdram/2;
  constant row_width : natural := choose(12,13);

  constant in_sdram : natural := 0;
  constant in_ram : natural := 1;
  constant in_rom : natural := 2;
  constant in_atari : natural := 3;
  constant in_nothing : natural := 4;
  constant size : natural := 2048; -- bytes that are used in each memory

  signal clk, clk_sdram, dram_clk, reset_n, sdram_ready, refresh : std_logic := '0';
  signal cycle : natural := 0;

  -- firmware
  signal f_fetch, f_read, f_w32, f_w16, f_w8, f_ready : std_logic := '0';
  signal f_addr : firmware_address_t := (others=>'0');
  signal f_wdata, f_rdata : std_logic_vector(31 downto 0) := (others=>'0');

  -- the Atari as master
  signal a_wdata : std_logic_vector(7 downto 0) := x"00";
  signal a_write : std_logic := '0';
  signal a_addr : std_logic_vector(22 downto 0) := (others=>'0');
  signal a_request, a_complete : std_logic_vector(0 to 2) := "000"; -- sdram, ram, rom

  -- its 64K
  signal w_fetch, w_write, w_ready : std_logic := '0';
  signal w_addr : std_logic_vector(15 downto 0);
  signal w_wdata, w_data, w_cache : std_logic_vector(7 downto 0) := x"00";

  -- memories
  signal s_request, s_complete, s_read, s_write : std_logic;
  signal s_addr : std_logic_vector(22 downto 0);
  signal s_wdata, s_data : std_logic_vector(31 downto 0);
  signal s_width : std_logic_vector(2 downto 0);
  signal r_request, r_complete, r_write, r_16 : std_logic := '0';
  signal r_addr : std_logic_vector(20 downto 0);
  signal r_wdata, r_data : std_logic_vector(15 downto 0) := (others=>'0');
  signal o_request, o_complete, o_write : std_logic := '0';
  signal o_addr : std_logic_vector(21 downto 0);
  signal o_wdata, o_data : std_logic_vector(7 downto 0) := x"00";
  signal p_request, p_write, p_ready : std_logic;
  signal p_addr : std_logic_vector(22 downto 0);
  signal p_wdata, p_data : std_logic_vector(31 downto 0);
  signal p_width : std_logic_vector(2 downto 0);

  signal c_addr, m_addr : std_logic_vector(12 downto 0);
  signal c_ctl, m_ctl : std_logic_vector(8 downto 0) := (others=>'0');
  signal dq : std_logic_vector(15 downto 0);

  signal go : std_logic := '0';
  signal atari_done : std_logic := '0';
  signal asked : std_logic_vector(0 to 3); -- a request in this clock

  -- what was written, and the clock in which it was complete. never: it is being written
  constant never : integer := integer'high;
  type byte_t is record
    data : std_logic_vector(7 downto 0);
    written : integer;
  end record;
  type bytes_t is array(0 to 3*size-1) of byte_t;
  shared variable memory : bytes_t := (others=>(data=>x"00", written=>-1000));

  function hash(a : std_logic_vector) return std_logic_vector is
  begin
    return std_logic_vector(to_unsigned((to_integer(unsigned(a))*37+11) mod 65536,16));
  end;
begin
  process begin
    wait for half; clk_sdram <= '1'; clk <= not clk;
    wait for half; clk_sdram <= '0';
  end process;
  dram_clk <= transport not clk_sdram after out_delay;
  m_ctl <= transport c_ctl after out_delay;
  m_addr <= transport c_addr after out_delay;
  reset_n <= '1' after 100 ns;

  dut : entity work.memory_masters
  generic map (ram_address_width=>21, firmware_sdram_port=>own_port)
  port map (CLK=>clk, RESET_N=>reset_n,
    DMA_FETCH=>f_fetch, DMA_ADDR=>f_addr, DMA_READ_ENABLE=>f_read, DMA_32BIT_WRITE_ENABLE=>f_w32, DMA_16BIT_WRITE_ENABLE=>f_w16,
    DMA_8BIT_WRITE_ENABLE=>f_w8, DMA_WRITE_DATA=>f_wdata, MEMORY_READY_DMA=>f_ready, DMA_MEMORY_DATA=>f_rdata,
    ATARI_WRITE_DATA=>a_wdata, ATARI_SDRAM_REQUEST=>a_request(0), ATARI_SDRAM_WRITE_ENABLE=>a_write, ATARI_SDRAM_ADDR=>a_addr,
    ATARI_SDRAM_COMPLETE=>a_complete(0), ATARI_RAM_REQUEST=>a_request(1), ATARI_RAM_WRITE_ENABLE=>a_write, ATARI_RAM_ADDR=>a_addr(20 downto 0),
    ATARI_RAM_COMPLETE=>a_complete(1), ATARI_ROM_REQUEST=>a_request(2), ATARI_ROM_WRITE_ENABLE=>a_write, ATARI_ROM_ADDR=>a_addr(21 downto 0),
    ATARI_ROM_COMPLETE=>a_complete(2),
    ATARI_DMA_FETCH=>w_fetch, ATARI_DMA_ADDR=>w_addr, ATARI_DMA_WRITE_ENABLE=>w_write, ATARI_DMA_WRITE_DATA=>w_wdata, ATARI_DMA_READY=>w_ready,
    ATARI_DATA=>w_data, ATARI_CACHE_DATA=>w_cache,
    SDRAM_REQUEST=>s_request, SDRAM_REQUEST_COMPLETE=>s_complete, SDRAM_READ_ENABLE=>s_read, SDRAM_WRITE_ENABLE=>s_write, SDRAM_ADDR=>s_addr,
    SDRAM_WRITE_DATA=>s_wdata, SDRAM_WIDTH=>s_width, SDRAM_DATA=>s_data,
    RAM_REQUEST=>r_request, RAM_REQUEST_COMPLETE=>r_complete, RAM_WRITE_ENABLE=>r_write, RAM_ADDR=>r_addr, RAM_WRITE_DATA=>r_wdata,
    RAM_WIDTH_16BIT=>r_16, RAM_DATA=>r_data,
    ROM_REQUEST=>o_request, ROM_REQUEST_COMPLETE=>o_complete, ROM_WRITE_ENABLE=>o_write, ROM_ADDR=>o_addr, ROM_WRITE_DATA=>o_wdata, ROM_DATA=>o_data,
    FIRMWARE_SDRAM_REQUEST=>p_request, FIRMWARE_SDRAM_WRITE_ENABLE=>p_write, FIRMWARE_SDRAM_ADDR=>p_addr, FIRMWARE_SDRAM_WRITE_DATA=>p_wdata,
    FIRMWARE_SDRAM_WIDTH=>p_width, FIRMWARE_SDRAM_READY=>p_ready, FIRMWARE_SDRAM_READ_DATA=>p_data);

  controller : entity work.sdram_atari
  generic map (multiport=>choose(0,1), sample_port=>0, firmware_port=>own_port, cache_bits=>10, cache_registered=>registered)
  port map (CLK_SYSTEM=>clk, CLK_SDRAM=>clk_sdram, RESET_N=>reset_n, DATA_IN=>s_wdata, ADDRESS_IN=>s_addr, READ_EN=>s_read, WRITE_EN=>s_write,
    REQUEST=>s_request, BYTE_ACCESS=>s_width(0), WORD_ACCESS=>s_width(1), LONGWORD_ACCESS=>s_width(2), REFRESH=>refresh, COMPLETE=>s_complete, DATA_OUT=>s_data,
    SAMPLE_RAM_REQUEST=>'0', SAMPLE_RAM_WRITE_ENABLE=>'0', SAMPLE_RAM_ADDR=>x"0000", SAMPLE_RAM_WRITE_DATA=>x"00",
    FIRMWARE_SDRAM_REQUEST=>p_request, FIRMWARE_SDRAM_WRITE_ENABLE=>p_write, FIRMWARE_SDRAM_ADDR=>p_addr, FIRMWARE_SDRAM_WRITE_DATA=>p_wdata,
    FIRMWARE_SDRAM_WIDTH=>p_width, FIRMWARE_SDRAM_READY=>p_ready, FIRMWARE_SDRAM_READ_DATA=>p_data, reset_client_n=>sdram_ready,
    SDRAM_ADDR=>c_addr, SDRAM_DQ=>dq, SDRAM_BA0=>c_ctl(0), SDRAM_BA1=>c_ctl(1), SDRAM_CKE=>c_ctl(2), SDRAM_CS_N=>c_ctl(3),
    SDRAM_RAS_N=>c_ctl(4), SDRAM_CAS_N=>c_ctl(5), SDRAM_WE_N=>c_ctl(6), SDRAM_ldqm=>c_ctl(7), SDRAM_udqm=>c_ctl(8));

  model : entity work.sdram_model
  generic map (row_width=>row_width, column_width=>choose(8,9), unwritten=>0, check_init=>sdram/=0, check_refresh=>sdram/=0, t_rp=>choose(17 ns, 20 ns))
  port map (clk=>dram_clk, cke=>m_ctl(2), cs_n=>m_ctl(3), ras_n=>m_ctl(4), cas_n=>m_ctl(5), we_n=>m_ctl(6), ldqm=>m_ctl(7), udqm=>m_ctl(8),
    ba=>m_ctl(1 downto 0), addr=>m_addr(row_width-1 downto 0), dq=>dq);

  asked <= (s_request or p_request)&r_request&o_request&w_fetch;

  process(clk)
    type mem_t is array(0 to size-1) of std_logic_vector(7 downto 0);
    variable ram, rom : mem_t := (others=>x"00");
    variable a, left : integer := 0;
  begin
    if rising_edge(clk) then
      cycle <= cycle+1;
      refresh <= '0';
      if (cycle/32) mod 114 >= 25 and (cycle/32) mod 114 < 61 and (cycle/32) mod 4 = 1 then refresh <= '1'; end if;

      -- RAM as tonnere's SRAM: 8 or 16 bits, complete in the next clock. The address must still be there then
      r_complete <= r_request;
      if r_request='1' then
        a := to_integer(unsigned(r_addr(10 downto 0)));
        if r_write='1' then
          ram(a) := r_wdata(7 downto 0);
          if r_16='1' then assert r_addr(0)='0' severity failure; ram(a+1) := r_wdata(15 downto 8); end if;
        end if;
        assert r_complete='0' report "two RAM accesses in a row" severity failure;
      end if;
      a := to_integer(unsigned(r_addr(10 downto 0))); r_data(7 downto 0) <= ram(a);
      r_data(15 downto 8) <= ram(a/2*2+1);

      -- ROM as flash: 5 clocks
      o_complete <= '0';
      if left>0 then left := left-1; if left=0 then o_complete <= '1'; end if; end if;
      if o_request='1' then
        assert left=0 report "second ROM access" severity failure;
        left := 5;
        a := to_integer(unsigned(o_addr(10 downto 0)));
        if o_write='1' then rom(a) := o_wdata; end if;
      end if;
      o_data <= rom(to_integer(unsigned(o_addr(10 downto 0))));
    end if;
  end process;

  -- the Atari's 64K
  process
    variable s1, s2 : positive := seed+77;
    variable x : real;
  begin
    wait until rising_edge(clk);
    w_ready <= '0';
    if w_fetch='1' and w_ready='0' then
      uniform(s1,s2,x);
      for i in 1 to integer(floor(x*20.0)) loop wait until rising_edge(clk); end loop;
      assert w_fetch='1' report "the request to the Atari went away" severity failure;
      w_ready <= '1'; w_data <= hash(w_addr)(7 downto 0); w_cache <= hash(w_addr)(15 downto 8);
      if w_write='1' then assert w_wdata=not hash(w_addr)(7 downto 0) report "data to the Atari" severity failure; end if;
    end if;
  end process;

  atari : process
    variable s1, s2 : positive;
    variable x : real;
    variable kind, a, clocks, start, strict : integer := 0;
    variable worst, total, count : integer_vector(0 to 2) := (0,0,0);
    impure function rnd(n : integer) return integer is begin uniform(s1,s2,x); return integer(floor(x*real(n))); end;
    variable b : byte_t;
    variable got : std_logic_vector(7 downto 0);
  begin
    s1 := seed; s2 := 99;
    wait until go='1' and rising_edge(clk);
    for i in 1 to accesses loop
      for j in 1 to rnd(gap+1) loop wait until rising_edge(clk); end loop;
      kind := rnd(3); if rnd(2)=0 then kind := 0; end if;
      a := rnd(size); if rnd(4)>0 then a := a mod 64; end if; -- mostly in a few lines
      if rnd(3)=0 and (a/4) mod 2=1 then a_write <= '1'; else a_write <= '0'; end if;
      a_wdata <= std_logic_vector(to_unsigned(rnd(256),8));
      a_addr <= std_logic_vector(to_unsigned(a,23));
      a_request <= "000"; a_request(kind) <= '1';
      wait for 1 ns;
      if a_write='1' then memory(kind*size+a).written := never; end if;
      start := cycle; clocks := 0;
      loop
        wait until rising_edge(clk);
        clocks := clocks+1;
        exit when a_complete(kind)='1';
        a_request <= "000";
        assert clocks<1000 report "the Atari hangs, memory " & integer'image(kind) severity failure;
      end loop;
      case kind is when in_sdram => got := s_data(7 downto 0); when in_ram => got := r_data(7 downto 0); when others => got := o_data; end case;
      total(kind) := total(kind)+clocks; count(kind) := count(kind)+1; worst(kind) := maximum(worst(kind), clocks);
      b := memory(kind*size+a);
      if a_write='1' then
        memory(kind*size+a) := (data=>a_wdata, written=>cycle);
      elsif b.written/=never and start>b.written+4 then -- 4: the cache is told when the firmware's write is ready
        strict := strict+1;
        assert got=b.data report "the Atari reads " & to_hstring(got) & " at " & integer'image(kind) & "/" & integer'image(a) & ", not " & to_hstring(b.data)
          & ", written in " & integer'image(b.written) & " read in " & integer'image(start) severity failure;
      end if;
      a_request <= "000";
      if gap>0 then wait until rising_edge(clk); end if;
    end loop;
    for k in 0 to 2 loop
      report "the Atari, memory " & integer'image(k) & ": " & integer'image(count(k)) & " accesses, clocks: " & to_string(real(total(k))/real(count(k)),"%.1f") & ", at most " & integer'image(worst(k));
    end loop;
    report "reads compared: " & integer'image(strict);
    atari_done <= '1';
    wait;
  end process;

  firmware : process
    variable s1, s2 : positive;
    variable x : real;
    variable kind, a, w, clocks, start, strict : integer := 0;
    variable worst, total, count : integer_vector(0 to 3) := (0,0,0,0);
    impure function rnd(n : integer) return integer is begin uniform(s1,s2,x); return integer(floor(x*real(n))); end;
    variable b : byte_t;
    variable wr, all_mine : boolean;
    variable got, expected : std_logic_vector(31 downto 0);
    variable seen : std_logic_vector(0 to 3);
    variable at : unsigned(23 downto 0);

    procedure run is
    begin
      f_fetch <= '1';
      clocks := 0; seen := "0000"; at := (others=>'0');
      loop
        wait until rising_edge(clk);
        clocks := clocks+1;
        seen := seen or asked;
        if asked(0)='1' then if own_port=1 then at(22 downto 0) := unsigned(p_addr); else at(22 downto 0) := unsigned(s_addr); end if; end if;
        if asked(1)='1' then at(20 downto 0) := unsigned(r_addr); end if;
        if asked(2)='1' then at(21 downto 0) := unsigned(o_addr); end if;
        if asked(3)='1' then at(15 downto 0) := unsigned(w_addr); end if;
        exit when f_ready='1';
        assert clocks<1000 report "the firmware hangs" severity failure;
      end loop;
      got := f_rdata;
      f_fetch <= '0';
      wait for 1 ns;
    end;

    procedure window(word : std_logic_vector(31 downto 0); kind : natural; addr : std_logic_vector(23 downto 0) := x"000000") is -- word: as the STM32 counts
      variable want : std_logic_vector(0 to 4) := "00000";
    begin
      f_addr <= word(29 downto 0)&'0'; f_read <= '1'; f_w16 <= '1'; f_w8 <= '0'; f_w32 <= '0';
      run;
      want(kind) := '1';
      assert kind/=in_nothing or clocks<=2 report "nothing should be complete at once" severity failure;
      assert seen=want(0 to 3) and std_logic_vector(at)=addr report "window " & to_hstring(word) & " asks " & to_string(seen) & " at " & to_hstring(std_logic_vector(at)) severity failure;
      wait until rising_edge(clk);
    end;
  begin
    s1 := seed; s2 := 4711;
    f_read <= '1';
    wait until sdram_ready='1' and rising_edge(clk);
    window(x"00000000", in_sdram, x"000000");
    window(x"003FFFFF", in_sdram, x"7FFFFE");
    window(x"00400000", in_nothing);
    window(x"07FFFFFF", in_nothing);
    window(x"08000000", in_nothing); -- SRAM1 is reserved
    window(x"08012345", in_nothing);
    window(x"09000000", in_ram, x"000000");
    window(x"090FFFFF", in_ram, x"1FFFFE");
    window(x"09100000", in_nothing);
    window(x"0A000000", in_rom, x"000000");
    window(x"0A1FFFFF", in_rom, x"3FFFFE");
    window(x"0A200000", in_nothing);
    window(x"0B000000", in_nothing);
    window(x"20000000", in_nothing);
    window(x"3E00D000", in_nothing);
    window(x"3F000000", in_atari, x"000000");
    window(x"3F00D01A", in_atari, x"00D01A");
    window(x"3F00FFFF", in_atari, x"00FFFF");
    window(x"3F010000", in_nothing);
    window(x"3F070000", in_nothing);
    window(x"3F80D000", in_nothing);
    -- the ZPU's addresses
    assert zpu_address(x"01D01A")="111111"&'0'&x"01A034" and zpu_address(x"02D01A")=zpu_address(x"01D01A") report "ZPU, Atari" severity failure;
    assert zpu_address(x"212345")="001001"&'0'&x"012345" and zpu_address(x"3FFFFF")="001001"&'0'&x"1FFFFF" report "ZPU, RAM" severity failure;
    assert zpu_address(x"412345")="001010"&'0'&x"012345" and zpu_address(x"7FFFFF")="001010"&'0'&x"3FFFFF" report "ZPU, ROM" severity failure;
    assert zpu_address(x"812345")="0000000"&x"012345" and zpu_address(x"FFFFFF")="0000000"&x"7FFFFF" report "ZPU, SDRAM" severity failure;
    assert zpu_address(x"051234")(24 downto 17)/=x"00" and zpu_address(x"100000")(24 downto 17)/=x"00" report "ZPU, nothing" severity failure;
    report "windows right";

    go <= '1';
    while atari_done='0' loop
      kind := rnd(4);
      w := rnd(3); -- 1, 2 or 4 bytes
      if kind=in_ram and w=2 then w := 1; end if; -- no 32 bit accesses there
      if kind=in_rom then w := 0; end if;
      a := rnd(size); if rnd(4)>0 then a := a mod 64; end if;
      wr := rnd(3)=0;
      if wr and kind/=in_atari then a := a-(a/4 mod 2)*4; end if; -- what it writes is its own
      a := a/2**w*2**w;
      f_wdata <= std_logic_vector(to_unsigned(rnd(65536),16)&to_unsigned(rnd(65536),16));
      f_w8 <= '0'; f_w16 <= '0'; f_w32 <= '0';
      case w is when 0 => f_w8 <= '1'; when 1 => f_w16 <= '1'; when others => f_w32 <= '1'; end case;
      if not wr and rnd(2)=0 and ((w=0 and a mod 4/=0) or w=2) then f_w8 <= '0'; f_w32 <= '0'; end if; -- it finds the width itself
      f_read <= '1'; if wr then f_read <= '0'; end if;
      case kind is
        when in_sdram => f_addr <= "0000000"&std_logic_vector(to_unsigned(a,24));
        when in_ram => f_addr <= "0010010"&std_logic_vector(to_unsigned(a,24));
        when in_rom => f_addr <= "0010100"&std_logic_vector(to_unsigned(a,24));
        when others =>
          f_addr <= "1111110"&std_logic_vector(to_unsigned(a*2,24));
          f_wdata(7 downto 0) <= not hash(std_logic_vector(to_unsigned(a,16)))(7 downto 0);
      end case;
      if wr and kind/=in_atari then
        for i in 0 to 2**w-1 loop memory(kind*size+a+i).written := never; end loop;
      end if;
      start := cycle;
      run;
      total(kind) := total(kind)+clocks; count(kind) := count(kind)+1; worst(kind) := maximum(worst(kind), clocks);
      if kind=in_atari then
        assert wr or got(15 downto 0)=hash(std_logic_vector(to_unsigned(a,16))) report "data from the Atari" severity failure;
      else
        for i in 0 to 2**w-1 loop
          b := memory(kind*size+a+i);
          if wr then
            memory(kind*size+a+i) := (data=>f_wdata(i*8+7 downto i*8), written=>cycle);
          elsif b.written/=never and start>b.written+60 then -- 60: the cache may still have to write it
            strict := strict+1;
            assert got(i*8+7 downto i*8)=b.data report "the firmware reads " & to_hstring(got) & " at " & integer'image(kind) & "/" & integer'image(a) & "+" & integer'image(i) & ", not "
              & to_hstring(b.data) & ", written in " & integer'image(b.written) & " read in " & integer'image(start) severity failure;
          end if;
        end loop;
      end if;
      for j in 0 to rnd(3) loop wait until rising_edge(clk); end loop;
    end loop;
    for k in 0 to 3 loop
      report "the firmware, memory " & integer'image(k) & ": " & integer'image(count(k)) & " accesses, clocks: " & to_string(real(total(k))/real(count(k)),"%.1f") & ", at most " & integer'image(worst(k));
    end loop;
    report "bytes compared: " & integer'image(strict);
    report "PASSED";
    finish;
  end process;
end tb;
