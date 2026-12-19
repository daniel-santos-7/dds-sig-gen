#!/usr/bin/env python3
"""Plot the dissertation figures from a finished simulation.

Reads samples.txt, test_case.txt and reg_values.txt from a test directory
written by `make run` and saves the figures next to them, as .pdf, .png and
.svg. Nothing is simulated here: run `make run` first, then `make figures`
with the same overrides (or pass the directory directly).

    python3 py/figures.py output/test_10000000hz_0deg_24000_120len_0.111drag
    python3 py/figures.py DIR --only pulse_iq pulse_fit

Figures:
    pulse_iq        I and Q as step plots against time
    pulse_fit       I and Q against the IQFit model, with fit-error RMS and beta
    pulse_envelope  I, Q and the |I + jQ| envelope as lines
    pulse_cycles    I and Q against the clock cycle, with the CSR values written

Titles give the physical beta, derived from the DRAG CSR through the DRAG
contract (DRAG_csr = beta * DRAG_PEAK * AMP/65535, see CLAUDE.md).
"""
import argparse
import os
import re
import sys

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

from sine_fit import IQFit

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DRAG_PEAK = 0.6065306597  # peak of -t*exp(-t^2/2), the DRAG_TABLE normalisation
AMP_FULL = 65535
COLOR_I = "#2a77d6"
COLOR_Q = "green"
FORMATS = ("pdf", "png", "svg")


def out_res_bits():
    """Datapath width, read from the generated sine LUT package."""
    path = os.path.join(REPO_ROOT, "rtl", "sine_lut_pkg.vhd")
    with open(path) as f:
        m = re.search(r"OUT_RES_BITS\s*:\s*natural\s*:=\s*(\d+)", f.read())
    return int(m.group(1)) if m else None


def read_keyvals(path, conv):
    out = {}
    with open(path) as f:
        for line in f:
            key, sep, val = line.partition(":")
            if sep:
                out[key.strip()] = conv(val.strip())
    return out


class Run:
    """The files one `make run` left in its test directory."""

    def __init__(self, test_dir, clk):
        self.dir, self.clk = test_dir, clk
        data = np.loadtxt(os.path.join(test_dir, "samples.txt"), delimiter=",", ndmin=2)
        self.i, self.q = data[:, 0], data[:, 1]
        self.n = np.arange(len(self.i))
        self.t_us = self.n / clk * 1e6
        tc = read_keyvals(os.path.join(test_dir, "test_case.txt"), float)
        self.freq, self.phase = tc["freq_hz"], tc["phase_deg"]
        self.amp, self.pulse_len, self.drag = tc["amp_val"], int(tc["pulse_len"]), tc["drag"]
        self.regs = read_keyvals(os.path.join(test_dir, "reg_values.txt"), lambda v: int(v, 16))

    @property
    def beta(self):
        return self.drag / (DRAG_PEAK * self.amp / AMP_FULL) if self.amp else float("nan")

    def params(self):
        beta = f"β={self.beta:.2f}" if self.amp else f"DRAG={self.drag:g} (AMP=0)"
        return (f"FREQ_HZ={self.freq / 1e6:g} MHz, PULSE_LEN={self.pulse_len} cycles, "
                f"{beta}, AMP_VAL={self.amp:g}")


def ylabel(bits, unit="counts"):
    return f"Amplitude ({unit}, {bits} bits)" if bits else "Amplitude"


def spines(ax):
    for side in ("top", "right"):
        ax.spines[side].set_visible(False)
    ax.grid(axis="y", color="lightgray")


def pulse_iq(r, bits):
    fig, axes = plt.subplots(2, 1, figsize=(6.4, 4.4), sharex=True)
    for ax, vals, color, name in ((axes[0], r.i, COLOR_I, "I"), (axes[1], r.q, COLOR_Q, "Q")):
        ax.step(r.t_us, vals, where="post", color=color, lw=0.9)
        ax.set_title(f"Channel {name}")
        ax.set_ylabel("Amplitude")
        ax.grid(alpha=0.3)
    axes[1].set_xlabel("Time (µs)")
    fig.tight_layout()
    return fig


def pulse_fit(r, bits):
    fit = IQFit(r.i, r.q, r.clk, r.freq)
    fig, axes = plt.subplots(2, 1, figsize=(6.4, 4.6), sharex=True)
    for ax, vals, ch, color, name in ((axes[0], r.i, fit.i, COLOR_I, "I"),
                                      (axes[1], r.q, fit.q, COLOR_Q, "Q")):
        ax.step(r.t_us, vals, where="post", color=color, lw=0.8, alpha=0.6,
                label="Samples (hardware)")
        ax.plot(r.t_us, ch.model_values(), color="black", lw=1.0, label="Ideal model (fit)")
        ax.set_title(f"Channel {name} — RMS = {ch.rms:.3f}, fitted β = {ch.beta:.3f}")
        ax.set_ylabel("Amplitude")
        ax.legend(loc="upper right", fontsize=8, frameon=False)
        ax.grid(alpha=0.3)
    axes[1].set_xlabel("Time (µs)")
    fig.tight_layout()
    return fig


def pulse_envelope(r, bits):
    env = np.hypot(r.i, r.q)
    fig, ax = plt.subplots(figsize=(6.4, 4.0))
    ax.plot(r.t_us, env, "--", color="gray", lw=1.0,
            label=r"Envelope $|\Omega(t)| = \sqrt{I^2 + Q^2}$")
    ax.plot(r.t_us, -env, "--", color="gray", lw=1.0)
    ax.plot(r.t_us, r.i, color=COLOR_I, lw=1.2, label="Channel I")
    ax.plot(r.t_us, r.q, color=COLOR_Q, lw=1.2, label="Channel Q")
    ax.set_title("Gaussian pulse with DRAG correction\n" + r.params(), fontsize=10, color="#444")
    ax.set_xlabel("Time (µs)")
    ax.set_ylabel(ylabel(bits))
    ax.set_xlim(0, r.t_us[-1])
    spines(ax)
    ax.legend(loc="upper center", bbox_to_anchor=(0.5, -0.18), ncol=3, frameon=False, fontsize=9)
    fig.tight_layout()
    return fig


def pulse_cycles(r, bits):
    g = r.regs
    fig, ax = plt.subplots(figsize=(6.8, 3.7))
    for vals, color, name in ((r.i, COLOR_I, "Channel I"), (r.q, COLOR_Q, "Channel Q")):
        ax.step(r.n, vals, where="post", color=color, lw=1.0, label=name)
        ax.plot(r.n, vals, ".", color=color, ms=3)
    ax.set_title("DRAG pulse — samples captured in GHDL simulation\n"
                 f"{r.pulse_len} cycles @ {r.clk / 1e6:g} MHz simulation clock",
                 fontsize=9, color="#444")
    ax.set_xlabel("Clock cycle (n)")
    ax.set_ylabel(ylabel(bits, "code"))
    spines(ax)
    ax.legend(loc="upper right", frameon=False)
    beta = f"β = {r.beta:.2f}, Q1.15" if r.amp else "Q1.15"
    box = "\n".join([
        "CSR values written (rtl/sig_gen_csrs.vhd):",
        f"FTW  = 0x{g['ftw']:08X}   (FREQ_HZ = {r.freq / 1e6:g} MHz)",
        f"POW  = 0x{g['pow']:08X}   (PHASE_DEG = {r.phase:g}°)",
        f"AMP  = 0x{g['amp'] & 0xFFFF:04X}       (AMP_VAL = {r.amp:g})",
        f"DRAG = 0x{g['drag'] & 0xFFFF:04X}       ({beta})",
        f"ENV  = 0x{g['env']:08X}   (PULSE_LEN = {r.pulse_len} cycles)",
    ])
    ax.text(0.01, 0.02, box, transform=ax.transAxes, family="monospace", fontsize=6.5,
            va="bottom", bbox=dict(boxstyle="round", fc="#f2f1ee", ec="#ccc"))
    fig.tight_layout()
    return fig


FIGURES = {f.__name__: f for f in (pulse_iq, pulse_fit, pulse_envelope, pulse_cycles)}


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("dirs", nargs="+", metavar="TEST_DIR", help="output/test_... directories")
    ap.add_argument("--clk", type=float, default=100e6, help="clock frequency (Hz)")
    ap.add_argument("--only", nargs="+", metavar="FIGURE", default=list(FIGURES),
                    help=f"figures to plot (default: all): {', '.join(FIGURES)}")
    args = ap.parse_args()
    unknown = [n for n in args.only if n not in FIGURES]
    if unknown:
        ap.error(f"unknown figure(s): {', '.join(unknown)}; choose from {', '.join(FIGURES)}")

    bits = out_res_bits()
    failed = False
    for d in args.dirs:
        try:
            r = Run(d, args.clk)
        except (OSError, KeyError, ValueError) as e:
            print(f"{d}: cannot read test files ({e}); run `make run` first", file=sys.stderr)
            failed = True
            continue
        for name in args.only:
            try:
                fig = FIGURES[name](r, bits)
            except Exception as e:  # e.g. IQFit not converging on too few carrier cycles
                print(f"{d}: {name} failed: {e}", file=sys.stderr)
                failed = True
                continue
            for ext in FORMATS:
                fig.savefig(os.path.join(d, f"{name}.{ext}"), dpi=300, bbox_inches="tight")
            plt.close(fig)
            print(f"{os.path.join(d, name)}.{{{','.join(FORMATS)}}}")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
