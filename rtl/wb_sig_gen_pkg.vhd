----------------------------------------------------------------------
-- DDS Signal Generator
-- developed by: Daniel Santos
-- module: wb_sig_gen_pkg
-- description: Wishbone interface widths and CSR addresses
-- license: MIT
----------------------------------------------------------------------

library IEEE;
use IEEE.std_logic_1164.all;

package wb_sig_gen_pkg is

    -- Fixed by the CSR map in sig_gen_csrs, not configurable
    constant DATA_WIDTH : natural := 32;
    constant ADDR_WIDTH : natural := 3;

    constant REG_FTW   : std_logic_vector(ADDR_WIDTH-1 downto 0) := "000"; -- 0x0
    constant REG_POW   : std_logic_vector(ADDR_WIDTH-1 downto 0) := "001"; -- 0x1
    constant REG_AMP   : std_logic_vector(ADDR_WIDTH-1 downto 0) := "010"; -- 0x2
    constant REG_DRAG  : std_logic_vector(ADDR_WIDTH-1 downto 0) := "011"; -- 0x3
    constant REG_ENV   : std_logic_vector(ADDR_WIDTH-1 downto 0) := "100"; -- 0x4
    constant REG_DELAY : std_logic_vector(ADDR_WIDTH-1 downto 0) := "101"; -- 0x5
    constant REG_TRIG  : std_logic_vector(ADDR_WIDTH-1 downto 0) := "110"; -- 0x6

end package wb_sig_gen_pkg;
