`timescale 1ns / 1ps

module SAD_tb;

    parameter N = 4;       // Matrix dimension (4x4)
    parameter WIDTH = 8;   // Pixel bit-width
    parameter OUT_WIDTH = WIDTH + $clog2(N * N);

    reg clk;
    reg rst;
    reg valid;
    reg [N*N*WIDTH-1:0] A;
    reg [N*N*WIDTH-1:0] B;
    wire [OUT_WIDTH-1:0] SAD_out;
    wire done;

    integer errors = 0;
    integer idx;

    // Instantiate SAD module
    SAD #(
        .N(N),
        .WIDTH(WIDTH),
        .OUT_WIDTH(OUT_WIDTH)
    ) uut (
        .clk(clk),
        .rst(rst),
        .valid(valid),
        .A(A),
        .B(B),
        .SAD_out(SAD_out),
        .done(done)
    );

    // 10 ns clock period (100 MHz simulation clock)
    initial clk = 1'b0;
    always #5 clk = ~clk;

    task automatic run_vector(
        input [N*N*WIDTH-1:0] vec_a,
        input [N*N*WIDTH-1:0] vec_b,
        input [OUT_WIDTH-1:0] expected_sad,
        input [8*32-1:0]      label
    );
        begin
            @(negedge clk);
            A = vec_a;
            B = vec_b;
            valid = 1'b1;
            @(posedge clk);
            #1;
            if (done !== 1'b1 || SAD_out !== expected_sad) begin
                $display("[FAIL] %0s: got SAD_out=%0d done=%b, expected SAD_out=%0d done=1",
                         label, SAD_out, done, expected_sad);
                errors = errors + 1;
            end else begin
                $display("[PASS] %0s: SAD_out=%0d (0x%03h), done=%b",
                         label, SAD_out, SAD_out, done);
            end
            @(negedge clk);
            valid = 1'b0;
            rst   = 1'b1;
            @(posedge clk);
            #1;
            if (done !== 1'b0 || SAD_out !== {OUT_WIDTH{1'b0}}) begin
                $display("[FAIL] %0s: reset did not clear SAD_out/done", label);
                errors = errors + 1;
            end
            @(negedge clk);
            rst = 1'b0;
        end
    endtask

    initial begin
        rst   = 1'b1;
        valid = 1'b0;
        A     = {(N*N*WIDTH){1'b0}};
        B     = {(N*N*WIDTH){1'b0}};

        #12;
        if (SAD_out !== 0 || done !== 1'b0) begin
            $display("[FAIL] Reset state mismatch: SAD_out=%0d done=%b", SAD_out, done);
            errors = errors + 1;
        end
        rst = 1'b0;

        // Test 1: Original reference matrices (|A[i] - B[i]| = 1 -> SAD = 16)
        run_vector(
            {8'd1,  8'd2,  8'd3,  8'd4,
             8'd5,  8'd6,  8'd7,  8'd8,
             8'd9,  8'd10, 8'd11, 8'd12,
             8'd13, 8'd14, 8'd15, 8'd16},
            {8'd2,  8'd3,  8'd4,  8'd5,
             8'd6,  8'd7,  8'd8,  8'd9,
             8'd10, 8'd11, 8'd12, 8'd13,
             8'd14, 8'd15, 8'd16, 8'd17},
            12'd16,
            "Reference A+1 Matrix"
        );

        // Test 2: Identical matrices -> SAD = 0
        run_vector(
            128'hAABBCCDD_11223344_55667788_9900FFE0,
            128'hAABBCCDD_11223344_55667788_9900FFE0,
            12'd0,
            "Identical Matrices"
        );

        // Test 3: Worst-case dynamic range (0 vs 255 -> 16 * 255 = 4080)
        run_vector(
            {16{8'd0}},
            {16{8'd255}},
            12'd4080,
            "Max Contrast (4080)"
        );

        // Test 4: Mixed signed differences (|200-50|=150 per pixel -> 16*150 = 2400)
        run_vector(
            {8{8'd200, 8'd50}},
            {8{8'd50,  8'd200}},
            12'd2400,
            "Alternating Differences"
        );

        if (errors == 0) begin
            $display("ALL SAD SELF-CHECK TESTS PASSED (0 errors).");
            $finish;
        end else begin
            $fatal(1, "SAD TESTBENCH FAILED WITH %0d ERRORS.", errors);
        end
    end

endmodule
