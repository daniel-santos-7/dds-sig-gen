----------------------------------------------------------------------
-- DDS Signal Generator
-- developed by: Daniel Santos
-- module: sig_gen_ctrl
-- description: pulse sequencing FSM and parameter latching
-- license: MIT
----------------------------------------------------------------------

library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

entity sig_gen_ctrl is
    generic (
        PHA_ACC_BITS : natural := 32;
        ENV_ACC_BITS : natural := 32
    );
    port (
        clk_i    : in  std_logic;
        rst_i    : in  std_logic;
        valid_i  : in  std_logic;
        done_i   : in  std_logic;
        ftw_i    : in  std_logic_vector(PHA_ACC_BITS-1 downto 0);
        pow_i    : in  std_logic_vector(PHA_ACC_BITS-1 downto 0);
        amp_i    : in  std_logic_vector(15 downto 0);
        env_i    : in  std_logic_vector(ENV_ACC_BITS-1 downto 0);
        drag_i   : in  std_logic_vector(15 downto 0);
        delay_i  : in  std_logic_vector(23 downto 0);
        clr_o    : out std_logic;
        ready_o  : out std_logic;
        ftw_o    : out std_logic_vector(PHA_ACC_BITS-1 downto 0);
        pow_o    : out std_logic_vector(PHA_ACC_BITS-1 downto 0);
        amp_o    : out std_logic_vector(15 downto 0);
        env_o    : out std_logic_vector(ENV_ACC_BITS-1 downto 0);
        drag_o   : out std_logic_vector(15 downto 0);
        en_o     : out std_logic;
        active_o : out std_logic
    );
end entity sig_gen_ctrl;

architecture rtl of sig_gen_ctrl is

    -- cycles from en_o to the matching sig_i_o/sig_q_o sample
    constant OUT_LATENCY : natural := 5;

    type state_t is (IDLE, ACTIVE, DELAY);
    signal state_reg : state_t;

    signal en              : std_logic;
    signal active_pipe_reg : std_logic_vector(OUT_LATENCY-1 downto 0);

    signal delay_cnt_reg : unsigned(23 downto 0);
    signal delay_done    : std_logic;
    signal ready         : std_logic;
    signal sync          : std_logic;
    signal delay_cnt_en  : std_logic;
    signal env_zero      : std_logic;
    signal valid         : std_logic;

begin

    ctrl_fsm : process(clk_i)
    begin
        if rising_edge(clk_i) then
            if rst_i = '1' then
                state_reg <= IDLE;
            else
                case state_reg is
                    when IDLE =>
                        if valid = '1' then
                            state_reg <= ACTIVE;
                        end if;

                    when ACTIVE =>
                        if done_i = '1' then
                            if delay_done = '1' then
                                state_reg <= IDLE;
                            else
                                state_reg <= DELAY;
                            end if;
                        end if;

                    when DELAY =>
                        if delay_done = '1' then
                            state_reg <= IDLE;
                        end if;
                end case;
            end if;
        end if;
    end process ctrl_fsm;

    ctrl_output : process(state_reg, done_i, delay_done)
    begin
        case state_reg is
            when IDLE =>
                en           <= '0';
                ready        <= '1';
                delay_cnt_en <= '0';
            when ACTIVE =>
                en           <= '1';
                ready        <= '0';
                delay_cnt_en <= done_i and not delay_done;
            when DELAY =>
                en           <= '0';
                ready        <= '0';
                delay_cnt_en <= not delay_done;
        end case;
    end process ctrl_output;

    env_zero <= '1' when unsigned(env_i) = 0 else '0';
    valid    <= valid_i and not env_zero;

    sync  <= valid and ready;

    param_reg : process(clk_i)
    begin
        if rising_edge(clk_i) then
            if rst_i = '1' then
                ftw_o   <= (others => '0');
                pow_o   <= (others => '0');
                amp_o   <= (others => '0');
                env_o   <= (others => '0');
                drag_o  <= (others => '0');
            elsif sync = '1' then
                ftw_o   <= ftw_i;
                pow_o   <= pow_i;
                amp_o   <= amp_i;
                env_o   <= env_i;
                drag_o  <= drag_i;
            end if;
        end if;
    end process param_reg;

    delay_proc : process(clk_i)
    begin
        if rising_edge(clk_i) then
            if rst_i = '1' then
                delay_cnt_reg <= (others => '0');
            elsif sync = '1' then
                delay_cnt_reg <= unsigned(delay_i);
            elsif delay_cnt_en = '1' then
                delay_cnt_reg <= delay_cnt_reg - 1;
            end if;
        end if;
    end process delay_proc;

    delay_done <= '1' when delay_cnt_reg = 0 else '0';

    active_pipe_proc : process(clk_i)
    begin
        if rising_edge(clk_i) then
            if rst_i = '1' then
                active_pipe_reg <= (others => '0');
            else
                active_pipe_reg <= active_pipe_reg(OUT_LATENCY-2 downto 0) & en;
            end if;
        end if;
    end process active_pipe_proc;

    clr_o    <= done_i;
    ready_o  <= ready;
    en_o     <= en;
    active_o <= active_pipe_reg(OUT_LATENCY-1);

end architecture rtl;
