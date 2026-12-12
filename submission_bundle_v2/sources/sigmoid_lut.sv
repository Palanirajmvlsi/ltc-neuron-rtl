`timescale 1ns / 1ps

module sigmoid_lut (
    input  logic               clk,
    input  logic signed [15:0] x_in,   // Q8.8 signed pre-activation input
    output logic signed [15:0] y_out   // Q8.8 signed sigmoid output [0, 256]
);

    // 256-entry ROM covering domain [-4.0, +3.96875] in steps of 1/32 (8 Q8.8 units)
    logic signed [15:0] rom [0:255];
    logic [7:0] addr;

    // Initialize ROM mathematically at elaboration/synthesis (no external .mem needed)
    initial begin
        int i;
        real x_val, sig_val;
        for (i = 0; i < 256; i++) begin
            x_val   = (real'(i) - 128.0) / 32.0; // Maps index 0..255 to -4.0..+3.96875
            sig_val = 1.0 / (1.0 + $exp(-x_val));
            rom[i]  = 16'($rtoi(sig_val * 256.0 + 0.5));
        end
    end

    // Saturate input to [-4.0, +3.96875] ([-1024, +1016] in Q8.8) and compute 8-bit address
    always_comb begin
        if (x_in <= -16'sd1024)
            addr = 8'd0;
        else if (x_in >= 16'sd1016)
            addr = 8'd255;
        else
            // Shift by 3 divides Q8.8 (1/256) by 8 -> step size 1/32; +128 offsets -4.0 to 0
            addr = 8'((x_in + 16'sd1024) >>> 3);
    end

    // Synchronous 1-cycle registered ROM read (infers cleanly on Spartan-7)
    always_ff @(posedge clk) begin
        y_out <= rom[addr];
    end

endmodule