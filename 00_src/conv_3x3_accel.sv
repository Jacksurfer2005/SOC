`timescale 1ns/1ps

//===================================================================================
// Module: conv_3x3_accel
// Description: Dedicated 3x3 2-D Convolution Accelerator IP (Implementation C)
//              Refactored into explicit Datapath + standalone Control Unit
//              (conv_3x3_ctrl) while preserving exact cycle-by-cycle behavior.
//===================================================================================
module conv_3x3_accel (
    input  logic        i_clk,
    input  logic        i_reset,       // Active-low reset

    // MMIO Control & Status (0x4000_0200 - 0x4000_020C)
    input  logic        i_conv_start,  // CONV_CTRL[0]
    output logic [31:0] o_conv_status, // {29'b0, err, done, busy}
    input  logic [31:0] i_img_width,   // IMG_WIDTH (W)
    input  logic [31:0] i_img_height,  // IMG_HEIGHT (H)

    // MMIO Input Image Port (0x4000_0210 - 0x4000_0214)
    input  logic [31:0] i_img_addr,
    input  logic [31:0] i_img_data,
    input  logic        i_img_we,

    // MMIO Kernel Port (0x4000_0218 - 0x4000_021C)
    input  logic [31:0] i_ker_addr,
    input  logic [31:0] i_ker_data,
    input  logic        i_ker_we,

    // MMIO Output Read Port (0x4000_0220 - 0x4000_0224)
    input  logic [31:0] i_out_addr,
    output logic [31:0] o_out_data
);

    //================================================================
    // 1. Control <-> Datapath Interconnect Wires
    //================================================================
    logic busy, done, err;

    // Status feedback (Datapath -> Control)
    logic valid_dims;
    logic kc_last, kr_last;
    logic c_last, r_last;

    // Control signals (Control -> Datapath)
    logic cfg_load;
    logic kc_clr, kc_inc;
    logic kr_clr, kr_inc;
    logic c_clr, c_inc;
    logic r_clr, r_inc;
    logic accum_clr, accum_en;
    logic out_idx_clr, out_we;

    assign o_conv_status = {29'b0, err, done, busy};

    //================================================================
    // 2. Standalone Control Unit Instance
    //================================================================
    conv_3x3_ctrl u_ctrl (
        .i_clk         (i_clk),
        .i_reset       (i_reset),

        .i_conv_start  (i_conv_start),
        .o_busy        (busy),
        .o_done        (done),
        .o_err         (err),

        .i_valid_dims  (valid_dims),
        .i_kc_last     (kc_last),
        .i_kr_last     (kr_last),
        .i_c_last      (c_last),
        .i_r_last      (r_last),

        .o_cfg_load    (cfg_load),
        .o_kc_clr      (kc_clr),
        .o_kc_inc      (kc_inc),
        .o_kr_clr      (kr_clr),
        .o_kr_inc      (kr_inc),
        .o_c_clr       (c_clr),
        .o_c_inc       (c_inc),
        .o_r_clr       (r_clr),
        .o_r_inc       (r_inc),
        .o_accum_clr   (accum_clr),
        .o_accum_en    (accum_en),
        .o_out_idx_clr (out_idx_clr),
        .o_out_we      (out_we)
    );

    //================================================================
    // 3. Datapath: Local Memories (16x16 input -> 14x14 = 196 output)
    //================================================================
    logic [7:0]         img_mem [0:255]; // Unsigned 8-bit pixels
    logic [7:0]         ker_mem [0:8];   // Signed 8-bit coefficients (raw bits)
    logic signed [31:0] out_mem [0:195]; // Signed 32-bit outputs

    // Write input image and kernel coefficients from CPU (write-locked while busy)
    always_ff @(posedge i_clk) begin
        if (i_img_we && !busy && (i_img_addr < 32'd256)) begin
            img_mem[i_img_addr[7:0]] <= i_img_data[7:0];
        end
        if (i_ker_we && !busy && (i_ker_addr < 32'd9)) begin
            ker_mem[i_ker_addr[3:0]] <= i_ker_data[7:0];
        end
    end

    // Read output results back to CPU
    always_comb begin
        if (i_out_addr < 32'd196)
            o_out_data = out_mem[i_out_addr[7:0]];
        else
            o_out_data = 32'b0;
    end

    //================================================================
    // 4. Datapath: Counters, Pointers & Config Latch Registers
    //================================================================
    logic [4:0] r, c;               // Output pixel coordinates (0..13)
    logic [1:0] kr, kc;             // Kernel tap coordinates (0..2)
    logic [7:0] img_row_base;       // = r * W (accumulated by +W)
    logic [7:0] img_kr_offset;      // = kr * W (accumulated by +W)
    logic [7:0] out_idx;            // = r * W_out + c (incremented by +1)
    logic signed [31:0] accum;      // 32-bit signed accumulator

    // [FIX 3.1] Configuration latched at START
    logic [4:0] width_q;            // latched W
    logic [4:0] last_c_q;           // latched W-3
    logic [4:0] last_r_q;           // latched H-3

    // Status flags sent back to Control Unit
    assign valid_dims = (i_img_width  >= 32'd3) && (i_img_width  <= 32'd16) &&
                        (i_img_height >= 32'd3) && (i_img_height <= 32'd16);
    assign kc_last    = (kc == 2'd2);
    assign kr_last    = (kr == 2'd2);
    assign c_last     = (c  == last_c_q);
    assign r_last     = (r  == last_r_q);

    //================================================================
    // 5. Datapath: Address Generation & Single Hardware Multiplier Core
    //================================================================
    logic [7:0] idx_img;
    logic [3:0] idx_ker;
    logic [7:0] cur_pixel_u8;
    logic [7:0] cur_kernel_s8;
    logic signed [31:0] mul_prod_32;

    assign idx_img = img_row_base + img_kr_offset + {3'b0, c} + {6'b0, kc};
    assign idx_ker = ({2'b0, kr} << 1) + {2'b0, kr} + {2'b0, kc}; // kr*3 + kc

    assign cur_pixel_u8  = img_mem[idx_img];
    assign cur_kernel_s8 = ker_mem[idx_ker];

    // Reused multiplier core from Implementation B (the ONLY hardware multiplier)
    mul_core_u8s8_s32 u_mul_core (
        .pixel_u8  (cur_pixel_u8),
        .kernel_s8 (cur_kernel_s8),
        .result_32 (mul_prod_32)
    );

    //================================================================
    // 6. Datapath: Sequential Register Updates Driven by Control Unit
    //================================================================
    always_ff @(posedge i_clk or negedge i_reset) begin
        if (!i_reset) begin
            width_q       <= 5'd0;
            last_c_q      <= 5'd0;
            last_r_q      <= 5'd0;
            r             <= 5'd0;
            c             <= 5'd0;
            kr            <= 2'd0;
            kc            <= 2'd0;
            img_row_base  <= 8'd0;
            img_kr_offset <= 8'd0;
            out_idx       <= 8'd0;
            accum         <= 32'sd0;
        end else begin
            // Config Latch
            if (cfg_load) begin
                width_q  <= i_img_width[4:0];
                last_c_q <= i_img_width[4:0]  - 5'd3;
                last_r_q <= i_img_height[4:0] - 5'd3;
            end

            // Kernel column counter
            if (kc_clr)
                kc <= 2'd0;
            else if (kc_inc)
                kc <= kc + 2'd1;

            // Kernel row counter & offset pointer
            if (kr_clr) begin
                kr            <= 2'd0;
                img_kr_offset <= 8'd0;
            end else if (kr_inc) begin
                kr            <= kr + 2'd1;
                img_kr_offset <= img_kr_offset + {3'b0, width_q};
            end

            // Output column counter
            if (c_clr)
                c <= 5'd0;
            else if (c_inc)
                c <= c + 5'd1;

            // Output row counter & row base pointer
            if (r_clr) begin
                r            <= 5'd0;
                img_row_base <= 8'd0;
            end else if (r_inc) begin
                r            <= r + 5'd1;
                img_row_base <= img_row_base + {3'b0, width_q};
            end

            // Accumulator
            if (accum_clr)
                accum <= 32'sd0;
            else if (accum_en)
                accum <= accum + mul_prod_32;

            // Output pointer
            if (out_idx_clr)
                out_idx <= 8'd0;
            else if (out_we)
                out_idx <= out_idx + 8'd1;
        end
    end

    // Synchronous write to output memory
    always_ff @(posedge i_clk) begin
        if (out_we) begin
            out_mem[out_idx] <= accum;
        end
    end

endmodule