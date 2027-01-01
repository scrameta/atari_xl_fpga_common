---------------------------------------------------------------------------
-- Checks the POKEY reference model (pokey_decap) at its pins against what is
-- documented for the real chip. Each test is one run: see run.sh.
---------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE ieee.numeric_std.all;
use std.textio.all;
use std.env.all;

entity tb_pokey_decap is
  generic (test : string := "random");
end entity;

architecture tb of tb_pokey_decap is
  constant T : time := 560 ns;
  signal PHI2 : std_logic := '0';
  signal A : std_logic_vector(3 downto 0) := x"0";
  signal D, PAD : std_logic_vector(7 downto 0);
  signal RW : std_logic := '1';
  signal CS0 : std_logic := '1';
  signal IRQ, SID, SOD, BCLK, OCLK, KR1, KR2 : std_logic;
  signal K : std_logic_vector(5 downto 0);
  signal AUD1, AUD2, AUD3, AUD4 : std_logic_vector(3 downto 0);
  signal cyc : integer := 0;
  signal key : integer := -1;          -- the key held down, 0-63
  signal ctrl, shift, brk : boolean := false;
  signal loopback : boolean := false;
  signal sid_drv : std_logic := '1';
  type ints is array (0 to 7) of integer;
  signal pot_delay : ints := (others => 1000000);   -- cycles to charge
begin
  clock : process begin
    PHI2 <= '0'; wait for T/2; PHI2 <= '1'; wait for T/2; cyc <= cyc + 1;
  end process;

  IRQ <= 'H'; SOD <= 'H'; BCLK <= 'H'; OCLK <= 'H';
  SID <= to_x01(SOD) when loopback else sid_drv;

  -- keyboard: K is the inverted scan count, as wired to the 4051s
  process (K, key, ctrl, shift, brk)
    variable n : integer;
  begin
    KR1 <= '1'; KR2 <= '1';
    n := to_integer(unsigned(not K));
    if n = key then KR1 <= '0'; end if;
    if (n = 0 and ctrl) or (n = 16 and shift) or (n = 48 and brk) then KR2 <= '0'; end if;
  end process;

  pots : for i in 0 to 7 generate
    process
      variable n : integer;
    begin
      PAD(i) <= 'L'; n := 0;
      -- charges from the moment the chip stops pulling low
      loop
        wait until falling_edge(PHI2);
        if PAD(i) = '0' then n := 0; PAD(i) <= 'L';
        else n := n + 1; if n >= pot_delay(i) then PAD(i) <= 'H'; end if; end if;
      end loop;
    end process;
  end generate;

  dut : entity work.pokey_decap port map (PHI2 => PHI2, A => A, D => D, RW => RW, CS0 => CS0, CS1 => '1',
    IRQ => IRQ, K => K, KR1 => KR1, KR2 => KR2, PAD => PAD, SID => SID, SOD => SOD, BCLK => BCLK, OCLK => OCLK,
    AUD1 => AUD1, AUD2 => AUD2, AUD3 => AUD3, AUD4 => AUD4);

  main : process
    variable v, v2 : integer;
    variable errors : integer := 0;

    procedure wr(r, x : integer) is
    begin
      wait until falling_edge(PHI2); wait for 30 ns;
      A <= std_logic_vector(to_unsigned(r, 4)); RW <= '0'; CS0 <= '0';
      wait until rising_edge(PHI2); wait for 100 ns;
      D <= std_logic_vector(to_unsigned(x, 8));
      wait until falling_edge(PHI2); wait for 20 ns;
      D <= (others => 'H'); CS0 <= '1'; RW <= '1';
    end procedure;
    procedure rd(r : integer; x : out integer) is
    begin
      wait until falling_edge(PHI2); wait for 30 ns;
      A <= std_logic_vector(to_unsigned(r, 4)); RW <= '1'; CS0 <= '0';
      wait until falling_edge(PHI2);
      assert not is_x(D) report "read of X" severity error;
      x := to_integer(unsigned(to_x01(D)));
      wait for 20 ns; CS0 <= '1';
    end procedure;
    procedure run(n : integer) is begin
      for i in 1 to n loop wait until falling_edge(PHI2); end loop;
    end procedure;
    procedure check(what : string; got, want : integer) is
    begin
      if got = want then report what & " = " & integer'image(got) & " ok";
      else report what & " = " & integer'image(got) & ", expected " & integer'image(want) severity warning; errors := errors + 1; end if;
    end procedure;
    procedure reset is begin
      wr(15, 0); run(300); wr(15, 3);
      for i in 0 to 8 loop wr(i, 0); end loop; wr(14, 0);
    end procedure;
    -- cycles between two edges of a pure tone on channel c, after a few
    procedure tone(c : integer; n : out integer) is
      variable t0 : integer;
      procedure e is begin
        case c is when 1 => wait on AUD1 for 100 ms; when 2 => wait on AUD2 for 100 ms;
                  when 3 => wait on AUD3 for 100 ms; when others => wait on AUD4 for 100 ms; end case;
      end procedure;
    begin
      e; e; e; t0 := cyc; e; n := cyc - t0;
    end procedure;
    type bytes is array (natural range <>) of integer;
    variable hist : bytes(0 to 1099);
    variable lf : std_logic_vector(16 downto 0);
    variable same : integer;
  begin
    D <= (others => 'H');
    reset;
    if test = "random" then
      wr(8, 16#80#); run(20);
      for i in hist'range loop rd(10, hist(i)); end loop;   -- one read every two cycles
      for p in 1 to 511 loop
        same := 1;
        for i in 0 to 510 loop if hist(i) /= hist(i+p) then same := 0; exit; end if; end loop;
        if same = 1 then v := p; exit; end if;
      end loop;
      check("9-bit poly period", v, 511);
      -- poly 4 and poly 5, inside the chip
      for c in hist'range loop wait until falling_edge(PHI2); hist(c) := 0;
        if << signal .tb_pokey_decap.dut.sheet4.poly4Out : std_logic >> = '1' then hist(c) := 1; end if;
        if << signal .tb_pokey_decap.dut.sheet4.poly5Out : std_logic >> = '1' then hist(c) := hist(c) + 2; end if;
      end loop;
      for m in 0 to 1 loop
        for p in 1 to 511 loop
          same := 1;
          for i in 0 to 510 loop if (hist(i)/(m+1)) mod 2 /= (hist(i+p)/(m+1)) mod 2 then same := 0; exit; end if; end loop;
          if same = 1 then v := p; exit; end if;
        end loop;
        check("poly " & integer'image(m+4) & " period", v, 15 + 16*m);
      end loop;
      -- 17-bit poly: each new bit 7 of RANDOM is the one of 17 cycles ago xor the one of 12
      -- cycles ago (xnor in the chip, but RANDOM reads inverted)
      wr(8, 0); run(40);
      A <= x"A"; CS0 <= '0'; run(2);                          -- a read in every cycle
      for i in hist'range loop wait until falling_edge(PHI2); hist(i) := to_integer(unsigned(to_x01(D))); end loop;
      wait for 20 ns; CS0 <= '1';
      same := 0; v2 := 0;
      for i in 17 to hist'high loop
        if hist(i) mod 128 /= hist(i-1)/2 then same := same + 1; end if;
        if (hist(i)/128 + hist(i-17)/128 + hist(i-12)/128) mod 2 /= 0 then v2 := v2 + 1; end if;
      end loop;
      check("17-bit poly, bits that do not shift", same, 0);
      check("17-bit poly, bits off the recurrence", v2, 0);
      wr(15, 0); run(40); rd(10, v); check("RANDOM in init", v, 255); wr(15, 3);
    elsif test = "timers" then
      for c in 1 to 4 loop wr(2*c-1, 16#AF#); end loop;
      wr(0, 3); wr(2, 5); wr(4, 7); wr(6, 9);
      tone(1, v); check("ch1 64 kHz AUDF=3", v, 4*28);
      tone(2, v); check("ch2 64 kHz AUDF=5", v, 6*28);
      tone(3, v); check("ch3 64 kHz AUDF=7", v, 8*28);
      tone(4, v); check("ch4 64 kHz AUDF=9", v, 10*28);
      wr(8, 1); tone(1, v); tone(1, v); check("ch1 15 kHz AUDF=3", v, 4*114);
      wr(8, 16#60#); tone(1, v); tone(1, v); check("ch1 1.79 MHz AUDF=3", v, 3+4);
      tone(3, v); tone(3, v); check("ch3 1.79 MHz AUDF=7", v, 7+4);
      wr(0, 16#40#); tone(1, v); tone(1, v); check("ch1 1.79 MHz AUDF=$40", v, 64+4);
      wr(8, 16#78#); wr(0, 16#23#); wr(2, 1); wr(4, 16#45#); wr(6, 1); wr(9, 0);
      tone(2, v); tone(2, v); check("ch1+2 1.79 MHz AUDF=$123", v, 16#123#+7);
      tone(4, v); tone(4, v); check("ch3+4 1.79 MHz AUDF=$145", v, 16#145#+7);
    elsif test = "irq" then
      wr(0, 20); wr(8, 16#40#); wr(14, 1); wr(9, 0);
      wait until falling_edge(IRQ) for 1 ms; rd(14, v); check("IRQST timer 1, bits 7-4,2-0", v - (v/8 mod 2)*8, 16#F6#);
      wr(14, 0); run(3); rd(14, v); check("IRQST after IRQEN=0, serial out idle", v, 16#F7#); v := 1; if to_x01(IRQ) = '0' then v := 0; end if; check("IRQ pin released", v, 1);
    elsif test = "keyboard" then
      wr(14, 16#C0#); key <= 16#2A#; shift <= true;
      if to_x01(IRQ) /= '0' then wait until falling_edge(IRQ) for 40 ms; end if;
      rd(14, v); check("IRQST key", v, 16#B7#);
      rd(9, v); check("KBCODE shift+$2A", v, 16#6A#);
      rd(15, v); check("SKSTAT bits 3,2", (v/4) mod 4, 0);
      wr(14, 0); wr(14, 16#C0#); key <= -1; shift <= false; run(64*114*3); rd(15, v); check("SKSTAT bits 3,2 released", (v/4) mod 4, 3);
      brk <= true; if to_x01(IRQ) /= '0' then wait until falling_edge(IRQ) for 40 ms; end if;
      rd(14, v); check("IRQST break", v, 16#77#);
      brk <= false; key <= 16#15#; ctrl <= true; wr(14, 0); wr(14, 16#40#);
      wait until falling_edge(IRQ) for 40 ms; rd(9, v); check("KBCODE ctrl+$15", v, 16#95#);
    elsif test = "pots" then
      run(114*232);   -- the scan that is running since power-up: only its end discharges the capacitors
      for i in 0 to 7 loop pot_delay(i) <= 114*(10+20*i); end loop;
      wr(11, 0); run(114*50); rd(8, v); check("ALLPOT at line 50", v, 16#FC#);
      run(114*200); rd(8, v); check("ALLPOT at the end", v, 0);
      for i in 0 to 7 loop rd(i, v); report "POT" & integer'image(i) & " = " & integer'image(v);
        if abs(v - (10+20*i)) > 1 then check("POT", v, 10+20*i); end if; end loop;
      for i in 0 to 7 loop pot_delay(i) <= 1000000; end loop;
      run(114*3); wr(11, 0); run(114*232); rd(0, v); check("POT0 never charged", v, 228);
    elsif test = "serial" then
      -- 19200 baud: channels 3+4 at 1.79 MHz, as the OS sets them, output to input
      loopback <= true;
      wr(4, 40); wr(6, 0); wr(8, 16#28#); wr(15, 16#13#); run(30);
      wr(15, 16#73#); wr(15, 16#23#); 
      wr(13, 255); run(3000);   -- SOD is low until the first byte has gone
      rd(13, v); wr(10, 0); wr(14, 0); wr(14, 16#38#);
      for b in 0 to 2 loop
        v2 := (16#A5# + b*16#5B#) mod 256;
        wr(13, v2); v := 255;
        while true loop rd(14, v); exit when (v/32) mod 2 = 0; run(20); exit when cyc > 60000; end loop;
        rd(13, v); check("SERIN after SEROUT", v, v2);
        wr(14, 16#18#); wr(14, 16#38#);
      end loop;
      run(3000); rd(14, v); check("IRQST serial out done", (v/8) mod 2, 0);
      rd(15, v); check("SKSTAT errors", v/32, 7);
    end if;
    if errors = 0 then report test & " PASSED"; stop(0); else report test & " FAILED" severity error; stop(1); end if;
  end process;
end architecture;
