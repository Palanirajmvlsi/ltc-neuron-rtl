# LiquiCore — Liquid Time-Constant (LTC) Neuromorphic Neuron Core (v2 Verified Baseline)

**Event-Driven Liquid Time-Constant (LTC) Neuromorphic Hardware IP**

![RTL](https://img.shields.io/badge/RTL-SystemVerilog-blue?style=flat-square)
![Arithmetic](https://img.shields.io/badge/Arithmetic-Q8.8%20Fixed--Point-informational?style=flat-square)
![FPGA](https://img.shields.io/badge/Target-Spartan--7%20XC7S50-red?style=flat-square)
![Verification](https://img.shields.io/badge/XSim%20vs%20Python-260%20Steps%20%7C%200%20Mismatches-brightgreen?style=flat-square)
![Maturity](https://img.shields.io/badge/Maturity-TRL%203%20Verified-orange?style=flat-square)

- **Author:** Palaniraj M ([mpalaniraj.vlsi2024@citchennai.net](mailto:mpalaniraj.vlsi2024@citchennai.net))
- **Affiliation:** B.E. Electronics Engineering (VLSI Design & Technology), Chennai Institute of Technology
- **Maturity Level:** **TRL 3** (Experimental Proof of Concept — behavioral simulation and post-implementation FPGA reports verified; live on-board silicon testing and multi-neuron v3 scaling planned next)

---

## Overview

**LiquiCore** is a compact, deterministic hardware IP core implementing a **Liquid Time-Constant (LTC)** neuromorphic neuron in hand-coded SystemVerilog RTL. Designed for low-power edge inference and neuromorphic signal processing on resource-constrained FPGAs and ASICs, the **v2 Verified Baseline** delivers bit-exact fixed-point arithmetic parity against a Python golden reference model while using minimal FPGA fabric and zero Block RAMs.

---

## Architecture (v2 Frozen Baseline)

```mermaid
flowchart LR
    IN["x_in (Q8.8) + step_en"] --> IDLE["S_IDLE: Latch input"]
    IDLE --> PRE["S_PRE_ACT: z = sat16((Wx*x + Wi*I) >>> 8 + b)"]
    PRE --> NL["S_NONLINEAR: 256-entry sigmoid_lut (0 BRAM)"]
    NL --> DYN["S_DYNAMICS: dx/dt = sat16((f*A - (1/tau + f)*x) >>> 8)"]
    DYN --> UPD["S_UPDATE: x_next = sat16((dx/dt*dt + x*256) >>> 8)"]
    UPD --> OUT["x_state (Q8.8) + step_done"]
    UPD -.->|feedback x_reg| PRE
```

- **Language:** Hand-coded SystemVerilog RTL (`Lnn.srcs/sources_1/new/ltc_neuron_core.sv`, `Lnn.srcs/sources_1/new/sigmoid_lut.sv`)
- **Datapath:** 5-cycle Finite State Machine (`S_IDLE` → `S_PRE_ACT` → `S_NONLINEAR` → `S_DYNAMICS` → `S_UPDATE`)
- **Arithmetic:** Signed 16-bit **Q8.8** fixed-point (`256 = 1.0`)
- **Non-Linearity:** Synchronous 256-entry distributed-LUT sigmoid ROM (`0` BRAMs), covering `[-4.0, +3.96875]` in steps of `1/32` with 1-cycle registered read
- **Core Equations (Discrete Euler LTC Step):**
  1. **Pre-activation:** $z = \text{sat16}\left(\lfloor (W_x \cdot x + W_i \cdot I) / 256 \rfloor + b\right)$
  2. **Sigmoid activation:** $f = \sigma_{\text{LUT}}(z)$
  3. **Liquid dynamics:** $\frac{dx}{dt} = \text{sat16}\left(\lfloor (f \cdot A_{\text{rev}} - (\frac{1}{\tau} + f) \cdot x) / 256 \rfloor\right)$
  4. **Euler state update:** $x_{\text{next}} = \text{sat16}\left(\lfloor (\frac{dx}{dt} \cdot \Delta t + 256 \cdot x) / 256 \rfloor\right)$
- **Key v2 Improvement (vs. v1):** Added wide intermediate accumulators feeding a lightweight LUT-based overflow-safe signed 16-bit saturation (`sat16`) across pre-activation, derivative, and Euler state-update paths to eliminate silent wrap-around overflow under high-gain inputs.

---

## Functional Verification

- **Simulator vs. Golden Reference:** Vivado XSim (`tb_ltc_neuron_core_v2.sv`) vs. Python reference model (`ltc_ref_model_v2.py`)
- **Total Simulation Steps:** **260**
  - **50** regression steps
  - **200** deterministic random steps
  - **10** high-gain saturation stress steps
- **Result:** **Bit-exact match — 0 mismatches**

---

## Post-Implementation FPGA Results (Vivado 2023.1 `impl_1`)

- **Target Device:** Xilinx Spartan-7 `XC7S50` (Arty S7-50)

| Metric | Post-Implementation Result | Utilization / Notes |
| --- | --- | --- |
| **Slice LUTs** | `113` | `0.35%` |
| **Flip-Flops (FFs)** | `70` | `0.11%` |
| **DSP48E1 Slices** | `2` | `1.67%` |
| **Block RAM (BRAM)** | `0` | Distributed LUT ROM only |
| **Maximum Frequency ($F_{\max}$)** | `115.83 MHz` | — |
| **Setup Slack @ 100 MHz** | `+1.367 ns` | — |
| **Critical Path Depth** | `2 LUT6 levels` | — |
| **Estimated Total On-Chip Power** | `0.123 W` | Routed power report |

---

## Verified Results & Reports

All raw verification logs and Vivado 2023.1 `impl_1` post-implementation reports for the v2 baseline are archived in [`results/`](results/):

### Simulation Logs (260-Step Bit-Exact Verification)
- **Python Golden Reference Output (260 steps):** [results/simulation/python_ref_v2_260steps.log](results/simulation/python_ref_v2_260steps.log)
- **Vivado XSim RTL Simulation Transcript (260 steps):** [results/simulation/xsim_rtl_v2_260steps.log](results/simulation/xsim_rtl_v2_260steps.log)

### Vivado `impl_1` Post-Implementation Reports (`XC7S50`)
- **Placed Utilization Report (`113` LUTs, `70` FFs, `2` DSP48E1, `0` BRAM):** [results/implementation/ltc_neuron_core_utilization_placed.rpt](results/implementation/ltc_neuron_core_utilization_placed.rpt)
- **Routed Timing Summary Report (`+1.367 ns` WNS @ 100 MHz, `115.83 MHz` Fmax):** [results/implementation/ltc_neuron_core_timing_summary_routed.rpt](results/implementation/ltc_neuron_core_timing_summary_routed.rpt)
- **Routed Power Report (`0.123 W` Total On-Chip Power):** [results/implementation/ltc_neuron_core_power_routed.rpt](results/implementation/ltc_neuron_core_power_routed.rpt)

---

## Repository Structure

```text
Lnn/
├── Lnn.xpr                              # Vivado 2023.1 project file
├── Lnn.srcs/
│   ├── sources_1/new/
│   │   ├── ltc_neuron_core.sv           # v2 LTC neuron RTL core (5-cycle FSM + sat16)
│   │   └── sigmoid_lut.sv               # Synchronous 256-entry distributed-LUT sigmoid ROM
│   ├── sim_1/new/
│   │   ├── tb_ltc_neuron_core.sv        # v1 testbench
│   │   └── tb_ltc_neuron_core_v2.sv     # v2 260-step verification testbench
│   └── constrs_1/new/
│       └── arty_s7_constraints.xdc      # Arty S7-50 timing/pin constraints
├── results/
│   ├── simulation/                      # Verified 260-step Python & XSim logs
│   └── implementation/                  # Vivado impl_1 utilization, timing, and power reports
├── ltc_ref_model.py                     # v1 Python reference model
├── ltc_ref_model_v2.py                  # v2 Python golden reference model (260-step suite)
├── rerun_impl.tcl                       # Vivado implementation script
├── submission_bundle/                   # Frozen v1 sources & Vivado reports
├── submission_bundle_v2/                # Frozen v2 sources & Vivado reports
└── v1_backup/                           # Archived v1 RTL & testbench
```

---

## Running the Python Golden Reference Model

```bash
python ltc_ref_model_v2.py
```

This executes the 260-step verification suite (`V1`, `RND`, `SAT`) and prints per-step Q8.8 fixed-point outputs (`u`, `z`, `dxdt`, `x`) and saturation statistics matching `tb_ltc_neuron_core_v2.sv`.

---

## Roadmap (v3)

- **Runtime Variable-$\Delta t$ & Multi-Neuron Scaling:** Extend the core into a runtime variable-`dt`, time-multiplexed multi-neuron LTC IP block.
- **Open-Source ASIC Flow Readiness:** Port verification and synthesis/PnR flows to **Verilator** + **OpenLane / OpenROAD** targeting the **Sky130 PDK**.
- **Hardware-in-the-Loop Validation (TRL 3 → TRL 4):** Live **Arty S7-50** FPGA validation over UART on an edge sensing workload (e.g., wearable ECG or industrial vibration anomaly detection).
