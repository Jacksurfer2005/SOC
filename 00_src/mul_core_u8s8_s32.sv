`timescale 1ns/1ps

module mul_core_u8s8_s32 (
    input  logic        [7:0]  pixel_u8,
    input  logic        [7:0]  kernel_s8,
    output logic signed [31:0] result_32
);

    logic [7:0]  kernel_magtitude;
    logic        kernel_negative;
    logic [15:0] unsigned_product;
    logic [15:0] signed_product_bits;

    mul_kernel_abs8 u_abs (
        .kernel_s8      (kernel_s8),
        .magnitude_u8   (kernel_magtitude),
        .kernel_negative(kernel_negative)
    );

    mul_array_u8 u_unsigned_array (
        .a(pixel_u8),
        .b(kernel_magtitude),
        .p(unsigned_product)
    );

    mul_product_sign16 u_apply_sign (
        .magtitude_product_u16 (unsigned_product),
        .kernel_negative       (kernel_negative),
        .product_s16           (signed_product_bits)
    );

    assign result_32 = {{16{signed_product_bits[15]}}, signed_product_bits};

endmodule
