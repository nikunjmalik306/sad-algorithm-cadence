# Sum of Absolute Differences (SAD) Accelerator in Verilog & Cadence 90nm ASIC Flow

[![Language](https://img.shields.io/badge/Language-Verilog%202001-blue.svg)](https://en.wikipedia.org/wiki/Verilog)
[![Technology](https://img.shields.io/badge/Library-90nm%20CMOS%20(slow.lib)-red.svg)](#synthesis--implementation-summary)
[![Synthesis](https://img.shields.io/badge/Synthesis-Cadence%20Genus%2021.14-orange.svg)](#logic-synthesis-results-cadence-genus--pre-layout)
[![Physical Design](https://img.shields.io/badge/Physical%20Design-Cadence%20Innovus%2021.15-purple.svg)](#physical-design-cadence-innovus)
[![Pre-Layout Slack](https://img.shields.io/badge/Genus%20Pre--Layout%20Slack-%2B1422%20ps%20(2.0%20ns)-brightgreen.svg)](#post-synthesis-timing-analysis)

Hardware implementation and Cadence 90nm ASIC flow (SimVision, Genus synthesis, Innovus floorplan/placement/CTS/routing) for a parameterized $N \times N$ Sum of Absolute Differences (SAD) compute block in Verilog HDL.

---

## At-a-Glance Summary

| Parameter / Metric | Value | Source / Scope |
| :--- | :--- | :--- |
| **Module & Default Config** | `SAD` ($4 \times 4$ pixels, 8-bit width $\rightarrow$ 12-bit `SAD_out`) | [`RTL/sad.v`](RTL/sad.v) |
| **Registered State (RTL & Genus)** | **13 flip-flop bits** (`SAD_out[11:0]` + `done`), **0 latches** | `sad_timing.rep` (`done_reg/CK` fanout = 13) & `sad_power.rep` (`latch = 0.00000e+00`) |
| **Total Standard Cells** | **971 leaf instances** (`7805.820 µm²` cell area, `1445` nets) | Cadence Genus `sad_area.rep` (`Images/area.jpg`, `Images/SAD_schematic.png`) |
| **Pre-Layout Synthesis Timing** | **+1422 ps** setup slack at **2.0 ns** (`500 MHz`) constraint (`420 ps` data path) | Cadence Genus `sad_timing.rep` (slow-corner `balanced_tree` wireload model) |
| **Pre-Layout Synthesis Power** | **3.086 mW** (`92.77%` logic, `6.93%` register, `0.30%` clock, `0.00%` latch) | Cadence Genus `sad_power.rep` (`Images/power.jpg`) |
| **Physical Design (PnR)** | Floorplan, PDN rings/followpins, placement, CTS, `Metal1`–`Metal4` routing | Cadence Innovus 21.15 (`Images/layout.png`) |

> [!IMPORTANT]
> **Pre-Layout vs. Post-Route & Report Corrections:**
> 1. **Pre-Layout Timing:** The **+1422 ps** setup slack, **7805.820 µm²** cell area, and **3.086 mW** power numbers are **pre-layout, post-synthesis** estimates from Cadence Genus using the 90nm `slow.lib` library and `balanced_tree` wireload model—not post-route physical timing closure.
> 2. **Sequential Count & Zero-Latch Verification:** Checked-in Genus reports confirm **0 inferred latches** (`latch = 0.00000e+00` in `Images/power.jpg`) and **13 sequential flip-flops** (`done_reg/CK` clock pin fanout = `13` in `Images/Timing.jpg`, matching 12-bit `SAD_out` + 1-bit `done`), within **971 total leaf instances** (`Images/area.jpg`). An earlier text note in [`VLSI_Project_SAD.docx`](VLSI_Project_SAD.docx) citing *"324 logic gates and 128 sequential elements"* was erroneous (likely conflating the 128-bit input vectors `A`/`B` or unpacked arrays with registers).

---

## Microarchitecture & RTL

The `SAD` core computes the $L_1$ block dissimilarity $\text{SAD} = \sum_{i=0}^{N^2-1} |A_i - B_i|$ combinationally in a single cycle and registers the result (`SAD_out`) alongside a sticky completion flag (`done`, cleared by `rst`) when `valid` is asserted.

```text
+===================================================================================================================+
|                                  PARAMETERIZED SAD ACCELERATOR ARCHITECTURE                                       |
+===================================================================================================================+
|   A[N*N*WIDTH-1:0] (128-bit)                        B[N*N*WIDTH-1:0] (128-bit)                                    |
|          |                                                 |                                                      |
|          +------------------------+------------------------+                                                      |
|                                   v                                                                               |
|                +--------------------------------------------------------------------+                             |
|                |  16x Parallel Absolute Difference Elements (|a_elem - b_elem|)     |                             |
|                |  + Balanced Accumulation Tree -> sum [WIDTH + $clog2(N*N) - 1 : 0] |                             |
|                +--------------------------------------------------------------------+                             |
|                                   |                                                                               |
|                                   v                                                                               |
|   clk, rst, valid ---> +-----------------------------------------------+ ---> done (1-bit FF)                     |
|                        |  Synchronous Output Register (13 FFs total)   | ---> SAD_out (12-bit FF)                 |
|                        +-----------------------------------------------+                                          |
+===================================================================================================================+
```

### Bit-Width Sizing & RTL Cleanliness
- **Exact Accumulator Sizing:** For $N \times N$ pixels of width `WIDTH`, $\text{MAX\_SAD} = N^2 (2^{\text{WIDTH}} - 1)$, requiring $\text{OUT\_WIDTH} = \text{WIDTH} + \lceil \log_2(N^2) \rceil = \text{WIDTH} + \$clog2(N \times N)$ bits (`12` bits for $4 \times 4$, 8-bit pixels: $\text{MAX\_SAD} = 4080 < 4096$).
- **Part-Select Indexing (Zero Unpacked Arrays):** `RTL/sad.v` originally extracted pixels into unpacked module-level `reg` arrays `A_matrix` / `B_matrix` inside `always @(*)`. Although Genus did not infer latches (`latch = 0.00%` in `sad_power.rep`), open-source tools like Yosys emit array-replacement warnings on unpacked `reg` memories inside combinational blocks; `RTL/sad.v` now uses scalar temporaries (`a_elem`, `b_elem`) with indexed part-selects (`A[i*WIDTH +: WIDTH]`) and `$clog2(N*N)` output sizing. *(Checked-in Genus/Innovus screenshots correspond to the original $4 \times 4$, 8-bit elaboration.)*

<details>
<summary><b>Port Interface & Mathematical Background</b></summary>

| Port | Dir | Width | Description |
| :--- | :---: | :---: | :--- |
| `clk` | In | 1 | System clock (constrained to `2.0 ns` / `500 MHz` in `Tb_tcl_sdc/sad.sdc`) |
| `rst` | In | 1 | Active-high asynchronous reset |
| `valid` | In | 1 | Input valid strobe; registers `sum` into `SAD_out` and sets `done` |
| `A`, `B` | In | `N*N*WIDTH` | Packed $N \times N$ template and candidate pixel matrices |
| `SAD_out` | Out | `WIDTH+$clog2(N*N)` | Registered SAD output (`12` bits default) |
| `done` | Out | 1 | Asserted high upon `SAD_out` registration until `rst` |

</details>

---

## Functional Verification

- **Cadence SimVision (Original Reference Vector):** Verified $A = [1..16]$, $B = [2..17]$ yielding $\text{SAD\_out} = 16$ (`12'h010`) with `done = 1` (`Images/SAD_simulation.png`, `Images/simulation.png`).
- **Self-Checking Icarus Verilog Suite (`Tb_tcl_sdc/sad_tb.v`):** Tests reset state, reference `A+1` vector (`16`), identical blocks (`0`), worst-case full-scale contrast (`4080`), and alternating differences (`2400`), plus `done` pulse deassertion.

<details>
<summary><b>Simulation Waveforms (Cadence SimVision)</b></summary>

<p align="center">
  <img src="Images/SAD_simulation.png" alt="Cadence SimVision Waveform" width="800"/>
  <br>
  <em>Cadence SimVision waveform showing clk, rst, valid, packed 128-bit inputs A and B, SAD_out = 16 (12'h010), and done assertion.</em>
</p>

</details>

---

## Logic Synthesis Results (Cadence Genus — Pre-Layout)

Synthesis was performed in **Cadence Genus 21.14** targeting a 90nm standard-cell library (`slow.lib`) with a `2.0 ns` clock constraint (`Tb_tcl_sdc/sad.sdc`, `Tb_tcl_sdc/sad.tcl`):

### Post-Synthesis Timing Analysis
- **Path:** `done_reg/CK -> OR2XL -> done_reg/D` (`Images/Timing.jpg`)
- **Clock Period / Uncertainty / Setup:** `2000 ps` period, `10 ps` uncertainty, `147 ps` setup $\rightarrow$ `1843 ps` required time
- **Data Path Delay:** `420 ps` $\rightarrow$ **+1422 ps pre-layout setup slack** (slow-corner `balanced_tree` wireload estimate)
- **Clock Pin Fanout (`done_reg/CK`):** **13** flip-flop endpoints (`SAD_out[11:0]` + `done`)

### Area & Power Summary
- **Cell Count & Area (`Images/area.jpg`, `Images/SAD_schematic.png`):** **971** leaf instances, **7805.820 µm²** cell area, **0.000** net area (wireload mode `<none> (D)`), **1445** nets, **272** terms.
- **Power Breakdown (`Images/power.jpg`):** **3.086 mW** total (`2.863 mW` combinational logic = `92.77%`, `0.214 mW` registers = `6.93%`, `0.009 mW` clock = `0.30%`, **`0.000 W` latch = `0.00%`**).

<details>
<summary><b>Genus Reports & Gate-Level Schematic Captures</b></summary>

<p align="center">
  <img src="Images/SAD_schematic.png" alt="Genus Design Browser and Schematic" width="800"/>
  <br>
  <em>Genus schematic & hierarchy browser: 971 leaf cells, 272 terms, 1445 nets.</em>
</p>
<p align="center">
  <img src="Images/Timing.jpg" alt="Cadence Genus Timing Report" width="650"/>
  <img src="Images/area.jpg" alt="Cadence Genus Area Report" width="650"/>
  <img src="Images/power.jpg" alt="Cadence Genus Power Report" width="650"/>
</p>

</details>

---

## Physical Design (Cadence Innovus)

Floorplanning, power grid generation (`VDD`/`VSS` rings and `Metal1` followpins), standard-cell placement, Clock Tree Synthesis (inspected in Clock Tree Debugger), and `Metal1`–`Metal4` routing were executed in **Cadence Innovus 21.15**.

<details>
<summary><b>Innovus Floorplan & Routed Layout Captures</b></summary>

<p align="center">
  <img src="Images/physical_design.png" alt="Cadence Innovus Floorplan" width="750"/>
  <br>
  <em>Cadence Innovus floorplan and placed cells.</em>
</p>
<p align="center">
  <img src="Images/layout.png" alt="Cadence Innovus Routed Layout and CTD" width="750"/>
  <br>
  <em>Routed layout (Metal1–Metal4) with Clock Tree Debugger (CTD).</em>
</p>

</details>

---

## Repository Structure & Quick Start

```text
sad-algorithm-cadence/
├── RTL/sad.v                  # Parameterized Verilog SAD engine
├── Tb_tcl_sdc/
│   ├── sad_tb.v               # Self-checking Verilog testbench
│   ├── sad.sdc                # 2.0 ns (500 MHz) synthesis clock constraint
│   └── sad.tcl                # Cadence Genus synthesis script
├── Images/                    # SimVision, Genus report, and Innovus layout captures
└── VLSI_Project_SAD.docx      # Original academic lab report archive
```

```bash
# Run open-source simulation & lint/latch check
iverilog -o sad_sim RTL/sad.v Tb_tcl_sdc/sad_tb.v && vvp sad_sim
yosys -p "read_verilog RTL/sad.v; proc; opt; stat"

# Run Cadence Genus synthesis (requires foundry PDK libs)
cd Tb_tcl_sdc && genus -f sad.tcl
```

---

## Limitations & Future Work

- **Pre-Layout Metrics Only for Signoff Numbers:** Reported slack (`+1422 ps`), area (`7805.820 µm²`), and power (`3.086 mW`) are pre-layout Genus synthesis estimates using a statistical wireload model; post-route SPEF-extracted Innovus STA timing, hold closure, and Foundry DRC/LVS signoff reports are not checked into this repository.
- **Unpipelined Combinational Accumulation Tree:** All $N^2 = 16$ pixel differences and additions execute in a single cycle; scaling $N$ (e.g., $8 \times 8$ or $16 \times 16$) will lengthen the combinational adder tree and require deeper pipelining to sustain $500\text{ MHz}$.
- **No Streaming Interface or Clock Gating:** Inputs `A` and `B` are presented simultaneously as wide packed ports (`256` input bits total for $4 \times 4$), which is I/O-heavy for larger blocks, and no ICG cell gates the combinational/output paths when `valid == 0`.
- **Future Work:** Pipeline the adder tree into $\lceil \log_2(N^2) \rceil$ stages, add an AXI4-Stream / systolic line-buffer frontend for sliding-window video frames, insert latch-based ICG cells on idle cycles, and archive post-route Innovus SPEF timing/power/DRC/LVS reports.
