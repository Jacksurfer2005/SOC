`timescale 1ns/1ps

module mul_mmio_wrapper (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        wr_en,      // asserted only for CPU STORE
    input  logic        rd_en,      // asserted only for CPU LOAD
    input  logic [2:0]  funct3,     // 3'b010 for LW/SW
    input  logic [31:0] addr,       // full CPU byte address
    input  logic [31:0] wdata,
    output logic [31:0] rdata,
    output logic        addr_hit    
);
    localparam logic [31:0] MUL_A      = 32'h4000_0100;
    localparam logic [31:0] MUL_B      = 32'h4000_0104;
    localparam logic [31:0] MUL_CTRL   = 32'h4000_0108;
    localparam logic [31:0] MUL_STATUS = 32'h4000_010C;
    localparam logic [31:0] MUL_RESULT = 32'h4000_0110;

    logic        word_access;
    logic        word_write;
    logic        word_read;
    logic        start_req;
    logic        accept_start;
    logic        capture_result;
    logic        busy;
    logic        done;

    logic [31:0] reg_mul_a;
    logic [31:0] reg_mul_b;
    logic [31:0] reg_result;
    logic [7:0]  active_pixel;
    logic [7:0]  active_kernel;
    logic signed [31:0] combinational_result;

    assign addr_hit = (addr == MUL_A)      || (addr == MUL_B) ||
                      (addr == MUL_CTRL)   || (addr == MUL_STATUS) ||
                      (addr == MUL_RESULT);

    assign word_access = (funct3 == 3'b010) && (addr[1:0] == 2'b00);
    assign word_write  = rst_n && wr_en && word_access && addr_hit;
    assign word_read   = rst_n && rd_en && word_access && addr_hit;
    assign start_req   = word_write && (addr == MUL_CTRL) && wdata[0];

    mul_controller u_controller (
        .clk            (clk),
        .rst_n          (rst_n),
        .start_req      (start_req),
        .accept_start   (accept_start),
        .capture_result (capture_result),
        .busy           (busy),
        .done           (done)
    );

    // Exactly ONE multiplier core instance. The operand snapshot prevents
    // CPU writes to MUL_A/MUL_B during BUSY from corrupting this operation.
    mul_core_u8s8_s32 u_core (
        .pixel_u8 (active_pixel),
        .kernel_s8(active_kernel),
        .result_32(combinational_result)
    );

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            reg_mul_a     <= 32'b0;
            reg_mul_b     <= 32'b0;
            reg_result    <= 32'b0;
            active_pixel  <= 8'b0;
            active_kernel <= 8'b0;
        end else begin
            if (word_write) begin
                case (addr)
                    MUL_A: reg_mul_a <= wdata;
                    MUL_B: reg_mul_b <= wdata;
                    default: ; // CTRL handled as pulse; RO writes ignored
                endcase
            end
            if (accept_start) begin
                active_pixel  <= reg_mul_a[7:0];
                active_kernel <= reg_mul_b[7:0];
            end
            if (capture_result)
                reg_result <= combinational_result;
        end
    end

    always_comb begin
        rdata = 32'b0;
        if (word_read) begin
            case (addr)
                MUL_A:      rdata = reg_mul_a;
                MUL_B:      rdata = reg_mul_b;
                MUL_CTRL:   rdata = 32'b0;  // self-clearing START
                MUL_STATUS: rdata = {30'b0, done, busy};
                MUL_RESULT: rdata = reg_result;
                default:    rdata = 32'b0;
            endcase
        end
    end
endmodule