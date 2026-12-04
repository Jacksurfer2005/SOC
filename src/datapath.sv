//===================================================================================
// Module: datapath
// Description: Implements the datapath for the single-cycle RISC-V processor
//              updated for SoC Milestone 1 MMIO interface.
//===================================================================================

module datapath (
    // -- Global Signals --
    input  logic        i_clk,
    input  logic        i_reset,

    // -- MMIO: GPIO & LEDs (0x4000_0000 - 0x4000_0004) --
    input  logic [31:0] i_gpio_in,
    output logic [31:0] o_led_out,

    // -- MMIO: Multiplier Peripheral (0x4000_01xx) --
    output logic [31:0] o_mul_a,
    output logic [31:0] o_mul_b,
    output logic        o_mul_start,
    input  logic [31:0] i_mul_status,
    input  logic [31:0] i_mul_result,

    // -- MMIO: Convolution Accelerator (0x4000_02xx) --
    output logic        o_conv_start,
    input  logic [31:0] i_conv_status,
    output logic [31:0] o_img_width,
    output logic [31:0] o_img_height,
    output logic [31:0] o_img_addr,
    output logic [31:0] o_img_data,
    output logic        o_img_we,
    output logic [31:0] o_ker_addr,
    output logic [31:0] o_ker_data,
    output logic        o_ker_we,
    output logic [31:0] o_out_addr,
    input  logic [31:0] i_out_data,

    // -- Debug Signals --
    output logic [31:0] o_pc_debug,
    output logic        o_insn_vld,

    // -- Control Signals from Control Unit --
    input  logic        i_pc_sel,      // 0: PC+4, 1: ALU result (for branches/jumps)
    input  logic        i_opa_sel,     // Selects Operand A for ALU
    input  logic        i_opb_sel,     // Selects Operand B for ALU
    input  logic [3:0]  i_alu_op,      // ALU operation code
    input  logic        i_br_un,       // Branch unsigned signal for BRC
    input  logic        i_mem_wren,    // Write enable for LSU
    input  logic [1:0]  i_wb_sel,      // Write-back MUX selector
    input  logic        i_rd_wren,     // Write enable for Register File
    input  logic        i_insn_vld,

    // -- Outputs to Control Unit --
    output logic [31:0] o_instr,       // Instruction fetched from memory
    output logic        o_br_equal,    // BRC equal result
    output logic        o_br_less      // BRC less-than result
);

    //=================================================
    //  Internal Wires and Signals
    //=================================================
    logic [31:0] pc;
    logic [31:0] pc_next;
    logic [31:0] pc_four;
    logic [31:0] rs1_data;
    logic [31:0] rs2_data;
    logic [31:0] ImmExt;
    logic [31:0] operand_a;
    logic [31:0] operand_b;
    logic [31:0] alu_data;
    logic [31:0] ld_data; // Data loaded from LSU
    logic [31:0] wb_data; // Data to be written back to Regfile

    //=================================================
    //  1. Instruction Fetch (IF) Stage
    //=================================================

    // Program Counter (PC) Register (Active-low reset)
    always_ff @(posedge i_clk or negedge i_reset) begin
        if (!i_reset)
            pc <= 32'b0;
        else
            pc <= pc_next;
    end

    // Adder for PC + 4
    pcplus4 pc_plus_four (
        .i_pc      (pc),
        .o_pc_four (pc_four)
    );

    // PCSel to select the next PC value
    pcsel pcsel (
        .i_alu_data (alu_data),
        .i_pc_four  (pc_four),
        .i_pc_sel   (i_pc_sel),
        .o_pc_next  (pc_next)
    );

    // Instruction Memory
    imem imem (
        .i_pc    (pc),
        .o_instr (o_instr)
    );

    //========================================================
    //  2. Instruction Decode (ID) Stage & Register File Read
    //========================================================

    regfile register_file (
        .i_clk      (i_clk),
        .i_reset    (i_reset),
        .i_rs1_addr (o_instr[19:15]),
        .i_rs2_addr (o_instr[24:20]),
        .o_rs1_data (rs1_data),
        .o_rs2_data (rs2_data),
        .i_rd_addr  (o_instr[11:7]),
        .i_rd_data  (wb_data),
        .i_rd_wren  (i_rd_wren)
    );

    ImmGen immediate_generator (
        .i_instr  (o_instr),
        .o_ImmExt (ImmExt)
    );

    brc branch_comparison_unit (
        .i_rs1_data (rs1_data),
        .i_rs2_data (rs2_data),
        .i_br_un    (i_br_un),
        .o_br_less  (o_br_less),
        .o_br_equal (o_br_equal)
    );

    //=================================================
    //  3. Execute (EX) Stage
    //=================================================

    opasel opasel (
        .i_pc        (pc),
        .i_rs1_data  (rs1_data),
        .i_opa_sel   (i_opa_sel),
        .o_operand_a (operand_a)
    );

    opbsel opbsel (
        .i_ImmExt    (ImmExt),
        .i_rs2_data  (rs2_data),
        .i_opb_sel   (i_opb_sel),
        .o_operand_b (operand_b)
    );

    alu main_alu (
        .i_op_a     (operand_a),
        .i_op_b     (operand_b),
        .i_alu_op   (i_alu_op),
        .o_alu_data (alu_data)
    );

    //=================================================
    //  4. Memory Access (MEM) Stage - LSU & MMIO
    //=================================================

    lsu load_store_unit (
        .i_clk         (i_clk),
        .i_reset       (i_reset),
        .i_lsu_addr    (alu_data),
        .i_st_data     (rs2_data),
        .i_lsu_wren    (i_mem_wren),
        .i_funct3      (o_instr[14:12]),
        .o_ld_data     (ld_data),

        // GPIO & LEDs
        .i_gpio_in     (i_gpio_in),
        .o_led_out     (o_led_out),

        // Multiplier Peripheral
        .o_mul_a       (o_mul_a),
        .o_mul_b       (o_mul_b),
        .o_mul_start   (o_mul_start),
        .i_mul_status  (i_mul_status),
        .i_mul_result  (i_mul_result),

        // Convolution Accelerator
        .o_conv_start  (o_conv_start),
        .i_conv_status (i_conv_status),
        .o_img_width   (o_img_width),
        .o_img_height  (o_img_height),
        .o_img_addr    (o_img_addr),
        .o_img_data    (o_img_data),
        .o_img_we      (o_img_we),
        .o_ker_addr    (o_ker_addr),
        .o_ker_data    (o_ker_data),
        .o_ker_we      (o_ker_we),
        .o_out_addr    (o_out_addr),
        .i_out_data    (i_out_data)
    );

    //=================================================
    //  5. Write-Back (WB) Stage
    //=================================================

    wbsel wbsel (
        .i_pc_four  (pc_four),
        .i_alu_data (alu_data),
        .i_ld_data  (ld_data),
        .i_wb_sel   (i_wb_sel),
        .o_wb_data  (wb_data)
    );

    //=================================================
    //  PC Debug and insn_vld
    //=================================================
    always_ff @(posedge i_clk or negedge i_reset) begin
        if (!i_reset)
            o_pc_debug <= 32'b0;
        else
            o_pc_debug <= pc;
    end

    always_ff @(posedge i_clk or negedge i_reset) begin
        if (!i_reset)
            o_insn_vld <= 1'b0;
        else
            o_insn_vld <= i_insn_vld;
    end

endmodule