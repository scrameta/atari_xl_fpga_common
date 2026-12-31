-- sdram_multiport and sdram_cache against sdram_model, with random accesses.
-- * port 0 is the cache, used as the address decoder does. Bytes, words and longs, reads and writes
-- * ports 1 to 3 do bursts of random length and single words, straight on the controller
-- Everything read is compared with what was written. The model checks the SDRAM's rules, including refresh.
-- First it measures how long reads take, and how much data goes through.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use work.sdram_pkg.all;

entity tb_sdram is
	generic (
		seed : natural := 1;
		accesses : natural := 40000;
		paced : natural := 0;           -- 1: one access each 32 clocks, as the Atari does at normal speed
		limit : natural := 0;           -- if not 0, no access of the cache's side may take more clocks
		fast_command : natural := 1;
		registered : natural := 0;      -- of the cache
		row_width : natural := 13;
		column_width : natural := 9);
end tb_sdram;

architecture sim of tb_sdram is
	constant half : time := 4.348 ns;       -- 115MHz
	constant out_delay : time := 3 ns;      -- of the FPGA's outputs, the clock too
	constant total_bits : natural := row_width+column_width+3;
	signal clk_sdram, clk : std_logic := '0';
	signal dram_clk : std_logic := '0';
	signal reset_n : std_logic := '0';
	signal req : sdram_request_array(0 to 3) := (others=>sdram_request_none);
	signal rsp : sdram_response_array(0 to 3);
	signal refresh, ready : std_logic := '0';
	signal c_addr, m_addr : std_logic_vector(row_width-1 downto 0);
	signal c_ctl, m_ctl : std_logic_vector(8 downto 0);
	signal dq : std_logic_vector(15 downto 0);
	signal refreshes, activates, reads, writes : natural;

	signal data_in, data_out : std_logic_vector(31 downto 0) := (others=>'0');
	signal address_in : std_logic_vector(22 downto 0) := (others=>'0');
	signal write_en, request, byte_access, word_access, longword_access, complete : std_logic := '0';
	signal read_en : std_logic;
	signal cycle : natural := 0;
	signal measured : std_logic := '0';
	signal finished : std_logic_vector(0 to 3) := "0000";
	signal beats : natural := 0;
begin
	process
	begin
		wait for half; clk_sdram <= '1'; clk <= not clk;
		wait for half; clk_sdram <= '0';
		if finished="1111" then wait; end if;
	end process;
	dram_clk <= transport not clk_sdram after out_delay;
	m_ctl <= transport c_ctl after out_delay;
	m_addr <= transport c_addr after out_delay;
	reset_n <= '1' after 100 ns;

	dut : entity work.sdram_multiport
	generic map (ports=>4, fast_command=>fast_command, row_width=>row_width, column_width=>column_width, t_powerup_us=>2)
	port map (CLK_SYSTEM=>clk, CLK_SDRAM=>clk_sdram, RESET_N=>reset_n, REQ=>req, RSP=>rsp, REFRESH=>refresh, READY=>ready,
		SDRAM_ADDR=>c_addr, SDRAM_DQ=>dq, SDRAM_BA0=>c_ctl(0), SDRAM_BA1=>c_ctl(1), SDRAM_CKE=>c_ctl(2), SDRAM_CS_N=>c_ctl(3),
		SDRAM_RAS_N=>c_ctl(4), SDRAM_CAS_N=>c_ctl(5), SDRAM_WE_N=>c_ctl(6), SDRAM_ldqm=>c_ctl(7), SDRAM_udqm=>c_ctl(8));

	model : entity work.sdram_model
	generic map (row_width=>row_width, column_width=>column_width)
	port map (clk=>dram_clk, cke=>m_ctl(2), cs_n=>m_ctl(3), ras_n=>m_ctl(4), cas_n=>m_ctl(5), we_n=>m_ctl(6), ldqm=>m_ctl(7), udqm=>m_ctl(8),
		ba=>m_ctl(1 downto 0), addr=>m_addr, dq=>dq, refreshes=>refreshes, activates=>activates, reads=>reads, writes=>writes);

	cache : entity work.sdram_cache
	generic map (registered=>registered)
	port map (CLK=>clk, RESET_N=>reset_n, DATA_IN=>data_in, ADDRESS_IN=>address_in, READ_EN=>read_en, WRITE_EN=>write_en, REQUEST=>request,
		BYTE_ACCESS=>byte_access, WORD_ACCESS=>word_access, LONGWORD_ACCESS=>longword_access, COMPLETE=>complete, DATA_OUT=>data_out,
		REQ=>req(0), RSP=>rsp(0));
	read_en <= not write_en;

	process(clk)
	begin
		if rising_edge(clk) then
			cycle <= cycle+1;
			for i in 0 to 3 loop
				if rsp(i).rvalid='1' then beats <= beats+1; end if;
			end loop;
			-- antic: 9 refresh cycles in a line of 114, each 32 clocks
			refresh <= '0';
			if (cycle/32) mod 114 >= 25 and (cycle/32) mod 114 < 61 and (cycle/32) mod 4 = 1 then refresh <= '1'; end if;
		end if;
	end process;

	-- the decoder's side
	process
		type ram_t is array(0 to 2**19-1) of integer range -1 to 255;
		type ram_p is access ram_t;
		variable ram : ram_p := new ram_t'(others=>-1);
		variable s1 : positive := seed; variable s2 : positive := 77;
		variable x : real;
		variable a, size, first, b, page : natural := 0;
		variable start : natural;
		variable hits, misses, miss_clocks, longest, next_cycle : natural := 0;
		impure function rnd(n : natural) return natural is
		begin uniform(s1,s2,x); return integer(floor(x*real(n))); end;
		procedure cpu(wr : std_logic; ad : natural; sz : natural; d : std_logic_vector(31 downto 0); clocks : out natural) is
			variable n : natural := 0;
		begin
			address_in <= std_logic_vector(to_unsigned(ad,23)); write_en <= wr; data_in <= d;
			byte_access <= '0'; word_access <= '0'; longword_access <= '0';
			case sz is when 1 => byte_access <= '1'; when 2 => word_access <= '1'; when others => longword_access <= '1'; end case;
			request <= '1';
			loop
				wait until falling_edge(clk); -- outputs have settled
				if complete='1' then exit; end if;
				wait until rising_edge(clk); n := n+1;
				request <= '0';
				assert n<2000 report "no answer" severity failure;
			end loop;
			clocks := n;
		end;
		procedure idle(n : natural) is
		begin
			for i in 1 to n loop wait until rising_edge(clk); request <= '0'; write_en <= '0'; end loop;
		end;
		variable n : natural;
		variable d : std_logic_vector(31 downto 0);
	begin
		wait until rising_edge(clk) and ready='1';
		idle(600); -- the tags are cleared
		-- latency
		cpu('1',16#10000#,4,x"33221100",n); report "write: complete after " & integer'image(n) & " clocks"; idle(20);
		cpu('0',16#10000#,1,x"00000000",n); report "read, not in the cache: " & integer'image(n) & " clocks"; idle(20);
		cpu('0',16#10001#,1,x"00000000",n); report "read, in the cache: " & integer'image(n) & " clocks"; idle(20);
		cpu('0',16#10010#,1,x"00000000",n); report "read, row open: " & integer'image(n) & " clocks"; idle(20);
		cpu('0',16#20000#,1,x"00000000",n); report "read, another row of the same bank open: " & integer'image(n) & " clocks"; idle(20);
		measured <= '1';
		-- random. Some pages that fight for the same lines, and some locality
		for t in 1 to accesses loop
			if rnd(8)=0 then page := rnd(12); b := rnd(1024); end if;
			b := (b + rnd(9)) mod 1024;
			a := (page mod 4)*8192 + (page/4)*65536 + b;
			case rnd(4) is when 0 => size := 2; when 1 => size := 4; when others => size := 1; end case;
			if size=4 then a := a/2*2; end if;
			if rnd(3)=0 then
				d := (others=>'-');
				for i in 0 to size-1 loop
					first := rnd(256);
					ram(a/4*4 + (a+i) mod 4) := first;
					d(i*8+7 downto i*8) := std_logic_vector(to_unsigned(first,8));
				end loop;
				for i in d'range loop if d(i)='-' then d(i) := '0'; end if; end loop;
				cpu('1',a,size,d,n);
			else
				cpu('0',a,size,x"00000000",n);
				if n=1+registered then hits := hits+1; else misses := misses+1; miss_clocks := miss_clocks+n; end if;
				for i in 0 to size-1 loop
					first := a/4*4 + (a+i) mod 4;
					if ram(first)>=0 then
						assert data_out(i*8+7 downto i*8)=std_logic_vector(to_unsigned(ram(first),8))
							report "cache: wrong data at " & integer'image(first) & " got " & to_hstring(data_out) severity failure;
					end if;
				end loop;
			end if;
			if n>longest then longest := n; end if;
			assert limit=0 or n<=limit report "an access took " & integer'image(n) & " clocks" severity failure;
			wait until rising_edge(clk); request <= '0';
			if paced=1 then
				if next_cycle<cycle then next_cycle := cycle; end if;
				while cycle<next_cycle loop idle(1); end loop;
				next_cycle := next_cycle+32;
			elsif rnd(3)=0 then idle(rnd(12)); else
				-- the next request can follow at once
				null;
			end if;
		end loop;
		report "random, all ports busy: " & integer'image(hits) & " hits, " & integer'image(misses) & " misses of "
			& real'image(round(10.0*real(miss_clocks)/real(misses))/10.0) & " clocks on average, the longest access " & integer'image(longest);
		finished(0) <= '1';
		wait;
	end process;

	-- the other ports, 64KB each: port 1 in bank 1, ports 2 and 3 both in banks 0, 2 and 3
	others_g : for p in 1 to 3 generate
		process
			type ram_t is array(0 to 16383) of std_logic_vector(31 downto 0);
			type known_t is array(0 to 16383) of boolean;
			type ram_p is access ram_t;
			type known_p is access known_t;
			variable ram : ram_p := new ram_t;
			variable known : known_p := new known_t'(others=>false);
			variable s1 : positive := seed+p; variable s2 : positive := 99;
			variable x : real;
			impure function rnd(n : natural) return natural is
			begin uniform(s1,s2,x); return integer(floor(x*real(n))); end;
			-- reads on their way: what must come, in order
			type queue_t is array(0 to 255) of std_logic_vector(31 downto 0);
			type flag_t is array(0 to 255) of boolean;
			variable queue : queue_t; variable check : flag_t;
			variable qin, qout : natural := 0;
			variable w, k, len, base_w, stay : natural := 0;
			variable r : sdram_request_t;
			variable pending : boolean := false;
			variable start_cycle, start_beats, left, wait_clocks, longest : natural := 0;
			impure function address(word : natural) return std_logic_vector is
				variable a : unsigned(24 downto 0) := (others=>'0');
			begin
				a(8 downto 2) := to_unsigned(word mod 128,7);
				a := a + shift_left(to_unsigned((word/128) mod 32 + p*64,25),column_width+1);
				if p=1 then
					a := a + shift_left(to_unsigned(word/4096*256,25),column_width+1);
					a(total_bits-1 downto total_bits-2) := "01";
				else
					case (word/4096) is
						when 0 => a(total_bits-1 downto total_bits-2) := "10";
						when 1 => a(total_bits-1 downto total_bits-2) := "11";
						when others => a(total_bits-1 downto total_bits-2) := "00"; a := a + shift_left(to_unsigned(1024+(word/4096)*32,25),column_width+1);
					end case;
				end if;
				return std_logic_vector(a(24 downto 2));
			end;
		begin
			req(p) <= sdram_request_none;
			wait until rising_edge(clk) and measured='1';
			loop
				wait until rising_edge(clk);
				if rsp(p).rvalid='1' then
					assert qin/=qout report "data without a read" severity failure;
					if check(qout mod 256) then
						assert rsp(p).rdata=queue(qout mod 256) report "port " & integer'image(p) & ": wrong data, got "
							& to_hstring(rsp(p).rdata) & " not " & to_hstring(queue(qout mod 256)) severity failure;
					end if;
					qout := qout+1;
				end if;
				if pending and rsp(p).ready='1' then
					pending := false; wait_clocks := 0;
				elsif pending then
					wait_clocks := wait_clocks+1;
					if wait_clocks>longest then longest := wait_clocks; end if;
				end if;
				if finished(0)='1' and not pending then
					req(p).valid <= '0';
					if qin=qout then exit; end if;
				elsif not pending then
					req(p).valid <= '0';
					if qin-qout<240 and (rnd(8)/=0) then
						if stay=0 then w := rnd(16384); stay := rnd(30); else stay := stay-1; end if;
						r := sdram_request_none;
						r.valid := '1';
						r.addr := address(w);
						len := 2**rnd(4);
						r.len := std_logic_vector(to_unsigned(len-1,3));
						if rnd(3)=0 then
							r.write := '1';
							r.be := std_logic_vector(to_unsigned(rnd(16),4));
							if rnd(2)=0 or not known(w) then r.be := "1111"; end if;
							r.data := std_logic_vector(to_unsigned(rnd(65536),16)) & std_logic_vector(to_unsigned(rnd(65536),16));
							for i in 0 to 3 loop
								if r.be(i)='1' then ram(w)(i*8+7 downto i*8) := r.data(i*8+7 downto i*8); end if;
							end loop;
							known(w) := true;
							len := 1;
						else
							for i in 0 to len-1 loop
								k := w/len*len + (w+i) mod len;
								queue(qin mod 256) := ram(k); check(qin mod 256) := known(k);
								qin := qin+1;
							end loop;
						end if;
						req(p) <= r; pending := true;
						w := (w+len) mod 16384;
					end if;
				end if;
			end loop;
			report "port " & integer'image(p) & ": " & integer'image(qout) & " words read, all right. A request waited at most "
				& integer'image(longest) & " clocks";
			finished(p) <= '1';
			wait;
		end process;
	end generate;

	process
		variable c, b : natural;
	begin
		wait until measured='1';
		wait until rising_edge(clk);
		c := cycle; b := beats+writes;
		wait until finished(0)='1';
		report "all ports together: " & integer'image((beats+writes-b)*100/(cycle-c)) & "% of the clocks moved a 32 bit word. "
			& integer'image(refreshes) & " refreshes, " & integer'image(activates) & " activates in " & integer'image(cycle) & " clocks";
		wait;
	end process;
end sim;
