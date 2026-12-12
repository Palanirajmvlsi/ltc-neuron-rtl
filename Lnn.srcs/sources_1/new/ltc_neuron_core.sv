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

    // Fast LUT-based signed 16-bit saturation on 26-bit signed input (no CARRY4 comparator)
    function automatic logic signed [15:0] sat16(input logic signed [25:0] v);
        if (!v[25] && (|v[24:15]))      return 16'sh7FFF; // > +32767
        else if (v[25] && !(&v[24:15])) return 16'sh8000; // < -32768
        else                            return v[15:0];
    endfunction

    // Datapath Registers (Q8.8)
    logic signed [15:0] x_reg;
    logic signed [15:0] in_latched;
    logic signed [15:0] pre_act_reg;
    logic signed [15:0] f_val_wire;
    logic signed [15:0] dxdt_reg;

    // Wide intermediate signals to prevent wrap-around before sat16
    logic signed [31:0] prod_wx, prod_wi;
    logic signed [32:0] pre_act_sum;
    logic signed [25:0] z_wide;

    logic signed [16:0] total_conductance;
    logic signed [31:0] prod_rev;
    logic signed [32:0] prod_leak;
    logic signed [33:0] dyn_diff;
    logic signed [25:0] dxdt_wide;

    logic signed [31:0] prod_dt;
    logic signed [32:0] x_acc;
    logic signed [25:0] x_wide;

    // Instantiate Sigmoid LUT
    sigmoid_lut u_sigmoid (
        .clk   (clk),
        .x_in  (pre_act_reg),
        .y_out (f_val_wire)
    );

    // Combinational Arithmetic (wide signed intermediates -> >>> 8 -> sat16)
    always_comb begin
        // 1. Pre-activation: z = sat16(((W_x*x + W_i*I) >>> 8) + b)
        prod_wx     = $signed({{16{x_reg[15]}}, x_reg}) * $signed({{16{W_X[15]}}, W_X});
        prod_wi     = $signed({{16{in_latched[15]}}, in_latched}) * $signed({{16{W_I[15]}}, W_I});
        pre_act_sum = $signed({prod_wx[31], prod_wx}) + $signed({prod_wi[31], prod_wi});
        z_wide      = $signed({pre_act_sum[32], pre_act_sum[32:8]}) + $signed({{10{BIAS[15]}}, BIAS});

        // 2. Original LTC Dynamics: dx/dt = sat16((f*A - (1/tau + f)*x) >>> 8)
        total_conductance = $signed({INV_TAU[15], INV_TAU}) + $signed({f_val_wire[15], f_val_wire});
        prod_rev          = $signed({{16{f_val_wire[15]}}, f_val_wire}) * $signed({{16{A_REV[15]}}, A_REV});
        prod_leak         = $signed({{16{total_conductance[16]}}, total_conductance}) * $signed({{17{x_reg[15]}}, x_reg});
        dyn_diff          = $signed({{2{prod_rev[31]}}, prod_rev}) - $signed({prod_leak[32], prod_leak});
        dxdt_wide         = $signed(dyn_diff[33:8]);

        // 3. Euler Step: x_next = sat16((dx/dt * dt + (x <<< 8)) >>> 8) -- folds add into DSP #2
        prod_dt = $signed({{16{dxdt_reg[15]}}, dxdt_reg}) * $signed({{16{DT[15]}}, DT});
        x_acc   = $signed({prod_dt[31], prod_dt}) + $signed({{9{x_reg[15]}}, x_reg, 8'b0});
        x_wide  = $signed({x_acc[32], x_acc[32:8]});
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
                    pre_act_reg <= sat16(z_wide);
                end

                S_NONLINEAR: begin
                    // Wait 1 cycle for synchronous sigmoid_lut ROM output
                end

                S_DYNAMICS: begin
                    dxdt_reg <= sat16(dxdt_wide);
                end

                S_UPDATE: begin
                    x_reg     <= sat16(x_wide);
                    step_done <= 1'b1;
                end

                default: begin
                    state <= S_IDLE;
                end
            endcase
        end
    end

    assign x_state = x_reg;

endmodule
