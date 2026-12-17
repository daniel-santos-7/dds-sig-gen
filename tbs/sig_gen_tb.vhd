----------------------------------------------------------------------
-- DDS Signal Generator
-- developed by: Daniel Santos
-- module: sig_gen_tb
-- description: system-level testbench
----------------------------------------------------------------------

library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.math_real.all;
use work.sig_gen_tb_pkg.all;
use work.wb_sig_gen_pkg.all;
use work.sine_lut_pkg.OUT_RES_BITS;
use IEEE.numeric_std.all;

entity sig_gen_tb is
    generic (
        FREQ_HZ       : natural := 1000000;
        PHASE_DEG     : natural := 0;
        AMP_VAL       : natural := 65535;
        PULSE_LEN     : natural := 200;
        DRAG_COEFF    : integer := 16384;  -- Q1.15: 0.5 * 32768
        SAMPLES_FILE  : string  := "samples.txt";
        CASE_FILE     : string  := "test_case.txt";
        REG_FILE      : string  := "reg_values.txt"
    );
end sig_gen_tb;

architecture tb of sig_gen_tb is

    constant CLK_PERIOD : time := 10 ns;

    constant FREQ_HZ_VAL   : real := real(FREQ_HZ);
    constant PHASE_DEG_VAL : real := real(PHASE_DEG);
    constant AMP_VAL_VAL   : real := real(AMP_VAL);

    constant TC   : test_case_t := (
        freq_hz   => FREQ_HZ_VAL, 
        phase_deg => PHASE_DEG_VAL, 
        amp_val   => AMP_VAL_VAL,
        pulse_len => PULSE_LEN,
        drag      => real(DRAG_COEFF) / 32768.0
    );

    constant REGS : reg_values_t  := to_regs(TC);

    -- Short pulse, so that its last sample is well above zero
    constant PAIR_REGS : reg_values_t := to_regs((
        freq_hz   => 10.0e6,
        phase_deg => 45.0,
        amp_val   => 65535.0,
        pulse_len => 12,
        drag      => 0.5
    ));

    signal clk_en : boolean := false;
    signal clk_i  : std_logic := '0';
    signal rst_i  : std_logic := '0';

    signal wb : wb_bus;

    signal sig_i    : std_logic_vector(OUT_RES_BITS-1 downto 0);
    signal sig_q    : std_logic_vector(OUT_RES_BITS-1 downto 0);
    signal active   : std_logic;

begin

    uut : entity work.wb_sig_gen generic map (
        PHA_ACC_BITS => PHA_ACC_BITS,
        ENV_ACC_BITS => ENV_ACC_BITS
    ) port map (
        rst_i    => rst_i,
        clk_i    => clk_i,
        adr_i    => wb.adr_i,
        cyc_i    => wb.cyc_i,
        stb_i    => wb.stb_i,
        we_i     => wb.we_i,
        sel_i    => wb.sel_i,
        dat_i    => wb.dat_i,
        ack_o    => wb.ack_o,
        stall_o  => wb.stall_o,
        dat_o    => wb.dat_o,
        sig_i_o  => sig_i,
        sig_q_o  => sig_q,
        active_o => active
    );

    clk_i <= not clk_i after (CLK_PERIOD / 2) when clk_en else '0';

    stim_process : process
        variable trig : std_logic_vector(DATA_WIDTH-1 downto 0);
        variable ref  : std_logic_vector(2*OUT_RES_BITS-1 downto 0);

        -- Fires a short pulse, changes one register while it runs and queues a
        -- second pulse. Returns the last I/Q sample of the first one.
        procedure pulse_pair (
            constant adr  : in  std_logic_vector(ADDR_WIDTH-1 downto 0);
            constant dat  : in  std_logic_vector(DATA_WIDTH-1 downto 0);
            variable last : out std_logic_vector(2*OUT_RES_BITS-1 downto 0)
        ) is
            variable prev : std_logic := '0';
        begin
            wb_write_params(clk_i, wb, PAIR_REGS);
            wb_write(clk_i, wb, REG_TRIG, x"00000001");
            wb_write(clk_i, wb, adr, dat);
            wb_write(clk_i, wb, REG_TRIG, x"00000001");
            loop
                wait until rising_edge(clk_i);
                exit when prev = '1' and active = '0';
                prev := active;
                last := sig_i & sig_q;
            end loop;
            wait until rising_edge(clk_i);
            assert active = '1'
                report "Queued pulse did not start back to back" severity failure;
            wait until rising_edge(clk_i) and active = '0';
        end procedure pulse_pair;

        procedure check_pair (
            constant name : in string;
            constant adr  : in std_logic_vector(ADDR_WIDTH-1 downto 0);
            constant dat  : in std_logic_vector(DATA_WIDTH-1 downto 0)
        ) is
            variable last : std_logic_vector(2*OUT_RES_BITS-1 downto 0);
        begin
            pulse_pair(adr, dat, last);
            assert last = ref
                report "Last sample of a pulse used the " & name & " of the next one"
                severity failure;
        end procedure check_pair;
    begin
        report "freq=" & img(TC.freq_hz) & " Hz, pulse=" & integer'image(TC.pulse_len) & " cycles";
        clk_en <= true;

        wb_init(wb);
        wb_reset(clk_i, rst_i);

        -- A trigger with ENV still at its reset value of 0 must be dropped,
        -- not hang the FSM in ACTIVE (issue #7)
        wb_write(clk_i, wb, REG_TRIG, x"00000001");
        wb_read(clk_i, wb, REG_TRIG, trig);
        assert trig(1 downto 0) = "10"
            report "TRIG with ENV=0 was not dropped: valid=" & std_logic'image(trig(0))
                 & ", ready=" & std_logic'image(trig(1))
            severity failure;
        assert active = '0'
            report "TRIG with ENV=0 started a pulse" severity failure;

        wb_write_params(clk_i, wb, REGS);

        -- A TRIG write that does not select byte 0 must leave valid_reg alone,
        -- so no pulse may start (issue #10)
        wb_write(clk_i, wb, REG_TRIG, x"00000001", "1110");
        wb_read(clk_i, wb, REG_TRIG, trig);
        assert trig(1 downto 0) = "10"
            report "TRIG with sel_i(0)='0' was not ignored: valid=" & std_logic'image(trig(0))
                 & ", ready=" & std_logic'image(trig(1))
            severity failure;

        wb_write(clk_i, wb, REG_TRIG, x"00000001");

        write_case_file(CASE_FILE, TC);
        write_reg_file(REG_FILE, REGS);

        save_samples(clk_i, SAMPLES_FILE, sig_i, sig_q, active);

        -- A queued pulse must not disturb the one before it (issue #9)
        pulse_pair(REG_AMP, PAIR_REGS.amp, ref);
        check_pair("AMP",  REG_AMP,  x"00000000");
        check_pair("DRAG", REG_DRAG, x"0000C000");
        check_pair("FTW",  REG_FTW,  x"40000000");
        check_pair("POW",  REG_POW,  x"80000000");
        check_pair("ENV",  REG_ENV,  x"20000000");

        clk_en <= false;
        report "Simulation complete";
        wait;
    end process stim_process;

end architecture tb;
