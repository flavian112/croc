// Copyright (c) 2026 ETH Zurich and University of Bologna.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

// One radix-2 complex butterfly with configurable scaling/rounding/saturation.
module fft_butterfly
  import fft_ctrl_pkg::*;
#(
  parameter int unsigned DataWidth     = 16,
  parameter int unsigned TwiddleWidth  = 16,
  parameter bit          Inverse       = 1'b0,
  parameter int unsigned ScalingMode   = FftScaleEachStage,
  parameter bit          UseRounding   = 1'b0,
  parameter bit          UseSaturation = 1'b0
) (
  input  logic signed [DataWidth-1:0]        lower_real_i,
  input  logic signed [DataWidth-1:0]        lower_imag_i,
  input  logic signed [DataWidth-1:0]        upper_real_i,
  input  logic signed [DataWidth-1:0]        upper_imag_i,
  input  logic signed [TwiddleWidth-1:0]     twiddle_real_i,
  input  logic signed [TwiddleWidth-1:0]     twiddle_imag_i,

  output logic signed [DataWidth-1:0]        next_lower_real_o,
  output logic signed [DataWidth-1:0]        next_lower_imag_o,
  output logic signed [DataWidth-1:0]        next_upper_real_o,
  output logic signed [DataWidth-1:0]        next_upper_imag_o
);

  logic signed [DataWidth+TwiddleWidth:0] product_real;
  logic signed [DataWidth+TwiddleWidth:0] product_imag;
  logic signed [DataWidth:0]              sum_real;
  logic signed [DataWidth:0]              sum_imag;
  logic signed [DataWidth:0]              diff_real;
  logic signed [DataWidth:0]              diff_imag;

  function automatic logic signed [DataWidth-1:0] narrow(input logic signed [DataWidth:0] value);
    narrow = value[DataWidth-1:0];
  endfunction

  function automatic logic signed [DataWidth-1:0] saturate(input logic signed [DataWidth:0] value);
    if (value[DataWidth] != value[DataWidth-1]) begin
      if (value[DataWidth-1]) begin
        saturate = {1'b1, {(DataWidth-1){1'b0}}};
      end else begin
        saturate = {1'b0, {(DataWidth-1){1'b1}}};
      end
    end else begin
      saturate = value[DataWidth-1:0];
    end
  endfunction

  generate
    if (Inverse) begin : gen_inverse_twiddle_multiply
      assign product_real = (($signed(twiddle_real_i) * $signed(upper_real_i))
                           - ($signed(twiddle_imag_i) * $signed(upper_imag_i))) >>> (TwiddleWidth - 1);
      assign product_imag = (($signed(twiddle_real_i) * $signed(upper_imag_i))
                           + ($signed(twiddle_imag_i) * $signed(upper_real_i))) >>> (TwiddleWidth - 1);
    end else begin : gen_forward_twiddle_multiply
      assign product_real = (($signed(twiddle_real_i) * $signed(upper_real_i))
                           + ($signed(twiddle_imag_i) * $signed(upper_imag_i))) >>> (TwiddleWidth - 1);
      assign product_imag = (($signed(twiddle_real_i) * $signed(upper_imag_i))
                           - ($signed(twiddle_imag_i) * $signed(upper_real_i))) >>> (TwiddleWidth - 1);
    end
  endgenerate

  assign sum_real  = $signed({lower_real_i[DataWidth-1], lower_real_i}) + $signed(product_real[DataWidth:0]);
  assign sum_imag  = $signed({lower_imag_i[DataWidth-1], lower_imag_i}) + $signed(product_imag[DataWidth:0]);
  assign diff_real = $signed({lower_real_i[DataWidth-1], lower_real_i}) - $signed(product_real[DataWidth:0]);
  assign diff_imag = $signed({lower_imag_i[DataWidth-1], lower_imag_i}) - $signed(product_imag[DataWidth:0]);

  generate
    if (ScalingMode == FftScaleEachStage) begin : gen_scaled_butterfly
      if (UseRounding) begin : gen_rounded_butterfly
        if (UseSaturation) begin : gen_rounded_saturated_butterfly
          assign next_lower_real_o = saturate((sum_real + 1) >>> 1);
          assign next_lower_imag_o = saturate((sum_imag + 1) >>> 1);
          assign next_upper_real_o = saturate((diff_real + 1) >>> 1);
          assign next_upper_imag_o = saturate((diff_imag + 1) >>> 1);
        end else begin : gen_rounded_truncated_butterfly
          assign next_lower_real_o = narrow((sum_real + 1) >>> 1);
          assign next_lower_imag_o = narrow((sum_imag + 1) >>> 1);
          assign next_upper_real_o = narrow((diff_real + 1) >>> 1);
          assign next_upper_imag_o = narrow((diff_imag + 1) >>> 1);
        end
      end else begin : gen_truncated_butterfly
        if (UseSaturation) begin : gen_truncated_saturated_butterfly
          assign next_lower_real_o = saturate(sum_real >>> 1);
          assign next_lower_imag_o = saturate(sum_imag >>> 1);
          assign next_upper_real_o = saturate(diff_real >>> 1);
          assign next_upper_imag_o = saturate(diff_imag >>> 1);
        end else begin : gen_truncated_wrapped_butterfly
          assign next_lower_real_o = narrow(sum_real >>> 1);
          assign next_lower_imag_o = narrow(sum_imag >>> 1);
          assign next_upper_real_o = narrow(diff_real >>> 1);
          assign next_upper_imag_o = narrow(diff_imag >>> 1);
        end
      end
    end else if (ScalingMode == FftScaleNone) begin : gen_unscaled_butterfly
      if (UseSaturation) begin : gen_unscaled_saturated_butterfly
        assign next_lower_real_o = saturate(sum_real);
        assign next_lower_imag_o = saturate(sum_imag);
        assign next_upper_real_o = saturate(diff_real);
        assign next_upper_imag_o = saturate(diff_imag);
      end else begin : gen_unscaled_wrapped_butterfly
        assign next_lower_real_o = narrow(sum_real);
        assign next_lower_imag_o = narrow(sum_imag);
        assign next_upper_real_o = narrow(diff_real);
        assign next_upper_imag_o = narrow(diff_imag);
      end
    end else begin : gen_invalid_scaling_mode
      assign next_lower_real_o = '0;
      assign next_lower_imag_o = '0;
      assign next_upper_real_o = '0;
      assign next_upper_imag_o = '0;
    end
  endgenerate

`ifndef SYNTHESIS
  initial begin
    assert (DataWidth == 16)
      else $fatal(1, "fft_butterfly currently expects DataWidth=16");
    assert (TwiddleWidth == 16)
      else $fatal(1, "fft_butterfly currently expects TwiddleWidth=16");
    assert ((ScalingMode == FftScaleNone) ||
            (ScalingMode == FftScaleEachStage))
      else $fatal(1, "fft_butterfly supports scaling modes 0=none and 1=each-stage");
  end
`endif

endmodule
