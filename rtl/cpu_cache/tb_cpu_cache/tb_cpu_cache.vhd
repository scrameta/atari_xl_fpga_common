-- cpu_cache with sdram_multiport and the SDRAM model. Every byte that the CPU reads is compared with a plain copy of the memory,
-- and every so often what the cache wrote to the SDRAM too.
-- The CPU is one of:
-- mode 0: random accesses, many of them to the same lines
-- mode 1: cpu_65816, running random bytes as its program
-- mode 2: the accesses of a program from a file, to see how many clocks they take. In each line - for an internal cycle, or the
--         address in hex and R, P or W
-- In modes 0 and 1 it stops at random times to let another master write to the SDRAM and to switch a bank, and clears the cache.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use std.textio.all;
use work.sdram_pkg.all;

entity tb_cpu_cache is
  generic (
    mode : natural := 0;
    steps : natural := 300000;      -- of the CPU
    hold_percent : natural := 0;    -- clocks with HOLD on
    gap : natural := 0;             -- clocks between accesses of the other master, 0: none
    seed : positive := 1;
    memory_file : string := "";     -- hex, a byte in each line: the first 256KB
    trace_file : string := "");
end tb_cpu_cache;

architecture tb of tb_cpu_cache is
  constant half : time := 4.348 ns;
  constant out_delay : time := 3 ns;

  signal clk, clk_sdram, dram_clk, reset_n, sdram_ready : std_logic := '0';
  signal finished : boolean := false;

  -- the CPU
  signal client_reset_n : std_logic := '0';
  signal addr, addr_next, d_addr, d_next, c_addr65, c_next65 : std_logic_vector(23 downto 0) := (others=>'0');
  signal valid, write_n, ready, d_valid, d_write_n, vda, vpa, rwb : std_logic := '0';
  signal d_valid_next, d_write_n_next : std_logic := '0';
  signal d_data, d_data_next, q65, data_in, data_out : std_logic_vector(7 downto 0) := x"00";
  signal irq_n, nmi_n : std_logic := '1';
  signal stopped : std_logic;
  signal hold, hold_random, hold_all, clear : std_logic := '0';
  signal resetting : boolean := false;
  signal run65 : std_logic := '0';

  signal cached, bank_switch, slow_request, slow_ready : std_logic := '0';
  signal slow_data : std_logic_vector(7 downto 0) := x"00";
  signal mapped : std_logic_vector(24 downto 0);

  signal req : sdram_request_array(0 to 1) := (others=>sdram_request_none);
  signal rsp : sdram_response_array(0 to 1);
  signal other, other_gap : sdram_request_t := sdram_request_none;

  signal c_addr, m_addr : std_logic_vector(12 downto 0);
  signal c_ctl, m_ctl : std_logic_vector(8 downto 0) := (others=>'0');
  signal dq : std_logic_vector(15 downto 0);

  subtype byte is natural range 0 to 255;
  type memory_t is array(natural range <>) of byte;
  type memory_p is access memory_t;
  type memory_s is protected
    procedure set(a : natural; v : byte);
    impure function get(a : natural) return byte;
  end protected;
  type memory_s is protected body
    variable m : memory_p := new memory_t'(0 to 2**24+2**18-1=>0);
    procedure set(a : natural; v : byte) is begin m(a) := v; end;
    impure function get(a : natural) return byte is begin return m(a); end;
  end protected body;
  shared variable memory, slow : memory_s;   -- as the CPU should see them
  constant recent_size : natural := 64;
  type recent_t is array(0 to recent_size-1) of natural;
  signal recent : recent_t := (others=>0);

  signal step, clocks, waited : natural := 0;
begin
  process begin
    if finished then wait; end if;
    wait for half; clk_sdram <= '1'; clk <= not clk;
    wait for half; clk_sdram <= '0';
  end process;
  dram_clk <= transport not clk_sdram after out_delay;
  m_ctl <= transport c_ctl after out_delay;
  m_addr <= transport c_addr after out_delay;
  reset_n <= '1' after 100 ns;

  controller : entity work.sdram_multiport
  generic map (ports=>2, max_wait=>(0=>32,1=>32))
  port map (CLK_SYSTEM=>clk, CLK_SDRAM=>clk_sdram, RESET_N=>reset_n, REQ=>req, RSP=>rsp, REFRESH=>'0', READY=>sdram_ready,
    SDRAM_ADDR=>c_addr, SDRAM_DQ=>dq, SDRAM_BA0=>c_ctl(0), SDRAM_BA1=>c_ctl(1), SDRAM_CKE=>c_ctl(2), SDRAM_CS_N=>c_ctl(3),
    SDRAM_RAS_N=>c_ctl(4), SDRAM_CAS_N=>c_ctl(5), SDRAM_WE_N=>c_ctl(6), SDRAM_ldqm=>c_ctl(7), SDRAM_udqm=>c_ctl(8));
  model : entity work.sdram_model
  generic map (unwritten=>0, init_file=>memory_file)
  port map (clk=>dram_clk, cke=>m_ctl(2), cs_n=>m_ctl(3), ras_n=>m_ctl(4), cas_n=>m_ctl(5), we_n=>m_ctl(6), ldqm=>m_ctl(7), udqm=>m_ctl(8),
    ba=>m_ctl(1 downto 0), addr=>m_addr, dq=>dq);
  req(0) <= other when hold_all='1' else other_gap;

  dut : entity work.cpu_cache
  port map (CLK=>clk, RESET_N=>client_reset_n, ADDR_NEXT=>addr_next, ADDR=>addr, VALID=>valid, WRITE_N=>write_n, DATA_IN=>data_in,
    DATA_OUT=>data_out, READY=>ready, HOLD=>hold, CLEAR=>clear, CACHED=>cached, MEMORY_ADDR=>mapped(24 downto 13),
    SLOW_REQUEST=>slow_request, SLOW_READY=>slow_ready, SLOW_DATA=>slow_data, REQ=>req(1), RSP=>rsp(1));
  hold <= hold_all or hold_random;

  -- The map. Modes 0 and 1: 4 banks of memory, seen in all 256 banks. 0: only in bank 0. 2 or 3: bank_switch. Banks 3,7..: slow
  process(all)
  begin
    cached <= '1';
    mapped <= '0'&addr;
    if mode<2 then
      mapped(23 downto 18) <= (others=>'0');
      if addr(17 downto 16)="00" and addr(23 downto 16)/=x"00" then mapped(17 downto 16) <= "01"; end if;
      if addr(17 downto 16)="10" then mapped(16) <= bank_switch; end if;
      if addr(17 downto 16)="11" then cached <= '0'; end if;
    end if;
    if addr(23 downto 11)=x"00"&"11010" then cached <= '0'; end if; -- $D000-$D7FF
    if is_x(addr) then cached <= '0'; mapped <= (others=>'0'); end if;
  end process;

  with_cpu : if mode=1 generate
    cpu : entity work.cpu_65816
    port map (clk=>clk, reset_n=>client_reset_n, rdy_in=>ready, irq_n=>irq_n, nmi_n=>nmi_n, d=>data_out, q=>q65, addr=>c_addr65,
      addr_next_out=>c_next65, rwb=>rwb, vda=>vda, vpa=>vpa, stopped=>stopped);
    addr <= c_addr65; addr_next <= c_next65; valid <= vda or vpa; write_n <= rwb; data_in <= q65;
  end generate;
  without_cpu : if mode/=1 generate
    addr <= d_addr; addr_next <= d_next; valid <= d_valid; write_n <= d_write_n; data_in <= d_data; stopped <= '0';
    process(clk,client_reset_n) begin
      if client_reset_n='0' then
        d_addr <= (others=>'0'); d_valid <= '0'; d_write_n <= '1';
      elsif rising_edge(clk) and ready='1' then
        d_addr <= d_next; d_valid <= d_valid_next; d_write_n <= d_write_n_next; d_data <= d_data_next;
      end if;
    end process;
  end generate;

  -- the next access of modes 0 and 2
  process
    variable s1 : positive := seed;
    variable s2 : positive := 5;
    variable x : real;
    variable a, n : natural := 0;
    variable av : std_logic_vector(23 downto 0);
    variable k : character;
    file f : text;
    variable l : line;
    impure function rnd(n : integer) return integer is begin uniform(s1,s2,x); return integer(floor(x*real(n))); end;
  begin
    if mode=1 then wait; end if;
    if mode=2 then file_open(f,trace_file,read_mode); end if;
    loop
      d_valid_next <= '1'; d_write_n_next <= '1';
      if mode=0 then
        n := rnd(16);
        if n<4 then a := rnd(512);                                         -- pages 0 and 1
        elsif n<10 then a := (a/16)*16+((a mod 16)+1) mod 16;              -- on in the same line
        elsif n<12 then a := (a+1) mod 2**24;
        elsif n<14 then a := rnd(8)*65536+rnd(3)*8192+rnd(64);             -- lines with the same place in the cache
        elsif n<15 then a := rnd(4)*65536+rnd(65536);
        end if;                                                            -- or the same byte again
        if rnd(3)=0 then d_write_n_next <= '0'; end if;
        if rnd(6)=0 then d_valid_next <= '0'; end if;
      else
        if endfile(f) then d_valid_next <= '0';
        else
          readline(f,l);
          if l(l'left)='-' then d_valid_next <= '0';
          else
            hread(l,av); read(l,k); read(l,k); a := to_integer(unsigned(av));
            if k='W' then d_write_n_next <= '0'; end if;
          end if;
        end if;
      end if;
      d_next <= std_logic_vector(to_unsigned(a,24));
      d_data_next <= std_logic_vector(to_unsigned(rnd(256),8));
      wait until rising_edge(clk) and ready='1' and client_reset_n='1';
    end loop;
  end process;

  -- check each step of the CPU
  process(clk)
    variable a, where_recent, n_valid, n_read, n_slow : natural := 0;
    variable s1 : positive := seed+7;
    variable s2 : positive := 7;
    variable x : real;
    variable want : byte;
  begin
    if rising_edge(clk) then
      uniform(s1,s2,x);
      hold_random <= '0';
      if x*100.0<real(hold_percent) then hold_random <= '1'; end if;
      if mode=1 then
        if x<0.002 then irq_n <= not irq_n; end if;
        if x>0.9995 then nmi_n <= not nmi_n; end if;
      end if;
      if client_reset_n='1' and hold_all='0' and step<steps then clocks <= clocks+1; end if;
      waited <= waited+1;
      if ready='1' or client_reset_n='0' or hold_all='1' then waited <= 0; end if;
      assert waited<5000 or stopped='1' report "the CPU waits for ever" severity failure;
      assert slow_request='0' or req(1).valid='0' report "a slow access before the writes" severity failure;
      if ready='1' and client_reset_n='1' then
        assert hold='0' report "the CPU went on with HOLD" severity failure;
        step <= step+1;
        if valid='1' then
          assert not is_x(addr) report "address X" severity failure;
          if step<steps then n_valid := n_valid+1; end if;
          a := to_integer(unsigned(mapped));
          if write_n='1' then
            if cached='1' then want := memory.get(a); else want := slow.get(a); if step<steps then n_slow := n_slow+1; end if; end if;
            assert data_out=std_logic_vector(to_unsigned(want,8))
              report "read "&to_hstring(addr)&": "&to_hstring(data_out)&", should be "&integer'image(want)&" step "&integer'image(step) severity failure;
            n_read := n_read+1;
          elsif cached='1' then
            memory.set(a,to_integer(unsigned(data_in)));
            recent(where_recent) <= a;
            where_recent := (where_recent+1) mod recent_size;
          else
            assert slow.get(a)=to_integer(unsigned(data_in)) report "slow write" severity failure;
          end if;
        end if;
        if step=steps then
          report "mode "&integer'image(mode)&" seed "&integer'image(seed)&": "&integer'image(steps)&" cycles of the CPU, "&integer'image(n_valid)&
            " of them accesses ("&integer'image(n_slow)&" slow reads), in "&integer'image(clocks)&" clocks. PASSED";
          finished <= true;
        end if;
      end if;
    end if;
  end process;

  -- the slow side
  process
    variable s1 : positive := seed+70;
    variable s2 : positive := 3;
    variable x : real;
    variable a : natural;
    variable was : std_logic_vector(23 downto 0);
  begin
    wait until rising_edge(clk) and slow_request='1';
    was := addr;
    uniform(s1,s2,x);
    for i in 1 to integer(floor(x*20.0)) loop wait until rising_edge(clk); end loop;
    assert slow_request='1' and addr=was and cached='0' and valid='1' report "the slow request went away" severity failure;
    a := to_integer(unsigned(mapped));
    if write_n='0' then slow.set(a,to_integer(unsigned(data_in))); end if;
    slow_data <= std_logic_vector(to_unsigned(slow.get(a),8));
    slow_ready <= '1';
    wait until rising_edge(clk);
    slow_ready <= '0'; slow_data <= x"XX";
    wait until rising_edge(clk);
    assert slow_request='0' report "slow request after ready" severity failure;
  end process;

  -- another master that keeps the SDRAM busy
  process
    variable a : natural := 0;
  begin
    if gap=0 then wait; end if;
    for i in 1 to gap loop wait until rising_edge(clk); end loop;
    if hold_all='0' then
      a := (a+1027) mod 2**20;
      other_gap.valid <= '1'; other_gap.addr <= std_logic_vector(to_unsigned(2**22+a,23)); other_gap.len <= "111";
      wait until rising_edge(clk) and rsp(0).ready='1' and req(0).valid='1';
      other_gap.valid <= '0';
      for i in 0 to 7 loop wait until rising_edge(clk) and rsp(0).rvalid='1'; end loop;
    end if;
  end process;

  -- start, and the other master that changes things
  process
    file f : text;
    variable l : line;
    variable b : std_logic_vector(7 downto 0);
    variable a : natural := 0;
    variable s1 : positive := seed+700;
    variable s2 : positive := 11;
    variable x : real;
    impure function rnd(n : integer) return integer is begin uniform(s1,s2,x); return integer(floor(x*real(n))); end;
    procedure clock(n : natural) is begin for i in 1 to n loop wait until rising_edge(clk); end loop; end;
  begin
    if memory_file/="" then
      file_open(f,memory_file,read_mode);
      while not endfile(f) loop readline(f,l); hread(l,b); memory.set(a,to_integer(unsigned(b))); a := a+1; end loop;
    end if;
    wait until rising_edge(clk) and sdram_ready='1';
    client_reset_n <= '1';
    if mode=2 then wait; end if;
    loop
      for i in 1 to 2000+rnd(20000) loop wait until rising_edge(clk); exit when stopped='1'; end loop;
      hold_all <= '1';
      clock(300); -- the writes go to the memory
      for i in 0 to recent_size-1 loop
        a := recent(i);
        other.valid <= '1'; other.write <= '0'; other.addr <= std_logic_vector(to_unsigned(a/4,23)); other.len <= "000";
        wait until rising_edge(clk) and rsp(0).ready='1';
        other.valid <= '0';
        wait until rising_edge(clk) and rsp(0).rvalid='1';
        assert to_integer(unsigned(rsp(0).rdata((a mod 4)*8+7 downto (a mod 4)*8)))=memory.get(a) report "the SDRAM is wrong at "&integer'image(a) severity failure;
      end loop;
      if rnd(4)/=0 then
        for i in 0 to 40 loop
          if rnd(2)=0 then a := recent(rnd(recent_size)); else a := rnd(2**18); end if;
          if i=0 and cached='1' then a := to_integer(unsigned(mapped)); end if; -- what the CPU waits for
          b := std_logic_vector(to_unsigned(rnd(256),8));
          if b=x"DB" or b=x"CB" then b := x"EA"; end if;
          memory.set(a,to_integer(unsigned(b)));
          other.valid <= '1'; other.write <= '1'; other.addr <= std_logic_vector(to_unsigned(a/4,23)); other.data <= b&b&b&b;
          other.be <= std_logic_vector(to_unsigned(2**(a mod 4),4));
          wait until rising_edge(clk) and rsp(0).ready='1';
          other.valid <= '0';
        end loop;
        clock(rnd(3)+1);
        bank_switch <= not bank_switch;
        clear <= '1'; clock(1); clear <= '0';
      end if;
      if stopped='1' or rnd(8)=0 then
        clock(600); client_reset_n <= '0'; clock(2); client_reset_n <= '1';
      end if;
      hold_all <= '0';
    end loop;
  end process;

  process begin
    wait until finished for 1 sec; assert finished report "too slow" severity failure; wait;
  end process;
end tb;
