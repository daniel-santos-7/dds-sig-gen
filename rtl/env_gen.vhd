----------------------------------------------------------------------
-- DDS Signal Generator
-- developed by: Daniel Santos
-- module: env_gen
-- description: Gaussian envelope lookup with amplitude and DRAG scaling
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
        adr_i    : in  std_logic_vector(ENV_LUT_ADDR_BITS-1 downto 0);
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
    signal lut_adr     : unsigned(ENV_LUT_ADDR_BITS-2 downto 0);

    signal gauss_reg : std_logic_vector(ENV_OUT_RES_BITS-1 downto 0);
    signal drag_reg  : std_logic_vector(ENV_OUT_RES_BITS-1 downto 0);

    signal gauss : std_logic_vector(ENV_OUT_RES_BITS-1 downto 0);
    signal drag  : std_logic_vector(ENV_OUT_RES_BITS-1 downto 0);

    signal gauss_pipe_reg : std_logic_vector(ENV_OUT_RES_BITS-1 downto 0);
    signal drag_pipe_reg  : std_logic_vector(ENV_OUT_RES_BITS-1 downto 0);

    signal amp_scale_pipe_reg  : std_logic_vector(15 downto 0);
    signal drag_scale_pipe_reg : std_logic_vector(15 downto 0);

    signal amp_mult   : unsigned(ENV_OUT_RES_BITS+15 downto 0);
    signal env_q_mult : signed(ENV_OUT_RES_BITS+15 downto 0);

    signal gauss_out_reg : std_logic_vector(OUT_RES_BITS downto 0);
    signal drag_out_reg  : std_logic_vector(OUT_RES_BITS downto 0);

begin

    lut_pha <= adr_i(ENV_LUT_ADDR_BITS-1);
    lut_adr <= not unsigned(adr_i(ENV_LUT_ADDR_BITS-2 downto 0)) when lut_pha = '1' else unsigned(adr_i(ENV_LUT_ADDR_BITS-2 downto 0));

    phase_proc : process(clk_i)
    begin
        if rising_edge(clk_i) then
            if rst_i = '1' then
                lut_pha_reg <= '0';
            else
                lut_pha_reg <= lut_pha;
            end if;
        end if;
    end process phase_proc;

    reg_proc: process(clk_i)
    begin
        if rising_edge(clk_i) then
            if active_i = '1' then
                gauss_reg <= GAUSS_TABLE(to_integer(lut_adr));
                drag_reg  <= DRAG_TABLE(to_integer(lut_adr));
            else
                gauss_reg <= (others => '0');
                drag_reg  <= (others => '0');
            end if;
        end if;
    end process reg_proc;

    gauss <= gauss_reg;
    drag  <= std_logic_vector(-signed(drag_reg)) when lut_pha_reg = '1' else drag_reg;

    neg_pipe_proc : process(clk_i)
    begin
        if rising_edge(clk_i) then
            if rst_i = '1' then
                gauss_pipe_reg      <= (others => '0');
                drag_pipe_reg       <= (others => '0');
                amp_scale_pipe_reg  <= (others => '0');
                drag_scale_pipe_reg <= (others => '0');
            else
                gauss_pipe_reg      <= gauss;
                drag_pipe_reg       <= drag;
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