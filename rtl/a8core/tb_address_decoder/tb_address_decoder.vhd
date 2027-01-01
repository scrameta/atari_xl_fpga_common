-- The address decoder against the one before the split, with the same random accesses and settings.
-- Without DMA: the same requests in the same order, the same data, and ready in the same clock.
-- With DMA: the same requests and data. It may come in another order, as DMA now waits only for the memory that it wants, and is
-- one clock later in the Atari's 64K and two in the memories.
-- Where the two differ on purpose is left out here: DMA to 040000-1FFFFF never ended, an access to the Atari's 64K is now always a
-- byte, and settings don't change within an access.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use std.env.all;
use work.tb_pkg.all;

entity tb_address_decoder is
  generic (low_memory : integer := 0; system : integer := 0; internal_ram : integer := 0; covox : integer := 1; ram_address_width : integer := 19;
    bundles : integer := 60000; seed : integer := 1);
end tb_address_decoder;

architecture tb of tb_address_decoder is
  signal clk : std_logic := '0';
  signal reset_n : std_logic := '0';
  signal settings : settings_t;
  signal bundle : bundle_t;
  signal go : std_logic := '0';
  signal done_old, done_new, hide_old, hide_new : std_logic;
  signal result_old, result_new : result_t;
  signal check_hide : std_logic := '0';
begin
  clk <= not clk after 5 ns;

  old_side : entity work.side
    generic map (is_old=>true, low_memory=>low_memory, system=>system, internal_ram=>internal_ram, covox=>covox, ram_address_width=>ram_address_width)
    port map (clk=>clk, reset_n=>reset_n, settings=>settings, bundle=>bundle, go=>go, done=>done_old, result=>result_old, hide=>hide_old);
  new_side : entity work.side
    generic map (is_old=>false, low_memory=>low_memory, system=>system, internal_ram=>internal_ram, covox=>covox, ram_address_width=>ram_address_width)
    port map (clk=>clk, reset_n=>reset_n, settings=>settings, bundle=>bundle, go=>go, done=>done_new, result=>result_new, hide=>hide_new);

  process(clk)
  begin
    if rising_edge(clk) and check_hide='1' then
      assert hide_old=hide_new report "VBXE_HIDE differs" severity failure;
    end if;
  end process;

  process
    variable s1, s2 : positive;
    variable b : bundle_t;
    variable s : settings_t;
    variable cpu_last : std_logic_vector(15 downto 0) := x"0000";
    variable log_old, log_new : log_t;
    variable clocks, dma_late : integer;
    type cover_t is array (0 to 15) of integer;
    variable kinds : cover_t := (others=>0);
    variable freezer_states : cover_t := (others=>0);
    variable with_dma, with_pbi : integer := 0;

    impure function rnd(n : integer) return integer is -- 0 to n-1
      variable x : real;
    begin
      uniform(s1,s2,x);
      return integer(floor(x*real(n)));
    end;
    impure function bits(n : integer) return std_logic_vector is
      variable v : std_logic_vector(n-1 downto 0);
    begin
      for i in v'range loop
        if rnd(2)=1 then v(i) := '1'; else v(i) := '0'; end if;
      end loop;
      return v;
    end;
    impure function chance(percent : integer) return std_logic is
    begin
      if rnd(100)<percent then return '1'; end if;
      return '0';
    end;
    impure function address return std_logic_vector is
    begin
      case rnd(16) is
        when 0|1 => return cpu_last(15 downto 0) xor x"0001";
        when 2 => return x"D"&'0'&bits(11); -- chips
        when 3 => return x"D5"&bits(8);
        when 4 => return x"D"&"011"&bits(1)&bits(8);
        when 5 => return x"D7"&'0'&bits(3)&bits(4); -- freezer control
        when 6|7 => return x"FFF"&'1'&bits(3); -- vectors
        when 8 => return bits(2)&"00"&x"F"&"11"&bits(6); -- Axlon
        when 9 => return x"CFFF";
        when 10 => if rnd(3)=0 then return x"D"&'1'&bits(11); end if; return "01"&bits(14); -- PBI ROM, banks
        when 11 => return "10"&bits(14);
        when 12 => return "00"&bits(14);
        when others => return bits(16);
      end case;
    end;
    procedure describe(n : integer) is
    begin
      report "bundle " & integer'image(n) & " antic " & std_logic'image(b.antic) & to_hstring(b.antic_addr) & " dma " & std_logic'image(b.dma) & to_hstring(b.dma_addr)
          & " w " & std_logic'image(b.dma_write) & " cpu " & std_logic'image(b.cpu) & to_hstring(b.cpu_addr) & " w " & std_logic'image(b.cpu_write) & " sample " & std_logic'image(b.sample)
          & " takeover " & std_logic'image(b.takeover) & " regions " & std_logic'image(s.pbi_regions) & " portb " & to_hstring(s.portb) & " 800 " & std_logic'image(s.atari800mode)
          & " ram " & to_string(s.ram_select) & " cart " & to_string(s.cart_select) & " freezer " & to_string(result_old.freezer_state) & to_string(result_new.freezer_state);
    end;
  begin
    s1 := seed; s2 := 4711;
    s := (portb=>x"FF", ram_select=>"000", cart_select=>"000000", memac_cpu_window=>x"0", memac_antic_window=>"00", others=>'0');
    b := (antic_delay|dma_delay|cpu_delay|sample_delay=>0, antic_addr|cpu_addr|sample_addr|window=>x"0000", dma_addr=>x"000000", dma_width=>"000",
      dma_data=>x"00000000", cpu_data|sample_data=>x"00", others=>'0');
    settings <= s;
    bundle <= b;
    wait for 42 ns;
    reset_n <= '1';
    wait until rising_edge(clk);

    for n in 1 to bundles loop
      -- settings
      if n mod 50 = 1 then
        s.atari800mode := chance(25);
        s.ram_select := bits(3);
        s.cart_select := bits(6);
        if rnd(2)=0 then s.cart_select := "000000"; end if;
        s.rom_in_ram := chance(50);
        s.vbxe_switch := chance(50);
        s.vbxe_reg_base := chance(50);
        s.covox_switch := chance(70);
        s.freezer_enable := '0';
        if low_memory/=2 then s.freezer_enable := chance(50); end if;
        s.pbi_regions := '0';
        s.pbi_bus_8000 := chance(50);
        s.pbi_bus_a000 := chance(50);
        s.pbi_bus_d800 := chance(50);
        s.memac_enable := '0';
        if system=0 then
          s.pbi_regions := chance(50);
          s.memac_enable := s.vbxe_switch and chance(60);
        else
          s.portb := x"00"; s.atari800mode := '0'; s.ram_select := "000"; s.cart_select := "000000"; s.freezer_enable := '0'; s.vbxe_switch := '0';
        end if;
      end if;
      if n mod 8 = 0 then
        if system=0 then
          s.portb := bits(8);
          s.portb(0) := chance(75);
        end if;
        s.pbi_mpd_n := chance(75);
        s.cart_rd5 := chance(50);
        s.memac_cpu_window := bits(4);
        s.memac_antic_window := bits(2);
        s.halt := chance(30);
      end if;
      s.freezer_activate := chance(80);

      -- accesses
      b.antic := chance(40); b.cpu := chance(80); b.sample := '0'; b.dma := chance(25);
      if low_memory=0 then b.sample := chance(30); end if;
      b.antic_delay := rnd(6); b.cpu_delay := rnd(6); b.sample_delay := rnd(6); b.dma_delay := 0;
      b.antic_addr := address;
      b.cpu_addr := address;
      b.cpu_write := chance(40);
      b.cpu_data := bits(8);
      b.sample_urgent := chance(30); b.sample_write := chance(50); b.sample_addr := bits(16); b.sample_data := bits(8);
      b.takeover := '0';
      if system=0 and s.pbi_regions='0' then b.takeover := chance(15); end if;
      b.window := bits(16) or x"1000";
      b.dma_data := bits(32);
      b.dma_write := chance(50);
      case rnd(4) is
        when 0 => b.dma_width := "001";
        when 1 => b.dma_width := "010";
        when 2 => b.dma_width := "100";
        when others => b.dma_width := "00"&b.dma_write;
      end case;
      b.dma_addr := bits(24);
      if b.dma_addr(23 downto 21)="000" then b.dma_addr(21) := '1'; end if;
      if b.dma='1' then
        b.antic_delay := 0; b.cpu_delay := 0; b.sample_delay := 0;
        if rnd(2)=0 then -- alone in the Atari's memory. With the others the result there depends on who is first
          b.antic := '0'; b.cpu := '0'; b.sample := '0';
          b.dma_addr := "000000"&bits(2)&address;
          b.dma_width := "001"; b.dma_data(31 downto 8) := (others=>'0');
        end if;
      end if;
      if b.cpu='1' then cpu_last := b.cpu_addr; end if;

      check_hide <= not b.dma;
      if b.dma_addr(23 downto 18)="000000" then dma_late := 1; else dma_late := 2; end if;
      settings <= s;
      bundle <= b;
      go <= '1';
      wait until rising_edge(clk);
      go <= '0';
      clocks := 0;
      loop
        wait until rising_edge(clk);
        exit when done_old='1' and done_new='1';
        clocks := clocks+1;
        if clocks=200 then describe(n); end if;
        assert clocks<200 report "bundle " & integer'image(n) & " never ends, old " & std_logic'image(done_old) & " new " & std_logic'image(done_new) severity failure;
      end loop;
      -- what changes after the last access
      wait until rising_edge(clk);
      wait until rising_edge(clk);

      log_old := result_old.log;
      log_new := result_new.log;
      assert result_old.count < events report "log full" severity failure;
      if b.dma='1' then
        with_dma := with_dma+1;
        log_old := sorted(log_old, result_old.count);
        log_new := sorted(log_new, result_new.count);
      end if;
      if log_old/=log_new or result_old.count/=result_new.count or result_old.antic_data/=result_new.antic_data or result_old.cpu_data/=result_new.cpu_data
        or result_old.sample_data/=result_new.sample_data or result_old.dma_data/=result_new.dma_data or result_old.trig3/=result_new.trig3
        or result_old.freezer_state/=result_new.freezer_state
        or (b.dma='0' and (result_old.antic_clock/=result_new.antic_clock or result_old.cpu_clock/=result_new.cpu_clock or result_old.sample_clock/=result_new.sample_clock))
        or (b.dma='1' and b.antic='0' and b.cpu='0' and b.sample='0' and result_new.dma_clock/=result_old.dma_clock+dma_late) then
        describe(n);
        report "old: antic " & to_hstring(result_old.antic_data) & integer'image(result_old.antic_clock) & " cpu " & to_hstring(result_old.cpu_data) & integer'image(result_old.cpu_clock)
          & " sample " & to_hstring(result_old.sample_data) & integer'image(result_old.sample_clock) & " dma " & to_hstring(result_old.dma_data) & integer'image(result_old.dma_clock);
        report "new: antic " & to_hstring(result_new.antic_data) & integer'image(result_new.antic_clock) & " cpu " & to_hstring(result_new.cpu_data) & integer'image(result_new.cpu_clock)
          & " sample " & to_hstring(result_new.sample_data) & integer'image(result_new.sample_clock) & " dma " & to_hstring(result_new.dma_data) & integer'image(result_new.dma_clock);
        for i in 0 to events-1 loop
          if i<result_old.count or i<result_new.count then
            report to_hstring(log_old(i)) & " " & to_hstring(log_new(i));
          end if;
        end loop;
        report "FAILED" severity failure;
      end if;
      for i in 0 to result_old.count-1 loop
        kinds(to_integer(unsigned(log_old(i)(75 downto 72)))) := kinds(to_integer(unsigned(log_old(i)(75 downto 72))))+1;
      end loop;
      freezer_states(to_integer(unsigned(result_old.freezer_state))) := freezer_states(to_integer(unsigned(result_old.freezer_state)))+1;
    end loop;

    report "PASSED, seen: ram " & integer'image(kinds(1)) & " rom " & integer'image(kinds(2)) & " sdram " & integer'image(kinds(3)) & " pokey " & integer'image(kinds(4))
      & " memac " & integer'image(kinds(5)) & " pbi " & integer'image(kinds(6)) & " gtia " & integer'image(kinds(7)) & " antic " & integer'image(kinds(8))
      & " pia " & integer'image(kinds(9)) & " vbxe " & integer'image(kinds(10)) & " pia read " & integer'image(kinds(13)) & " dma " & integer'image(with_dma)
      & " freezer " & integer'image(freezer_states(0)) & " " & integer'image(freezer_states(1)) & " " & integer'image(freezer_states(2)) & " " & integer'image(freezer_states(4)) & " " & integer'image(freezer_states(5));
    finish;
  end process;
end tb;
