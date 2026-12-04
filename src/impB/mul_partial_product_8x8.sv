`timescale 1ns/1ps

module mul_partial_product_8x8 (
    input   logic [7:0]     a,
    input   logic [7:0]     b,
    output  logic [127:0]   pp_flat
);

    genvar r;
    generate
        for (r = 0; r < 8; r = r + 1) begin : GEN_PP_ROW
            logic [7:0] raw_pp;
            mul_pp_row8 u_row (
                .a        (a),
                .b_bit    (b[r]),
                .pp8      (raw_pp)
            );

            assign pp_flat[r*16 +: 16] = ({8'b0, raw_pp} << r);
        end
    endgenerate

endmodule
