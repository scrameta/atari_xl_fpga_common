library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package tb_pkg is
  constant events : integer := 24;
  subtype event_t is std_logic_vector(75 downto 0);
  type log_t is array (0 to events-1) of event_t;

  type settings_t is record
    portb : std_logic_vector(7 downto 0);
    atari800mode : std_logic;
    ram_select : std_logic_vector(2 downto 0);
    cart_select : std_logic_vector(5 downto 0);
    rom_in_ram, vbxe_switch, vbxe_reg_base, covox_switch, cart_rd5, pbi_mpd_n, freezer_enable, freezer_activate, halt : std_logic;
    pbi_regions, pbi_bus_8000, pbi_bus_a000, pbi_bus_d800 : std_logic;
    memac_enable : std_logic;
    memac_cpu_window : std_logic_vector(3 downto 0);
    memac_antic_window : std_logic_vector(1 downto 0);
  end record;

  type bundle_t is record
    antic, dma, cpu, sample : std_logic;
    antic_delay, dma_delay, cpu_delay, sample_delay : integer;
    antic_addr : std_logic_vector(15 downto 0);
    dma_addr : std_logic_vector(23 downto 0);
    dma_write : std_logic;
    dma_width : std_logic_vector(2 downto 0);
    dma_data : std_logic_vector(31 downto 0);
    cpu_addr : std_logic_vector(15 downto 0);
    cpu_write : std_logic;
    cpu_data : std_logic_vector(7 downto 0);
    sample_urgent, sample_write : std_logic;
    sample_addr : std_logic_vector(15 downto 0);
    sample_data : std_logic_vector(7 downto 0);
    takeover : std_logic;
    window : std_logic_vector(15 downto 0);
  end record;

  type result_t is record
    log : log_t;
    count : integer;
    antic_data, cpu_data, sample_data : std_logic_vector(7 downto 0);
    dma_data : std_logic_vector(31 downto 0);
    antic_clock, cpu_clock, sample_clock, dma_clock : integer;
    trig3 : std_logic;
    freezer_state : std_logic_vector(2 downto 0);
  end record;
  constant result_none : result_t := (log=>(others=>(others=>'0')), count=>0, antic_data|cpu_data|sample_data=>x"00", dma_data=>x"00000000",
    antic_clock|cpu_clock|sample_clock|dma_clock=>-1, trig3=>'0', freezer_state=>"000");

  function hash(kind : integer; addr : std_logic_vector(23 downto 0)) return std_logic_vector;
  function sorted(log : log_t; count : integer) return log_t;
end tb_pkg;

package body tb_pkg is
  function hash(kind : integer; addr : std_logic_vector(23 downto 0)) return std_logic_vector is
    variable h : unsigned(31 downto 0);
  begin
    h := unsigned(addr)&to_unsigned(kind,8);
    for i in 0 to 2 loop
      h := h xor shift_right(h,15);
      h := resize(h*to_unsigned(16#2C1B3C6D#,32),32);
      h := h xor shift_right(h,12);
    end loop;
    return std_logic_vector(h);
  end;

  function sorted(log : log_t; count : integer) return log_t is
    variable l : log_t := log;
    variable t : event_t;
  begin
    for i in 1 to count-1 loop
      for j in i downto 1 loop
        if unsigned(l(j)) < unsigned(l(j-1)) then t := l(j); l(j) := l(j-1); l(j-1) := t; end if;
      end loop;
    end loop;
    return l;
  end;
end tb_pkg;
