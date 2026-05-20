// Copyright (c) 2026 ETH Zurich and University of Bologna.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

// Local in-place FFT sample memory with load/compute/unload access paths.
module fft_sample_mem #(
  parameter int unsigned FftLength = 16,
  parameter int unsigned DataWidth = 16
) (
  input  logic                       clk_i,

  input  logic                       accept_sample_i,
  input  logic [$clog2(FftLength)-1:0] load_addr_i,
  input  logic [2*DataWidth-1:0]     sample_i,

  input  logic                       compute_en_i,
  input  logic [$clog2(FftLength)-1:0] lower_addr_i,
  input  logic [$clog2(FftLength)-1:0] upper_addr_i,
  input  logic signed [DataWidth-1:0] next_lower_real_i,
  input  logic signed [DataWidth-1:0] next_lower_imag_i,
  input  logic signed [DataWidth-1:0] next_upper_real_i,
  input  logic signed [DataWidth-1:0] next_upper_imag_i,

  input  logic [$clog2(FftLength)-1:0] unload_addr_i,

  output logic signed [DataWidth-1:0] lower_real_o,
  output logic signed [DataWidth-1:0] lower_imag_o,
  output logic signed [DataWidth-1:0] upper_real_o,
  output logic signed [DataWidth-1:0] upper_imag_o,
  output logic [2*DataWidth-1:0]      result_o
);

  typedef logic signed [DataWidth-1:0] data_t;

  data_t real_mem_q [FftLength];
  data_t imag_mem_q [FftLength];

  assign lower_real_o = real_mem_q[lower_addr_i];
  assign lower_imag_o = imag_mem_q[lower_addr_i];
  assign upper_real_o = real_mem_q[upper_addr_i];
  assign upper_imag_o = imag_mem_q[upper_addr_i];

  assign result_o = {
    real_mem_q[unload_addr_i],
    imag_mem_q[unload_addr_i]
  };

  // Memory is intentionally not reset. Every location is overwritten during
  // load before it is read by compute.
  always_ff @(posedge clk_i) begin
    if (accept_sample_i) begin
      real_mem_q[load_addr_i] <= data_t'(sample_i[2*DataWidth-1:DataWidth]);
      imag_mem_q[load_addr_i] <= data_t'(sample_i[DataWidth-1:0]);
    end else if (compute_en_i) begin
      real_mem_q[lower_addr_i] <= next_lower_real_i;
      imag_mem_q[lower_addr_i] <= next_lower_imag_i;
      real_mem_q[upper_addr_i] <= next_upper_real_i;
      imag_mem_q[upper_addr_i] <= next_upper_imag_i;
    end
  end

`ifndef SYNTHESIS
  initial begin
    assert (fft_ctrl_pkg::fft_length_supported(FftLength))
      else $fatal(1, "fft_sample_mem supports FftLength in {2,4,8,16}");
  end

  // half_span >= 1 (= 2^stage) guarantees lower != upper; assert it explicitly.
  property p_no_write_conflict;
    @(posedge clk_i) compute_en_i |-> lower_addr_i != upper_addr_i;
  endproperty
  assert property (p_no_write_conflict)
    else $error("fft_sample_mem: lower_addr==%0d == upper_addr during compute", lower_addr_i);
`endif

endmodule
