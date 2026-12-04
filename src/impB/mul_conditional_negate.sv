`timescale 1ns/1ps

module mul_conditional_negate #(
    parameter integer WIDTH = 8
)(
    input   logic [WIDTH-1:0] x,
    input   logic             negate, 
    output  logic [WIDTH-1:0] y
);
    logic [WIDTH-1:0] conditioned;
    logic             unused_cout;

    assign conditioned = x ^ {WIDTH{negate}};

    mul_rca #(.WIDTH (WIDTH)) u_mul_rca (
        .a    (conditioned),
        .b    ({WIDTH{1'b0}}),
        .cin  (negate),
        .sum  (y),
        .cout (unused_cout)
    );
endmodule
