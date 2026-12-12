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


def generate_pkg(lut_type, lut_addr_bits=10, out_res_bits=12, initial_phase=0, final_phase=90):
    if lut_type == "sine":
        return generate_sine_pkg(lut_addr_bits, out_res_bits, initial_phase, final_phase)
    return generate_env_pkg(lut_addr_bits, out_res_bits)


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


def generate_env_pkg(lut_addr_bits=10, out_res_bits=16):
    samples = 2 ** lut_addr_bits
    half_samples = samples // 2
    amplitude = 2 ** (out_res_bits - 1) - 1
    sigma_range = 4.0

    gauss_values = []
    drag_values = []

    for i in range(half_samples):
        t = (i / (samples - 1)) * 2 * sigma_range - sigma_range
        gauss = math.exp(-0.5 * (t ** 2))
        drag = -t * math.exp(-0.5 * (t ** 2))
        g_val = int(round(gauss * amplitude))
        d_val = int(round(drag * amplitude / DRAG_PEAK))
        g_val = max(0, min(amplitude, g_val))
        d_val = max(-amplitude, min(amplitude, d_val))
        gauss_values.append(_int_to_vhdl_bit_str(g_val, out_res_bits))
        drag_values.append(_int_to_vhdl_bit_str(d_val, out_res_bits))

    gauss_lut = ',\n\t\t'.join(gauss_values)
    drag_lut = ',\n\t\t'.join(drag_values)

    return f'''{_header("envelope_lut_pkg", "generated Gaussian envelope and DRAG lookup tables")}library IEEE;
use IEEE.std_logic_1164.all;

package envelope_lut_pkg is

    constant ENV_LUT_ADDR_BITS : natural := {lut_addr_bits};
    constant ENV_OUT_RES_BITS  : natural := {out_res_bits};

    -- Named constant so the bound is a natural expression: VHDL-93 rejects a
    -- universal-integer range bound that is not a literal or an attribute.
    constant ENV_LUT_DEPTH : natural := 2 ** (ENV_LUT_ADDR_BITS-1);

    type env_lut_array is array (0 to ENV_LUT_DEPTH-1) of std_logic_vector(ENV_OUT_RES_BITS-1 downto 0);

    constant GAUSS_TABLE : env_lut_array := (
\t\t{gauss_lut}
\t);

    constant DRAG_TABLE : env_lut_array := (
\t\t{drag_lut}
\t);

end package envelope_lut_pkg;'''
