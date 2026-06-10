`timescale 1ns/1ps

module tb_fft8_real;

  localparam W_X = 12;  // Q3.9
  localparam W_Y = 12;  // Q5.7

  // DUT signals
  reg clk;
  reg rst_n;
  reg in_valid;
  reg  signed [W_X-1:0] x [0:7];
  wire out_valid;
  wire signed [W_Y-1:0] X_re [0:7];
  wire signed [W_Y-1:0] X_im [0:7];

  // Instantiate DUT
  fft8_real_q dut (
    .clk(clk),
    .rst_n(rst_n),
    .in_valid(in_valid),
    .x(x),
    .out_valid(out_valid),
    .X_re(X_re),
    .X_im(X_im)
  );

  integer i;

  // Clock
  initial clk = 0;
  always #5 clk = ~clk;

  // Helper task to drive one vector and print results
  task drive_vector_and_print;
    input string test_name;
    begin
      // Drive inputs
      @(posedge clk);
      in_valid <= 1;
      @(posedge clk);
      in_valid <= 0;

      // Wait for output
      @(posedge out_valid);

      $display("\n--- %s ---\n", test_name);

      $display("Input Vector (Raw / Real):");
      for (i = 0; i < 8; i=i+1) begin
        $display("x[%0d] = %0d (0x%03h) -> real = %f", 
                 i, x[i], x[i], $itor(x[i])/(1<<9)); // Q3.9
      end

      $display("\nFFT Output (Raw / Real):");
      for (i = 0; i < 8; i=i+1) begin
        $display("X[%0d] = %0d (0x%03h) + j%0d (0x%03h) -> real = %f + j%f",
                 i,
                 X_re[i], X_re[i], 
                 X_im[i], X_im[i],
                 $itor(X_re[i])/(1<<7),   // Q5.7
                 $itor(X_im[i])/(1<<7));
      end
    end
  endtask

  // Stimulus
  initial begin
    // Reset
    rst_n = 0;
    in_valid = 0;
    #20;
    rst_n = 1;

    // -------- Test 1: Impulse --------
    for (i = 0; i < 8; i=i+1) x[i] = 0;
    x[0] = 12'sd512;   // 1.0 in Q3.9
    drive_vector_and_print("Impulse Input Test");

   


    $finish;
  end

endmodule