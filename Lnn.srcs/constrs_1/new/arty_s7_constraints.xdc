## 100 MHz System Clock Constraint (Arty S7-50 Oscillator)
create_clock -period 10.000 -name sys_clk -waveform {0.000 5.000} [get_ports clk]

## Standard 3.3V CMOS I/O Standard for Spartan-7 (XC7S50CSGA324-1)
set_property IOSTANDARD LVCMOS33 [get_ports *]