// Copyright (c) 2026 ETH Zurich and University of Bologna.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

// Shared control-state types for fft_core helper modules.
package fft_ctrl_pkg;

  typedef enum logic [1:0] {
    FftStateIdle,
    FftStateLoad,
    FftStateCompute,
    FftStateUnload
  } fft_state_e;

  typedef enum int unsigned {
    FftScaleNone      = 0,
    FftScaleEachStage = 1
  } fft_scale_e;

  typedef struct packed {
    logic [3:0] rsvd1;       // [31:28]
    logic       bit_reverse; // [27]
    logic [1:0] scaling;     // [26:25]
    logic       inverse;     // [24]
    logic [7:0] data_width;  // [23:16]
    logic [3:0] rsvd2;       // [15:12]
    logic [3:0] log2_length; // [11:8]
    logic [7:0] length;      // [7:0]
  } fft_config_reg_t;

  function automatic bit fft_length_supported(input int unsigned fft_length);
    return (fft_length == 2) || (fft_length == 4) || (fft_length == 8) || (fft_length == 16);
  endfunction

endpackage
