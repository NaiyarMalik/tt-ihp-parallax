module timing_engine
    #()(

    input logic clk,
    input logic rst_n,
    input logic start, // start executing instructions
    
    // Writing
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

    logic [31:0] instr_mem [0:7]; // instruction memory
    logic [2:0] pc; // program counter
    logic [31:0] instruction;
    logic [15:0] timer; // timer registers
    logic [31:0] shift_reg;
    logic [7:0] loop_remaining;
    logic sample_reg;
    logic condition_flag;
    logic [15:0] measure_reg; // measure pulse duration     
    
    
    
    //Instruction decoding signals
    logic [3:0] opcode;
    logic [2:0] pin;
    logic [2:0] aux_pin;
    logic [1:0] aux_op;
    logic [3:0] flags;
    logic [15:0] duration;
    

    assign instruction = instr_mem[pc]; // constantly getting the next instr.
    assign opcode = instruction[31:28];
    assign pin = instruction[27:25];
    assign aux_pin = instruction[24:22];
    assign aux_op = instruction[21:20];
    assign flags = instruction[19:16];
    assign duration = instruction[15:0];



    always_ff @(posedge clk) 
        begin

            if(instr_we && rst_n && !busy)
                begin
                    instr_mem[instr_addr] <= instr_data;
                end
            


        end

endmodule