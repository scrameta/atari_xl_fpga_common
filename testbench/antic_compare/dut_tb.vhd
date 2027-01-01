-- Runs antic.vhdl with the timing that the core gives it, and writes one line for each machine cycle. See run.py.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use std.env.all;

entity dut_tb is
	generic
	(
		dir : string;
		pal : integer := 1;
		cycles : integer := 1000;
		reads : integer := 0;
		cycle_length : integer := 16
	);
end entity;

architecture sim of dut_tb is
	type mem_type is array(0 to 65535) of std_logic_vector(7 downto 0);
	impure function load_mem return mem_type is
		file f : text open read_mode is dir & "/mem.hex";
		variable l : line;
		variable b : std_logic_vector(7 downto 0);
		variable m : mem_type;
	begin
		for i in m'range loop
			readline(f, l);
			hread(l, b);
			m(i) := b;
		end loop;
		return m;
	end function;
	constant mem : mem_type := load_mem;

	constant ready_phase : integer := 3; -- the clock in which the memory has the data

	signal clk : std_logic := '0';
	signal reset_n : std_logic := '0';
	signal phase : integer range 0 to cycle_length-1 := 0;
	signal enable_179 : std_logic;

	type access_type is (access_memory, access_read, access_write);
	signal cpu_access : access_type := access_memory;
	signal cpu_addr : std_logic_vector(3 downto 0) := (others => '0');
	signal cpu_data : std_logic_vector(7 downto 0) := (others => '0');
	signal wr_en, ready_antic, ready_cpu : std_logic;
	signal memory_data, data_out : std_logic_vector(7 downto 0);
	signal lightpen : std_logic := '1';
	signal nmi_n, rdy, fetch, refresh : std_logic;
	signal next_cycle_type : std_logic_vector(2 downto 0);
	signal an : std_logic_vector(2 downto 0);
	signal fetch_addr, next_addr : std_logic_vector(15 downto 0);
	signal hcount : std_logic_vector(7 downto 0);
	signal vcount : std_logic_vector(8 downto 0);
	signal pal_s : std_logic;
begin
	clk <= not clk after 5 ns;
	reset_n <= '1' after 52 ns;
	pal_s <= '1' when pal /= 0 else '0';

	-- The 6502's access starts in the first clock of the cycle. Registers answer at once, memory later. ANTIC's fetches have priority
	enable_179 <= '1' when phase = cycle_length-1 else '0';
	wr_en <= '1' when cpu_access = access_write and phase = 0 else '0';
	ready_antic <= '1' when fetch = '1' and phase = ready_phase else '0';
	ready_cpu <= '1' when fetch = '0' and refresh = '0' and
		((cpu_access = access_memory and phase = ready_phase) or (cpu_access /= access_memory and phase = 0)) else '0';
	memory_data <= mem(to_integer(unsigned(fetch_addr))) when fetch = '1' else
		data_out when cpu_access = access_read else cpu_data;

	process(clk)
		file f_writes : text open read_mode is dir & "/writes_done.txt";
		file f_lp : text open read_mode is dir & "/lp.txt";
		file f_trace : text open write_mode is dir & "/dut.txt";
		variable l : line;
		variable cycle : integer := -1;
		variable w_cycle, lp_cycle : integer := -2; -- -2: nothing read yet. -1: no more
		variable w_addr, w_data, lp_level, which : integer := 0;
		variable own_antic, own_refresh, s_rdy, s_nmi, halt_n : std_logic;
		variable s_data : std_logic_vector(7 downto 0);
		variable s_addr, s_next_addr : std_logic_vector(15 downto 0);
		variable an0 : std_logic_vector(2 downto 0);

		procedure next_write is begin
			w_cycle := -1;
			if not endfile(f_writes) then
				readline(f_writes, l);
				read(l, w_cycle); read(l, w_addr); read(l, w_data);
			end if;
		end procedure;
		procedure next_lp is begin
			lp_cycle := -1;
			if not endfile(f_lp) then
				readline(f_lp, l);
				read(l, lp_cycle); read(l, lp_level);
			end if;
		end procedure;
	begin
		if rising_edge(clk) and reset_n = '1' then
			if w_cycle = -2 then
				next_write;
				next_lp;
			end if;

			if phase = 0 then -- as the 6502 sees them when its access ends
				own_antic := fetch;
				own_refresh := refresh;
				s_rdy := rdy;
				halt_n := '1' when next_cycle_type = "000" else '0';
				s_nmi := nmi_n;
				s_data := data_out;
				s_addr := fetch_addr;
				s_next_addr := next_addr;
			end if;
			if phase = cycle_length/2-1 then
				an0 := an;
			end if;
			if phase = cycle_length/8 and cycle >= 0 and lp_cycle = cycle then
				lightpen <= '0' when lp_level = 0 else '1';
				next_lp;
			end if;

			phase <= (phase + 1) mod cycle_length;
			if enable_179 = '1' then
				if cycle >= 0 then
					write(l, cycle); write(l, ' ');
					write(l, to_integer(unsigned(vcount))); write(l, ' ');
					write(l, to_integer(unsigned(hcount))); write(l, ' ');
					if own_refresh = '1' then write(l, 'R');
					elsif own_antic = '1' then write(l, 'D');
					else write(l, 'C'); end if;
					write(l, ' '); hwrite(l, s_addr);
					write(l, ' '); write(l, s_rdy);
					write(l, ' '); write(l, s_nmi);
					write(l, ' '); write(l, an0);
					write(l, ' '); write(l, an); write(l, ' ');
					write(l, halt_n); write(l, ' ');
					if next_cycle_type /= "001" then
						write(l, string'("-"));
					elsif s_next_addr = next_addr then -- the whole cycle
						hwrite(l, next_addr);
					else
						write(l, string'("changed"));
					end if;
					write(l, ' ');
					if cpu_access = access_read and own_antic = '0' and own_refresh = '0' then
						hwrite(l, s_data);
					else
						write(l, string'("--"));
					end if;
					writeline(f_trace, l);
					cycle := cycle + 1;
				-- The missile DMA is fetched after hcount=0. This is cycle 0 of a line
				elsif unsigned(vcount) = 1 and unsigned(hcount) = 0 then
					cycle := 0;
				end if;
				if cycle = cycles then
					finish;
				end if;

				cpu_access <= access_memory;
				cpu_addr <= "0000";
				if cycle >= 0 then
					cpu_data <= std_logic_vector(to_unsigned((cycle * 37 + 11) mod 256, 8));
					if w_cycle = cycle then
						cpu_access <= access_write;
						cpu_addr <= std_logic_vector(to_unsigned(w_addr mod 16, 4));
						cpu_data <= std_logic_vector(to_unsigned(w_data, 8));
						next_write;
					elsif reads = 1 then
						cpu_access <= access_read;
						cpu_addr <= x"b";
					elsif reads = 2 then
						cpu_access <= access_read;
						cpu_addr <= x"f";
					elsif cycle mod 5 = 0 then
						cpu_access <= access_read;
						which := (cycle / 5) mod 4;
						case which is
							when 0 => cpu_addr <= x"b";
							when 1 => cpu_addr <= x"c";
							when 2 => cpu_addr <= x"d";
							when others => cpu_addr <= x"f";
						end case;
					end if;
				end if;
			end if;
		end if;
	end process;

	dut : entity work.antic
	generic map (cycle_length => cycle_length)
	port map
	(
		CLK => clk, ADDR => cpu_addr, CPU_DATA_IN => cpu_data, WR_EN => wr_en, RESET_N => reset_n,
		MEMORY_READY_ANTIC => ready_antic, MEMORY_READY_CPU => ready_cpu, MEMORY_DATA_IN => memory_data,
		ANTIC_ENABLE_179 => enable_179, PAL => pal_s, lightpen => lightpen,
		DATA_OUT => data_out, NMI_N_OUT => nmi_n, ANTIC_READY => rdy, AN => an,
		dma_fetch_out => fetch, dma_address_out => fetch_addr, refresh_out => refresh, next_cycle_type => next_cycle_type, next_dma_address => next_addr,
		hcount_out => hcount, vcount_out => vcount
	);
end architecture;
