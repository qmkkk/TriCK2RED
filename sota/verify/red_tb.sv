`timescale 1ns/1ps
module red_tb;
    reg clk = 0, rst_n = 0, bypass = 0;
    reg [1:0] mode = 0;
    reg [49:0] data = 0;
    wire [23:0] y;
    registered dut(.clk(clk), .rst_n(rst_n), .bypass_canon(bypass), .mode_sel(mode), .data_in(data), .data_out(y));

    // step_and_check checks BEFORE shifting, so LAT=7 checks after 8 posedges (exact 7-cycle R0->R7)
    localparam LAT = 7;
    integer fd, rc, sent = 0, checked = 0, i;
    integer m, b;
    reg [49:0] x;
    reg [23:0] e;
    reg [23:0] q [0:LAT-1];
    reg [LAT-1:0] valid = 0;

    always #5 clk = ~clk;

    task step_and_check;
        input v_in;
        input [23:0] exp_in;
        begin
            @(posedge clk);
            #1;
            if (valid[LAT-1]) begin
                if (y !== q[LAT-1]) begin
                    $display("FAIL index=%0d got=%h expected=%h", checked, y, q[LAT-1]);
                    $fatal(1, "mismatch");
                end
                checked = checked + 1;
            end
            for (i = LAT-1; i > 0; i = i - 1) begin
                q[i] = q[i-1];
                valid[i] = valid[i-1];
            end
            q[0] = exp_in;
            valid[0] = v_in;
            @(negedge clk);
        end
    endtask

    initial begin
        fd = $fopen("verify/current_vectors.txt", "r");
        if (!fd) $fatal(1, "missing vectors");
        repeat (3) @(negedge clk);
        rst_n = 1;
        while (!$feof(fd)) begin
            rc = $fscanf(fd, "%d %d %h %h\n", m, b, x, e);
            if (rc == 4) begin
                mode = m[1:0];
                bypass = b[0];
                data = x;
                sent = sent + 1;
                step_and_check(1'b1, e);
            end
        end
        $fclose(fd);
        repeat (LAT + 2) begin
            mode = 0; bypass = 0; data = 0;
            step_and_check(1'b0, 24'd0);
        end
        if (checked != sent || checked == 0) $fatal(1, "count mismatch sent=%0d checked=%0d", sent, checked);
        $display("PASS sent=%0d checked=%0d mismatches=0", sent, checked);
        $finish;
    end
endmodule
