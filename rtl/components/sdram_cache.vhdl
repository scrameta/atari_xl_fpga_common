---------------------------------------------------------------------------
-- (c) 2026 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- One write port and one read port on the same clock. Reading what is written in that clock gives anything.
ENTITY sdram_cache_ram IS
GENERIC
(
	address_width : natural;
	data_width : natural
);
PORT
(
	CLK : IN STD_LOGIC;
	WRITE_ENABLE : IN STD_LOGIC;
	WRITE_ADDR : IN STD_LOGIC_VECTOR(address_width-1 downto 0);
	WRITE_DATA : IN STD_LOGIC_VECTOR(data_width-1 downto 0);
	READ_ADDR : IN STD_LOGIC_VECTOR(address_width-1 downto 0);
	READ_DATA : OUT STD_LOGIC_VECTOR(data_width-1 downto 0)
);
END sdram_cache_ram;

ARCHITECTURE vhdl OF sdram_cache_ram IS
	type mem_t is array(0 to 2**address_width-1) of std_logic_vector(data_width-1 downto 0);
	signal mem : mem_t;
	attribute ramstyle : string;
	attribute ramstyle of mem : signal is "no_rw_check";
BEGIN
	process(CLK)
	begin
		if (CLK'event and CLK='1') then
			if (WRITE_ENABLE='1') then
				mem(to_integer(unsigned(WRITE_ADDR))) <= WRITE_DATA;
			end if;
			READ_DATA <= mem(to_integer(to_01(unsigned(READ_ADDR))));
			-- synthesis translate_off
			if (WRITE_ENABLE='1' and WRITE_ADDR=READ_ADDR) then
				READ_DATA <= (others=>'X');
			end if;
			-- synthesis translate_on
		end if;
	end process;
END vhdl;

LIBRARY ieee;
USE ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.sdram_pkg.all;

-- A cache between the address decoder and a port of sdram_multiport. The decoder's side is that of
-- sdram_statemachine: the same signals with the same meaning.
--
-- * direct mapped, lines of 16 bytes, 2**size_bits bytes in total
-- * a read that hits is complete in the clock after the request, like block RAM
-- * a read that misses is complete when its word comes, which is the first of the line. The rest of the line
--   follows behind it, and can be used as it comes.
-- * writes go to the SDRAM and into a line that is there already. The 6502 doesn't wait for them, unless the
--   write before is still here.
--
-- What is written to this memory by another port isn't seen here, so other ports must use other memory.
ENTITY sdram_cache IS
GENERIC
(
	size_bits : natural := 13;               -- 8KB. At most 13 is best: these are not changed by banking, so early
	base : std_logic_vector(24 downto 23) := "00" -- which 8MB of the SDRAM
);
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	-- as sdram_statemachine
	DATA_IN : IN STD_LOGIC_VECTOR(31 downto 0);
	ADDRESS_IN : IN STD_LOGIC_VECTOR(22 downto 0);
	READ_EN : IN STD_LOGIC;
	WRITE_EN : IN STD_LOGIC;
	REQUEST : IN STD_LOGIC;
	BYTE_ACCESS : IN STD_LOGIC;
	WORD_ACCESS : IN STD_LOGIC;
	LONGWORD_ACCESS : IN STD_LOGIC;
	COMPLETE : OUT STD_LOGIC;
	DATA_OUT : OUT STD_LOGIC_VECTOR(31 downto 0);

	-- to sdram_multiport
	REQ : OUT sdram_request_t;
	RSP : IN sdram_response_t
);
END sdram_cache;

ARCHITECTURE vhdl OF sdram_cache IS
	constant line_bits : natural := size_bits-4;
	constant tag_bits : natural := 23-size_bits;

	type access_t is record
		valid : std_logic;
		write : std_logic;
		posted : std_logic;                               -- the decoder was already told that it is complete
		addr : std_logic_vector(22 downto 0);
		data : std_logic_vector(31 downto 0);
		be : std_logic_vector(3 downto 0);
	end record;
	constant access_none : access_t :=
		(valid=>'0', write=>'0', posted=>'0', addr=>(others=>'0'), data=>(others=>'0'), be=>"0000");

	-- the access being done, and one that came while a posted write was still being done
	signal now_reg, now_next : access_t;
	signal then_reg, then_next : access_t;
	signal first_reg, first_next : std_logic;             -- first clock of now_reg: the tag and data are there
	signal hit_reg, hit_next : std_logic;                 -- after that

	-- the last line that was read
	type line_t is array(0 to 3) of std_logic_vector(31 downto 0);
	signal line_reg, line_next : line_t;
	signal line_addr_reg, line_addr_next : std_logic_vector(22 downto 4);
	signal line_got_reg, line_got_next : std_logic_vector(3 downto 0);
	signal line_valid_reg, line_valid_next : std_logic;   -- it is that of line_addr_reg
	signal line_word_reg, line_word_next : unsigned(1 downto 0); -- comes next
	signal filling : std_logic;

	-- the last write to the data RAM, if it was in the clock that now_reg was read
	signal last_write_reg, last_write_next : std_logic_vector(3 downto 0);
	signal last_addr_reg, last_addr_next : std_logic_vector(size_bits-1 downto 2);
	signal last_data_reg, last_data_next : std_logic_vector(31 downto 0);

	-- after reset all tags are cleared
	signal clear_reg, clear_next : unsigned(line_bits downto 0);
	signal clearing : std_logic;

	signal read_addr : std_logic_vector(22 downto 0);
	signal tag_read : std_logic_vector(tag_bits downto 0);
	signal tag_write : std_logic;
	signal tag_write_addr : std_logic_vector(line_bits-1 downto 0);
	signal tag_write_data : std_logic_vector(tag_bits downto 0);
	signal data_read : std_logic_vector(31 downto 0);
	signal data_write : std_logic_vector(3 downto 0);
	signal data_write_addr : std_logic_vector(size_bits-1 downto 2);
	signal data_write_data : std_logic_vector(31 downto 0);

	function rotate_left(d : std_logic_vector(31 downto 0); a : std_logic_vector(1 downto 0)) return std_logic_vector is
	begin
		case a is
			when "01" => return d(23 downto 0)&d(31 downto 24);
			when "10" => return d(15 downto 0)&d(31 downto 16);
			when "11" => return d(7 downto 0)&d(31 downto 8);
			when others => return d;
		end case;
	end;
	function rotate_right(d : std_logic_vector(31 downto 0); a : std_logic_vector(1 downto 0)) return std_logic_vector is
	begin
		case a is
			when "01" => return d(7 downto 0)&d(31 downto 8);
			when "10" => return d(15 downto 0)&d(31 downto 16);
			when "11" => return d(23 downto 0)&d(31 downto 24);
			when others => return d;
		end case;
	end;
BEGIN
	-- register
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			now_reg <= access_none;
			then_reg <= access_none;
			first_reg <= '0';
			hit_reg <= '0';
			line_reg <= (others=>(others=>'0'));
			line_addr_reg <= (others=>'0');
			line_got_reg <= (others=>'1');
			line_valid_reg <= '0';
			line_word_reg <= (others=>'0');
			last_write_reg <= (others=>'0');
			last_addr_reg <= (others=>'0');
			last_data_reg <= (others=>'0');
			clear_reg <= (others=>'0');
		elsif (CLK'event and CLK='1') then
			now_reg <= now_next;
			then_reg <= then_next;
			first_reg <= first_next;
			hit_reg <= hit_next;
			line_reg <= line_next;
			line_addr_reg <= line_addr_next;
			line_got_reg <= line_got_next;
			line_valid_reg <= line_valid_next;
			line_word_reg <= line_word_next;
			last_write_reg <= last_write_next;
			last_addr_reg <= last_addr_next;
			last_data_reg <= last_data_next;
			clear_reg <= clear_next;
		end if;
	end process;

	tags : entity work.sdram_cache_ram
	GENERIC MAP
	(
		address_width => line_bits,
		data_width => tag_bits+1
	)
	PORT MAP
	(
		CLK => CLK,
		WRITE_ENABLE => tag_write,
		WRITE_ADDR => tag_write_addr,
		WRITE_DATA => tag_write_data,
		READ_ADDR => read_addr(size_bits-1 downto 4),
		READ_DATA => tag_read
	);

	lanes : for i in 0 to 3 generate
		data : entity work.sdram_cache_ram
		GENERIC MAP
		(
			address_width => size_bits-2,
			data_width => 8
		)
		PORT MAP
		(
			CLK => CLK,
			WRITE_ENABLE => data_write(i),
			WRITE_ADDR => data_write_addr,
			WRITE_DATA => data_write_data(i*8+7 downto i*8),
			READ_ADDR => read_addr(size_bits-1 downto 2),
			READ_DATA => data_read(i*8+7 downto i*8)
		);
	end generate;

	clearing <= not(clear_reg(line_bits));
	filling <= '0' when line_got_reg="1111" else '1';
	read_addr <= then_reg.addr when then_reg.valid='1' else ADDRESS_IN;

	process(now_reg,then_reg,first_reg,hit_reg,line_reg,line_addr_reg,line_got_reg,line_valid_reg,line_word_reg,filling,
		last_write_reg,last_addr_reg,last_data_reg,clear_reg,clearing,tag_read,data_read,
		DATA_IN,ADDRESS_IN,WRITE_EN,REQUEST,BYTE_ACCESS,WORD_ACCESS,RSP)
		variable new_access : access_t;
		variable post : std_logic;                            -- a write now is complete at once
		variable done : std_logic;
		variable hit : std_logic;
		variable in_line : std_logic;
		variable word : natural range 0 to 3;
		variable data : std_logic_vector(31 downto 0);
	begin
		now_next <= now_reg;
		then_next <= then_reg;
		first_next <= '0';
		line_next <= line_reg;
		line_addr_next <= line_addr_reg;
		line_got_next <= line_got_reg;
		line_valid_next <= line_valid_reg;
		line_word_next <= line_word_reg;
		clear_next <= clear_reg;

		tag_write <= clearing;
		tag_write_addr <= std_logic_vector(clear_reg(line_bits-1 downto 0));
		tag_write_data <= (others=>'0');
		data_write <= "0000";
		data_write_addr <= line_addr_reg(size_bits-1 downto 4)&std_logic_vector(line_word_reg);
		data_write_data <= RSP.rdata;

		REQ <= sdram_request_none;
		REQ.addr <= base&now_reg.addr(22 downto 2);
		REQ.data <= now_reg.data;
		REQ.be <= now_reg.be;

		if (clearing='1') then
			clear_next <= clear_reg+1;
		end if;

		-- is it here?
		word := to_integer(unsigned(now_reg.addr(3 downto 2)));
		in_line := '0';
		if (line_valid_reg='1' and line_addr_reg=now_reg.addr(22 downto 4)) then
			in_line := '1';
		end if;
		hit := hit_reg;
		if (first_reg='1') then
			hit := '0';
			if (tag_read='1'&now_reg.addr(22 downto size_bits)) then
				hit := '1';
			end if;
		end if;
		if (clearing='1') then
			hit := '0';
		end if;
		hit_next <= hit;

		-- the data for a read, wherever it is
		data := data_read;
		for i in 0 to 3 loop
			if (last_write_reg(i)='1' and last_addr_reg=now_reg.addr(size_bits-1 downto 2)) then
				data(i*8+7 downto i*8) := last_data_reg(i*8+7 downto i*8);
			end if;
		end loop;
		if (in_line='1') then
			data := line_reg(word);
			if (line_got_reg(word)='0') then
				data := RSP.rdata;
			end if;
		end if;

		-- the line comes in
		if (RSP.rvalid='1') then
			line_next(to_integer(line_word_reg)) <= RSP.rdata;
			line_got_next(to_integer(line_word_reg)) <= '1';
			line_word_next <= line_word_reg+1;
			data_write <= "1111";
		end if;

		-- do the access
		done := '0';
		if (now_reg.valid='1' and clearing='0') then
			if (now_reg.write='1') then
				-- not into a line that is coming in, as the SDRAM gives the old data
				if (RSP.rvalid='0' and not(in_line='1' and filling='1')) then
					REQ.valid <= '1';
					REQ.write <= '1';
					if (RSP.ready='1') then
						done := '1';
						data_write_addr <= now_reg.addr(size_bits-1 downto 2);
						data_write_data <= now_reg.data;
						if (hit='1') then
							data_write <= now_reg.be;
						end if;
						if (in_line='1') then
							for i in 0 to 3 loop
								if (now_reg.be(i)='1') then
									line_next(word)(i*8+7 downto i*8) <= now_reg.data(i*8+7 downto i*8);
								end if;
							end loop;
						end if;
					end if;
				end if;
			elsif (in_line='1') then
				if (line_got_reg(word)='1' or (RSP.rvalid='1' and line_word_reg=word)) then
					done := '1';
				end if;
			elsif (first_reg='1' and hit='1') then
				done := '1';
			elsif (filling='0') then
				REQ.valid <= '1';
				REQ.len <= "011";
				if (RSP.ready='1') then
					line_addr_next <= now_reg.addr(22 downto 4);
					line_valid_next <= '1';
					line_got_next <= "0000";
					line_word_next <= unsigned(now_reg.addr(3 downto 2));
					tag_write <= '1';
					tag_write_addr <= now_reg.addr(size_bits-1 downto 4);
					tag_write_data <= '1'&now_reg.addr(22 downto size_bits);
				end if;
			end if;
		end if;

		-- take the next access
		post := not(now_reg.valid) and not(then_reg.valid) and not(clearing);
		new_access.valid := REQUEST;
		new_access.write := WRITE_EN;
		new_access.posted := WRITE_EN and post;
		new_access.addr := ADDRESS_IN;
		new_access.data := rotate_left(DATA_IN,ADDRESS_IN(1 downto 0));
		new_access.be := "1111";
		if (BYTE_ACCESS='1') then
			case ADDRESS_IN(1 downto 0) is
				when "00" => new_access.be := "0001";
				when "01" => new_access.be := "0010";
				when "10" => new_access.be := "0100";
				when others => new_access.be := "1000";
			end case;
		elsif (WORD_ACCESS='1') then
			case ADDRESS_IN(1 downto 0) is
				when "00" => new_access.be := "0011";
				when "01" => new_access.be := "0110";
				when "10" => new_access.be := "1100";
				when others => new_access.be := "1001";
			end case;
		else -- a(0) is ignored, as in sdram_statemachine
			new_access.addr(0) := '0';
			new_access.data := rotate_left(DATA_IN,ADDRESS_IN(1)&'0');
		end if;

		if (now_reg.valid='0' or done='1') then
			first_next <= '1';
			if (then_reg.valid='1') then
				now_next <= then_reg;
				then_next.valid <= '0';
			else
				now_next <= new_access;
			end if;
		elsif (REQUEST='1') then
			then_next <= new_access;
		end if;

		-- the data RAM writes in this clock, and may read it too
		last_write_next <= "0000";
		last_addr_next <= now_reg.addr(size_bits-1 downto 2);
		last_data_next <= now_reg.data;
		if (done='1' and now_reg.write='1' and hit='1') then
			last_write_next <= now_reg.be;
		end if;

		COMPLETE <= (done and not(now_reg.posted)) or (WRITE_EN and post);
		DATA_OUT <= rotate_right(data,now_reg.addr(1 downto 0));
	end process;
END vhdl;
