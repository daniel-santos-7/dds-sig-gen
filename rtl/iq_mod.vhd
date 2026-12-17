----------------------------------------------------------------------
-- DDS Signal Generator
-- developed by: Daniel Santos
-- module: iq_mod
-- description: IQ modulator: complex envelope upconversion
-- license: MIT
----------------------------------------------------------------------

library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use work.sine_lut_pkg.OUT_RES_BITS;

entity iq_mod is
    port (
        clk_i   : in  std_logic;
        rst_i   : in  std_logic;
        gauss_i : in  std_logic_vector(OUT_RES_BITS downto 0);
        drag_i  : in  std_logic_vector(OUT_RES_BITS downto 0);
        sin_i   : in  std_logic_vector(OUT_RES_BITS-1 downto 0);
        cos_i   : in  std_logic_vector(OUT_RES_BITS-1 downto 0);
        sig_i_o : out std_logic_vector(OUT_RES_BITS-1 downto 0);
        sig_q_o : out std_logic_vector(OUT_RES_BITS-1 downto 0)
    );
end entity iq_mod;

architecture rtl of iq_mod is

    signal gauss : signed(OUT_RES_BITS downto 0);
    signal drag  : signed(OUT_RES_BITS downto 0);
    signal sin   : signed(OUT_RES_BITS-1 downto 0);
    signal cos   : signed(OUT_RES_BITS-1 downto 0);

    signal sin_gauss_reg : signed(2*OUT_RES_BITS downto 0);
    signal cos_drag_reg  : signed(2*OUT_RES_BITS downto 0);
    signal sin_drag_reg  : signed(2*OUT_RES_BITS downto 0);
    signal cos_gauss_reg : signed(2*OUT_RES_BITS downto 0);

    -- Half an output LSB. A bare slice floors, because the discarded low bits
    -- are always a non-negative remainder in two's complement, so every sample
    -- is biased down by half an LSB. Adding this first re-centres the error.
    -- It folds into the adders below as a carry-in, so it costs no hardware.
    constant ROUND_HALF : signed(2*OUT_RES_BITS downto 0) := (OUT_RES_BITS-1 => '1', others => '0');

    signal sig_i : signed(2*OUT_RES_BITS downto 0);
    signal sig_q : signed(2*OUT_RES_BITS downto 0);

    -- Set when the sum does not fit the output slice
    signal sig_i_ovf : std_logic;
    signal sig_q_ovf : std_logic;

    signal i_reg : std_logic_vector(OUT_RES_BITS-1 downto 0);
    signal q_reg : std_logic_vector(OUT_RES_BITS-1 downto 0);

begin

    gauss <= signed(gauss_i);
    drag  <= signed(drag_i);
    sin   <= signed(sin_i);
    cos   <= signed(cos_i);

    mult_pipe_proc : process(clk_i)
    begin
        if rising_edge(clk_i) then
            if rst_i = '1' then
                sin_gauss_reg <= (others => '0');
                cos_drag_reg  <= (others => '0');
                sin_drag_reg  <= (others => '0');
                cos_gauss_reg <= (others => '0');
            else
                sin_gauss_reg <= sin * gauss;
                cos_drag_reg  <= cos * drag;
                sin_drag_reg  <= sin * drag;
                cos_gauss_reg <= cos * gauss;
            end if;
        end if;
    end process mult_pipe_proc;

    sig_i <= cos_gauss_reg - sin_drag_reg + ROUND_HALF;
    sig_q <= sin_gauss_reg + cos_drag_reg + ROUND_HALF;

    sig_i_ovf <= sig_i(2*OUT_RES_BITS) xor sig_i(2*OUT_RES_BITS-1);
    sig_q_ovf <= sig_q(2*OUT_RES_BITS) xor sig_q(2*OUT_RES_BITS-1);

    sig_reg_proc : process(clk_i)
    begin
        if rising_edge(clk_i) then
            if rst_i = '1' then
                i_reg <= (others => '0');
                q_reg <= (others => '0');
            else
                if sig_i_ovf = '1' then
                    i_reg <= (others => not sig_i(2*OUT_RES_BITS));
                    i_reg(OUT_RES_BITS-1) <= sig_i(2*OUT_RES_BITS);
                else
                    i_reg <= std_logic_vector(sig_i(2*OUT_RES_BITS-1 downto OUT_RES_BITS));
                end if;
                if sig_q_ovf = '1' then
                    q_reg <= (others => not sig_q(2*OUT_RES_BITS));
                    q_reg(OUT_RES_BITS-1) <= sig_q(2*OUT_RES_BITS);
                else
                    q_reg <= std_logic_vector(sig_q(2*OUT_RES_BITS-1 downto OUT_RES_BITS));
                end if;
            end if;
        end if;
    end process sig_reg_proc;

    sig_i_o <= i_reg;
    sig_q_o <= q_reg;

end architecture rtl;
