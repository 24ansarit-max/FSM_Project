
`timescale 1ns/1ps

module vending_machine_tb;

    //====================================================
    // PARAMETERS
    //====================================================
    parameter COIN_WIDTH    = 4;
    parameter PRICE_WIDTH   = 8;
    parameter BALANCE_WIDTH = 9;

    //====================================================
    // INPUT SIGNALS
    //====================================================
    logic clk;
    logic rst;

    logic coin_valid;
    logic [COIN_WIDTH-1:0] coin_value;

    logic item_select;
    logic [PRICE_WIDTH-1:0] item_price;
    logic stock_available;

    //====================================================
    // OUTPUT SIGNALS
    //====================================================
    logic dispense_item;
    logic [PRICE_WIDTH-1:0] change_amount;
    logic error;
    logic [BALANCE_WIDTH-1:0] balance;

    //====================================================
    // TEST COUNTERS
    //====================================================
    integer pass_count = 0;
    integer fail_count = 0;
    integer i;

    //====================================================
    // DUT INSTANTIATION
    //====================================================
    vending_machine #(
        .COIN_WIDTH(COIN_WIDTH),
        .PRICE_WIDTH(PRICE_WIDTH),
        .BALANCE_WIDTH(BALANCE_WIDTH)
    ) DUT (
        .clk(clk),
        .rst(rst),

        .coin_valid(coin_valid),
        .coin_value(coin_value),

        .item_select(item_select),
        .item_price(item_price),
        .stock_available(stock_available),

        .dispense_item(dispense_item),
        .change_amount(change_amount),
        .error(error),
        .balance(balance)
    );

    //====================================================
    // CLOCK GENERATION : 100 MHz
    // 10 ns clock period
    //====================================================
    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    //====================================================
    // TASK 1: CHECK OUTPUTS
    //====================================================
    task automatic check(
        input string test_name,
        input logic exp_dispense,
        input logic [PRICE_WIDTH-1:0] exp_change,
        input logic exp_error,
        input logic [BALANCE_WIDTH-1:0] exp_balance
    );
    begin
        #1;

        if ((dispense_item === exp_dispense) &&
            (change_amount === exp_change) &&
            (error === exp_error) &&
            (balance === exp_balance)) begin

            $display("[PASS] %s", test_name);
            pass_count = pass_count + 1;

        end
        else begin

            $display("[FAIL] %s", test_name);

            $display("Expected: DISPENSE=%b CHANGE=%0d ERROR=%b BALANCE=%0d",
                exp_dispense, exp_change,
                exp_error, exp_balance);

            $display("Actual  : DISPENSE=%b CHANGE=%0d ERROR=%b BALANCE=%0d",
                dispense_item, change_amount,
                error, balance);

            fail_count = fail_count + 1;

        end
    end
    endtask

    //====================================================
    // TASK 2: INSERT COIN
    //====================================================
    task automatic insert_coin(
        input logic [COIN_WIDTH-1:0] value
    );
    begin
        @(negedge clk);
        coin_value = value;
        coin_valid = 1'b1;

        @(posedge clk);
        #1;

        @(negedge clk);
        coin_valid = 1'b0;
        coin_value = '0;
    end
    endtask

    //====================================================
    // TASK 3: SELECT ITEM
    // Advances through ITEM_SELECTED into the next state.
    //====================================================
    task automatic select_and_advance(
        input logic [PRICE_WIDTH-1:0] price,
        input logic stock
    );
    begin
        @(negedge clk);
        item_price = price;
        stock_available = stock;
        item_select = 1'b1;

        // COIN_INSERTED -> ITEM_SELECTED
        @(posedge clk);
        #1;

        @(negedge clk);
        item_select = 1'b0;

        // ITEM_SELECTED -> DISPENSING or OUT_OF_STOCK_ERR
        @(posedge clk);
        #1;
    end
    endtask

    //====================================================
    // TASK 4: RESET DUT
    //====================================================
    task automatic reset_dut;
    begin
        @(negedge clk);
        rst = 1'b1;

        @(posedge clk);
        #1;

        @(negedge clk);
        rst = 1'b0;

        #1;
    end
    endtask

    //====================================================
    // MAIN TEST SEQUENCE
    //====================================================
    initial begin

        $dumpfile("vending_machine_tb.vcd");
        $dumpvars(0, vending_machine_tb);

        // Initialize all inputs
        rst = 1'b1;
        coin_valid = 1'b0;
        coin_value = '0;
        item_select = 1'b0;
        item_price = '0;
        stock_available = 1'b1;

        $display("\n==========================================");
        $display("       VENDING MACHINE TESTBENCH");
        $display("==========================================");

        //================================================
        // TEST 1: RESET
        //================================================
        reset_dut();

        check("TEST 1: Reset",
              0, 0, 0, 0);

        //================================================
        // TEST 2: SINGLE COIN INSERTION
        //================================================
        insert_coin(1);

        check("TEST 2: Insert coin denomination 1",
              0, 0, 0, 1);

        //================================================
        // TEST 3: DIFFERENT COIN DENOMINATIONS
        //================================================
        insert_coin(2);
        insert_coin(5);
        insert_coin(10);

        check("TEST 3: Insert coins 1+2+5+10",
              0, 0, 0, 18);

        //================================================
        // TEST 4: EXACT PAYMENT
        //================================================
        reset_dut();

        insert_coin(10);
        insert_coin(10);
        insert_coin(10);

        check("TEST 4A: Balance before exact payment",
              0, 0, 0, 30);

        select_and_advance(30, 1);

        check("TEST 4B: Exact payment - dispense item",
              1, 0, 0, 30);

        @(posedge clk);
        #1;

        check("TEST 4C: Exact payment - clear balance",
              0, 0, 0, 0);

        //================================================
        // TEST 5: EXCESS PAYMENT AND CHANGE
        //================================================
        insert_coin(10);
        insert_coin(10);
        insert_coin(10);
        insert_coin(10);
        insert_coin(10);

        check("TEST 5A: Excess payment balance",
              0, 0, 0, 50);

        select_and_advance(30, 1);

        check("TEST 5B: Dispensing after excess payment",
              1, 0, 0, 50);

        @(posedge clk);
        #1;

        check("TEST 5C: Return change of 20",
              0, 20, 0, 50);

        @(posedge clk);
        #1;

        check("TEST 5D: Transaction completed",
              0, 0, 0, 0);

        //================================================
        // TEST 6: INSUFFICIENT BALANCE
        //================================================
        insert_coin(10);

        @(negedge clk);
        item_price = 30;
        item_select = 1;

        @(posedge clk);
        #1;

        @(negedge clk);
        item_select = 0;

        check("TEST 6: Insufficient balance - no dispensing",
              0, 0, 0, 10);

        //================================================
        // TEST 7: ADDITIONAL COIN AFTER INSUFFICIENT
        //================================================
        insert_coin(10);
        insert_coin(10);

        check("TEST 7A: Additional coins accepted",
              0, 0, 0, 30);

        select_and_advance(30, 1);

        check("TEST 7B: Item dispensed after sufficient payment",
              1, 0, 0, 30);

        @(posedge clk);
        #1;

        check("TEST 7C: Balance cleared",
              0, 0, 0, 0);

        //================================================
        // TEST 8: OUT OF STOCK
        //================================================
        insert_coin(10);
        insert_coin(10);
        insert_coin(10);
        insert_coin(10);

        select_and_advance(30, 0);

        check("TEST 8A: Out of stock error",
              0, 40, 1, 40);

        @(posedge clk);
        #1;

        check("TEST 8B: Full refund and transaction reset",
              0, 0, 0, 0);

        //================================================
        // TEST 9: STOCK INTERLOCK
        //================================================
        insert_coin(10);
        insert_coin(10);
        insert_coin(10);
        insert_coin(10);
        insert_coin(10);

        // Stock is available during selection.
        select_and_advance(30, 1);

        // Stock becomes unavailable during dispensing.
        stock_available = 0;

        check("TEST 9A: Safety interlock disables dispensing",
              0, 0, 0, 50);

        @(posedge clk);
        #1;

        check("TEST 9B: Change calculation remains correct",
              0, 20, 0, 50);

        @(posedge clk);
        #1;

        check("TEST 9C: Transaction cleared",
              0, 0, 0, 0);

        stock_available = 1;

        //================================================
        // TEST 10: ITEM PRICE LATCHING
        //================================================
        insert_coin(10);
        insert_coin(10);
        insert_coin(10);
        insert_coin(10);
        insert_coin(10);

        select_and_advance(30, 1);

        // Change external price after selection.
        item_price = 100;

        check("TEST 10A: Price correctly latched",
              1, 0, 0, 50);

        @(posedge clk);
        #1;

        check("TEST 10B: Change based on latched price",
              0, 20, 0, 50);

        @(posedge clk);
        #1;

        check("TEST 10C: Transaction cleared",
              0, 0, 0, 0);

        //================================================
        // TEST 11: BALANCE OVERFLOW / SATURATION
        //================================================
        reset_dut();

        // 35 x 15 = 525.
        // Maximum 9-bit balance = 511.
        for (i = 0; i < 35; i = i + 1)
            insert_coin(15);

        check("TEST 11: Balance saturation at 511",
              0, 0, 0, 511);

        //================================================
        // TEST 12: RESET DURING TRANSACTION
        //================================================
        reset_dut();

        insert_coin(10);
        insert_coin(10);
        insert_coin(10);

        check("TEST 12A: Balance before reset",
              0, 0, 0, 30);

        reset_dut();

        check("TEST 12B: Reset clears active transaction",
              0, 0, 0, 0);

        //================================================
        // FINAL TEST REPORT
        //================================================
        $display("\n==========================================");
        $display("         FINAL SIMULATION REPORT");
        $display("==========================================");

        $display("Total Test Checks : %0d",
                 pass_count + fail_count);

        $display("Passed            : %0d", pass_count);
        $display("Failed            : %0d", fail_count);

        if (fail_count == 0)
            $display("\nRESULT: ALL TESTS PASSED");
        else
            $display("\nRESULT: TESTING FAILED");

        $display("==========================================\n");

        $finish;
    end

endmodule
