import numpy as np

rom = np.zeros(256, dtype=np.int32)
for i in range(256):
    x_val = (i - 128.0) / 32.0
    rom[i] = int((1.0 / (1.0 + np.exp(-x_val))) * 256.0 + 0.5)

def hw_sigmoid(x_q88):
    if x_q88 <= -1024:
        addr = 0
    elif x_q88 >= 1016:
        addr = 255
    else:
        addr = (x_q88 + 1024) >> 3
    return int(rom[addr])

def sat16(v):
    return max(-32768, min(32767, int(v)))

def run_suite(tag, inputs, W_X=128, W_I=256, BIAS=0, INV_TAU=64, A_REV=512, DT=26, X_INIT=0):
    x = X_INIT
    stats = {"z_hi": 0, "z_lo": 0, "d_hi": 0, "d_lo": 0, "x_hi": 0, "x_lo": 0, "lut_clamp": 0}
    rows = []
    for idx, u in enumerate(inputs, 1):
        z_raw = ((x * W_X + u * W_I) >> 8) + BIAS
        if z_raw > 32767:  stats["z_hi"] += 1
        if z_raw < -32768: stats["z_lo"] += 1
        z = sat16(z_raw)
        if z <= -1024 or z >= 1016:
            stats["lut_clamp"] += 1

        f = hw_sigmoid(z)
        d_raw = (f * A_REV - (INV_TAU + f) * x) >> 8
        if d_raw > 32767:  stats["d_hi"] += 1
        if d_raw < -32768: stats["d_lo"] += 1
        dxdt = sat16(d_raw)

        x_raw = x + ((dxdt * DT) >> 8)
        if x_raw > 32767:  stats["x_hi"] += 1
        if x_raw < -32768: stats["x_lo"] += 1
        x = sat16(x_raw)
        rows.append((tag, idx, u, z, dxdt, x))
    return rows, stats

# Suite A: v1 50-step regression
v1_in = [256]*20 + [0]*15 + [-256]*15
rows_v1, stats_v1 = run_suite("V1", v1_in)

# Suite B: 200-step deterministic random inputs matching SV LCG
seed = 0x12345678
rnd_in = []
for _ in range(200):
    seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF
    rnd_in.append(((seed >> 16) % 4097) - 2048)
rows_rnd, stats_rnd = run_suite("RND", rnd_in)

# Suite C: 10-step high-gain forced saturation stress
sat_in = [32767, 32767, -32768, -32768, 32767, -32768, 0, 32767, -32768, 0]
rows_sat, stats_sat = run_suite("SAT", sat_in, W_X=1024, W_I=1024, BIAS=0, INV_TAU=2048, A_REV=32767, DT=512, X_INIT=-30000)

for r in rows_v1 + rows_rnd + rows_sat:
    print(f"{r[0]:3s} {r[1]:3d} | u={r[2]:6d} | z={r[3]:6d} | dxdt={r[4]:6d} | x={r[5]:6d}")

print("SUMMARY_V1 :", [rows_v1[i][5] for i in (0, 19, 34, 49)], stats_v1)
print("SUMMARY_RND:", stats_rnd)
print("SUMMARY_SAT:", stats_sat)
