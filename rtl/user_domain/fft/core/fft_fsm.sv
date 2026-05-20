// Copyright (c) 2026 ETH Zurich and University of Bologna.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

// Next-state logic helper for fft_core.
module fft_fsm
  import fft_ctrl_pkg::*;
(
  input  fft_state_e state_i,
  input  logic       start_i,
  input  logic       last_load_i,
  input  logic       last_compute_i,
  input  logic       unload_done_i,
  output fft_state_e state_o
);

  always_comb begin
    state_o = state_i;

    unique case (state_i)
      FftStateIdle:    if (start_i) state_o = FftStateLoad;
      FftStateLoad:    if (last_load_i) state_o = FftStateCompute;
      FftStateCompute: if (last_compute_i) state_o = FftStateUnload;
      FftStateUnload:  if (unload_done_i) state_o = FftStateIdle;
      default:         state_o = FftStateIdle;
    endcase
  end

endmodule
