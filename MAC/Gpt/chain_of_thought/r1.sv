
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

    // Parameter checking
    initial begin
        if ((DATA_WIDTH != 8) && (DATA_WIDTH != 16))
            $error("DATA_WIDTH must be 8 or 16");

        if (ACC_WIDTH < PROD_WIDTH)
            $error("ACC_WIDTH must be at least 2*DATA_WIDTH");
    end

    // FSM states
    typedef enum logic [2:0] {
        IDLE       = 3'b000,
        LOAD       = 3'b001,
        MULTIPLY   = 3'b010,
        ACCUMULATE = 3'b011,
        SATURATE   = 3'b100,
        DONE       = 3'b101
    } state_t;

    state_t state, next_state;

    // Input registers
    logic [DATA_WIDTH-1:0] A_reg;
    logic [DATA_WIDTH-1:0] B_reg;

    logic signed_mode_reg;
    logic last_reg;

    // Product register
    logic [PROD_WIDTH-1:0] product_reg;

    // Accumulator
    logic [ACC_WIDTH-1:0] accumulator;

    // Extended product
    logic [ACC_WIDTH-1:0] product_ext;

    // Extended sum
    logic [ACC_WIDTH:0] unsigned_sum_ext;
    logic signed [ACC_WIDTH:0] signed_sum_ext;

    // Saturation limits
    localparam logic [ACC_WIDTH-1:0] UNSIGNED_MAX =
        {ACC_WIDTH{1'b1}};

    localparam logic signed [ACC_WIDTH-1:0] SIGNED_MAX =
        {1'b0, {(ACC_WIDTH-1){1'b1}}};

    localparam logic signed [ACC_WIDTH-1:0] SIGNED_MIN =
        {1'b1, {(ACC_WIDTH-1){1'b0}}};

    //============================================================
    // STATE REGISTER
    // Only this block assigns state.
    //============================================================
    always_ff @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
        end
        else if (clear_acc &&
                 (state != IDLE) &&
                 (state != DONE)) begin
            state <= LOAD;
        end
        else begin
            state <= next_state;
        end
    end

    //============================================================
    // NEXT STATE LOGIC
    //============================================================
    always_comb begin
        next_state = state;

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
                if (start)
                    next_state = LOAD;
                else
                    next_state = IDLE;
            end

            default: begin
                next_state = IDLE;
            end

        endcase
    end

    //============================================================
    // COMBINATIONAL DATAPATH
    //============================================================
    always_comb begin

        product_ext = '0;

        // Signed or unsigned product extension
        if (signed_mode_reg) begin
            product_ext =
                {{(ACC_WIDTH-PROD_WIDTH){
                    product_reg[PROD_WIDTH-1]}},
                  product_reg};
        end
        else begin
            product_ext =
                {{(ACC_WIDTH-PROD_WIDTH){1'b0}},
                  product_reg};
        end

        // Unsigned addition
        unsigned_sum_ext =
            {1'b0, accumulator} +
            {1'b0, product_ext};

        // Signed addition
        signed_sum_ext =
            $signed({accumulator[ACC_WIDTH-1], accumulator}) +
            $signed({product_ext[ACC_WIDTH-1], product_ext});

    end

    //============================================================
    // BUSY OUTPUT
    //============================================================
    always_comb begin
        busy = (state != IDLE) && (state != DONE);
    end

    //============================================================
    // DATAPATH AND OUTPUT REGISTERS
    //============================================================
    always_ff @(posedge clk) begin

        if (rst) begin

            A_reg           <= '0;
            B_reg           <= '0;

            signed_mode_reg <= 1'b0;
            last_reg        <= 1'b0;

            product_reg     <= '0;
            accumulator     <= '0;

            acc_out         <= '0;
            valid_out       <= 1'b0;
            done            <= 1'b0;
            overflow        <= 1'b0;
            saturated       <= 1'b0;

        end
        else begin

            // Default pulse outputs
            valid_out <= 1'b0;
            done      <= 1'b0;

            // Clear accumulator
            if (clear_acc) begin

                accumulator <= '0;
                overflow    <= 1'b0;
                saturated   <= 1'b0;

                // Capture mode if a new sequence starts
                if (((state == IDLE) || (state == DONE)) && start)
                    signed_mode_reg <= signed_mode;

            end

            else begin

                case (state)

                    // IDLE
                    IDLE: begin
                        if (start) begin
                            accumulator     <= '0;
                            overflow        <= 1'b0;
                            saturated       <= 1'b0;
                            signed_mode_reg <= signed_mode;
                        end
                    end

                    // LOAD
                    LOAD: begin
                        if (valid_in) begin
                            A_reg    <= A;
                            B_reg    <= B;
                            last_reg <= last;
                        end
                    end

                    // MULTIPLY
                    MULTIPLY: begin
                        if (signed_mode_reg) begin
                            product_reg <=
                                $signed(A_reg) * $signed(B_reg);
                        end
                        else begin
                            product_reg <= A_reg * B_reg;
                        end
                    end

                    // ACCUMULATE
                    ACCUMULATE: begin
                        // Sum is calculated combinationally.
                    end

                    // SATURATION AND OVERFLOW CHECK
                    SATURATE: begin

                        if (signed_mode_reg) begin

                            // Positive signed overflow
                            if (signed_sum_ext > SIGNED_MAX) begin
                                accumulator <= SIGNED_MAX;
                                overflow    <= 1'b1;
                                saturated   <= 1'b1;
                            end

                            // Negative signed overflow
                            else if (signed_sum_ext < SIGNED_MIN) begin
                                accumulator <= SIGNED_MIN;
                                overflow    <= 1'b1;
                                saturated   <= 1'b1;
                            end

                            // No signed overflow
                            else begin
                                accumulator <=
                                    signed_sum_ext[ACC_WIDTH-1:0];
                            end

                        end

                        else begin

                            // Unsigned overflow
                            if (unsigned_sum_ext[ACC_WIDTH]) begin
                                accumulator <= UNSIGNED_MAX;
                                overflow    <= 1'b1;
                                saturated   <= 1'b1;
                            end

                            // No unsigned overflow
                            else begin
                                accumulator <=
                                    unsigned_sum_ext[ACC_WIDTH-1:0];
                            end

                        end

                    end

                    // DONE
                    DONE: begin

                        acc_out   <= accumulator;
                        valid_out <= 1'b1;
                        done      <= 1'b1;

                        if (start) begin
                            accumulator     <= '0;
                            overflow        <= 1'b0;
                            saturated       <= 1'b0;
                            signed_mode_reg <= signed_mode;
                        end

                    end

                    default: begin
                        // No state assignment here.
                    end

                endcase

            end

        end

    end

endmodule
