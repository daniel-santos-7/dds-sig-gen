----------------------------------------------------------------------
-- DDS Signal Generator
-- developed by: Daniel Santos
-- module: env_gen
-- description: interpolated Gaussian envelope with amplitude and DRAG scaling
-- license: MIT
----------------------------------------------------------------------

library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use work.envelope_lut_pkg.all;
use work.sine_lut_pkg.OUT_RES_BITS;

entity env_gen is
    port (
        clk_i    : in  std_logic;
        rst_i    : in  std_logic;
        adr_i    : in  std_logic_vector(ENV_ADDR_BITS-1 downto 0);
        active_i : in  std_logic;
        drag_i   : in  std_logic_vector(15 downto 0);
        amp_i    : in  std_logic_vector(15 downto 0);
        gauss_o  : out std_logic_vector(OUT_RES_BITS downto 0);
        drag_o   : out std_logic_vector(OUT_RES_BITS downto 0)
    );
end entity env_gen;

architecture rtl of env_gen is

    signal lut_pha     : std_logic;
    signal lut_pha_reg : std_logic;
    signal half_adr    : std_logic_vector(ENV_ADDR_BITS-2 downto 0);
    signal lut_adr     : unsigned(ENV_LUT_ADDR_BITS-2 downto 0);
    signal frac_reg    : std_logic_vector(ENV_FRAC_BITS-1 downto 0);

    signal gauss_reg      : std_logic_vector(ENV_OUT_RES_BITS-1 downto 0);
    signal drag_reg       : std_logic_vector(ENV_OUT_RES_BITS-1 downto 0);
    signal gauss_diff_reg : std_logic_vector(ENV_DIFF_BITS-1 downto 0);
    signal drag_diff_reg  : std_logic_vector(ENV_DIFF_BITS-1 downto 0);

    signal gauss_step : signed(ENV_DIFF_BITS+ENV_FRAC_BITS downto 0);
    signal drag_step  : signed(ENV_DIFF_BITS+ENV_FRAC_BITS downto 0);

    signal gauss    : signed(ENV_OUT_RES_BITS-1 downto 0);
    signal drag_mag : signed(ENV_OUT_RES_BITS-1 downto 0);
    signal drag     : signed(ENV_OUT_RES_BITS-1 downto 0);

    signal gauss_pipe_reg : std_logic_vector(ENV_OUT_RES_BITS-1 downto 0);
    signal drag_pipe_reg  : std_logic_vector(ENV_OUT_RES_BITS-1 downto 0);

    signal amp_scale_pipe_reg  : std_logic_vector(15 downto 0);
    signal drag_scale_pipe_reg : std_logic_vector(15 downto 0);

    signal amp_mult   : unsigned(ENV_OUT_RES_BITS+15 downto 0);
    signal env_q_mult : signed(ENV_OUT_RES_BITS+15 downto 0);

    signal gauss_out_reg : std_logic_vector(OUT_RES_BITS downto 0);
    signal drag_out_reg  : std_logic_vector(OUT_RES_BITS downto 0);

begin

    lut_pha  <= adr_i(ENV_ADDR_BITS-1);
    half_adr <= not adr_i(ENV_ADDR_BITS-2 downto 0) when lut_pha = '1' else adr_i(ENV_ADDR_BITS-2 downto 0);
    lut_adr  <= unsigned(half_adr(ENV_ADDR_BITS-2 downto ENV_FRAC_BITS));

    phase_proc : process(clk_i)
    begin
        if rising_edge(clk_i) then
            if rst_i = '1' then
                lut_pha_reg <= '0';
                frac_reg    <= (others => '0');
            else
                lut_pha_reg <= lut_pha;
                frac_reg    <= half_adr(ENV_FRAC_BITS-1 downto 0);
            end if;
        end if;
    end process phase_proc;

    reg_proc: process(clk_i)
    begin
        if rising_edge(clk_i) then
            if active_i = '1' then
                gauss_reg      <= GAUSS_TABLE(to_integer(lut_adr));
                drag_reg       <= DRAG_TABLE(to_integer(lut_adr));
                gauss_diff_reg <= GAUSS_DIFF_TABLE(to_integer(lut_adr));
                drag_diff_reg  <= DRAG_DIFF_TABLE(to_integer(lut_adr));
            else
                gauss_reg      <= (others => '0');
                drag_reg       <= (others => '0');
                gauss_diff_reg <= (others => '0');
                drag_diff_reg  <= (others => '0');
            end if;
        end if;
    end process reg_proc;

    gauss_step <= signed(gauss_diff_reg) * signed('0' & frac_reg);
    drag_step  <= signed(drag_diff_reg) * signed('0' & frac_reg);

    gauss    <= signed(gauss_reg) + gauss_step(ENV_DIFF_BITS+ENV_FRAC_BITS downto ENV_FRAC_BITS);
    drag_mag <= signed(drag_reg) + drag_step(ENV_DIFF_BITS+ENV_FRAC_BITS downto ENV_FRAC_BITS);
    drag     <= -drag_mag when lut_pha_reg = '1' else drag_mag;

    neg_pipe_proc : process(clk_i)
    begin
        if rising_edge(clk_i) then
            if rst_i = '1' then
                gauss_pipe_reg      <= (others => '0');
                drag_pipe_reg       <= (others => '0');
                amp_scale_pipe_reg  <= (others => '0');
                drag_scale_pipe_reg <= (others => '0');
            else
                gauss_pipe_reg      <= std_logic_vector(gauss);
                drag_pipe_reg       <= std_logic_vector(drag);
                amp_scale_pipe_reg  <= amp_i;
                drag_scale_pipe_reg <= drag_i;
            end if;
        end if;
    end process neg_pipe_proc;

    amp_mult <= unsigned(gauss_pipe_reg) * unsigned(amp_scale_pipe_reg);
    env_q_mult <= signed(drag_pipe_reg) * signed(drag_scale_pipe_reg);

    out_reg_proc: process(clk_i)
    begin
        if rising_edge(clk_i) then
            if rst_i = '1' then
                gauss_out_reg <= (others => '0');
                drag_out_reg  <= (others => '0');
            else
                gauss_out_reg <= '0' & std_logic_vector(amp_mult(ENV_OUT_RES_BITS+14 downto ENV_OUT_RES_BITS+15-OUT_RES_BITS));
                drag_out_reg  <= std_logic_vector(env_q_mult(ENV_OUT_RES_BITS+14 downto ENV_OUT_RES_BITS+15-OUT_RES_BITS-1));
            end if;
        end if;
    end process out_reg_proc;

    gauss_o <= gauss_out_reg;
    drag_o  <= drag_out_reg;

end architecture rtl;