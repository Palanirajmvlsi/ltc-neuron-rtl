import numpy as np

# 1. Exact Hardware Parameters (Q8.8 format, 256 = 1.0)
SCALE = 256.0
W_X     = 128   # 0.5
W_I     = 256   # 1.0
BIAS    = 0     # 0.0
INV_TAU = 64    # 0.25
A_REV   = 512   # 2.0
DT      = 26    # 26/256 (~0.1015625)
X_INIT  = 0     # 0.0

# Build exact 256-entry Sigmoid LUT matching sigmoid_lut.sv
rom = np.zeros(256, dtype=np.int32)
for i in range(256):
    x_val = (i - 128.0) / 32.0
    sig_val = 1.0 / (1.0 + np.exp(-x_val))
    rom[i] = int(sig_val * 256.0 + 0.5)

def hw_sigmoid(x_q88):
    if x_q88 <= -1024:
        addr = 0
    elif x_q88 >= 1016:
        addr = 255
    else:
        addr = (x_q88 + 1024) >> 3
    return int(rom[addr])

def arith_shift_right(val, shift=8):
    return val >> shift  # Python >> on signed ints is arithmetic floor shift, matching >>>

# 2. Run 50-Step Comparison (Phase 1: I=1.0, Phase 2: I=0.0, Phase 3: I=-1.0)
inputs_q88 = [256]*20 + [0]*15 + [-256]*15

x_hw = X_INIT
x_fp = X_INIT / SCALE

print(f"{'Step':>4} | {'Input':>6} | {'HW (Q8.8)':>9} | {'HW (Real)':>9} | {'Float64':>9} | {'Abs Error':>9}")
print("-" * 62)

errors = []
for step, u_q88 in enumerate(inputs_q88, start=1):
    # --- Bit-accurate Hardware Q8.8 Model ---
    pre_act = arith_shift_right(x_hw * W_X + u_q88 * W_I, 8) + BIAS
    f_hw = hw_sigmoid(pre_act)
    prod_rev = f_hw * A_REV
    prod_leak = (INV_TAU + f_hw) * x_hw
    dxdt_hw = arith_shift_right(prod_rev - prod_leak, 8)
    x_hw = x_hw + arith_shift_right(dxdt_hw * DT, 8)

    # --- Ideal Floating-Point LTC ODE Model ---
    u_fp = u_q88 / SCALE
    z_fp = (W_X / SCALE) * x_fp + (W_I / SCALE) * u_fp + (BIAS / SCALE)
    f_fp = 1.0 / (1.0 + np.exp(-z_fp))
    dxdt_fp = -((INV_TAU / SCALE) + f_fp) * x_fp + f_fp * (A_REV / SCALE)
    x_fp = x_fp + (DT / SCALE) * dxdt_fp

    err = abs((x_hw / SCALE) - x_fp)
    errors.append(err)
    print(f"{step:4d} | {u_fp:6.2f} | {x_hw:9d} | {x_hw/SCALE:9.4f} | {x_fp:9.4f} | {err:9.5f}")

print("-" * 62)
print(f"Mean Absolute Error (MAE): {np.mean(errors):.6f}")
print(f"Max  Absolute Error (MAX): {np.max(errors):.6f}")