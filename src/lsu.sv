`timescale 1ns/1ps

//===================================================================================
// Module: lsu
// Description: Load-Store Unit & MMIO Address Decoder for RISC-V Single-Cycle SoC
//              Supports:
//              - 2 KiB Data Memory (0x0000_0000 - 0x0000_07FF): LB, LH, LW, LBU, LHU, SB, SH, SW
//              - GPIO & LED MMIO   (0x4000_0000 - 0x4000_0004)
//              - Multiplier MMIO   (0x4000_0100 - 0x4000_0110) - Imp B
//              - 3x3 Conv MMIO     (0x4000_0200 - 0x4000_0224) - Imp C
//===================================================================================
module lsu (
    input  logic        i_clk,
    input  logic        i_reset,      // Active-low reset
    input  logic [31:0] i_lsu_addr,   // Byte address from ALU
    input  logic [31:0] i_st_data,    // Store data (rs2)
    input  logic        i_lsu_wren,   // Store enable (mem_wren)
    input  logic [2:0]  i_funct3,     // Load/Store width & sign control
    output logic [31:0] o_ld_data,    // Load data to Write-Back MUX

    // -- MMIO: GPIO & LEDs (0x4000_0000 - 0x4000_0004) --
    input  logic [31:0] i_gpio_in,
    output logic [31:0] o_led_out,

    // -- MMIO: Multiplier Peripheral (0x4000_0100 - 0x4000_0110) --
    output logic [31:0] o_mul_a,
    output logic [31:0] o_mul_b,
    output logic        o_mul_start,
    input  logic [31:0] i_mul_status,
    input  logic [31:0] i_mul_result,

    // -- MMIO: 3x3 Convolution Accelerator (0x4000_0200 - 0x4000_0224) --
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
    input  logic [31:0] i_out_data
);

    //================================================================
    // 1. MMIO Register Address Map (Table 1 - Project Milestone 1)
    //================================================================
    localparam logic [31:0] ADDR_GPIO_IN     = 32'h4000_0000;
    localparam logic [31:0] ADDR_LED_OUT     = 32'h4000_0004;

    localparam logic [31:0] ADDR_MUL_A       = 32'h4000_0100;
    localparam logic [31:0] ADDR_MUL_B       = 32'h4000_0104;
    localparam logic [31:0] ADDR_MUL_CTRL    = 32'h4000_0108;
    localparam logic [31:0] ADDR_MUL_STATUS  = 32'h4000_010C;
    localparam logic [31:0] ADDR_MUL_RESULT  = 32'h4000_0110;

    localparam logic [31:0] ADDR_CONV_CTRL   = 32'h4000_0200;
    localparam logic [31:0] ADDR_CONV_STATUS = 32'h4000_0204;
    localparam logic [31:0] ADDR_IMG_WIDTH   = 32'h4000_0208;
    localparam logic [31:0] ADDR_IMG_HEIGHT  = 32'h4000_020C;
    localparam logic [31:0] ADDR_IMG_ADDR    = 32'h4000_0210;
    localparam logic [31:0] ADDR_IMG_DATA    = 32'h4000_0214;
    localparam logic [31:0] ADDR_KER_ADDR    = 32'h4000_0218;
    localparam logic [31:0] ADDR_KER_DATA    = 32'h4000_021C;
    localparam logic [31:0] ADDR_OUT_ADDR    = 32'h4000_0220;
    localparam logic [31:0] ADDR_OUT_DATA    = 32'h4000_0224;

    //================================================================
    // 2. Address Region Decoding
    //================================================================
    logic       dmem_hit;
    logic       mmio_hit;
    logic       mmio_word_access;
    logic       mmio_word_write;
    logic       dmem_write;
    logic [8:0] dmem_word_addr;

    assign dmem_hit         = (i_lsu_addr[31:11] == 21'd0); // 0x0000_0000 - 0x0000_07FF (2 KiB)
    assign mmio_hit         = (i_lsu_addr[31:16] == 16'h4000);
    assign mmio_word_access = mmio_hit && (i_funct3 == 3'b010) && (i_lsu_addr[1:0] == 2'b00);
    assign mmio_word_write  = i_reset && i_lsu_wren && mmio_word_access;
    assign dmem_write       = i_reset && i_lsu_wren && dmem_hit;
    assign dmem_word_addr   = i_lsu_addr[10:2];

    //================================================================
    // 3. 2 KiB Data Memory (512 x 32-bit words)
    //================================================================
    logic [31:0] memory [0:511];

    // Luu y: Doi thanh "mem0.hex" neu bien dich doc lap trong thu muc goc Quartus
    initial begin
        $readmemh("box16_init.hex", memory);
    end

    always_ff @(posedge i_clk) begin
        if (dmem_write) begin
            case (i_funct3)
                3'b000: begin // SB (Store Byte)
                    case (i_lsu_addr[1:0])
                        2'b00: memory[dmem_word_addr][7:0]   <= i_st_data[7:0];
                        2'b01: memory[dmem_word_addr][15:8]  <= i_st_data[7:0];
                        2'b10: memory[dmem_word_addr][23:16] <= i_st_data[7:0];
                        2'b11: memory[dmem_word_addr][31:24] <= i_st_data[7:0];
                        default: ;
                    endcase
                end
                3'b001: begin // SH (Store Halfword)
                    if (i_lsu_addr[1] == 1'b0)
                        memory[dmem_word_addr][15:0]  <= i_st_data[15:0];
                    else
                        memory[dmem_word_addr][31:16] <= i_st_data[15:0];
                end
                3'b010: begin // SW (Store Word)
                    memory[dmem_word_addr] <= i_st_data;
                end
                default: ;
            endcase
        end
    end

    // Data Memory Read Path (LB, LH, LW, LBU, LHU)
    logic [31:0] dmem_rdata_raw;
    logic [7:0]  selected_byte;
    logic [15:0] selected_half;
    logic [31:0] dmem_ld_data;

    assign dmem_rdata_raw = memory[dmem_word_addr];

    always_comb begin
        case (i_lsu_addr[1:0])
            2'b00: selected_byte = dmem_rdata_raw[7:0];
            2'b01: selected_byte = dmem_rdata_raw[15:8];
            2'b10: selected_byte = dmem_rdata_raw[23:16];
            2'b11: selected_byte = dmem_rdata_raw[31:24];
            default: selected_byte = 8'b0;
        endcase
    end

    assign selected_half = (i_lsu_addr[1] == 1'b0) ? dmem_rdata_raw[15:0] : dmem_rdata_raw[31:16];

    always_comb begin
        case (i_funct3)
            3'b000:  dmem_ld_data = {{24{selected_byte[7]}}, selected_byte}; // LB
            3'b001:  dmem_ld_data = {{16{selected_half[15]}}, selected_half}; // LH
            3'b010:  dmem_ld_data = dmem_rdata_raw;                           // LW
            3'b100:  dmem_ld_data = {24'b0, selected_byte};                   // LBU
            3'b101:  dmem_ld_data = {16'b0, selected_half};                   // LHU
            default: dmem_ld_data = dmem_rdata_raw;
        endcase
    end

    //================================================================
    // 4. MMIO Programmer-Visible Registers & Single-Cycle Pulses
    //================================================================
    logic [31:0] reg_led_out;
    logic [31:0] reg_mul_a;
    logic [31:0] reg_mul_b;
    logic [31:0] reg_img_width;
    logic [31:0] reg_img_height;
    logic [31:0] reg_img_addr;
    logic [31:0] reg_ker_addr;
    logic [31:0] reg_out_addr;

    // Continuous register outputs to peripherals
    assign o_led_out    = reg_led_out;
    assign o_mul_a      = reg_mul_a;
    assign o_mul_b      = reg_mul_b;
    assign o_img_width  = reg_img_width;
    assign o_img_height = reg_img_height;
    assign o_img_addr   = reg_img_addr;
    assign o_ker_addr   = reg_ker_addr;
    assign o_out_addr   = reg_out_addr;

    // Single-cycle self-clearing START pulses & write strobes (NO latching!)
    assign o_mul_start  = mmio_word_write && (i_lsu_addr == ADDR_MUL_CTRL)  && i_st_data[0];
    assign o_conv_start = mmio_word_write && (i_lsu_addr == ADDR_CONV_CTRL) && i_st_data[0];
    assign o_img_we     = mmio_word_write && (i_lsu_addr == ADDR_IMG_DATA);
    assign o_ker_we     = mmio_word_write && (i_lsu_addr == ADDR_KER_DATA);
    assign o_img_data   = i_st_data;
    assign o_ker_data   = i_st_data;

    always_ff @(posedge i_clk or negedge i_reset) begin
        if (!i_reset) begin
            reg_led_out    <= 32'b0;
            reg_mul_a      <= 32'b0;
            reg_mul_b      <= 32'b0;
            reg_img_width  <= 32'b0;
            reg_img_height <= 32'b0;
            reg_img_addr   <= 32'b0;
            reg_ker_addr   <= 32'b0;
            reg_out_addr   <= 32'b0;
        end else if (mmio_word_write) begin
            case (i_lsu_addr)
                ADDR_LED_OUT:    reg_led_out    <= i_st_data;
                ADDR_MUL_A:      reg_mul_a      <= i_st_data;
                ADDR_MUL_B:      reg_mul_b      <= i_st_data;
                ADDR_IMG_WIDTH:  reg_img_width  <= i_st_data;
                ADDR_IMG_HEIGHT: reg_img_height <= i_st_data;
                ADDR_IMG_ADDR:   reg_img_addr   <= i_st_data;
                ADDR_KER_ADDR:   reg_ker_addr   <= i_st_data;
                ADDR_OUT_ADDR:   reg_out_addr   <= i_st_data;
                default: ; // WO pulse/strobe & RO registers handled combinationally
            endcase
        end
    end

    //================================================================
    // 5. MMIO Read MUX & Final Load Data Selection
    //================================================================
    logic [31:0] mmio_ld_data;

    always_comb begin
        mmio_ld_data = 32'b0;
        if (mmio_word_access) begin
            case (i_lsu_addr)
                ADDR_GPIO_IN:     mmio_ld_data = i_gpio_in;
                ADDR_LED_OUT:     mmio_ld_data = reg_led_out;

                ADDR_MUL_A:       mmio_ld_data = reg_mul_a;
                ADDR_MUL_B:       mmio_ld_data = reg_mul_b;
                ADDR_MUL_CTRL:    mmio_ld_data = 32'b0; // Self-clearing WO
                ADDR_MUL_STATUS:  mmio_ld_data = i_mul_status;
                ADDR_MUL_RESULT:  mmio_ld_data = i_mul_result;

                ADDR_CONV_CTRL:   mmio_ld_data = 32'b0; // Self-clearing WO
                ADDR_CONV_STATUS: mmio_ld_data = i_conv_status;
                ADDR_IMG_WIDTH:   mmio_ld_data = reg_img_width;
                ADDR_IMG_HEIGHT:  mmio_ld_data = reg_img_height;
                ADDR_IMG_ADDR:    mmio_ld_data = reg_img_addr;
                ADDR_IMG_DATA:    mmio_ld_data = 32'b0; // WO port
                ADDR_KER_ADDR:    mmio_ld_data = reg_ker_addr;
                ADDR_KER_DATA:    mmio_ld_data = 32'b0; // WO port
                ADDR_OUT_ADDR:    mmio_ld_data = reg_out_addr;
                ADDR_OUT_DATA:    mmio_ld_data = i_out_data;
                default:          mmio_ld_data = 32'b0;
            endcase
        end
    end

    always_comb begin
        if (dmem_hit)
            o_ld_data = dmem_ld_data;
        else if (mmio_hit)
            o_ld_data = mmio_ld_data;
        else
            o_ld_data = 32'b0;
    end

endmodule
