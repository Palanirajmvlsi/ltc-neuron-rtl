`timescale 1ns / 1ps

module ltc_neuron_core #(
    // Q8.8 Fixed-Point Parameters (256 = 1.0)
    parameter logic signed [15:0] W_X     = 16'sd128, // Recurrent weight = 0.5
    parameter logic signed [15:0] W_I     = 16'sd256, // Input weight     = 1.0
    parameter logic signed [15:0] BIAS    = 16'sd0,   // Bias             = 0.0
    parameter logic signed [15:0] INV_TAU = 16'sd64,  // Base leak 1/tau  = 0.25
    parameter logic signed [15:0] A_REV   = 16'sd512, // Reversal A       = 2.0
    parameter logic signed [15:0] DT      = 16'sd26,  // Step size dt     = 26/256 (~0.1016)
    parameter logic signed [15:0] X_INIT  = 16'sd0    // Initial state    = 0.0
)(
    input  logic               clk,
    input  logic               rst_n,      // Active-low synchronous reset
    input  logic               step_en,    // Pulse high for 1 clock cycle per time step
    input  logic signed [15:0] x_in,       // External input I[n] in Q8.8
    output logic signed [15:0] x_state,    // Neuron state x[n] in Q8.8
    output logic               step_done   // Pulses high for 1 cycle when x_state updates
);

    typedef enum logic [2:0] {
        S_IDLE      = 3'd0,
        S_PRE_ACT   = 3'd1,
        S_NONLINEAR = 3'd2,
        S_DYNAMICS  = 3'd3,
        S_UPDATE    = 3'd4
    } state_t;

    state_t state, next_state;

    // Datapath Registers (Q8.8)
    logic signed [15:0] x_reg;
    logic signed [15:0] in_latched;
    logic signed [15:0] pre_act_reg;
    logic signed [15:0] f_val_wire;
    logic signed [15:0] dxdt_reg;

    // Intermediate 32-bit products (Q16.16) to prevent overflow before shifting
    logic signed [31:0] prod_wx, prod_wi;
    logic signed [31:0] prod_leak, prod_rev;
    logic signed [31:0] prod_dt;
    logic signed [15:0] total_conductance;

    // Instantiate Sigmoid LUT
    sigmoid_lut u_sigmoid (
        .clk   (clk),
        .x_in  (pre_act_reg),
        .y_out (f_val_wire)
    );

    // Combinational Arithmetic (Q8.8 * Q8.8 -> Q16.16 >>> 8 -> Q8.8)
    always_comb begin
        // 1. Pre-activation: z = W_x * x + W_i * I + b
        prod_wx = x_reg * W_X;
        prod_wi = in_latched * W_I;

        // 2. Original LTC Dynamics: dx/dt = -(1/tau + f)*x + f*A
        total_conductance = INV_TAU + f_val_wire;
        prod_leak         = total_conductance * x_reg;
        prod_rev          = f_val_wire * A_REV;

        // 3. Euler Step: dx = dt * (dx/dt)
        prod_dt           = dxdt_reg * DT;
    end

    // Next-State Logic
    always_comb begin
        next_state = state;
        case (state)
            S_IDLE:      if (step_en) next_state = S_PRE_ACT;
            S_PRE_ACT:   next_state = S_NONLINEAR;
            S_NONLINEAR: next_state = S_DYNAMICS;
            S_DYNAMICS:  next_state = S_UPDATE;
            S_UPDATE:    next_state = S_IDLE;
            default:     next_state = S_IDLE;
        endcase
    end

    // Sequential Datapath & FSM Registers
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            state       <= S_IDLE;
            x_reg       <= X_INIT;
            in_latched  <= 16'sd0;
            pre_act_reg <= 16'sd0;
            dxdt_reg    <= 16'sd0;
            step_done   <= 1'b0;
        end else begin
            state     <= next_state;
            step_done <= 1'b0;

            case (state)
                S_IDLE: begin
                    if (step_en) begin
                        in_latched <= x_in;
                    end
                end

                S_PRE_ACT: begin
                    pre_act_reg <= 16'((prod_wx + prod_wi) >>> 8) + BIAS;
                end

                S_NONLINEAR: begin
                    // Wait 1 cycle for synchronous sigmoid_lut ROM output
                end

                S_DYNAMICS: begin
                    dxdt_reg <= 16'((prod_rev - prod_leak) >>> 8);
                end

                S_UPDATE: begin
                    x_reg     <= x_reg + 16'(prod_dt >>> 8);
                    step_done <= 1'b1;
                end
            endcase
        end
    end

    assign x_state = x_reg;

endmodule
