module timing_engine
    (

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
    
    logic [7:0] gpio_meta;
    logic [7:0] gpio_sync;
    logic [7:0] gpio_prev;
    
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

    typedef enum logic [1:0] {
        IDLE,
        RUN,
        WAIT_EVENT
    } state_t;

    state_t state;

    localparam logic [3:0]
        OP_NOP        = 4'h0,
        OP_DRIVE      = 4'h1,
        OP_RELEASE    = 4'h2,
        OP_SAMPLE     = 4'h3,
        OP_SHIFT_OUT  = 4'h4,
        OP_SHIFT_IN   = 4'h5,
        OP_WAIT_EDGE  = 4'h6,
        OP_WAIT_LEVEL = 4'h7,
        OP_EXPECT     = 4'h8,
        OP_MEASURE    = 4'h9,
        OP_TOGGLE     = 4'hA,
        OP_SYNC       = 4'hB,
        OP_COMPARE    = 4'hC,
        OP_BRANCH     = 4'hD,
        OP_DONE       = 4'hF;



    always_ff @(posedge clk)
        begin
            if (!rst_n)
            begin
                gpio_meta <= 8'd0;
                gpio_sync <= 8'd0;
                gpio_prev <= 8'd0;
            end
            else
            begin
                gpio_meta <= gpio_in;
                gpio_sync <= gpio_meta;
                gpio_prev <= gpio_sync;
            end
        end
            

    always_ff @(posedge clk) 
        begin

            if(instr_we && rst_n && !busy)
                begin
                    instr_mem[instr_addr] <= instr_data;
                end
            
        end

    always_ff @(posedge clk)
        begin
            if (!rst_n)
            begin
                state <= IDLE;
                pc <= 3'd0;
                timer <= 16'd0;
                shift_reg <= 32'd0;
                loop_remaining <= 8'd0;
                sample_reg <= 1'b0;
                condition_flag <= 1'b0;
                measure_reg <= 16'd0;

                gpio_out <= 8'd0;
                gpio_oe <= 8'd0;
                rx_data <= 32'd0;

                busy <= 1'b0;
                done <= 1'b0;
                error <= 1'b0;
            end
            else
            begin
                case (state)

                    // IDLE state
                    IDLE:
                    begin
                        busy <= 1'b0;

                        if (start && !instr_we)
                        begin
                            state <= RUN;
                            pc <= 3'd0;
                            timer <= 16'd0;
                            shift_reg <= tx_data;
                            loop_remaining <= loop_count;
                            sample_reg <= 1'b0;
                            condition_flag <= 1'b0;
                            measure_reg <= 16'd0;

                            busy <= 1'b1;
                            done <= 1'b0;
                            error <= 1'b0;
                        end
                    end

                    // RUN state
                    RUN:
                    begin
                        if (timer != 0)
                        begin
                            timer <= timer - 16'd1;
                        end
                        else
                        begin
                            case (opcode)

                                OP_NOP, OP_DRIVE, OP_RELEASE, OP_SHIFT_OUT, OP_TOGGLE:
                                begin
                                    if (duration == 0)
                                    begin
                                        error <= 1'b1;
                                        busy <= 1'b0;
                                        state <= IDLE;
                                    end
                                    else
                                    begin
                                        timer <= duration - 16'd1;

                                        // Primary pin operation
                                        case (opcode)

                                            OP_NOP:
                                            begin
                                                // Hold current outputs
                                            end

                                            OP_DRIVE:
                                            begin
                                                gpio_out[pin] <= flags[0];
                                                gpio_oe[pin] <= 1'b1;
                                            end

                                            OP_RELEASE:
                                            begin
                                                gpio_oe[pin] <= 1'b0;
                                            end

                                            OP_SHIFT_OUT:
                                            begin
                                                gpio_oe[pin] <= 1'b1;

                                                if (flags[0])
                                                begin
                                                    // MSB first
                                                    gpio_out[pin] <= shift_reg[31];
                                                    shift_reg <= shift_reg << 1;
                                                end
                                                else
                                                begin
                                                    // LSB first
                                                    gpio_out[pin] <= shift_reg[0];
                                                    shift_reg <= shift_reg >> 1;
                                                end
                                            end

                                            OP_TOGGLE:
                                            begin
                                                gpio_out[pin] <= ~gpio_out[pin];
                                                gpio_oe[pin] <= 1'b1;
                                            end

                                            default:
                                            begin
                                            end

                                        endcase

                                        // Auxiliary pin operation
                                        case (aux_op)

                                            2'b00:
                                            begin
                                                // Hold current output
                                            end

                                            2'b01:
                                            begin
                                                gpio_out[aux_pin] <= 1'b0;
                                                gpio_oe[aux_pin] <= 1'b1;
                                            end

                                            2'b10:
                                            begin
                                                gpio_out[aux_pin] <= 1'b1;
                                                gpio_oe[aux_pin] <= 1'b1;
                                            end

                                            2'b11:
                                            begin
                                                gpio_oe[aux_pin] <= 1'b0;
                                            end

                                        endcase

                                        // Hardware loop
                                        if ((pc == loop_end) && (loop_remaining > 1))
                                        begin
                                            pc <= loop_start;
                                            loop_remaining <= loop_remaining - 8'd1;
                                        end
                                        else
                                        begin
                                            pc <= pc + 3'd1;
                                        end
                                    end
                                end

                                OP_DONE:
                                begin
                                    rx_data <= shift_reg;
                                    busy <= 1'b0;
                                    done <= 1'b1;
                                    state <= IDLE;
                                end

                                default:
                                begin
                                    error <= 1'b1;
                                    busy <= 1'b0;
                                    state <= IDLE;
                                end

                            endcase
                        end
                    end

                    // WAIT_EVENT state
                    WAIT_EVENT:
                    begin
                        // To be implemented
                        error <= 1'b1;
                        busy <= 1'b0;
                        state <= IDLE;
                    end

                    default:
                    begin
                        state <= IDLE;
                        busy <= 1'b0;
                        error <= 1'b1;
                    end

                endcase
            end
        end

endmodule