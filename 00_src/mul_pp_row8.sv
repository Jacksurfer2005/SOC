`timescale 1ns/1ps

module mul_pp_row8 (
    input   logic [7:0]     a,
    input   logic           b_bit,
    output  logic [7:0]     pp8
);

    assign pp8 = a & {8{b_bit}};

endmodule
