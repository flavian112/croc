// Copyright (c) 2026 ETH Zurich and University of Bologna.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

// 16-point sine/cosine twiddle lookup table used by fft_core.
module fft_twiddle_lut_16 #(
  parameter int unsigned TwiddleWidth = 16
) (
  input  logic [3:0]                         index_i,
  output logic signed [TwiddleWidth-1:0]     cos_o,
  output logic signed [TwiddleWidth-1:0]     sin_o
);

  always_comb begin
    unique case (index_i)
      4'd0: begin
        cos_o = 16'sd32767;
        sin_o = 16'sd0;
      end
      4'd1: begin
        cos_o = 16'sd30274;
        sin_o = 16'sd12540;
      end
      4'd2: begin
        cos_o = 16'sd23170;
        sin_o = 16'sd23170;
      end
      4'd3: begin
        cos_o = 16'sd12540;
        sin_o = 16'sd30274;
      end
      4'd4: begin
        cos_o = 16'sd0;
        sin_o = 16'sd32767;
      end
      4'd5: begin
        cos_o = -16'sd12540;
        sin_o = 16'sd30274;
      end
      4'd6: begin
        cos_o = -16'sd23170;
        sin_o = 16'sd23170;
      end
      4'd7: begin
        cos_o = -16'sd30274;
        sin_o = 16'sd12540;
      end
      default: begin
        cos_o = '0;
        sin_o = '0;
      end
    endcase
  end

`ifndef SYNTHESIS
  initial begin
    assert (TwiddleWidth == 16)
      else $fatal(1, "fft_twiddle_lut_16 currently expects TwiddleWidth=16");
  end
`endif

endmodule
