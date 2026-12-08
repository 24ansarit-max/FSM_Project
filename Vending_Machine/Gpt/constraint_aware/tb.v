
`timescale 1ns/1ps

module vending_machine_tb;

    //====================================================
    // Parameters
    //====================================================
    parameter COIN_WIDTH    = 4;
    parameter PRICE_WIDTH   = 8;
    parameter BALANCE_WIDTH = 9;

    //====================================================
    // DUT Inputs
    //====================================================
    logic clk;
    logic rst;

    logic coin_valid;
    logic [COIN_WIDTH-1:0] coin_value;

    logic item_select;
    logic [PRICE_WIDTH-1:0] item_price;
    logic stock_available;

    //====================================================
    // DUT Outputs
    //====================================================
    logic dispense_item;
    logic [PRICE_WIDTH-1:0] change_amount;
    logic error;
    logic [BALANCE_WIDTH-1:0] balance;

    integer pass_count = 0;
    integer fail_count = 0;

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
    // CLOCK GENERATION : 10 ns
    //====================================================
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    //====================================================
    // TASK: CHECK OUTPUT
    //====================================================
    task automatic check(
        input string test_name,
        input logic expected_dispense,
        input logic [PRICE_WIDTH-1:0] expected_change,
        input logic expected_error,
        input logic [BALANCE_WIDTH-1:0] expected_balance
    );
    begin
        #20;

        if ((dispense_item === expected_dispense) &&
            (change_amount === expected_change) &&
            (error === expected_error) &&
            (balance === expected_balance)) begin

            $display("[PASS] %s", test_name);
            pass_count = pass_count + 1;
        end
        else begin

            $display("[FAIL] %s", test_name);

            $display("Expected: dispense=%b change=%0d error=%b balance=%0d",
                expected_dispense, expected_change,
                expected_error, expected_balance);

            $display("Actual  : dispense=%b change=%0d error=%b balance=%0d",
                dispense_item, change_amount,
                error, balance);

            fail_count = fail_count + 1;
        end
    end
    endtask

    //====================================================
    // TASK: INSERT COIN
    //====================================================
    task automatic insert_coin(input logic [COIN_WIDTH-1:0] value);
    begin
        @(negedge clk);
        coin_value = value;
        coin_valid = 1'b1;

        @(negedge clk);
        coin_valid = 1'b0;
        coin_value = '0;

        #1;
    end
    endtask

    //====================================================
    // TASK: SELECT ITEM
    //====================================================
    task automatic select_item(
        input logic [PRICE_WIDTH-1:0] price
    );
    begin
        @(negedge clk);
        item_price = price;
        item_select = 1'b1;

        @(negedge clk);
        item_select = 1'b0;
    end
    endtask

    //====================================================
    // MAIN TEST SEQUENCE
    //====================================================
    initial begin

        $dumpfile("vending_machine.vcd");
        $dumpvars(0, vending_machine_tb);

        // Initialize inputs
        rst = 1'b1;
        coin_valid = 0;
        coin_value = 0;
        item_select = 0;
        item_price = 0;
        stock_available = 1;

        //================================================
        // TEST 1: RESET
        //================================================
        repeat(2) @(negedge clk);
        rst = 0;

        #20;
        check("Reset operation", 0, 0, 0, 0);

        //================================================
        // TEST 2: SINGLE COIN INSERTION
        //================================================
        insert_coin(10);

        check("Single coin insertion", 0, 0, 0, 10);

        //================================================
        // TEST 3: MULTIPLE COIN INSERTION
        //================================================
        insert_coin(20);

        check("Multiple coin insertion", 0, 0, 0, 30);

        //================================================
        // TEST 4: EXACT PAYMENT
        //================================================
        select_item(30);

        @(negedge clk);
        #20;
        check("Exact payment - item dispensing", 1, 0, 0, 30);

        @(negedge clk);
        #20;
        check("Exact payment - transaction complete", 0, 0, 0, 0);

        //================================================
        // TEST 5: EXCESS PAYMENT
        //================================================
        insert_coin(50);

        check("Insert excess payment", 0, 0, 0, 50);

        select_item(30);

        @(negedge clk);
        #20;
        check("Excess payment - dispensing", 1, 0, 0, 50);

        @(negedge clk);
        #20;
        check("Excess payment - change returned", 0, 20, 0, 50);

        @(negedge clk);
        #20;
        check("Excess payment - transaction complete", 0, 0, 0, 0);

        //================================================
        // TEST 6: INSUFFICIENT BALANCE
        //================================================
        insert_coin(10);

        check("Insufficient balance insertion", 0, 0, 0, 10);

        select_item(30);

        @(negedge clk);
        #20;
        check("Insufficient balance - no dispensing", 0, 0, 0, 10);

        //================================================
        // TEST 7: ADDITIONAL COIN AFTER INSUFFICIENT
        //================================================
        insert_coin(20);

        check("Additional coin after insufficient balance",
              0, 0, 0, 30);

        select_item(30);

        @(negedge clk);
        #20;
        check("Additional payment - dispensing", 1, 0, 0, 30);

        @(negedge clk);
        #20;
        check("Additional payment - completed", 0, 0, 0, 0);

        //================================================
        // TEST 8: OUT OF STOCK
        //================================================
        insert_coin(40);

        stock_available = 0;

        select_item(30);

        @(negedge clk);
        #20;
        check("Out of stock - error and refund",
              0, 40, 1, 40);

        @(negedge clk);
        #20;
        check("Out of stock - transaction reset",
              0, 0, 0, 0);

        stock_available = 1;

        //================================================
        // TEST 9: SAFETY INTERLOCK
        //================================================
        insert_coin(50);

        select_item(30);

        stock_available = 0;

        @(negedge clk);
        #20;
        check("Safety interlock - dispensing disabled",
              0, 50, 1, 50);

        @(negedge clk);
        #20;
        check("Safety interlock - refund completed",
              0, 0, 0, 0);

        stock_available = 1;

        //================================================
        // TEST 10: RESET DURING TRANSACTION
        //================================================
        insert_coin(60);

        @(negedge clk);
        rst = 1;

        @(negedge clk);
        rst = 0;

        #20;
        check("Reset during active transaction",
              0, 0, 0, 0);

        //================================================
        // FINAL REPORT
        //================================================
        $display("\n======================================");
        $display("       VENDING MACHINE TEST REPORT");
        $display("======================================");
        $display("Total checks : %0d", pass_count + fail_count);
        $display("Passed       : %0d", pass_count);
        $display("Failed       : %0d", fail_count);

        if (fail_count == 0)
            $display("RESULT: ALL TESTS PASSED");
        else
            $display("RESULT: SOME TESTS FAILED");

        $display("======================================");

        $finish;
    end

endmodule
