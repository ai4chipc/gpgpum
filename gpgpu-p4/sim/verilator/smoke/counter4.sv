// SPDX-License-Identifier: MIT
// Minimal 4-bit up-counter used to validate the project-local Verilator
// installation (see docs/verilator_setup.md).
//
// Counter behaviour:
//   * async active-low reset clears the count to 0
//   * 'en' gates the increment
//   * the count wraps modulo 16
module counter4 (
    input  logic       clk,
    input  logic       rst_n,
    input  logic       en,
    output logic [3:0] count
);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            count <= 4'd0;
        end else if (en) begin
            count <= count + 4'd1;
        end
    end

endmodule
