`timescale 1ns / 1ps

module tb_ltc_neuron_core_v2;

    localparam time CLK_PERIOD = 10ns;

    logic clk;
    initial begin
        clk = 1'b0;
        forever #(CLK_PERIOD / 2) clk = ~clk;
    end

    // --- DUT 1: Default v1 parameters (for 50-step regression + 200-step random test) ---
    logic               rst_n_1, step_en_1, step_done_1;
    logic signed [15:0] x_in_1, x_state_1;

    ltc_neuron_core #(
        .W_X(16'sd128), .W_I(16'sd256), .BIAS(16'sd0),
        .INV_TAU(16'sd64), .A_REV(16'sd512), .DT(16'sd26), .X_INIT(16'sd0)
    ) dut_std (
        .clk(clk), .rst_n(rst_n_1), .step_en(step_en_1),
        .x_in(x_in_1), .x_state(x_state_1), .step_done(step_done_1)
    );

    // --- DUT 2: High-gain stress parameters (forces +/- sat16 on z, dx/dt, and x) ---
    logic               rst_n_2, step_en_2, step_done_2;
    logic signed [15:0] x_in_2, x_state_2;

    ltc_neuron_core #(
        .W_X(16'sd1024), .W_I(16'sd1024), .BIAS(16'sd0),
        .INV_TAU(16'sd2048), .A_REV(16'sd32767), .DT(16'sd512), .X_INIT(-16'sd30000)
    ) dut_sat (
        .clk(clk), .rst_n(rst_n_2), .step_en(step_en_2),
        .x_in(x_in_2), .x_state(x_state_2), .step_done(step_done_2)
    );

    task automatic step_std(input logic signed [15:0] u, input string tag, input int idx);
        int wd;
        begin
            @(posedge clk);
            x_in_1    <= u;
            step_en_1 <= 1'b1;
            @(posedge clk);
            step_en_1 <= 1'b0;
            wd = 0;
            while (step_done_1 !== 1'b1 && wd < 50) begin
                @(posedge clk);
                wd++;
            end
            #1;
            $display("%s %3d | u=%6d | z=%6d | dxdt=%6d | x=%6d",
                     tag, idx, u, dut_std.pre_act_reg, dut_std.dxdt_reg, x_state_1);
        end
    endtask

    task automatic step_sat(input logic signed [15:0] u, input int idx);
        int wd;
        begin
            @(posedge clk);
            x_in_2    <= u;
            step_en_2 <= 1'b1;
            @(posedge clk);
            step_en_2 <= 1'b0;
            wd = 0;
            while (step_done_2 !== 1'b1 && wd < 50) begin
                @(posedge clk);
                wd++;
            end
            #1;
            $display("SAT %3d | u=%6d | z=%6d | dxdt=%6d | x=%6d",
                     idx, u, dut_sat.pre_act_reg, dut_sat.dxdt_reg, x_state_2);
        end
    endtask

    int unsigned seed;
    logic signed [15:0] rand_u;
    logic signed [15:0] sat_vec [0:9] = '{
        16'sd32767, 16'sd32767, -16'sd32768, -16'sd32768, 16'sd32767,
        -16'sd32768, 16'sd0, 16'sd32767, -16'sd32768, 16'sd0
    };

    initial begin
        rst_n_1 = 1'b0; step_en_1 = 1'b0; x_in_1 = 16'sd0;
        rst_n_2 = 1'b0; step_en_2 = 1'b0; x_in_2 = 16'sd0;
        repeat (5) @(posedge clk);
        rst_n_1 = 1'b1;
        rst_n_2 = 1'b1;
        repeat (2) @(posedge clk);

        // Test A: v1 50-step regression
        for (int i = 1; i <= 20; i++) step_std(16'sd256,  "V1 ", i);
        for (int i = 21; i <= 35; i++) step_std(16'sd0,    "V1 ", i);
        for (int i = 36; i <= 50; i++) step_std(-16'sd256, "V1 ", i);

        // Reset DUT 1 for Test B: 200-step deterministic random inputs in [-2048, +2048]
        rst_n_1 = 1'b0;
        repeat (3) @(posedge clk);
        rst_n_1 = 1'b1;
        repeat (2) @(posedge clk);

        seed = 32'h12345678;
        for (int i = 1; i <= 200; i++) begin
            seed   = (seed * 32'd1103515245 + 32'd12345) & 32'h7FFFFFFF;
            rand_u = signed'(16'(((seed >> 16) % 32'd4097) - 32'd2048));
            step_std(rand_u, "RND", i);
        end

        // Test C: Forced +/- saturation stress on high-gain DUT 2
        for (int i = 0; i < 10; i++) begin
            step_sat(sat_vec[i], i + 1);
        end

        $finish;
    end
endmodule
