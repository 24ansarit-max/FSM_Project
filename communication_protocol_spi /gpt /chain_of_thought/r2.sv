
module spi_master #(
    parameter int DATA_WIDTH = 8,
    parameter int CLK_DIV    = 4,
    parameter bit CPOL       = 1'b0,
    parameter bit CPHA       = 1'b0
)(
    input  logic                  clk,
    input  logic                  rst,
    input  logic                  start,
    input  logic [DATA_WIDTH-1:0] tx_data,
    input  logic                  miso,

    output logic                  sclk,
    output logic                  mosi,
    output logic                  cs_n,
    output logic [DATA_WIDTH-1:0] rx_data,
    output logic                  busy,
    output logic                  done
);

    localparam int DIV_WIDTH =
        (CLK_DIV <= 1) ? 1 : $clog2(CLK_DIV);

    localparam int COUNT_WIDTH =
        (DATA_WIDTH <= 1) ? 1 : $clog2(DATA_WIDTH + 1);

    typedef enum logic [2:0] {
        IDLE,
        ASSERT_CS,
        SHIFT,
        DEASSERT_CS,
        DONE
    } state_t;

    state_t state, next_state;

    logic [DIV_WIDTH-1:0] div_count;
    logic [COUNT_WIDTH-1:0] bit_count;

    logic [DATA_WIDTH-1:0] tx_shift;
    logic [DATA_WIDTH-1:0] rx_shift;

    logic leading_edge;
    logic trailing_edge;
    logic sample_edge;
    logic shift_edge;

    logic sclk_next;

    // ------------------------------------------------
    // Clock divider
    // ------------------------------------------------

    always_ff @(posedge clk or posedge rst) begin
        if (rst)
            div_count <= '0;
        else if (state == SHIFT) begin
            if (div_count == CLK_DIV - 1)
                div_count <= '0;
            else
                div_count <= div_count + 1'b1;
        end
        else
            div_count <= '0;
    end

    // ------------------------------------------------
    // SPI clock edge generation
    // ------------------------------------------------

    always_comb begin
        sclk_next = sclk;

        if (state == SHIFT && div_count == CLK_DIV - 1)
            sclk_next = ~sclk;
    end

    always_comb begin
        leading_edge  = 1'b0;
        trailing_edge = 1'b0;
        sample_edge   = 1'b0;
        shift_edge    = 1'b0;

        if (state == SHIFT && div_count == CLK_DIV - 1) begin

            if (sclk == CPOL)
                leading_edge = 1'b1;
            else
                trailing_edge = 1'b1;

            if (CPHA == 1'b0) begin
                sample_edge = leading_edge;
                shift_edge  = trailing_edge;
            end
            else begin
                sample_edge = trailing_edge;
                shift_edge  = leading_edge;
            end
        end
    end

    // ------------------------------------------------
    // State register and SPI datapath
    // ------------------------------------------------

    always_ff @(posedge clk or posedge rst) begin
        if (rst) begin
            state     <= IDLE;
            sclk      <= CPOL;
            cs_n      <= 1'b1;
            mosi      <= 1'b0;
            rx_data   <= '0;
            tx_shift  <= '0;
            rx_shift  <= '0;
            bit_count <= '0;
        end
        else begin

            state <= next_state;

            // Chip select has ONE driver only
            case (next_state)
                ASSERT_CS, SHIFT:
                    cs_n <= 1'b0;

                default:
                    cs_n <= 1'b1;
            endcase

            case (state)

                IDLE: begin
                    sclk      <= CPOL;
                    bit_count <= '0;

                    if (start) begin
                        tx_shift <= tx_data;
                        rx_shift <= '0;

                        if (CPHA == 1'b0)
                            mosi <= tx_data[DATA_WIDTH-1];
                        else
                            mosi <= tx_data[DATA_WIDTH-1];
                    end
                end

                ASSERT_CS: begin
                    sclk <= CPOL;

                    if (CPHA == 1'b0)
                        mosi <= tx_shift[DATA_WIDTH-1];
                end

                SHIFT: begin

                    if (div_count == CLK_DIV - 1)
                        sclk <= ~sclk;

                    if (sample_edge) begin
                        rx_shift <=
                            (rx_shift << 1) |
                            {{(DATA_WIDTH-1){1'b0}}, miso};

                        bit_count <= bit_count + 1'b1;
                    end

                    if (shift_edge) begin
                        tx_shift <= tx_shift << 1;
                        mosi <= tx_shift[DATA_WIDTH-1];
                    end
                end

                DEASSERT_CS: begin
                    sclk <= CPOL;
                    rx_data <= rx_shift;
                end

                DONE: begin
                    sclk <= CPOL;
                end

                default: begin
                    sclk <= CPOL;
                end

            endcase
        end
    end

    // ------------------------------------------------
    // Next-state logic
    // ------------------------------------------------

    always_comb begin
        next_state = state;

        case (state)

            IDLE: begin
                if (start)
                    next_state = ASSERT_CS;
            end

            ASSERT_CS: begin
                next_state = SHIFT;
            end

            SHIFT: begin
                if (sample_edge && bit_count == DATA_WIDTH - 1)
                    next_state = DEASSERT_CS;
            end

            DEASSERT_CS: begin
                next_state = DONE;
            end

            DONE: begin
                next_state = IDLE;
            end

            default: begin
                next_state = IDLE;
            end

        endcase
    end

    // ------------------------------------------------
    // Status outputs
    // ------------------------------------------------

    always_comb begin
        busy = 1'b0;
        done = 1'b0;

        case (state)

            IDLE: begin
                busy = 1'b0;
                done = 1'b0;
            end

            ASSERT_CS,
            SHIFT: begin
                busy = 1'b1;
                done = 1'b0;
            end

            DEASSERT_CS: begin
                busy = 1'b0;
                done = 1'b0;
            end

            DONE: begin
                busy = 1'b0;
                done = 1'b1;
            end

            default: begin
                busy = 1'b0;
                done = 1'b0;
            end

        endcase
    end

endmodule
