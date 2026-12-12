`timescale 1ns / 1ps

module tb_ltc_neuron_core;

    // ---------------------------------------------------------
    // 1. Parameters matching ltc_neuron_core (Q8.8 format)
    // ---------------------------------------------------------
    localparam logic signed [15:0] W_X     = 16'sd128; //  0.5
    localparam logic signed [15:0] W_I     = 16'sd256; //  1.0
    localparam logic signed [15:0] BIAS    = 16'sd0;   //  0.0
    localparam logic signed [15:0] INV_TAU = 16'sd64;  //  0.25
    localparam logic signed [15:0] A_REV   = 16'sd512; //  2.0
    localparam logic signed [15:0] DT      = 16'sd26;  // ~0.1016 (26/256)
    localparam logic signed [15:0] X_INIT  = 16'sd0;   //  0.0

    localparam time CLK_PERIOD = 10ns; // 100 MHz clock (matches Arty S7-50)

    // ---------------------------------------------------------
    // 2. Testbench Signals
    // ---------------------------------------------------------
    logic               clk;
    logic               rst_n;
    logic               step_en;
    logic signed [15:0] x_in;
    logic signed [15:0] x_state;
    logic               step_done;

    int step_count;

    // ---------------------------------------------------------
    // 3. Instantiate Device Under Test (DUT)
    // ---------------------------------------------------------
    ltc_neuron_core #(
        .W_X     (W_X),
        .W_I     (W_I),
        .BIAS    (BIAS),
        .INV_TAU (INV_TAU),
        .A_REV   (A_REV),
        .DT      (DT),
        .X_INIT  (X_INIT)
    ) dut (
        .clk       (clk),
        .rst_n     (rst_n),
        .step_en   (step_en),
        .x_in      (x_in),
        .x_state   (x_state),
        .step_done (step_done)
    );

    // ---------------------------------------------------------
    // 4. 100 MHz Clock Generation
    // ---------------------------------------------------------
    initial begin
        clk = 1'b0;
        forever #(CLK_PERIOD / 2) clk = ~clk;
    end

    // ---------------------------------------------------------
    // 5. Helper Task: Execute One LTC Time Step
    // ---------------------------------------------------------
    task automatic run_ltc_step(input logic signed [15:0] input_val);
        int timeout_cycles;
        begin
            // Drive input and assert step_en for 1 clock cycle
            @(posedge clk);
            x_in    <= input_val;
            step_en <= 1'b1;

            @(posedge clk);
            step_en <= 1'b0;

            // Wait for step_done pulse with a safety watchdog
            timeout_cycles = 0;
            while (step_done !== 1'b1 && timeout_cycles < 50) begin
                @(posedge clk);
                timeout_cycles++;
            end

            if (timeout_cycles >= 50) begin
                $error("[TIMEOUT] step_done did not assert at Step %0d!", step_count);
                $finish;
            end

            // Allow one delta/edge so x_state register settles cleanly
            #1;
            step_count++;
            $display("Step %2d | x_in = %6d (%7.4f) | x_state = %6d (%7.4f)",
                     step_count,
                     input_val, real'(input_val) / 256.0,
                     x_state,   real'(x_state)   / 256.0);
        end
    endtask

    // ---------------------------------------------------------
    // 6. Main Stimulus Sequence
    // ---------------------------------------------------------
    initial begin
        // Initialize signals
        rst_n      = 1'b0;
        step_en    = 1'b0;
        x_in       = 16'sd0;
        step_count = 0;

        $display("=================================================================");
        $display("   Starting LTC Neuron Core XSim Verification (Q8.8 Format)");
        $display("=================================================================");

        // Hold reset for 5 clock cycles
        repeat (5) @(posedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        $display("Initial State after Reset: x_state = %0d (%0.4f)",
                 x_state, real'(x_state) / 256.0);
        $display("-----------------------------------------------------------------");

        // Test Phase 1: Constant positive step input I(t) = 1.0 (256 in Q8.8) for 20 steps
        $display("--- Phase 1: Constant Input I = 1.0 (Q8.8 = 256) ---");
        repeat (20) begin
            run_ltc_step(16'sd256);
        end

        // Test Phase 2: Input drops to zero I(t) = 0.0 (decay test) for 15 steps
        $display("--- Phase 2: Zero Input I = 0.0 (Q8.8 = 0) ---");
        repeat (15) begin
            run_ltc_step(16'sd0);
        end

        // Test Phase 3: Negative input I(t) = -1.0 (-256 in Q8.8) for 15 steps
        $display("--- Phase 3: Negative Input I = -1.0 (Q8.8 = -256) ---");
        repeat (15) begin
            run_ltc_step(-16'sd256);
        end

        $display("=================================================================");
        $display("   Simulation Complete. Compare Step values with Python model.");
        $display("=================================================================");
        $finish;
    end

endmodule