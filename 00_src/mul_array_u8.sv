`timescale 1ns/1ps

module mul_array_u8 (
    input   logic [7:0]     a,
    input   logic [7:0]     b,
    output  logic [15:0]    p
);

    logic [127:0] pp;
    logic [9:0]   s01;
    logic [10:0]  s02;
    logic [11:0]  s03;
    logic [12:0]  s04;
    logic [13:0]  s05;
    logic [14:0]  s06;
    logic [15:0]  s07;
    logic [6:0]   unused_cout;

    mul_partial_product_8x8 u_mul_partial_product_8x8 (
        .a       (a),
        .b       (b),
        .pp_flat (pp)
    );

    mul_rca #(.WIDTH(10)) u_add01 (
        .a    (pp[0 +: 10]),
        .b    (pp[16 +: 10]),
        .cin  (1'b0),
        .sum  (s01),
        .cout (unused_cout[0])
    );

    mul_rca #(.WIDTH(11)) u_add02 (
        .a    ({1'b0, s01}),
        .b    (pp[32 +: 11]),
        .cin  (1'b0),
        .sum  (s02),
        .cout (unused_cout[1])
    );

    mul_rca #(.WIDTH(12)) u_add03 (
        .a    ({1'b0, s02}),
        .b    (pp[48 +: 12]),
        .cin  (1'b0),
        .sum  (s03),
        .cout (unused_cout[2])
    );

    mul_rca #(.WIDTH(13)) u_add04 (
        .a    ({1'b0, s03}),
        .b    (pp[64 +: 13]),
        .cin  (1'b0),
        .sum  (s04),
        .cout (unused_cout[3])
    );

    mul_rca #(.WIDTH(14)) u_add05 (
        .a    ({1'b0, s04}),
        .b    (pp[80 +: 14]),
        .cin  (1'b0),
        .sum  (s05),
        .cout (unused_cout[4])
    );

    mul_rca #(.WIDTH(15)) u_add06 (
        .a    ({1'b0, s05}),
        .b    (pp[96 +: 15]),
        .cin  (1'b0),
        .sum  (s06),
        .cout (unused_cout[5])
    );

    mul_rca #(.WIDTH(16)) u_add07 (
        .a    ({1'b0, s06}),
        .b    (pp[112 +: 16]),
        .cin  (1'b0),
        .sum  (s07),
        .cout (unused_cout[6])
    );

    assign p = s07;

endmodule
