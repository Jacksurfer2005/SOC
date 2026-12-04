`timescale 1ns/1ps

module mul_kernel_abs8 (
    input  logic [7:0] kernel_s8,
    output logic [7:0] magnitude_u8,
    output logic       kernel_negative
);

    assign kernel_negative = kernel_s8[7];
    mul_conditional_negate #(.WIDTH(8)) u_abs (
        .x      (kernel_s8),
        .negate (kernel_negative),
        .y      (magnitude_u8)
    );
endmodule
