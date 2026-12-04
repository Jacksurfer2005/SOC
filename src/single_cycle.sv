`timescale 1ns/1ps

//===================================================================================
// Module: single_cycle
// Description: Top-level Single-Cycle RISC-V SoC for Milestone 1 Implementation C
//              Integrates CPU datapath, control unit, MMIO LSU, and conv_3x3_accel.
//===================================================================================
module single_cycle (
    input  logic        i_clk,
    input  logic        i_reset,      // Active-low reset
    input  logic [31:0] i_gpio_in,    // 0x4000_0000: Switch/Button input
    output logic [31:0] o_led_out,    // 0x4000_0004: LED output
    output logic [31:0] o_pc_debug,
    output logic        o_insn_vld,
	 output logic        o_conv_busy   // Thêm cổng báo trạng thái BUSY của Accelerator
);

    //==========================================
    //  CPU Control & Datapath Internal Signals
    //==========================================
    logic        pc_sel;
    logic        opa_sel;
    logic        opb_sel;
    logic [3:0]  alu_op;
    logic        br_un;
    logic        mem_wren;
    logic [1:0]  wb_sel;
    logic        rd_wren;
    logic        insn_vld;
    logic [31:0] instr;
    logic        br_equal;
    logic        br_less;

    //==========================================
    //  MMIO Peripheral Wires
    //==========================================
    // Multiplier wires (unused in Implementation C; tied off)
    logic [31:0] mul_a;
    logic [31:0] mul_b;
    logic        mul_start;
    logic [31:0] mul_status;
    logic [31:0] mul_result;

    assign mul_status = 32'b0;
    assign mul_result = 32'b0;

    // Convolution Accelerator wires (0x4000_0200 - 0x4000_0224)
    logic        conv_start;
    logic [31:0] conv_status;
    logic [31:0] img_width;
    logic [31:0] img_height;
    logic [31:0] img_addr;
    logic [31:0] img_data;
    logic        img_we;
    logic [31:0] ker_addr;
    logic [31:0] ker_data;
    logic        ker_we;
    logic [31:0] out_addr;
    logic [31:0] out_data;

    //==========================================
    //  Datapath
    //==========================================
    datapath u_datapath (
        // -- Global Signals --
        .i_clk         (i_clk),
        .i_reset       (i_reset),

        // -- MMIO: GPIO & LEDs --
        .i_gpio_in     (i_gpio_in),
        .o_led_out     (o_led_out),

        // -- MMIO: Multiplier Peripheral --
        .o_mul_a       (mul_a),
        .o_mul_b       (mul_b),
        .o_mul_start   (mul_start),
        .i_mul_status  (mul_status),
        .i_mul_result  (mul_result),

        // -- MMIO: Convolution Accelerator --
        .o_conv_start  (conv_start),
        .i_conv_status (conv_status),
        .o_img_width   (img_width),
        .o_img_height  (img_height),
        .o_img_addr    (img_addr),
        .o_img_data    (img_data),
        .o_img_we      (img_we),
        .o_ker_addr    (ker_addr),
        .o_ker_data    (ker_data),
        .o_ker_we      (ker_we),
        .o_out_addr    (out_addr),
        .i_out_data    (out_data),

        // -- Debug Signals --
        .o_pc_debug    (o_pc_debug),
        .o_insn_vld    (o_insn_vld),

        // -- Control Signals from Control Unit --
        .i_pc_sel      (pc_sel),
        .i_opa_sel     (opa_sel),
        .i_opb_sel     (opb_sel),
        .i_alu_op      (alu_op),
        .i_br_un       (br_un),
        .i_mem_wren    (mem_wren),
        .i_wb_sel      (wb_sel),
        .i_rd_wren     (rd_wren),
        .i_insn_vld    (insn_vld),

        // -- Outputs to Control Unit --
        .o_instr       (instr),
        .o_br_equal    (br_equal),
        .o_br_less     (br_less)
    );

    //===========================================
    //  Control Unit
    //===========================================
    control_unit u_control_unit (
        // Instruction input
        .i_instr    (instr),

        // Branch comparison inputs
        .i_br_less  (br_less),
        .i_br_equal (br_equal),

        // Control outputs
        .o_pc_sel   (pc_sel),
        .o_rd_wren  (rd_wren),
        .o_insn_vld (insn_vld),
        .o_br_un    (br_un),
        .o_opa_sel  (opa_sel),
        .o_opb_sel  (opb_sel),
        .o_alu_op   (alu_op),
        .o_mem_wren (mem_wren),
        .o_wb_sel   (wb_sel)
    );

    //===========================================
    //  3x3 Convolution Accelerator IP (Imp C)
    //===========================================
    conv_3x3_accel u_conv_accel (
        .i_clk         (i_clk),
        .i_reset       (i_reset),
        .i_conv_start  (conv_start),
        .o_conv_status (conv_status),
        .i_img_width   (img_width),
        .i_img_height  (img_height),
        .i_img_addr    (img_addr),
        .i_img_data    (img_data),
        .i_img_we      (img_we),
        .i_ker_addr    (ker_addr),
        .i_ker_data    (ker_data),
        .i_ker_we      (ker_we),
        .i_out_addr    (out_addr),
        .o_out_data    (out_data)
    );
assign o_conv_busy = conv_status[0];
endmodule
