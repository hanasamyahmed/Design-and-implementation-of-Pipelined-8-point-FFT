// -----------------------------------------------------------------------------
// Author      : Hana Samy Ahmed
// File        : rtl_module.sv
// Description :  8-point Radix-2 DIT FFT (real input), fixed-point, round-to-nearest
// Date        : 17-8-2025
// -----------------------------------------------------------------------------


// 8-point Radix-2 DIT FFT (real input), fixed-point, round-to-nearest
// Q-formats matching  MATLAB fi() settings:
//   T.x     : signed Q3.9   -> total bits = 12, frac = 9
//   T.W     : signed Q2.10  -> total bits = 12, frac = 10
//   T.stage : signed Q5.7   -> total bits = 12, frac = 7
//   T.y     : signed Q5.7   -> total bits = 12, frac = 7
//
// Pipeline stages:
//   S0: bit-reversal load & cast x (Q3.9 -> Q5.7) (imag=0)
//   S1: butterflies distance=1 (no twiddles, Q5.7)
//   S2: butterflies distance=2 (twiddles W^0 and W^2) (product rounds back to Q5.7)
//   S3: butterflies distance=4 (twiddles W^0..W^3) (product rounds back to Q5.7)
// Output registered (Q5.7)

module fft8_real_q #(
  // Bit widths (total bits)
  parameter N = 8,
  parameter W_X      = 12,  // T.x total bits (Q3.9)
  parameter F_X      = 9,   // T.x frac bits
  parameter W_W      = 12,  // T.W total bits (Q2.10)
  parameter F_W      = 10,  // T.W frac bits
  parameter W_STAGE  = 12,  // T.stage total bits (Q5.7)
  parameter F_STAGE  = 7    // T.stage frac bits
)(
  input  wire                 clk,
  input  wire                 rst_n,
  input  wire                 in_valid,

  // 8 real inputs, Q3.9 (12-bit signed, 9 fractional)
  input  reg signed [W_X-1:0] x[0:N-1],
  
  output reg                  out_valid,

  // 8 complex outputs, each Re/Im Q5.7 (12-bit signed, 7 fractional)
  output reg signed [W_STAGE-1:0] X_re[0:N-1], 
  output reg signed [W_STAGE-1:0] X_im[0:N-1]
  
);

  // -------------------------
  // Helper: round-to-nearest when downshifting fractional bits
  // Rounds half away from zero (nearest, ties away from zero).
  // frac_in = total fractional bits of input value passed to this helper
  // We will call round_cast_stage(ext, frac_in) and it will right-shift to F_STAGE.
  function automatic signed [W_STAGE-1:0]
    round_cast_stage;
    input signed [W_STAGE+16:0] in_val; // wide enough accumulator
    input integer               frac_in;
    integer shift;
    reg signed [W_STAGE+16:0] adj;
  begin
    shift = frac_in - F_STAGE; // how many bits to drop
    if (shift <=0) begin
      // no downscale; left shift if needed (not used in our flow)
      round_cast_stage = in_val <<< (-shift);
    end else begin
      // rounding: add/subtract 0.5 LSB then arithmetic right shift
      if (in_val >= 0)
        adj = in_val + ({{(W_STAGE+16-1){1'b0}}, 1'b1} <<< (shift-1));
      else
        adj = in_val - ({{(W_STAGE+16-1){1'b0}}, 1'b1} <<< (shift-1));
      round_cast_stage = adj >>> shift; // arithmetic shift keeps sign
    end
  end
  endfunction

  // -------------------------
  // Cast from Q3.9 (T.x) to Q5.7 (T.stage)
  function automatic signed [W_STAGE-1:0]
    cast_x_to_stage;
    input signed [W_X-1:0] xin;
    reg signed [W_STAGE+16:0] ext;
  begin
    // sign-extend xin to wide temp
    ext = $signed(xin);
    // xin has frac = F_X (9); we want frac = F_STAGE (7)
    // round_cast_stage will perform rounding from 9 -> 7
    cast_x_to_stage = round_cast_stage(ext, F_X);
  end
  endfunction

  // Multiply (Q5.7) * (Q2.10) -> fractional bits = 7 + 10 = 17
  // Then round back to Q5.7 (drop 10 fractional bits with rounding)
  /*function automatic signed [W_STAGE-1:0]
    mult_twiddle_to_stage;
    input signed [W_STAGE-1:0] a; // Q5.7
    input signed [W_W-1:0]     b; // Q2.10
    reg   signed [W_STAGE+W_W-1:0] prod; // full product (24 bits)
    reg   signed [W_STAGE+W_W+8:0] ext;
  begin
    prod = a * b; // fractional = 7 + 10 = 17
    ext  = prod;
    mult_twiddle_to_stage = round_cast_stage(ext, (F_STAGE + F_W)); // round 17 -> 7
  end
  endfunction */

  // Complex multiply: (ar + j ai) * (wr + j wi)
  // Inputs: ar,ai in Q5.7; wr,wi in Q2.10
  // Outputs: pr,pi in Q5.7 after rounding
  task automatic cmul_w_to_stage;
    input  signed [W_STAGE-1:0] ar, ai; // Q5.7
    input  signed [W_W-1:0]     wr, wi; // Q2.10
    output signed [W_STAGE-1:0] pr, pi; // Q5.7
    reg signed [W_STAGE+W_W-1:0] ar_wr, ai_wi, ar_wi, ai_wr;
    reg signed [W_STAGE+W_W+8:0] acc_r, acc_i;
  begin
    ar_wr = ar * wr;  // frac 17
    ai_wi = ai * wi;  // frac 17
    ar_wi = ar * wi;  // frac 17
    ai_wr = ai * wr;  // frac 17

    acc_r = ar_wr - ai_wi; // Re (frac 17)
    acc_i = ar_wi + ai_wr; // Im (frac 17)

    // round 17 -> 7 fractional bits
    pr = round_cast_stage(acc_r, F_STAGE + F_W);
    pi = round_cast_stage(acc_i, F_STAGE + F_W);
  end
  endtask

  // -------------------------
  // Twiddle constants (Q2.10)
  // scaled by 2^10
  localparam signed [W_W-1:0] W0_RE =  12'sd1024; //  1.0 * 2^10
  localparam signed [W_W-1:0] W0_IM =  12'sd0;

  localparam signed [W_W-1:0] W1_RE =  12'sd724;  //  0.70710678 * 2^10
  localparam signed [W_W-1:0] W1_IM = -12'sd724;  // -0.70710678 * 2^10

  localparam signed [W_W-1:0] W2_RE =  12'sd0;
  localparam signed [W_W-1:0] W2_IM = -12'sd1024; // -1.0 * 2^10

  localparam signed [W_W-1:0] W3_RE = -12'sd724;
  localparam signed [W_W-1:0] W3_IM = -12'sd724;

  // -------------------------
  // S0: Bit-reversal load into stage-precision complex buffer (Q5.7)
  // Bit-reversed order for N=8: [0,4,2,6,1,5,3,7]
  reg signed [W_STAGE-1:0] s0_re [0:7];
  reg signed [W_STAGE-1:0] s0_im [0:7];
  reg                      v0;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      v0 <= 1'b0;
    end else begin
      v0 <= in_valid;

      // imag = 0, cast Q3.9 -> Q5.7 with rounding (9 -> 7 frac)
      s0_re[0] <= cast_x_to_stage(x[0]); s0_im[0] <= 'sd0; // index 0 (bit-rev)
      s0_re[1] <= cast_x_to_stage(x[4]); s0_im[1] <= 'sd0; // index 4
      s0_re[2] <= cast_x_to_stage(x[2]); s0_im[2] <= 'sd0; // index 2
      s0_re[3] <= cast_x_to_stage(x[6]); s0_im[3] <= 'sd0; // index 6
      s0_re[4] <= cast_x_to_stage(x[1]); s0_im[4] <= 'sd0; // index 1
      s0_re[5] <= cast_x_to_stage(x[5]); s0_im[5] <= 'sd0; // index 5
      s0_re[6] <= cast_x_to_stage(x[3]); s0_im[6] <= 'sd0; // index 3
      s0_re[7] <= cast_x_to_stage(x[7]); s0_im[7] <= 'sd0; // index 7
    end
  end

  // -------------------------
  // S1: distance=1 butterflies (no twiddle), arithmetic done in Q5.7
  reg signed [W_STAGE-1:0] s1_re [0:7];
  reg signed [W_STAGE-1:0] s1_im [0:7];
  reg                      v1;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      v1 <= 1'b0;
    end else begin
      v1 <= v0;

      // (0,1), (2,3), (4,5), (6,7)  -- sums/diffs in Q5.7 (no extra scaling needed)
      s1_re[0] <= s0_re[0] + s0_re[1];
      s1_im[0] <= s0_im[0] + s0_im[1];
      s1_re[1] <= s0_re[0] - s0_re[1];
      s1_im[1] <= s0_im[0] - s0_im[1];

      s1_re[2] <= s0_re[2] + s0_re[3];
      s1_im[2] <= s0_im[2] + s0_im[3];
      s1_re[3] <= s0_re[2] - s0_re[3];
      s1_im[3] <= s0_im[2] - s0_im[3];

      s1_re[4] <= s0_re[4] + s0_re[5];
      s1_im[4] <= s0_im[4] + s0_im[5];
      s1_re[5] <= s0_re[4] - s0_re[5];
      s1_im[5] <= s0_im[4] - s0_im[5];

      s1_re[6] <= s0_re[6] + s0_re[7];
      s1_im[6] <= s0_im[6] + s0_im[7];
      s1_re[7] <= s0_re[6] - s0_re[7];
      s1_im[7] <= s0_im[6] - s0_im[7];
    end
  end

  // -------------------------
  // S2: distance=2 butterflies
  // Groups of 4: (0,2) with W^0, (1,3) with W^2; (4,6) with W^0, (5,7) with W^2
  reg signed [W_STAGE-1:0] s2_re [0:7];
  reg signed [W_STAGE-1:0] s2_im [0:7];
  reg                      v2;

  // temp buffers for complex products (already in Q5.7)
  reg signed [W_STAGE-1:0] v02_re, v02_im;
  reg signed [W_STAGE-1:0] v13_re, v13_im;
  reg signed [W_STAGE-1:0] v46_re, v46_im;
  reg signed [W_STAGE-1:0] v57_re, v57_im;

  always @(*) begin
    // multiply and round back to Q5.7
    cmul_w_to_stage(s1_re[2], s1_im[2], W0_RE, W0_IM, v02_re, v02_im); // W^0 = 1
    cmul_w_to_stage(s1_re[3], s1_im[3], W2_RE, W2_IM, v13_re, v13_im); // W^2 = -j
    cmul_w_to_stage(s1_re[6], s1_im[6], W0_RE, W0_IM, v46_re, v46_im); // W^0 = 1
    cmul_w_to_stage(s1_re[7], s1_im[7], W2_RE, W2_IM, v57_re, v57_im); // W^2 = -j
  end

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      v2 <= 1'b0;
    end else begin
      v2 <= v1;

      // Butterfly combine (results stay in Q5.7)
      s2_re[0] <= s1_re[0] + v02_re;  s2_im[0] <= s1_im[0] + v02_im;
      s2_re[2] <= s1_re[0] - v02_re;  s2_im[2] <= s1_im[0] - v02_im;

      s2_re[1] <= s1_re[1] + v13_re;  s2_im[1] <= s1_im[1] + v13_im;
      s2_re[3] <= s1_re[1] - v13_re;  s2_im[3] <= s1_im[1] - v13_im;

      s2_re[4] <= s1_re[4] + v46_re;  s2_im[4] <= s1_im[4] + v46_im;
      s2_re[6] <= s1_re[4] - v46_re;  s2_im[6] <= s1_im[4] - v46_im;

      s2_re[5] <= s1_re[5] + v57_re;  s2_im[5] <= s1_im[5] + v57_im;
      s2_re[7] <= s1_re[5] - v57_re;  s2_im[7] <= s1_im[5] - v57_im;
    end
  end

  // -------------------------
  // S3: distance=4 butterflies
  // Pairs: (0,4)*W^0, (1,5)*W^1, (2,6)*W^2, (3,7)*W^3
  reg signed [W_STAGE-1:0] s3_re [0:7];
  reg signed [W_STAGE-1:0] s3_im [0:7];
  reg                      v3;

  reg signed [W_STAGE-1:0] v04_re, v04_im;
  reg signed [W_STAGE-1:0] v15_re, v15_im;
  reg signed [W_STAGE-1:0] v26_re, v26_im;
  reg signed [W_STAGE-1:0] v37_re, v37_im;

  always @(*) begin
    cmul_w_to_stage(s2_re[4], s2_im[4], W0_RE, W0_IM, v04_re, v04_im); // W^0
    cmul_w_to_stage(s2_re[5], s2_im[5], W1_RE, W1_IM, v15_re, v15_im); // W^1
    cmul_w_to_stage(s2_re[6], s2_im[6], W2_RE, W2_IM, v26_re, v26_im); // W^2
    cmul_w_to_stage(s2_re[7], s2_im[7], W3_RE, W3_IM, v37_re, v37_im); // W^3
  end

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      v3 <= 1'b0;
    end else begin
      v3 <= v2;

      s3_re[0] <= s2_re[0] + v04_re;  s3_im[0] <= s2_im[0] + v04_im;
      s3_re[4] <= s2_re[0] - v04_re;  s3_im[4] <= s2_im[0] - v04_im;

      s3_re[1] <= s2_re[1] + v15_re;  s3_im[1] <= s2_im[1] + v15_im;
      s3_re[5] <= s2_re[1] - v15_re;  s3_im[5] <= s2_im[1] - v15_im;

      s3_re[2] <= s2_re[2] + v26_re;  s3_im[2] <= s2_im[2] + v26_im;
      s3_re[6] <= s2_re[2] - v26_re;  s3_im[6] <= s2_im[2] - v26_im;

      s3_re[3] <= s2_re[3] + v37_re;  s3_im[3] <= s2_im[3] + v37_im;
      s3_re[7] <= s2_re[3] - v37_re;  s3_im[7] <= s2_im[3] - v37_im;
    end
  end

  // -------------------------
  // Output register (Q5.7), order matches MATLAB final X(1..8)
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      out_valid <= 1'b0;
      {X_re[0],X_im[0],X_re[1],X_im[1],X_re[2],X_im[2],X_re[3],X_im[3],
       X_re[4],X_im[4],X_re[5],X_im[5],X_re[6],X_im[6],X_re[7],X_im[7]} <= '0;
    end else begin
      out_valid <= v3;

      X_re[0] <= s3_re[0]; X_im[0] <= s3_im[0];
      X_re[1] <= s3_re[1]; X_im[1] <= s3_im[1];
      X_re[2] <= s3_re[2]; X_im[2] <= s3_im[2];
      X_re[3] <= s3_re[3]; X_im[3] <= s3_im[3];
      X_re[4] <= s3_re[4]; X_im[4] <= s3_im[4];
      X_re[5] <= s3_re[5]; X_im[5] <= s3_im[5];
      X_re[6] <= s3_re[6]; X_im[6] <= s3_im[6];
      X_re[7] <= s3_re[7]; X_im[7] <= s3_im[7];
    end
  end

endmodule