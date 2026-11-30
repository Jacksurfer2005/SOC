module de10_top (
    input  logic       CLOCK_50,   // Xung thạch anh 50 MHz (PIN_AF14)
    input  logic [3:0] KEY,        // Nút nhấn tích cực mức thấp (KEY[0] = Reset)
    input  logic [9:0] SW,         // Công tắc chọn chế độ hiển thị
    output logic [9:0] LEDR,       // 10 LED đỏ báo hoàn tất (0x3FF = xong)
    output logic [6:0] HEX0,       // Chữ số hàng đơn vị
    output logic [6:0] HEX1,       // Chữ số hàng chục
    output logic [6:0] HEX2,       // Chữ số hàng trăm
    output logic [6:0] HEX3,       // Chữ số hàng nghìn
    output logic [6:0] HEX4,       // Chữ số hàng chục nghìn
    output logic [6:0] HEX5        // Chữ số hàng trăm nghìn
);

    // 1. Chia xung 50 MHz -> 25 MHz (chu kỳ 40 ns) để khớp Fmax của Single-Cycle CPU
    logic clk_25m;
    always_ff @(posedge CLOCK_50 or negedge KEY[0]) begin
        if (!KEY[0])
            clk_25m <= 1'b0;
        else
            clk_25m <= ~clk_25m;
    end

    // 2. Kết nối SoC Single-Cycle (Implementation C)
    logic [31:0] gpio_in_32;
    logic [31:0] led_out_32;
    logic [31:0] pc_debug_unused;
    logic        insn_vld_unused;
    logic        conv_busy;

    assign gpio_in_32 = {22'b0, SW[9:0]};
    assign LEDR[9:0]  = led_out_32[9:0]; // Sáng cả 10 đèn (0x3FF) khi CPU chạy xong

    single_cycle u_soc (
        .i_clk       (clk_25m),
        .i_reset     (KEY[0]),
        .i_gpio_in   (gpio_in_32),
        .o_led_out   (led_out_32),
        .o_pc_debug  (pc_debug_unused),
        .o_insn_vld  (insn_vld_unused),
        .o_conv_busy (conv_busy)
    );

    // 3. Bộ đếm chu kỳ phần cứng (Dừng ngay khi CPU ghi 0x3FF ra LED_OUT)
    logic        task_done;
    logic [31:0] total_cycles; // End-to-End Execution Cycles (toàn trình)
    logic [31:0] ip_cycles;    // Accelerator Compute Latency (riêng khối IP)

    assign task_done = (led_out_32[9:0] == 10'h3FF);

    always_ff @(posedge clk_25m or negedge KEY[0]) begin
        if (!KEY[0]) begin
            total_cycles <= 32'd0;
            ip_cycles    <= 32'd0;
        end else if (!task_done) begin
            total_cycles <= total_cycles + 32'd1;
            if (conv_busy)
                ip_cycles <= ip_cycles + 32'd1;
        end
    end

    // 4. Chọn tham số & tách 6 chữ số thập phân (hoặc Hex) đưa ra HEX5..HEX0
    // SW[0] = 0: End-to-End Cycles | SW[0] = 1: IP Compute Cycles
    // SW[1] = 0: Hiển thị Thập phân (Decimal) | SW[1] = 1: Hiển thị Hex
    logic [23:0] disp_val;
    logic [3:0]  d0, d1, d2, d3, d4, d5;

    assign disp_val = SW[0] ? ip_cycles[23:0] : total_cycles[23:0];

    always_ff @(posedge clk_25m or negedge KEY[0]) begin
        if (!KEY[0]) begin
            d0 <= 4'd0; d1 <= 4'd0; d2 <= 4'd0;
            d3 <= 4'd0; d4 <= 4'd0; d5 <= 4'd0;
        end else if (SW[1]) begin
            d0 <= disp_val[3:0];
            d1 <= disp_val[7:4];
            d2 <= disp_val[11:8];
            d3 <= disp_val[15:12];
            d4 <= disp_val[19:16];
            d5 <= disp_val[23:20];
        end else begin
            d0 <= (disp_val[19:0] % 20'd10);
            d1 <= (disp_val[19:0] / 20'd10)     % 20'd10;
            d2 <= (disp_val[19:0] / 20'd100)    % 20'd10;
            d3 <= (disp_val[19:0] / 20'd1000)   % 20'd10;
            d4 <= (disp_val[19:0] / 20'd10000)  % 20'd10;
            d5 <= (disp_val[19:0] / 20'd100000) % 20'd10;
        end
    end

    // 5. Giải mã 7 đoạn tích cực mức thấp (Common Anode trên DE10-Standard)
    function automatic logic [6:0] seg7_decode(input logic [3:0] val);
        case (val)
            4'h0: seg7_decode = 7'b100_0000;
            4'h1: seg7_decode = 7'b111_1001;
            4'h2: seg7_decode = 7'b010_0100;
            4'h3: seg7_decode = 7'b011_0000;
            4'h4: seg7_decode = 7'b001_1001;
            4'h5: seg7_decode = 7'b001_0010;
            4'h6: seg7_decode = 7'b000_0010;
            4'h7: seg7_decode = 7'b111_1000;
            4'h8: seg7_decode = 7'b000_0000;
            4'h9: seg7_decode = 7'b001_0000;
            4'hA: seg7_decode = 7'b000_1000;
            4'hB: seg7_decode = 7'b000_0011;
            4'hC: seg7_decode = 7'b100_0110;
            4'hD: seg7_decode = 7'b010_0001;
            4'hE: seg7_decode = 7'b000_0110;
            4'hF: seg7_decode = 7'b000_1110;
            default: seg7_decode = 7'b111_1111;
        endcase
    endfunction

    assign HEX0 = seg7_decode(d0);
    assign HEX1 = seg7_decode(d1);
    assign HEX2 = seg7_decode(d2);
    assign HEX3 = seg7_decode(d3);
    assign HEX4 = seg7_decode(d4);
    assign HEX5 = seg7_decode(d5);

endmodule