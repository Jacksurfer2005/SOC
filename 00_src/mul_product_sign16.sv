`timescale 1ns/1ps

module mul_product_sign16 (
    input  logic [15:0] magtitude_product_u16,
    input  logic        kernel_negative,
    output logic [15:0] product_s16
);

    mul_conditional_negate #(.WIDTH(16)) u_correct_sign (
        .x      (magtitude_product_u16),
        .negate (kernel_negative),
        .y      (product_s16)
    );

endmodule
