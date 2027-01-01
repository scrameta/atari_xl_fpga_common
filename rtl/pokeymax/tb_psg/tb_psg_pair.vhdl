-- PSG_pair's mixing: the output must settle on the sum of the channels' volumes, however long the flash
-- takes for the volume curve (LATENCY clocks), and must not wrap when all six channels are loud in mono.
LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE ieee.numeric_std.all;
USE work.AudioTypes.all;

ENTITY tb_psg_pair IS
GENERIC (latency : integer := 1);
END tb_psg_pair;

ARCHITECTURE test OF tb_psg_pair IS
	signal clk, reset_n, enable : std_logic := '0';
	signal we : std_logic_vector(1 downto 0) := "00";
	signal addr : std_logic_vector(3 downto 0) := "0000";
	signal di : std_logic_vector(7 downto 0) := x"00";
	signal profile_addr : std_logic_vector(4 downto 0);
	signal request, ready : std_logic := '0';
	signal profile_data : std_logic_vector(15 downto 0) := x"0000";
	signal audio : UNSIGNED_AUDIO_TYPE(1 downto 0);

	-- linear, to full scale
	function volume(x : std_logic_vector(4 downto 0)) return integer is
	begin
		if (x="11111") then
			return 65535;
		end if;
		return to_integer(unsigned(x))*2048;
	end function volume;
BEGIN
	clk <= not(clk) after 5 ns;

	-- 2MHz from 57MHz
	process(clk)
		variable count : integer := 0;
	begin
		if (rising_edge(clk)) then
			count := (count+1) mod 29;
			enable <= '0';
			if (count=0) then
				enable <= '1';
			end if;
		end if;
	end process;

	process(clk)
		variable count : integer := 0;
	begin
		if (rising_edge(clk)) then
			ready <= '0';
			if (request='1' and ready='0') then
				count := count+1;
				if (count=latency) then
					ready <= '1';
					profile_data <= std_logic_vector(to_unsigned(volume(profile_addr),16));
					count := 0;
				end if;
			end if;
		end if;
	end process;

	psgs : entity work.PSG_pair
	PORT MAP
	(
		CLK => clk, RESET_N => reset_n,
		ENABLE_2MHZ => enable, ENABLE_1MHZ => '0', ENABLE_PHI2 => '0', EXT_CLK => '0',
		ADDR => addr, WRITE_ENABLE => we, DI => di, DO => open,
		FREQ => "00", STEREOMODE => "00", ENVELOPE16 => '0',
		PROFILE_ADDR => profile_addr, PROFILE_REQUEST => request, PROFILE_READY => ready, PROFILE_DATA => profile_data,
		AUDIO_OUT => audio
	);

	process
		alias channel is <<signal psgs.channel : PSG_CHANNEL_TYPE(5 downto 0)>>;
		variable sum, last, stable, checked, wrong : integer := 0;

		procedure write(psg, reg, value : integer) is
		begin
			wait until falling_edge(clk);
			addr <= std_logic_vector(to_unsigned(reg,4));
			di <= std_logic_vector(to_unsigned(value,8));
			we(psg) <= '1';
			wait until falling_edge(clk);
			we <= "00";
		end procedure write;

		procedure watch(clocks : integer) is
		begin
			for i in 1 to clocks loop
				wait until rising_edge(clk);
				sum := 0;
				for c in 0 to 5 loop
					sum := sum+volume(channel(c));
				end loop;
				sum := minimum(sum/4,65535);
				stable := stable+1;
				if (sum/=last) then
					stable := 0;
					last := sum;
				end if;
				-- time for the update in progress and a whole one
				if (stable>2*(12*(latency+1)+5)) then
					checked := checked+1;
					if (to_integer(audio(0))/=sum or to_integer(audio(1))/=sum) then
						wrong := wrong+1;
					end if;
				end if;
			end loop;
		end procedure watch;
	begin
		wait for 52 ns;
		reset_n <= '1';

		-- envelope and tones that change together
		write(0,7,16#38#); write(0,0,3); write(0,2,5); write(0,11,1); write(0,13,14); write(0,8,16); write(0,9,13);
		watch(20000);
		-- up to six channels at full volume
		for psg in 0 to 1 loop
			write(psg,7,16#3f#);
			for c in 8 to 10 loop
				write(psg,c,15);
				watch(1000);
			end loop;
		end loop;

		assert checked>1000 and wrong=0
			report "latency "&integer'image(latency)&": wrong in "&integer'image(wrong)&" of "&integer'image(checked)&" settled clocks" severity failure;
		report "latency "&integer'image(latency)&": ok";
		std.env.finish;
	end process;
END test;
