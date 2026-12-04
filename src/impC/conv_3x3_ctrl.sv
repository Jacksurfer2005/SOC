`timescale 1ns/1ps

//===================================================================================
// Module: conv_3x3_ctrl
// Description: Standalone FSMD Control Unit for 3x3 2-D Convolution Accelerator
//===================================================================================
module conv_3x3_ctrl (
    input  logic i_clk,
    input  logic i_reset,        // Active-low reset

    // External Start & Status Flags
    input  logic i_conv_start,   // CONV_CTRL[0]
    output logic o_busy,         // CONV_STATUS[0]
    output logic o_done,         // CONV_STATUS[1]
    output logic o_err,          // CONV_STATUS[2]

    // Status Feedback from Datapath
    input  logic i_valid_dims,   // 3 <= W, H <= 16
    input  logic i_kc_last,      // kc == 2
    input  logic i_kr_last,      // kr == 2
    input  logic i_c_last,       // c == last_c_q
    input  logic i_r_last,       // r == last_r_q

    // Control Signals to Datapath
    output logic o_cfg_load,     // Latch width_q, last_c_q, last_r_q
    output logic o_kc_clr,
    output logic o_kc_inc,
    output logic o_kr_clr,       // Clears kr and img_kr_offset
    output logic o_kr_inc,       // Increments kr and adds width_q to img_kr_offset
    output logic o_c_clr,
    output logic o_c_inc,
    output logic o_r_clr,        // Clears r and img_row_base
    output logic o_r_inc,        // Increments r and adds width_q to img_row_base
    output logic o_accum_clr,
    output logic o_accum_en,
    output logic o_out_idx_clr,
    output logic o_out_we        // Writes out_mem[out_idx] and increments out_idx
);

    typedef enum logic [1:0] {
        S_IDLE  = 2'b00,
        S_MAC   = 2'b01,
        S_STORE = 2'b10,
        S_DONE  = 2'b11
    } state_t;

    state_t state;

    // START is accepted only when FSM is idle or finished
    logic start_req;
    logic valid_start;

    assign start_req   = i_conv_start && ((state == S_IDLE) || (state == S_DONE));
    assign valid_start = start_req && i_valid_dims;

    //================================================================
    // 1. Sequential State & Status Flag Registers
    //================================================================
    always_ff @(posedge i_clk or negedge i_reset) begin
        if (!i_reset) begin
            state  <= S_IDLE;
            o_busy <= 1'b0;
            o_done <= 1'b0;
            o_err  <= 1'b0;
        end else begin
            case (state)
                S_IDLE: begin
                    o_busy <= 1'b0;
                    // Hold o_done and o_err until next START
                end

                S_MAC: begin
                    if (i_kc_last && i_kr_last)
                        state <= S_STORE;
                    else
                        state <= S_MAC;
                end

                S_STORE: begin
                    if (i_c_last && i_r_last)
                        state <= S_DONE;
                    else
                        state <= S_MAC;
                end

                S_DONE: begin
                    o_busy <= 1'b0;
                    o_done <= 1'b1;
                end

                default: state <= S_IDLE;
            endcase

            // START handling (overrides S_IDLE / S_DONE assignments above)
            if (start_req) begin
                if (i_valid_dims) begin
                    state  <= S_MAC;
                    o_busy <= 1'b1;
                    o_done <= 1'b0;   // [FIX 3.2] Clear stale DONE
                    o_err  <= 1'b0;
                end else begin
                    state  <= S_IDLE;
                    o_busy <= 1'b0;
                    o_done <= 1'b1;   // [FIX 3.2] Immediate DONE + ERR on invalid dims
                    o_err  <= 1'b1;
                end
            end
        end
    end

    //================================================================
    // 2. Combinational Datapath Control Decoder
    //================================================================
    always_comb begin
        // Configuration latch
        o_cfg_load    = valid_start;

        // Kernel tap counters & kernel row offset
        o_kc_clr      = valid_start || ((state == S_MAC) && i_kc_last);
        o_kc_inc      = (state == S_MAC) && !i_kc_last;

        o_kr_clr      = valid_start || ((state == S_MAC) && i_kc_last && i_kr_last);
        o_kr_inc      = (state == S_MAC) && i_kc_last && !i_kr_last;

        // Output pixel counters & image row base pointer
        o_c_clr       = valid_start || ((state == S_STORE) && i_c_last);
        o_c_inc       = (state == S_STORE) && !i_c_last;

        o_r_clr       = valid_start || ((state == S_STORE) && i_c_last && i_r_last);
        o_r_inc       = (state == S_STORE) && i_c_last && !i_r_last;

        // Accumulator & Output memory control
        o_accum_clr   = valid_start || (state == S_STORE);
        o_accum_en    = (state == S_MAC);

        o_out_idx_clr = valid_start;
        o_out_we      = (state == S_STORE);
    end

endmodule