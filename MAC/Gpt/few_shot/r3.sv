
module parameterized_mac #(
    parameter int DATA_WIDTH = 8,
    parameter int ACC_WIDTH  = (2 * DATA_WIDTH) + 16
)(
    input  logic                  clk,
    input  logic                  rst,
    input  logic                  start,
    input  logic                  clear_acc,

    input  logic [DATA_WIDTH-1:0] A,
    input  logic [DATA_WIDTH-1:0] B,

    input  logic                  signed_mode,
    input  logic                  valid_in,
    input  logic                  last,

    output logic [ACC_WIDTH-1:0]  acc_out,
    output logic                  valid_out,
    output logic                  done,
    output logic                  busy,
    output logic                  overflow,
    output logic                  saturated
);

    localparam int PROD_WIDTH = 2 * DATA_WIDTH;

    //============================================================
    // FSM STATES
    //============================================================
    typedef enum logic [2:0] {
        IDLE       = 3'b000,
        LOAD       = 3'b001,
        MULTIPLY   = 3'b010,
        ACCUMULATE = 3'b011,
        SATURATE   = 3'b100,
        DONE       = 3'b101
    } state_t;

    state_t state, next_state;

    //============================================================
    // DATAPATH REGISTERS
    //============================================================
    logic [DATA_WIDTH-1:0] A_reg, B_reg;

    logic [PROD_WIDTH-1:0] product_reg;
    logic [ACC_WIDTH-1:0] accumulator;

    logic signed_mode_reg;
    logic last_reg;

    //============================================================
    // SIGNED MULTIPLICATION
    //============================================================
    logic signed [PROD_WIDTH-1:0] mult_a;
    logic signed [PROD_WIDTH-1:0] mult_b;

    logic [PROD_WIDTH-1:0] product_comb;

    //============================================================
    // EXTENDED ARITHMETIC
    //============================================================
    logic [ACC_WIDTH-1:0] product_ext;

    logic [ACC_WIDTH:0] unsigned_sum_ext;
    logic signed [ACC_WIDTH:0] signed_sum_ext;

    //============================================================
    // SATURATION LIMITS
    //============================================================
    localparam logic [ACC_WIDTH-1:0] UNSIGNED_MAX =
        {ACC_WIDTH{1'b1}};

    localparam logic signed [ACC_WIDTH-1:0] SIGNED_MAX =
        {1'b0, {(ACC_WIDTH-1){1'b1}}};

    localparam logic signed [ACC_WIDTH-1:0] SIGNED_MIN =
        {1'b1, {(ACC_WIDTH-1){1'b0}}};

    //============================================================
    // 1. STATE REGISTER - ONLY DRIVER OF STATE
    //============================================================
    always_ff @(posedge clk) begin

        if (rst)
            state <= IDLE;

        else
            state <= next_state;

    end

    //============================================================
    // 2. NEXT STATE LOGIC
    //============================================================
    always_comb begin

        next_state = state;

        if (clear_acc) begin

            if ((state != IDLE) && (state != DONE))
                next_state = LOAD;

        end
        else begin

            case (state)

                IDLE: begin
                    if (start)
                        next_state = LOAD;
                end

                LOAD: begin
                    if (valid_in)
                        next_state = MULTIPLY;
                end

                MULTIPLY: begin
                    next_state = ACCUMULATE;
                end

                ACCUMULATE: begin
                    next_state = SATURATE;
                end

                SATURATE: begin
                    if (last_reg)
                        next_state = DONE;
                    else
                        next_state = LOAD;
                end

                DONE: begin
                    next_state = IDLE;
                end

                default: begin
                    next_state = IDLE;
                end

            endcase

        end

    end

    //============================================================
    // 3. SIGNED / UNSIGNED MULTIPLIER
    //============================================================
    always_comb begin

        if (signed_mode_reg) begin

            mult_a = $signed({
                {DATA_WIDTH{A_reg[DATA_WIDTH-1]}},
                A_reg
            });

            mult_b = $signed({
                {DATA_WIDTH{B_reg[DATA_WIDTH-1]}},
                B_reg
            });

        end
        else begin

            mult_a = $signed({
                {DATA_WIDTH{1'b0}},
                A_reg
            });

            mult_b = $signed({
                {DATA_WIDTH{1'b0}},
                B_reg
            });

        end

        product_comb = mult_a * mult_b;

    end

    //============================================================
    // 4. PRODUCT EXTENSION AND ADDITION
    //============================================================
    always_comb begin

        product_ext = '0;

        if (signed_mode_reg) begin

            product_ext = {
                {(ACC_WIDTH-PROD_WIDTH){
                    product_reg[PROD_WIDTH-1]
                }},
                product_reg
            };

        end
        else begin

            product_ext = {
                {(ACC_WIDTH-PROD_WIDTH){1'b0}},
                product_reg
            };

        end

        unsigned_sum_ext =
            {1'b0, accumulator} +
            {1'b0, product_ext};

        signed_sum_ext =
            $signed({
                accumulator[ACC_WIDTH-1],
                accumulator
            }) +
            $signed({
                product_ext[ACC_WIDTH-1],
                product_ext
            });

    end

    //============================================================
    // 5. BUSY OUTPUT - SINGLE DRIVER
    //============================================================
    always_comb begin

        busy = (state != IDLE) && (state != DONE);

    end

    //============================================================
    // 6. DATAPATH AND OUTPUT REGISTERS
    //============================================================
    always_ff @(posedge clk) begin

        if (rst) begin

            A_reg           <= '0;
            B_reg           <= '0;

            product_reg     <= '0;
            accumulator     <= '0;

            signed_mode_reg <= 1'b0;
            last_reg        <= 1'b0;

            acc_out         <= '0;
            valid_out       <= 1'b0;
            done            <= 1'b0;

            overflow        <= 1'b0;
            saturated       <= 1'b0;

        end

        else begin

            // Default output pulses
            valid_out <= 1'b0;
            done      <= 1'b0;

            //====================================================
            // CLEAR ACCUMULATOR
            //====================================================
            if (clear_acc) begin

                accumulator <= '0;
                overflow    <= 1'b0;
                saturated   <= 1'b0;

            end

            else begin

                case (state)

                    //============================================
                    // IDLE
                    //============================================
                    IDLE: begin

                        if (start) begin

                            accumulator <= '0;
                            overflow    <= 1'b0;
                            saturated   <= 1'b0;

                            signed_mode_reg <= signed_mode;

                        end

                    end

                    //============================================
                    // LOAD
                    //============================================
                    LOAD: begin

                        if (valid_in) begin

                            A_reg    <= A;
                            B_reg    <= B;
                            last_reg <= last;

                        end

                    end

                    //============================================
                    // MULTIPLY
                    //============================================
                    MULTIPLY: begin

                        product_reg <= product_comb;

                    end

                    //============================================
                    // ACCUMULATE
                    //============================================
                    ACCUMULATE: begin

                        // Arithmetic is calculated combinationally.
                        // The result is committed in SATURATE.

                    end

                    //============================================
                    // SATURATE
                    //============================================
                    SATURATE: begin

                        if (signed_mode_reg) begin

                            if (signed_sum_ext >
                                $signed({SIGNED_MAX[ACC_WIDTH-1],
                                         SIGNED_MAX})) begin

                                accumulator <= SIGNED_MAX;
                                overflow    <= 1'b1;
                                saturated   <= 1'b1;

                            end

                            else if (signed_sum_ext <
                                $signed({SIGNED_MIN[ACC_WIDTH-1],
                                         SIGNED_MIN})) begin

                                accumulator <= SIGNED_MIN;
                                overflow    <= 1'b1;
                                saturated   <= 1'b1;

                            end

                            else begin

                                accumulator <=
                                    signed_sum_ext[ACC_WIDTH-1:0];

                            end

                        end

                        else begin

                            if (unsigned_sum_ext[ACC_WIDTH]) begin

                                accumulator <= UNSIGNED_MAX;
                                overflow    <= 1'b1;
                                saturated   <= 1'b1;

                            end

                            else begin

                                accumulator <=
                                    unsigned_sum_ext[ACC_WIDTH-1:0];

                            end

                        end

                    end

                    //============================================
                    // DONE
                    //============================================
                    DONE: begin

                        acc_out   <= accumulator;
                        valid_out <= 1'b1;
                        done      <= 1'b1;

                    end

                    default: begin

                        // State recovery handled by next_state.

                    end

                endcase

            end

        end

    end

endmodule
