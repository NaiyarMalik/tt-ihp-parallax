module timing_engine (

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
    output logic error,
    input logic peer_ready,
    output logic sync_ready,
    output logic sample_reg,
    output logic [15:0] measure_reg

    );

    logic [31:0] instr_mem [0:7]; // instruction memory
    logic [2:0] pc; // program counter
    logic [31:0] instruction;
    logic [15:0] timer; // timer registers
    logic [31:0] shift_reg;
    logic [7:0] loop_remaining;

    logic condition_flag;

    //Instruction decoding signals
    logic [3:0] opcode;
    logic [2:0] pin;
    logic [2:0] aux_pin;
    logic [1:0] aux_op;
    logic [3:0] flags;
    logic [15:0] duration;

    assign instruction = instr_mem[pc]; // current instruction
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

    logic [7:0] valid;
    logic [2:0] first_pc, last_pc;
    logic [7:0] gpio_prev;
    (* async_reg = "true" *) logic [7:0] gpio_meta, gpio_sync;
    logic [2:0] history;
    logic measuring;
    logic [15:0] width_count;
    logic input_bit, changed, event_hit, is_event, is_timed;
    logic expires, last_tick, fault, finish, branch_taken, repeat_loop;
    logic primary_write, auxiliary_allowed, ready_to_read;

    always_ff @(posedge clk)
    begin
        if (!rst_n)
        begin
            valid <= 0;
            gpio_meta <= 0;
            gpio_sync <= 0;
            gpio_prev <= 0;
            history <= 0;
        end
        else
        begin
            gpio_meta <= gpio_in;
            gpio_sync <= gpio_meta;
            gpio_prev <= gpio_sync;
            history <= {history[1:0], 1'b1};

            if (instr_we && !busy)
            begin
                instr_mem[instr_addr] <= instr_data;
                valid[instr_addr] <= 1'b1;
            end
        end
    end

    assign input_bit = gpio_sync[pin];
    assign changed = history[2] && (input_bit != gpio_prev[pin]);
    assign ready_to_read = history[1];
    assign primary_write = opcode == OP_DRIVE || opcode == OP_SHIFT_OUT ||
                           opcode == OP_RELEASE || opcode == OP_TOGGLE;
    assign is_timed = primary_write || opcode == OP_NOP || opcode == OP_SAMPLE ||
                      opcode == OP_EXPECT || opcode == OP_SHIFT_IN;
    assign is_event = opcode == OP_WAIT_EDGE || opcode == OP_WAIT_LEVEL ||
                      opcode == OP_MEASURE || opcode == OP_SYNC;
    assign auxiliary_allowed = is_timed || is_event;
    assign last_tick = timer == duration - 16'd1;
    assign expires = duration != 0 && last_tick;
    assign repeat_loop = pc == last_pc && loop_remaining > 1;
    assign branch_taken = opcode == OP_BRANCH && condition_flag == flags[3];
    assign sync_ready = busy && valid[pc] && opcode == OP_SYNC;

    // A matching event wins on the final allowed cycle.
    always_comb
    begin
        event_hit = 1'b0;
        case (opcode)
            OP_WAIT_EDGE: event_hit = changed && (flags[1] || input_bit == flags[0]);
            OP_WAIT_LEVEL: event_hit = ready_to_read && input_bit == flags[0];
            OP_MEASURE: event_hit = measuring && input_bit != flags[0];
            OP_SYNC: event_hit = peer_ready;
            default: event_hit = 1'b0;
        endcase
    end

    always_comb
    begin
        finish = 1'b0;
        fault = !valid[pc] || opcode == 4'hE;
        if (is_timed)
        begin
            finish = last_tick;
            if (duration == 0 || (primary_write && aux_op != 0 && pin == aux_pin))
                fault = 1'b1;
            if (last_tick && (opcode == OP_SAMPLE || opcode == OP_EXPECT ||
                              opcode == OP_SHIFT_IN) && !ready_to_read)
                fault = 1'b1;
            if (last_tick && opcode == OP_EXPECT && flags[1] && input_bit != flags[0])
                fault = 1'b1;
        end
        else if (is_event)
        begin
            finish = event_hit;
            if (!event_hit && (expires || (measuring && width_count == 16'hFFFF)))
                fault = 1'b1;
        end
        else if (opcode == OP_BRANCH || opcode == OP_COMPARE)
            finish = 1'b1;

        if (finish && pc == 7 && !branch_taken && !repeat_loop)
            fault = 1'b1;
    end

    always_ff @(posedge clk)
    begin
        if (!rst_n)
        begin
            state <= IDLE;
            pc <= 0;
            timer <= 0;
            shift_reg <= 0;
            first_pc <= 0;
            last_pc <= 0;
            loop_remaining <= 0;
            sample_reg <= 0;
            condition_flag <= 0;
            measuring <= 0;
            width_count <= 0;
            measure_reg <= 0;
            gpio_out <= 0;
            gpio_oe <= 0;
            rx_data <= 0;
            busy <= 0;
            done <= 0;
            error <= 0;
        end
        else
        begin
            case (state)
                IDLE:
                begin
                    if (start && !instr_we)
                    begin
                        pc <= 0;
                        timer <= 0;
                        shift_reg <= tx_data;
                        first_pc <= loop_start;
                        last_pc <= loop_end;
                        loop_remaining <= loop_count;
                        sample_reg <= 0;
                        condition_flag <= 0;
                        measuring <= 0;
                        width_count <= 0;
                        measure_reg <= 0;
                        done <= 0;
                        if (!valid[0] || (loop_count > 1 && loop_start > loop_end))
                        begin
                            error <= 1;
                            gpio_oe <= 0;
                        end
                        else
                        begin
                            state <= RUN;
                            busy <= 1;
                            error <= 0;
                        end
                    end
                end

                RUN, WAIT_EVENT:
                begin
                    if (fault)
                    begin
                        state <= IDLE;
                        error <= 1;
                        busy <= 0;
                        gpio_oe <= 0;
                    end
                    else if (opcode == OP_DONE)
                    begin
                        rx_data <= shift_reg;
                        busy <= 0;
                        done <= 1;
                        state <= IDLE;
                    end
                    else
                    begin
                        // Perform pin writes exactly once on instruction entry.
                        if (timer == 0 && state == RUN)
                        begin
                            case (opcode)
                                OP_DRIVE:
                                begin
                                    gpio_out[pin] <= flags[0];
                                    gpio_oe[pin] <= 1;
                                end
                                OP_RELEASE: gpio_oe[pin] <= 0;
                                OP_SHIFT_OUT:
                                begin
                                    gpio_oe[pin] <= 1;
                                    gpio_out[pin] <= (flags[0] ? shift_reg[31] : shift_reg[0]) ^ flags[1];
                                    shift_reg <= flags[0] ? shift_reg << 1 : shift_reg >> 1;
                                end
                                OP_TOGGLE:
                                begin
                                    gpio_out[pin] <= ~gpio_out[pin];
                                    gpio_oe[pin] <= 1;
                                end
                                default: ;
                            endcase

                            if (auxiliary_allowed)
                            begin
                                case (aux_op)
                                    2'b01, 2'b10:
                                    begin
                                        gpio_out[aux_pin] <= aux_op[1];
                                        gpio_oe[aux_pin] <= 1;
                                    end
                                    2'b11: gpio_oe[aux_pin] <= 0;
                                    default: ;
                                endcase
                            end
                        end

                        if (finish)
                        begin
                            timer <= 0;
                            state <= RUN;
                            measuring <= 0;
                            if (branch_taken)
                                pc <= flags[2:0];
                            else if (repeat_loop)
                            begin
                                pc <= first_pc;
                                loop_remaining <= loop_remaining - 1'b1;
                            end
                            else
                                pc <= pc + 1'b1;

                            case (opcode)
                                OP_SAMPLE:
                                begin
                                    sample_reg <= input_bit ^ flags[0];
                                    condition_flag <= input_bit ^ flags[0];
                                end
                                OP_SHIFT_IN:
                                begin
                                    if (flags[0])
                                        shift_reg <= {shift_reg[30:0], input_bit ^ flags[1]};
                                    else
                                        shift_reg <= {input_bit ^ flags[1], shift_reg[31:1]};
                                end
                                OP_EXPECT:
                                begin
                                    condition_flag <= input_bit == flags[0];
                                    if (input_bit != flags[0])
                                        error <= 1;
                                end
                                OP_MEASURE: measure_reg <= width_count;
                                OP_COMPARE:
                                begin
                                    case (flags[1:0])
                                        2'b00: condition_flag <= measure_reg >= duration;
                                        2'b01: condition_flag <= measure_reg < duration;
                                        2'b10: condition_flag <= measure_reg == duration;
                                        2'b11: condition_flag <= measure_reg != duration;
                                    endcase
                                end
                                default: ;
                            endcase
                        end
                        else
                        begin
                            if (timer != 16'hFFFF)
                                timer <= timer + 1'b1;
                            if (is_event)
                                state <= WAIT_EVENT;
                            if (opcode == OP_MEASURE)
                            begin
                                if (measuring)
                                    width_count <= width_count + 1'b1;
                                else if (changed && input_bit == flags[0])
                                begin
                                    measuring <= 1;
                                    width_count <= 1;
                                end
                            end
                        end
                    end
                end

                default:
                begin
                    state <= IDLE;
                    gpio_oe <= 0;
                    busy <= 0;
                    done <= 0;
                    error <= 1;
                end
            endcase
        end
    end
endmodule
