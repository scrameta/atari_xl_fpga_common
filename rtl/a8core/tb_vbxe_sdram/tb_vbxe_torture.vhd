-- testbench/vbxe_torture/torture.s on the whole core with PokeyMAX's samples and VBXE in one SDRAM. The program checks everything
-- itself. It prepares at 32x, then goes on at the speed to be tested.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use work.tb_vbxe_pkg.all;

entity tb_vbxe_torture is
	generic (turbo : positive := 1; rounds : positive := 6;
		program : string := "torture.bin"; wrong_pixel : boolean := false); -- with it test 4 must find errors, and no other
end tb_vbxe_torture;

architecture sim of tb_vbxe_torture is
	signal clk, clk_sdram, reset_n, ready : std_logic := '0';
	signal speed : std_logic_vector(5 downto 0);
	signal video : std_logic_vector(26 downto 0);
	signal results : std_logic_vector(63 downto 0);
	signal checksum : std_logic_vector(31 downto 0);
	signal blits : natural;
	signal slow : slow_t;
	alias prepared : std_logic_vector(7 downto 0) is results(7 downto 0);
	alias round : std_logic_vector(7 downto 0) is results(15 downto 8);
	signal failed : std_logic_vector(6 downto 0) := (others=>'0');
	alias errors : std_logic_vector(7 downto 0) is results(23 downto 16); -- the details are in the other bytes
	signal ran : std_logic_vector(6 downto 0) := (others=>'0'); -- the tests that have done something
begin
	speed <= std_logic_vector(to_unsigned(turbo,6)) when prepared=x"01" else std_logic_vector(to_unsigned(32,6));

	process
	begin
		wait for 4.348 ns; clk_sdram <= '1'; clk <= not clk;
		wait for 4.348 ns; clk_sdram <= '0';
	end process;

	system : entity work.tb_vbxe_system generic map (1,32,false,1,program)
	port map (clk,clk_sdram,reset_n,speed,ready,video,results,false,checksum,blits,slow);

	process(results,errors)
	begin
		if errors'event and errors/=x"00" then failed(to_integer(unsigned(results(30 downto 24)))) <= '1'; end if;
		if results(31)='1' then ran(to_integer(unsigned(results(30 downto 24)))) <= '1'; end if;
	end process;

	process
		variable start : time;
	begin
		wait until rising_edge(clk) and ready='1';
		for i in 1 to 600 loop wait until rising_edge(clk); end loop; -- the caches clear their tags
		reset_n <= '1';
		wait until prepared=x"01" for 400 ms;
		assert prepared=x"01" report "failure: the program doesn't get through its preparation" severity failure;
		report "prepared, " & integer'image(blits) & " bytes blitted";
		start := now; -- three frames at least, for the picture
		while now<start+50 ms or unsigned(round)<rounds or ran/="1111111" loop
			wait on round, errors for 200 ms;
			assert round'event or errors'event report "failure: the program hangs" severity failure;
			if round'event then
				report "round " & integer'image(to_integer(unsigned(round))) & ", errors " & integer'image(to_integer(unsigned(errors))) & ", " & integer'image(blits) & " bytes blitted";
			else
				report "error in test " & integer'image(to_integer(unsigned(results(31 downto 24)))+1) & " at " & to_hstring(results(47 downto 32))
					& ", expected " & to_hstring(results(55 downto 48)) & ", got " & to_hstring(results(63 downto 56));
			end if;
		end loop;
		report "the slowest in the SDRAM, in clocks of the 32 in a cycle: 6502 and ANTIC " & integer'image(slow.ram) & ", MEMAC " & integer'image(slow.memac)
			& ", overlay " & integer'image(slow.overlay) & ", font " & integer'image(slow.font) & ", map and XDL " & integer'image(slow.map_or_xdl)
			& ", blitter " & integer'image(slow.blitter);
		assert failed="0000000" or wrong_pixel report "failure: the program found errors" severity failure;
		assert failed="0001000" or not wrong_pixel report "failure: the wrong pixel wasn't found" severity failure;
		report "note: passed";
		finish;
	end process;
end sim;
