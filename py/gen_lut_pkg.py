#!/usr/bin/env python3

import math


# Peak of -t*exp(-t^2/2), reached at t = -1. DRAG_TABLE is normalised by it so
# the table spans full scale, which means the factor does not disappear: it is
# part of the DRAG register contract, and callers must fold it back in.
#
#     DRAG_csr = beta * DRAG_PEAK * (AMP / 65535)    in Q1.15
#
# where beta is the Motzoi et al. (2009) / Qiskit Pulse DRAG coefficient. The
# AMP term is there because env_gen scales only the gaussian path by amp_i; the
# DRAG register is expected to arrive already scaled by the amplitude.
DRAG_PEAK = 0.6065306597


def _int_to_vhdl_bit_str(integer: int, bits: int) -> str:
    # Binary string literal, exactly `bits` wide. A hex literal x"..." is always
    # a multiple of 4 bits and overflows a vector whose width is not, and the
    # length-qualified form 10x"..." is VHDL-2008 only.
    value = (2 ** bits + integer) if integer < 0 else integer
    return f'"{value:0{bits}b}"'


def _header(module: str, description: str) -> str:
    rule = "-" * 70
    return (f"{rule}\n"
            f"-- DDS Signal Generator\n"
            f"-- developed by: Daniel Santos\n"
            f"-- module: {module}\n"
            f"-- description: {description}\n"
            f"-- license: MIT\n"
            f"{rule}\n\n")


def generate_pkg(lut_type, lut_addr_bits=10, out_res_bits=12, initial_phase=0, final_phase=90, frac_bits=6):
    if lut_type == "sine":
        return generate_sine_pkg(lut_addr_bits, out_res_bits, initial_phase, final_phase)
    return generate_env_pkg(lut_addr_bits, out_res_bits, frac_bits)


def generate_sine_pkg(lut_addr_bits=10, out_res_bits=12, initial_phase=0, final_phase=90):
    samples = 2 ** lut_addr_bits
    amplitude = 2 ** (out_res_bits - 1) - 1
    delta = (final_phase - initial_phase) / 180 * math.pi
    omega = delta / samples
    phi = initial_phase / 180 * math.pi
    # Sampled at half-step offsets so the table is symmetric under the
    # N-1-k mirror sin_pac uses for quadrants 1 and 3. Sampling at n*delta
    # instead would repeat the peak and the zero crossing (issue #5).
    sine_values = [amplitude * math.sin(omega * (n + 0.5) + phi) for n in range(samples)]
    hex_values = [_int_to_vhdl_bit_str(int(round(v)), out_res_bits) for v in sine_values]
    lut = ',\n\t\t'.join(hex_values)

    return f'''{_header("sine_lut_pkg", "generated quarter-wave sine lookup table")}library IEEE;
use IEEE.std_logic_1164.all;

package sine_lut_pkg is

    constant LUT_ADDR_BITS : natural := {lut_addr_bits};

    constant OUT_RES_BITS  : natural := {out_res_bits};

    -- Named constant so the bound is a natural expression: VHDL-93 rejects a
    -- universal-integer range bound that is not a literal or an attribute.
    constant LUT_DEPTH : natural := 2 ** LUT_ADDR_BITS;

    type sine_lut_array is array (0 to LUT_DEPTH-1) of std_logic_vector(OUT_RES_BITS-1 downto 0);

    constant SINE_TABLE : sine_lut_array := (
\t\t{lut}
\t);

end package sine_lut_pkg;'''


def generate_env_pkg(lut_addr_bits=7, out_res_bits=12, frac_bits=6):
    samples = 2 ** lut_addr_bits
    half_samples = samples // 2
    amplitude = 2 ** (out_res_bits - 1) - 1
    sigma_range = 4.0

    # One point past the half table: the pulse centre, needed only as the end
    # of the last interpolation segment. With points at i/samples the centre is
    # a table point, so inverting the address and the fraction mirrors exactly.
    gauss_values = []
    drag_values = []
    for i in range(half_samples + 1):
        t = (i / samples) * 2 * sigma_range - sigma_range
        gauss = math.exp(-0.5 * (t ** 2))
        gauss_values.append(int(round(gauss * amplitude)))
        drag_values.append(int(round(-t * gauss * amplitude / DRAG_PEAK)))

    gauss_diffs = [b - a for a, b in zip(gauss_values, gauss_values[1:])]
    drag_diffs = [b - a for a, b in zip(drag_values, drag_values[1:])]
    diff_bits = max(abs(d) for d in gauss_diffs + drag_diffs).bit_length() + 1

    def table(values, bits):
        return ',\n\t\t'.join(_int_to_vhdl_bit_str(v, bits) for v in values)

    return f'''{_header("envelope_lut_pkg", "generated Gaussian envelope and DRAG lookup tables")}library IEEE;
use IEEE.std_logic_1164.all;

package envelope_lut_pkg is

    constant ENV_LUT_ADDR_BITS : natural := {lut_addr_bits};
    constant ENV_FRAC_BITS     : natural := {frac_bits};
    constant ENV_ADDR_BITS     : natural := ENV_LUT_ADDR_BITS + ENV_FRAC_BITS;
    constant ENV_OUT_RES_BITS  : natural := {out_res_bits};
    constant ENV_DIFF_BITS     : natural := {diff_bits};

    -- Named constant so the bound is a natural expression: VHDL-93 rejects a
    -- universal-integer range bound that is not a literal or an attribute.
    constant ENV_LUT_DEPTH : natural := 2 ** (ENV_LUT_ADDR_BITS-1);

    type env_lut_array is array (0 to ENV_LUT_DEPTH-1) of std_logic_vector(ENV_OUT_RES_BITS-1 downto 0);
    type env_diff_array is array (0 to ENV_LUT_DEPTH-1) of std_logic_vector(ENV_DIFF_BITS-1 downto 0);

    constant GAUSS_TABLE : env_lut_array := (
\t\t{table(gauss_values[:-1], out_res_bits)}
\t);

    constant DRAG_TABLE : env_lut_array := (
\t\t{table(drag_values[:-1], out_res_bits)}
\t);

    -- Signed difference to the next table point
    constant GAUSS_DIFF_TABLE : env_diff_array := (
\t\t{table(gauss_diffs, diff_bits)}
\t);

    constant DRAG_DIFF_TABLE : env_diff_array := (
\t\t{table(drag_diffs, diff_bits)}
\t);

end package envelope_lut_pkg;'''
