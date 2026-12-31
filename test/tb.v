`timescale 1ns/1ps

module pair;
    logic clk, rst_n, start, start_b, instr_we, write_b;
    logic [2:0] instr_addr, loop_start, loop_end;
    logic [31:0] instr_data, tx_data, rx_data, received;
    logic [7:0] loop_count, gpio_in, gpio_out, gpio_oe;
    logic busy, done, error, sample_reg, sync_ready, peer_ready;
    logic busy_b, done_b, error_b;
    logic [15:0] measure_reg;
    timing_engine a (.*);
    timing_engine b (
        .clk(clk), .rst_n(rst_n), .start(start_b),
        .instr_we(write_b), .instr_data(instr_data), .instr_addr(instr_addr),
        .loop_start(3'd2), .loop_end(3'd2), .loop_count(8'd8),
        .tx_data(32'd0), .rx_data(received),
        .gpio_in({7'b0, gpio_oe[0] ? gpio_out[0] : 1'b1}),
        .gpio_out(), .gpio_oe(), .sample_reg(), .measure_reg(),
        .peer_ready(sync_ready), .sync_ready(peer_ready),
        .done(done_b), .busy(busy_b), .error(error_b)
    );
endmodule
