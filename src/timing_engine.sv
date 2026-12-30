module timing_engine
    #()(

    input logic clk,
    input logic rst_n,
    input logic start, // start executing instructions
    input logic instr_we, // write enable for instruction memory
    input logic [2:0] instr_addr, // instruction memory address
    input logic [31:0] instr_data, // instruction memory data
    input logic [31:0] tx_data, // transmission data
    input logic [2:0] loop_start, 
    input logic [2:0] loop_end,
    input logic [7:0] loop_count,
    input logic [7:0] gpio_in, // GPIO input data

    output logic [7:0] gpio_out, // GPIO output data
    output logic [31:0] rx_data, // received data
    output logic [7:0] gpio_oe, // output enable for each pin
    output logic busy,
    output logic done,
    output logic error

    );

    reg [31:0] instr_mem [0:7]; // instruction memory
    reg [2:0] pc; // program counter
    reg [31:0] instruction;
    reg [15:0] timer; // timer registers
    reg [31:0] shift_reg;
    reg [7:0] loop_remaining;
    reg sample_reg;
    reg condition_flag;
    reg [15:0] measure_reg; // measure pulse duration   


    // Instruction decoding signals
    reg [3:0] opcode;
    reg [2:0] pin;
    reg [2:0] aux_pin;
    reg [1:0] aux_op;
    reg [3:0] flags;
    reg [15:0] duration;

    

endmodule