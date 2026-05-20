// Copyright (c) 2026 ETH Zurich and University of Bologna.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0
//
// Authors:
// - Flavian Kaufmann
// - Thanu Kanagalingam

// Memory-mapped FFT accelerator for the Croc user domain.
//
// Register map, byte offsets relative to the accelerator base address:
//   0x00 CTRL      bit 0: START, write-only, self-clearing
//   0x04 STATUS    bit 0: BUSY, bit 1: DONE, bit 2: ERROR
//                  write 1 to DONE or ERROR bit to clear (write-one-to-clear)
//   0x08 SRC_ADDR  source address of FftLength packed complex input samples
//   0x0C DST_ADDR  destination address for FftLength packed complex output samples
//   0x10 IRQ_CTRL  bit 0: enable completion interrupt while DONE is set
//   0x14 CONFIG    read-only build configuration
//   0x18 CYCLES    read-only cycle count of the previous run
//
// DONE is sticky: a new START clears it, transfer completion sets it, and
// software may clear it via STATUS write-one-to-clear.
//
// Sample format is one 32-bit word per complex sample:
//   sample[31:16] = signed real component
//   sample[15:0]  = signed imaginary component

module fft_obi
  import croc_pkg::*;
  import fft_ctrl_pkg::*;
#(
  parameter int unsigned FftLength     = 16,
  parameter int unsigned DataWidth     = 16,
  parameter int unsigned ScalingMode   = fft_ctrl_pkg::FftScaleEachStage,
  parameter bit          Inverse       = 1'b0,
  parameter bit          UseRounding   = 1'b0,
  parameter bit          UseSaturation = 1'b0
) (
  input  logic clk_i,
  input  logic rst_ni,

  input  sbr_obi_req_t obi_sbr_req_i,
  output sbr_obi_rsp_t obi_sbr_rsp_o,

  output mgr_obi_req_t obi_mgr_req_o,
  input  mgr_obi_rsp_t obi_mgr_rsp_i,

  output logic irq_o
);

  localparam int unsigned SampleWidth = 2 * DataWidth;

  // Read-only CONFIG register value, packed from compile-time parameters.
  fft_config_reg_t config_value;
  assign config_value = '{
    rsvd1:       4'h0,
    bit_reverse: 1'b1,
    scaling:     2'(ScalingMode),
    inverse:     Inverse,
    data_width:  8'(DataWidth),
    rsvd2:       4'h0,
    log2_length: 4'($clog2(FftLength)),
    length:      8'(FftLength)
  };

  // Internal wires between submodules
  logic [31:0] src_addr, dst_addr;
  logic        irq_en;
  logic        ctrl_start_write, status_done_clear, status_error_clear;
  logic        busy, done, error;
  logic [31:0] last_cycles;

  logic                   start_pulse;
  logic                   fft_sample_valid;
  logic [SampleWidth-1:0] fft_sample;
  logic                   fft_sample_ready;
  logic                   fft_result_valid;
  logic                   fft_result_ready;
  logic [SampleWidth-1:0] fft_result;

  assign irq_o = irq_en & done;

  // ---------------------------------------------------------------------------
  // Register file: OBI subordinate interface + config/status registers
  // ---------------------------------------------------------------------------

  fft_obi_regs i_regs (
    .clk_i,
    .rst_ni,
    .obi_sbr_req_i,
    .obi_sbr_rsp_o,
    .src_addr_o          ( src_addr          ),
    .dst_addr_o          ( dst_addr          ),
    .irq_en_o            ( irq_en            ),
    .ctrl_start_write_o   ( ctrl_start_write   ),
    .status_done_clear_o  ( status_done_clear  ),
    .status_error_clear_o ( status_error_clear ),
    .busy_i               ( busy               ),
    .done_i               ( done               ),
    .error_i              ( error              ),
    .last_cycles_i        ( last_cycles        ),
    .config_value_i       ( config_value       )
  );

  // ---------------------------------------------------------------------------
  // Transfer controller: FSM, DMA, fft_core handshakes
  // ---------------------------------------------------------------------------

  fft_obi_ctrl #(
    .FftLength ( FftLength ),
    .DataWidth ( DataWidth )
  ) i_ctrl (
    .clk_i,
    .rst_ni,
    .ctrl_start_write_i   ( ctrl_start_write   ),
    .status_done_clear_i  ( status_done_clear  ),
    .status_error_clear_i ( status_error_clear ),
    .src_addr_i           ( src_addr           ),
    .dst_addr_i           ( dst_addr           ),
    .obi_mgr_req_o,
    .obi_mgr_rsp_i,
    .start_pulse_o        ( start_pulse        ),
    .fft_sample_valid_o   ( fft_sample_valid   ),
    .fft_sample_o         ( fft_sample         ),
    .fft_sample_ready_i   ( fft_sample_ready   ),
    .fft_result_valid_i   ( fft_result_valid   ),
    .fft_result_ready_o   ( fft_result_ready   ),
    .fft_result_i         ( fft_result         ),
    .busy_o               ( busy               ),
    .done_o               ( done               ),
    .error_o              ( error              ),
    .last_cycles_o        ( last_cycles        )
  );

  // ---------------------------------------------------------------------------
  // FFT compute core
  // ---------------------------------------------------------------------------

  fft_core #(
    .FftLength       ( FftLength     ),
    .DataWidth       ( DataWidth     ),
    .TwiddleWidth    ( 16            ),
    .Inverse         ( Inverse       ),
    .ScalingMode     ( ScalingMode   ),
    .BitReverseInput ( 1'b1          ),
    .UseRounding     ( UseRounding   ),
    .UseSaturation   ( UseSaturation )
  ) i_fft_core (
    .clk_i,
    .rst_ni,
    .start_i        ( start_pulse       ),
    .sample_valid_i ( fft_sample_valid  ),
    .sample_ready_o ( fft_sample_ready  ),
    .sample_i       ( fft_sample        ),
    .result_valid_o ( fft_result_valid  ),
    .result_ready_i ( fft_result_ready  ),
    .result_o       ( fft_result        )
  );

`ifndef SYNTHESIS
  initial begin
    assert (fft_length_supported(FftLength))
      else $fatal(1, "fft_obi supports FftLength in {2,4,8,16}");
    assert (DataWidth == 16)
      else $fatal(1, "fft_obi currently expects DataWidth=16");
    assert ((ScalingMode == FftScaleNone) || (ScalingMode == FftScaleEachStage))
      else $fatal(1, "fft_obi supports scaling modes 0=none and 1=each-stage");
  end
`endif

endmodule
