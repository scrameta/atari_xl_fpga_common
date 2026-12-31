---------------------------------------------------------------------------
-- (c) 2020 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------

-- The PokeyMAX core version: "40" is 1.40. Bump it for each release, when either the common core or a board
-- changes. It starts the 8 character version string that pokeycfg shows:
--   PokeyMAX board:  version, board, FPGA size, features, e.g. 404516QF. Its build.sh reads the number from
--                    this file, so keep the constant on one line
--   in an Atari core: version, name of the board, e.g. 40ECLXL. See a8core/pokeymax_atari
package PokeymaxVersion is

constant POKEYMAX_VERSION : string(1 to 2) := "40";

end package PokeymaxVersion;
