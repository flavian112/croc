// Copyright (c) 2026 ETH Zurich and University of Bologna.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

// Counter/control register next-value helper for fft_core.
module fft_counter_ctrl
  import fft_ctrl_pkg::*;
#(
  parameter int unsigned FftLength = 16
) (
  input  fft_state_e                          state_i,
  input  logic                               accept_sample_i,
  input  logic                               accept_result_i,
  input  logic                               last_butterfly_in_group_i,
  input  logic                               last_group_in_stage_i,
  input  logic [$clog2(FftLength):0]         span_i,

  input  logic [$clog2(FftLength):0]         load_count_i,
  input  logic [$clog2(FftLength):0]         unload_count_i,
  input  logic [$clog2(FftLength)-1:0]       stage_i,
  input  logic [$clog2(FftLength):0]         group_base_i,
  input  logic [$clog2(FftLength):0]         butterfly_index_i,

  output logic [$clog2(FftLength):0]         load_count_o,
  output logic [$clog2(FftLength):0]         unload_count_o,
  output logic [$clog2(FftLength)-1:0]       stage_o,
  output logic [$clog2(FftLength):0]         group_base_o,
  output logic [$clog2(FftLength):0]         butterfly_index_o
);

  always_comb begin
    load_count_o      = load_count_i;
    unload_count_o    = unload_count_i;
    stage_o           = stage_i;
    group_base_o      = group_base_i;
    butterfly_index_o = butterfly_index_i;

    unique case (state_i)
      FftStateIdle: begin
        load_count_o      = '0;
        unload_count_o    = '0;
        stage_o           = '0;
        group_base_o      = '0;
        butterfly_index_o = '0;
      end

      FftStateLoad: begin
        if (accept_sample_i) begin
          load_count_o = load_count_i + 1'b1;
        end
      end

      FftStateCompute: begin
        if (last_butterfly_in_group_i) begin
          butterfly_index_o = '0;
          if (last_group_in_stage_i) begin
            group_base_o = '0;
            stage_o      = stage_i + 1'b1;
          end else begin
            group_base_o = group_base_i + span_i;
          end
        end else begin
          butterfly_index_o = butterfly_index_i + 1'b1;
        end
      end

      FftStateUnload: begin
        if (accept_result_i) begin
          unload_count_o = unload_count_i + 1'b1;
        end
      end

      default: begin
        load_count_o      = '0;
        unload_count_o    = '0;
        stage_o           = '0;
        group_base_o      = '0;
        butterfly_index_o = '0;
      end
    endcase
  end

`ifndef SYNTHESIS
  initial begin
    assert (fft_length_supported(FftLength))
      else $fatal(1, "fft_counter_ctrl supports FftLength in {2,4,8,16}");
  end
`endif

endmodule
