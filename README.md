# DDS Signal Generator

A Direct Digital Synthesis (DDS) signal generator in VHDL, exposed as a Wishbone peripheral. It produces Gaussian pulses with DRAG correction for the control of superconducting qubits.

The RTL is written in VHDL-93 and simulated with GHDL. The simulated output is analysed in Python.

## Getting started

Requirements: [GHDL](https://ghdl.github.io/ghdl/) and Python 3. The Python dependencies are installed into `py/.venv` automatically.

```bash
make run     FREQ_HZ=1234567 PULSE_LEN=2000   # simulate one pulse
make fit     FREQ_HZ=1234567 PULSE_LEN=2000   # fit the ideal model to the samples
make figures FREQ_HZ=1234567 PULSE_LEN=2000   # plot the pulse
```

Results are written to `output/test_<parameters>/`. Pass the analysis targets the same parameters as the `make run` they follow.

## Architecture

```
wb_sig_gen              Wishbone B4 pipelined slave
├── sig_gen_csrs        Control/status registers
└── sig_gen
    ├── sig_gen_ctrl    Pulse sequencing FSM
    ├── env_seq         Envelope address generator
    ├── pha_acc         Phase accumulator
    ├── sin_pac         Sine/cosine lookup
    ├── env_gen         Gaussian and DRAG envelope, interpolated lookup
    └── iq_mod          IQ modulator: (gauss + j·drag)·e^{jθ}
```

## Registers

| Address | Register | Description |
|---------|----------|-------------|
| `0x0` | FTW   | Frequency tuning word |
| `0x1` | POW   | Phase offset word |
| `0x2` | AMP   | Amplitude (16-bit, unsigned) |
| `0x3` | DRAG  | Pre-scaled DRAG value (Q1.15) |
| `0x4` | ENV   | Envelope step: `ceil(2^32 / PULSE_LEN)` |
| `0x5` | DELAY | Inter-pulse delay (cycles) |
| `0x6` | TRIG  | Write bit 0 to trigger a pulse |

Parameters are latched when the pulse starts, and a trigger issued during a pulse is queued. A trigger with `ENV = 0` is dropped without producing a pulse.

The DRAG register does not hold the coefficient β directly. Write

```
DRAG = β · 0.6065306597 · AMP / 65535
```

`AMP = 65535` is the full output range. For |β| > 1 the output saturates unless the amplitude is limited to

```
AMP ≤ 65535 · exp((1 − 1/β²) / 2) / |β|
```

## Make targets

| Target | Description |
|--------|-------------|
| `make run`      | Simulate one pulse |
| `make analyze`  | Run `raw`, `fit` and `spectrum` |
| `make fit`      | Fit the ideal pulse model to the samples |
| `make spectrum` | Spectral metrics |
| `make figures`  | Plot the pulse |
| `make sweep`    | Run and fit over a parameter grid |
| `make luts`     | Regenerate the lookup tables |
| `make clean`    | Remove build and simulation output |

Main simulation parameters, with their defaults: `FREQ_HZ=100000`, `PHASE_DEG=0`, `AMP_VAL=65535`, `PULSE_LEN=200`, `DRAG_COEFF=0.5`.

`DRAG_COEFF` is the raw register value. It is not β.

## License

MIT. See [LICENSE](LICENSE).
