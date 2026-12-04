`timescale 1ns/1ps

module mul_controller (
    input  logic clk,
    input  logic rst_n,
    input  logic start_req,
    output logic accept_start,
    output logic capture_result,
    output logic busy,
    output logic done
);
    typedef enum logic [1:0] {
        ST_IDLE = 2'b00,
        ST_BUSY = 2'b01,
        ST_DONE = 2'b10
    } state_t;

    state_t state;

    // START while BUSY is ignored. A new START in DONE is accepted.
    assign accept_start  = rst_n && start_req && (state != ST_BUSY);
    assign capture_result = (state == ST_BUSY);
    assign busy          = (state == ST_BUSY);
    assign done          = (state == ST_DONE);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            state <= ST_IDLE;
        else begin
            case (state)
                ST_IDLE: if (accept_start) state <= ST_BUSY;
                ST_BUSY:                   state <= ST_DONE;
                ST_DONE: if (accept_start) state <= ST_BUSY;
                default:                   state <= ST_IDLE;
            endcase
        end
    end
endmodule