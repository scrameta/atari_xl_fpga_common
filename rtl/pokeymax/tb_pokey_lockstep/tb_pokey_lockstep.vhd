---------------------------------------------------------------------------
-- Runs pokey.vhdl and the reference model (pokey_decap) on the same stimulus
-- and writes what each does, one line for each 1.79 MHz cycle. compare.py makes
-- the stimulus and compares. Neither side is checked here.
--
-- A cycle is PHI2 low then high. The core's ENABLE_179 is the last clock of the
-- cycle and a write reaches it one clock later, as in the a8core (shared_enable).
---------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE ieee.numeric_std.all;
use std.textio.all;
use ieee.std_logic_textio.all;
use std.env.all;

entity tb_pokey_lockstep is
  generic (stim, trace : string);
end entity;

architecture tb of tb_pokey_lockstep is
  constant N : integer := 16;           -- clocks in a cycle
  constant TC : time := 35 ns;
  signal clk, en, we, reset_n, PHI2 : std_logic := '0';
  signal a : std_logic_vector(3 downto 0) := x"0";
  signal wd, qc, dc, pot : std_logic_vector(7 downto 0) := x"00";
  signal D, PAD : std_logic_vector(7 downto 0);
  signal RW : std_logic := '1';
  signal sid, ext_bclk : std_logic := '1';
  signal key : integer := -1;
  signal mods : std_logic_vector(3 downto 0) := "0000";   -- break, control, shift
  -- reference
  signal IRQ, SOD, BCLK, OCLK : std_logic;
  signal K : std_logic_vector(5 downto 0);
  signal a1, a2, a3, a4, c1, c2, c3, c4 : std_logic_vector(3 downto 0);
  signal kr, ckr : std_logic_vector(1 downto 0);
  -- core
  signal cirq, csod, coclk, cbo, cboe, cbi, cpr : std_logic;
  signal ck : std_logic_vector(5 downto 0);
  signal cpot : std_logic_vector(7 downto 0);

  function resp(scan : std_logic_vector(5 downto 0); held : integer; m : std_logic_vector(3 downto 0)) return std_logic_vector is
    variable r : std_logic_vector(1 downto 0) := "11"; variable c : integer;
  begin
    c := to_integer(unsigned(not scan));
    if c = held then r(0) := '0'; end if;
    if (c = 0 and m(1) = '1') or (c = 16 and m(0) = '1') or (c = 48 and m(2) = '1') then r(1) := '0'; end if;
    return r;
  end function;
begin
  IRQ <= 'H'; SOD <= 'H'; OCLK <= 'H'; BCLK <= '0' when ext_bclk = '0' else 'H';
  pads : for i in 0 to 7 generate PAD(i) <= 'H' when pot(i) = '1' else 'L'; end generate;
  kr <= resp(K, key, mods);  ckr <= resp(ck, key, mods);

  ref : entity work.pokey_decap port map (PHI2 => PHI2, A => a, D => D, RW => RW, CS0 => '0', CS1 => '1',
    IRQ => IRQ, K => K, KR1 => kr(0), KR2 => kr(1), PAD => PAD, SID => sid, SOD => SOD, BCLK => BCLK, OCLK => OCLK,
    AUD1 => a1, AUD2 => a2, AUD3 => a3, AUD4 => a4);

  cbi  <= ext_bclk and (cbo or not cboe);
  cpot <= pot when cpr = '0' else x"00";
  core : entity work.pokey generic map (CUSTOM_KEYBOARD_SCAN => 0) port map (CLK => clk, ENABLE_179 => en, ADDR => a,
    DATA_IN => wd, WR_EN => we, RESET_N => reset_n, keyboard_scan => ck, keyboard_response => ckr, POT_IN => cpot,
    SIO_IN1 => sid, DATA_OUT => qc, CHANNEL_0_OUT => c1, CHANNEL_1_OUT => c2, CHANNEL_2_OUT => c3, CHANNEL_3_OUT => c4,
    IRQ_N_OUT => cirq, SIO_OUT1 => csod, SIO_CLOCKIN_IN => cbi, SIO_CLOCKIN_OUT => cbo, SIO_CLOCKIN_OE => cboe,
    SIO_CLOCKOUT => coclk, POT_RESET => cpr);

  main : process
    file fi : text open read_mode is stim;
    file fo : text open write_mode is trace;
    variable li, lo : line;
    variable cnt, vk, vwe, vs, vb : integer;
    variable va, vm : std_logic_vector(3 downto 0);
    variable vd, vp : std_logic_vector(7 downto 0);
    variable next_we : std_logic := '0';
    variable next_d : std_logic_vector(7 downto 0);
    variable next_a : std_logic_vector(3 downto 0);
    variable mid : std_logic_vector(15 downto 0);

    procedure tick is begin clk <= '0'; wait for TC/2; clk <= '1'; wait for TC/2; end procedure;
  begin
    D <= (others => 'H');
    for i in 1 to 4 loop tick; end loop;
    reset_n <= '1';
    while not endfile(fi) loop
      readline(fi, li);
      read(li, cnt); read(li, vwe); hread(li, va); hread(li, vd); read(li, vs); read(li, vb); read(li, vk); hread(li, vm); hread(li, vp);
      for c in 1 to cnt loop
        -- clock 0: the write of the last cycle reaches the core
        wait for 5 ns;
        if next_we = '0' then a <= va; end if;
        sid <= '1' when vs = 1 else '0'; ext_bclk <= '1' when vb = 1 else '0';
        key <= vk; mods <= vm; pot <= vp;
        PHI2 <= '0';
        we <= next_we; wd <= next_d;
        wait for 15 ns; D <= (others => 'H'); 
        tick; we <= '0'; a <= va; RW <= '0' when vwe = 1 else '1';
        for i in 2 to N/2 loop tick; end loop;
        mid := a1 & a2 & a3 & a4;
        PHI2 <= '1';
        if vwe = 1 then wait for 10 ns; D <= vd; end if;
        for i in N/2+1 to N loop
          if i = N then en <= '1'; end if;
          tick; en <= '0';
        end loop;
        wait for 10 ns;
        hwrite(lo, a1 & a2 & a3 & a4); write(lo, ' '); hwrite(lo, mid);
        write(lo, string'(" ") & to_string(to_x01(IRQ)) & to_string(to_x01(SOD)) & to_string(to_x01(OCLK)) & to_string(to_x01(BCLK)) & " ");
        hwrite(lo, "00" & K); write(lo, ' '); hwrite(lo, to_x01(D)); write(lo, string'(" | "));
        hwrite(lo, c1 & c2 & c3 & c4);
        write(lo, string'(" ") & to_string(cirq) & to_string(csod) & to_string(coclk) & to_string(cbi) & " ");
        hwrite(lo, "00" & ck); write(lo, ' '); hwrite(lo, qc);
        write(lo, string'(" | ")); write(lo, vwe); hwrite(lo, va); hwrite(lo, vd);
        writeline(fo, lo);
        next_we := '1' when vwe = 1 else '0'; next_d := vd; next_a := va;
        exit when vwe = 2 and (to_x01(D) and vd) = x"00";  -- read until these bits are 0 on the reference model
      end loop;
    end loop;
    stop(0);
  end process;
end architecture;
