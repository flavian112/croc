// Copyright (c) 2026 ETH Zurich and University of Bologna.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

// Address and loop-boundary helper for fft_core compute/load/unload phases.
module fft_addr_gen #(
  parameter int unsigned FftLength = 16
) (
  input  logic                              bit_reverse_input_i,
  input  logic [$clog2(FftLength):0]        load_count_i,
  input  logic [$clog2(FftLength)-1:0]      stage_i,
  input  logic [$clog2(FftLength):0]        group_base_i,
  input  logic [$clog2(FftLength):0]        butterfly_index_i,
  input  logic [$clog2(FftLength):0]        unload_count_i,

  output logic [$clog2(FftLength)-1:0]      load_addr_o,
  output logic [$clog2(FftLength):0]        half_span_o,
  output logic [$clog2(FftLength):0]        span_o,
  output logic [$clog2(FftLength):0]        lower_addr_o,
  output logic [$clog2(FftLength):0]        upper_addr_o,
  output logic [3:0]                        twiddle_index_o,

  output logic                              last_butterfly_in_group_o,
  output logic                              last_group_in_stage_o,
  output logic                              last_stage_o,
  output logic                              last_unload_o
);

  localparam int unsigned IndexWidth = $clog2(FftLength);

  function automatic logic [IndexWidth-1:0] bit_reverse(input logic [IndexWidth-1:0] value);
    for (int index = 0; index < IndexWidth; index++) begin
      bit_reverse[index] = value[IndexWidth-1-index];
    end
  endfunction

  assign load_addr_o = bit_reverse_input_i ? bit_reverse(load_count_i[IndexWidth-1:0])
                                           : load_count_i[IndexWidth-1:0];

  assign half_span_o  = {{IndexWidth{1'b0}}, 1'b1} << stage_i;
  assign span_o       = half_span_o << 1;
  assign lower_addr_o = group_base_i + butterfly_index_i;
  assign upper_addr_o = lower_addr_o + half_span_o;

  // The LUT holds twiddles for a 16-point FFT (W_N^k for k=0..7, stride 1).
  // For a length-N sub-FFT at stage s, the effective twiddle stride is N/2
  // divided by 2^s = 2^(log2(N)-1-s) = 2^(3-s) (for N=16, IndexWidth=4).
  // Multiplying butterfly_index by that stride selects the correct LUT entry,
  // so the same 16-entry LUT covers all supported lengths {2,4,8,16}.
  assign twiddle_index_o = butterfly_index_i[3:0] << (4'd3 - {1'b0, stage_i});

  assign last_butterfly_in_group_o = butterfly_index_i == (half_span_o - 1);
  assign last_group_in_stage_o     = group_base_i == (FftLength - span_o);
  assign last_stage_o              = stage_i == (IndexWidth - 1);
  assign last_unload_o             = unload_count_i == (FftLength - 1);

`ifndef SYNTHESIS
  initial begin
    assert (fft_ctrl_pkg::fft_length_supported(FftLength))
      else $fatal(1, "fft_addr_gen supports FftLength in {2,4,8,16}");
  end
`endif

endmodule
