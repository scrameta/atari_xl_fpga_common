---------------------------------------------------------------------------
-- (c) 2020 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------

LIBRARY ieee;
USE ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.CommonFunctions.all;

-- The sample engine's port to a RAM that takes a variable time, such as the SDRAM of an Atari core.
-- (Block RAM that always has the data in the next clock doesn't need this.)
-- The idea of a request and a ready is from Wojciech Mostowski's PokeyMAX in the Atari core.
--
-- It serves one access at a time, in this order:
-- * the 6502's write (RAMDATA/RAMDATAINC), kept here so the 6502 doesn't wait for it
-- * the byte at the 6502's address, read ahead so it is there when the 6502 asks for it
-- * the channels: a read, or a write when recording
-- * the copper
-- RAM_URGENT is on while there is anything to do for the 6502. Whoever shares the RAM must then let
-- this go before the 6502's next access: RAMDATA is only right while RAM_URGENT is off.
--
-- The first 2**fast_bits bytes can be in block RAM. The copper's context area is there, and it is
-- used many times for each instruction.
ENTITY sample_ram_slow IS
GENERIC
(
	fast_bits : integer := 0                              -- 0=no block RAM
);
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	-- 6502
	CPU_ADDR : IN STD_LOGIC_VECTOR(15 downto 0);
	CPU_ADDR_CHANGE : IN STD_LOGIC;                       -- CPU_ADDR may be another in the next clock
	CPU_WRITE_ENABLE : IN STD_LOGIC;                      -- one clock
	CPU_WRITE_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	CPU_READ_DATA : OUT STD_LOGIC_VECTOR(7 downto 0);
	CPU_WRITE_BUSY : OUT STD_LOGIC;                       -- the last write still waits here

	-- channels. Request held until ready
	DMA_REQUEST : IN STD_LOGIC;
	DMA_WRITE_ENABLE : IN STD_LOGIC;
	DMA_ADDR : IN STD_LOGIC_VECTOR(16 downto 0);          -- in nibbles
	DMA_WRITE_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	DMA_READY : OUT STD_LOGIC;                            -- one clock, with READ_DATA
	DMA_NIBBLE : OUT STD_LOGIC;                           -- which half of READ_DATA was asked for

	-- copper. Request held until ready
	COPPER_REQUEST : IN STD_LOGIC;
	COPPER_WRITE_ENABLE : IN STD_LOGIC;
	COPPER_ADDR : IN STD_LOGIC_VECTOR(15 downto 0);
	COPPER_WRITE_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	COPPER_READY : OUT STD_LOGIC;                         -- one clock, with READ_DATA

	READ_DATA : OUT STD_LOGIC_VECTOR(7 downto 0);

	-- RAM. Request, address and data held until ready. The data comes with ready. Both go straight into a
	-- register, as they may come from far away: in an Atari core from the SDRAM through the address decoder
	RAM_REQUEST : OUT STD_LOGIC;
	RAM_URGENT : OUT STD_LOGIC;
	RAM_WRITE_ENABLE : OUT STD_LOGIC;
	RAM_ADDR : OUT STD_LOGIC_VECTOR(15 downto 0);
	RAM_WRITE_DATA : OUT STD_LOGIC_VECTOR(7 downto 0);
	RAM_READY : IN STD_LOGIC;
	RAM_READ_DATA : IN STD_LOGIC_VECTOR(7 downto 0)
);
END sample_ram_slow;

ARCHITECTURE vhdl OF sample_ram_slow IS
	-- the access under way
	signal client_reg : std_logic_vector(2 downto 0);
	signal client_next : std_logic_vector(2 downto 0);
	constant client_none : std_logic_vector(2 downto 0) := "000";
	constant client_cpu_write : std_logic_vector(2 downto 0) := "001";
	constant client_cpu_read : std_logic_vector(2 downto 0) := "010";
	constant client_dma : std_logic_vector(2 downto 0) := "011";
	constant client_copper : std_logic_vector(2 downto 0) := "100";

	signal addr_reg : std_logic_vector(15 downto 0);
	signal addr_next : std_logic_vector(15 downto 0);
	signal write_enable_reg : std_logic;
	signal write_enable_next : std_logic;
	signal write_data_reg : std_logic_vector(7 downto 0);
	signal write_data_next : std_logic_vector(7 downto 0);
	signal nibble_reg : std_logic;
	signal nibble_next : std_logic;
	signal fast_reg : std_logic;                          -- it is in the block RAM
	signal fast_next : std_logic;

	signal start : std_logic;                             -- the *_next above are a new access
	signal done : std_logic;                              -- the access under way ends in this clock

	-- 6502: the write that waits
	signal cpu_write_reg : std_logic;
	signal cpu_write_next : std_logic;
	signal cpu_write_addr_reg : std_logic_vector(15 downto 0);
	signal cpu_write_addr_next : std_logic_vector(15 downto 0);
	signal cpu_write_data_reg : std_logic_vector(7 downto 0);
	signal cpu_write_data_next : std_logic_vector(7 downto 0);

	-- 6502: the byte read ahead
	signal cpu_read_valid_reg : std_logic;
	signal cpu_read_valid_next : std_logic;
	signal cpu_read_stale_reg : std_logic;                -- the address moved during the read
	signal cpu_read_stale_next : std_logic;
	signal cpu_read_data_reg : std_logic_vector(7 downto 0);
	signal cpu_read_data_next : std_logic_vector(7 downto 0);

	signal dma_ready_reg : std_logic;
	signal dma_ready_next : std_logic;
	signal copper_ready_reg : std_logic;
	signal copper_ready_next : std_logic;
	signal read_data_reg : std_logic_vector(7 downto 0);
	signal read_data_next : std_logic_vector(7 downto 0);

	signal ram_request_reg : std_logic;
	signal ram_request_next : std_logic;
	signal ram_urgent_reg : std_logic;
	signal ram_urgent_next : std_logic;
	signal ram_ready_reg : std_logic;
	signal ram_ready_next : std_logic;
	signal ram_data_reg : std_logic_vector(7 downto 0);
	signal ram_data_next : std_logic_vector(7 downto 0);

	signal data_in : std_logic_vector(7 downto 0);
	signal fast_data : std_logic_vector(7 downto 0);
BEGIN
	-- register
	process(clk,reset_n)
	begin
		if (reset_n='0') then
			client_reg <= client_none;
			addr_reg <= (others=>'0');
			write_enable_reg <= '0';
			write_data_reg <= (others=>'0');
			nibble_reg <= '0';
			fast_reg <= '0';
			cpu_write_reg <= '0';
			cpu_write_addr_reg <= (others=>'0');
			cpu_write_data_reg <= (others=>'0');
			cpu_read_valid_reg <= '0';
			cpu_read_stale_reg <= '0';
			cpu_read_data_reg <= (others=>'0');
			dma_ready_reg <= '0';
			copper_ready_reg <= '0';
			read_data_reg <= (others=>'0');
			ram_request_reg <= '0';
			ram_urgent_reg <= '1';
			ram_ready_reg <= '0';
			ram_data_reg <= (others=>'0');
		elsif (clk'event and clk='1') then
			client_reg <= client_next;
			addr_reg <= addr_next;
			write_enable_reg <= write_enable_next;
			write_data_reg <= write_data_next;
			nibble_reg <= nibble_next;
			fast_reg <= fast_next;
			cpu_write_reg <= cpu_write_next;
			cpu_write_addr_reg <= cpu_write_addr_next;
			cpu_write_data_reg <= cpu_write_data_next;
			cpu_read_valid_reg <= cpu_read_valid_next;
			cpu_read_stale_reg <= cpu_read_stale_next;
			cpu_read_data_reg <= cpu_read_data_next;
			dma_ready_reg <= dma_ready_next;
			copper_ready_reg <= copper_ready_next;
			read_data_reg <= read_data_next;
			ram_request_reg <= ram_request_next;
			ram_urgent_reg <= ram_urgent_next;
			ram_ready_reg <= ram_ready_next;
			ram_data_reg <= ram_data_next;
		end if;
	end process;

	ram_ready_next <= RAM_READY;
	ram_data_next <= RAM_READ_DATA;

	done <= '1' when client_reg/=client_none and (fast_reg='1' or ram_ready_reg='1') else '0';

	-- next state: choose the next access
	process(
		client_reg,addr_reg,write_enable_reg,write_data_reg,nibble_reg,done,
		cpu_write_reg,cpu_write_addr_reg,cpu_write_data_reg,cpu_read_valid_reg,CPU_ADDR,
		DMA_REQUEST,DMA_WRITE_ENABLE,DMA_ADDR,DMA_WRITE_DATA,dma_ready_reg,
		COPPER_REQUEST,COPPER_WRITE_ENABLE,COPPER_ADDR,COPPER_WRITE_DATA,copper_ready_reg
		)
	begin
		client_next <= client_reg;
		addr_next <= addr_reg;
		write_enable_next <= write_enable_reg;
		write_data_next <= write_data_reg;
		nibble_next <= nibble_reg;
		start <= '0';

		-- a client whose access ends now, or has just ended, still has its request up
		if (client_reg=client_none or done='1') then
			client_next <= client_none;
			write_enable_next <= '0';

			if (cpu_write_reg='1') then
				client_next <= client_cpu_write;
				addr_next <= cpu_write_addr_reg;
				write_enable_next <= '1';
				write_data_next <= cpu_write_data_reg;
				start <= '1';
			elsif (cpu_read_valid_reg='0' and client_reg/=client_cpu_read) then
				client_next <= client_cpu_read;
				addr_next <= CPU_ADDR;
				start <= '1';
			elsif (DMA_REQUEST='1' and client_reg/=client_dma and dma_ready_reg='0') then
				client_next <= client_dma;
				addr_next <= DMA_ADDR(16 downto 1);
				nibble_next <= DMA_ADDR(0);
				write_enable_next <= DMA_WRITE_ENABLE;
				write_data_next <= DMA_WRITE_DATA;
				start <= '1';
			elsif (COPPER_REQUEST='1' and client_reg/=client_copper and copper_ready_reg='0') then
				client_next <= client_copper;
				addr_next <= COPPER_ADDR;
				write_enable_next <= COPPER_WRITE_ENABLE;
				write_data_next <= COPPER_WRITE_DATA;
				start <= '1';
			end if;
		end if;
	end process;

	-- next state: the 6502's write
	process(
		cpu_write_reg,cpu_write_addr_reg,cpu_write_data_reg,
		start,client_next,CPU_WRITE_ENABLE,CPU_ADDR,CPU_WRITE_DATA
		)
	begin
		cpu_write_next <= cpu_write_reg;
		cpu_write_addr_next <= cpu_write_addr_reg;
		cpu_write_data_next <= cpu_write_data_reg;

		if (start='1' and client_next=client_cpu_write) then
			cpu_write_next <= '0';
		end if;

		if (CPU_WRITE_ENABLE='1') then
			cpu_write_next <= '1';
			cpu_write_addr_next <= CPU_ADDR;
			cpu_write_data_next <= CPU_WRITE_DATA;
		end if;
	end process;

	-- next state: the 6502's byte
	process(
		cpu_read_valid_reg,cpu_read_stale_reg,cpu_read_data_reg,
		client_reg,addr_reg,write_enable_reg,done,start,data_in,CPU_ADDR,CPU_ADDR_CHANGE,CPU_WRITE_ENABLE
		)
		variable changed : std_logic;
	begin
		-- after a write the byte is read again, so that RAM_URGENT stays until the write is in the RAM
		changed := CPU_ADDR_CHANGE or CPU_WRITE_ENABLE;

		cpu_read_valid_next <= cpu_read_valid_reg;
		cpu_read_stale_next <= cpu_read_stale_reg or changed;
		cpu_read_data_next <= cpu_read_data_reg;

		if (done='1' and client_reg=client_cpu_read) then
			cpu_read_valid_next <= not(cpu_read_stale_reg);
			cpu_read_data_next <= data_in;
		end if;

		if (done='1' and write_enable_reg='1' and addr_reg=CPU_ADDR) then
			cpu_read_valid_next <= '0';
		end if;

		if (changed='1') then
			cpu_read_valid_next <= '0';
		end if;

		if (start='1') then
			cpu_read_stale_next <= changed;
		end if;
	end process;

	-- next state: answers to the channels and the copper
	dma_ready_next <= done when client_reg=client_dma else '0';
	copper_ready_next <= done when client_reg=client_copper else '0';

	process(read_data_reg,client_reg,write_enable_reg,write_data_reg,done,data_in)
	begin
		read_data_next <= read_data_reg;

		if (done='1' and (client_reg=client_dma or client_reg=client_copper)) then
			read_data_next <= data_in;
			if (write_enable_reg='1') then -- a channel plays what it records
				read_data_next <= write_data_reg;
			end if;
		end if;
	end process;

	-- block RAM: started with the *_next, so its data is there in the first clock of the access
	fast_on : if fast_bits>0 generate
		signal write_fast : std_logic;
		signal start_fast : std_logic;
	begin
		start_fast <= to_sl(unsigned(addr_next(15 downto fast_bits))=0);
		fast_next <= start_fast when start='1' else fast_reg;
		write_fast <= start and start_fast and write_enable_next;

		fast_ram : entity work.generic_ram_infer
		GENERIC MAP
		(
			ADDRESS_WIDTH => fast_bits,
			SPACE => 2**fast_bits,
			DATA_WIDTH => 8
		)
		PORT MAP
		(
			clock => CLK,
			address => addr_next(fast_bits-1 downto 0),
			data => write_data_next,
			we => write_fast,
			q => fast_data
		);
	end generate fast_on;

	fast_off : if fast_bits=0 generate
		fast_next <= '0';
		fast_data <= (others=>'0');
	end generate fast_off;

	data_in <= fast_data when fast_reg='1' else ram_data_reg;

	-- next state: the RAM's request, in registers as the arbitration in the Atari core is on its longest path
	ram_request_next <= '1' when client_next/=client_none and fast_next='0' and ram_ready_next='0' else '0';
	ram_urgent_next <= cpu_write_next or not(cpu_read_valid_next);

	-- output
	CPU_READ_DATA <= cpu_read_data_reg;
	CPU_WRITE_BUSY <= cpu_write_reg;

	DMA_READY <= dma_ready_reg;
	DMA_NIBBLE <= nibble_reg;
	COPPER_READY <= copper_ready_reg;
	READ_DATA <= read_data_reg;

	RAM_REQUEST <= ram_request_reg;
	RAM_URGENT <= ram_urgent_reg;
	RAM_WRITE_ENABLE <= write_enable_reg;
	RAM_ADDR <= addr_reg;
	RAM_WRITE_DATA <= write_data_reg;
END vhdl;
