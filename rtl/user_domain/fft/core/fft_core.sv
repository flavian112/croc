// Copyright (c) 2026 ETH Zurich and University of Bologna.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0
//
// Authors:
// - Flavian Kaufmann
// - Thanu Kanagalingam

// Small iterative radix-2 FFT core.
//
// This core is intentionally area-oriented: it stores the full vector locally
// and reuses one butterfly datapath. The supported configuration space is kept
// narrow because Croc currently needs only a compact fixed-point accelerator.

module fft_core
  import fft_ctrl_pkg::*;
#(
  parameter int unsigned FftLength       = 16,
  parameter int unsigned DataWidth       = 16,
  parameter int unsigned TwiddleWidth    = 16,
  parameter bit          Inverse         = 1'b0,
  parameter int unsigned ScalingMode     = FftScaleEachStage,
  parameter bit          BitReverseInput = 1'b1,
  parameter bit          UseRounding     = 1'b0,
  parameter bit          UseSaturation   = 1'b0
) (
  input  logic                       clk_i,
  input  logic                       rst_ni,

  input  logic                       start_i,

  input  logic                       sample_valid_i,
  output logic                       sample_ready_o,
  input  logic [2*DataWidth-1:0]     sample_i,

  output logic                       result_valid_o,
  input  logic                       result_ready_i,
  output logic [2*DataWidth-1:0]     result_o
);

  localparam int unsigned IndexWidth = $clog2(FftLength);
  typedef logic signed [DataWidth-1:0]    data_t;
  typedef logic signed [TwiddleWidth-1:0] twiddle_t;

  fft_state_e state_q, state_d;

  logic [IndexWidth:0]   load_count_q;
  logic [IndexWidth:0]   unload_count_q;
  logic [IndexWidth-1:0] stage_q;
  logic [IndexWidth:0]   group_base_q;
  logic [IndexWidth:0]   butterfly_index_q;

  logic [IndexWidth:0]   load_count_d;
  logic [IndexWidth:0]   unload_count_d;
  logic [IndexWidth-1:0] stage_d;
  logic [IndexWidth:0]   group_base_d;
  logic [IndexWidth:0]   butterfly_index_d;

  logic [IndexWidth-1:0] load_addr;
  logic [IndexWidth:0]   half_span;
  logic [IndexWidth:0]   span;
  logic [IndexWidth:0]   lower_addr;
  logic [IndexWidth:0]   upper_addr;
  logic [3:0]            twiddle_index;

  data_t lower_real;
  data_t lower_imag;
  data_t upper_real;
  data_t upper_imag;
  twiddle_t twiddle_real;
  twiddle_t twiddle_imag;

  data_t next_lower_real;
  data_t next_lower_imag;
  data_t next_upper_real;
  data_t next_upper_imag;

  logic accept_sample;
  logic accept_result;
  logic last_load;
  logic last_compute;
  logic last_butterfly_in_group;
  logic last_group_in_stage;
  logic last_stage;
  logic last_unload;

  assign sample_ready_o = state_q == FftStateLoad;
  assign result_valid_o = state_q == FftStateUnload;

  assign accept_sample = sample_valid_i & sample_ready_o;
  assign accept_result = result_valid_o & result_ready_i;

  logic [2*DataWidth-1:0] result_mem;

  // Address and loop boundary generation.
  fft_addr_gen #(
    .FftLength ( FftLength )
  ) i_addr_gen (
    .bit_reverse_input_i      ( BitReverseInput          ),
    .load_count_i             ( load_count_q             ),
    .stage_i                  ( stage_q                  ),
    .group_base_i             ( group_base_q             ),
    .butterfly_index_i        ( butterfly_index_q        ),
    .unload_count_i           ( unload_count_q           ),
    .load_addr_o              ( load_addr                ),
    .half_span_o              ( half_span                ),
    .span_o                   ( span                     ),
    .lower_addr_o             ( lower_addr               ),
    .upper_addr_o             ( upper_addr               ),
    .twiddle_index_o          ( twiddle_index            ),
    .last_butterfly_in_group_o( last_butterfly_in_group ),
    .last_group_in_stage_o    ( last_group_in_stage      ),
    .last_stage_o             ( last_stage               ),
    .last_unload_o            ( last_unload              )
  );

  fft_sample_mem #(
    .FftLength ( FftLength ),
    .DataWidth ( DataWidth )
  ) i_sample_mem (
    .clk_i            ( clk_i                        ),
    .accept_sample_i  ( accept_sample                ),
    .load_addr_i      ( load_addr                    ),
    .sample_i         ( sample_i                     ),
    .compute_en_i     ( state_q == FftStateCompute        ),
    .lower_addr_i     ( lower_addr[IndexWidth-1:0]  ),
    .upper_addr_i     ( upper_addr[IndexWidth-1:0]  ),
    .next_lower_real_i( next_lower_real             ),
    .next_lower_imag_i( next_lower_imag             ),
    .next_upper_real_i( next_upper_real             ),
    .next_upper_imag_i( next_upper_imag             ),
    .unload_addr_i    ( unload_count_q[IndexWidth-1:0] ),
    .lower_real_o     ( lower_real                  ),
    .lower_imag_o     ( lower_imag                  ),
    .upper_real_o     ( upper_real                  ),
    .upper_imag_o     ( upper_imag                  ),
    .result_o         ( result_mem                  )
  );

  assign result_o = result_mem;

  // Datapath helpers: twiddle lookup and one reusable butterfly.
  fft_twiddle_lut_16 #(
    .TwiddleWidth ( TwiddleWidth )
  ) i_twiddle_lut (
    .index_i ( twiddle_index ),
    .cos_o   ( twiddle_real  ),
    .sin_o   ( twiddle_imag  )
  );

  fft_butterfly #(
    .DataWidth     ( DataWidth     ),
    .TwiddleWidth  ( TwiddleWidth  ),
    .Inverse       ( Inverse       ),
    .ScalingMode   ( ScalingMode   ),
    .UseRounding   ( UseRounding   ),
    .UseSaturation ( UseSaturation )
  ) i_butterfly (
    .lower_real_i      ( lower_real      ),
    .lower_imag_i      ( lower_imag      ),
    .upper_real_i      ( upper_real      ),
    .upper_imag_i      ( upper_imag      ),
    .twiddle_real_i    ( twiddle_real    ),
    .twiddle_imag_i    ( twiddle_imag    ),
    .next_lower_real_o ( next_lower_real ),
    .next_lower_imag_o ( next_lower_imag ),
    .next_upper_real_o ( next_upper_real ),
    .next_upper_imag_o ( next_upper_imag )
  );

  assign last_load    = accept_sample && (load_count_q == (FftLength - 1));
  assign last_compute = last_butterfly_in_group && last_group_in_stage && last_stage;

  // Control helpers: FSM next-state and counter/register next values.
  fft_fsm i_fsm (
    .state_i        ( state_q                    ),
    .start_i        ( start_i                    ),
    .last_load_i    ( last_load                  ),
    .last_compute_i ( last_compute               ),
    .unload_done_i  ( accept_result && last_unload ),
    .state_o        ( state_d                    )
  );

  fft_counter_ctrl #(
    .FftLength ( FftLength )
  ) i_counter_ctrl (
    .state_i                  ( state_q                 ),
    .accept_sample_i          ( accept_sample           ),
    .accept_result_i          ( accept_result           ),
    .last_butterfly_in_group_i( last_butterfly_in_group ),
    .last_group_in_stage_i    ( last_group_in_stage     ),
    .span_i                   ( span                    ),
    .load_count_i             ( load_count_q            ),
    .unload_count_i           ( unload_count_q          ),
    .stage_i                  ( stage_q                 ),
    .group_base_i             ( group_base_q            ),
    .butterfly_index_i        ( butterfly_index_q       ),
    .load_count_o             ( load_count_d            ),
    .unload_count_o           ( unload_count_d          ),
    .stage_o                  ( stage_d                 ),
    .group_base_o             ( group_base_d            ),
    .butterfly_index_o        ( butterfly_index_d       )
  );

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      state_q           <= FftStateIdle;
      load_count_q      <= '0;
      unload_count_q    <= '0;
      stage_q           <= '0;
      group_base_q      <= '0;
      butterfly_index_q <= '0;
    end else begin
      state_q <= state_d;
      load_count_q      <= load_count_d;
      unload_count_q    <= unload_count_d;
      stage_q           <= stage_d;
      group_base_q      <= group_base_d;
      butterfly_index_q <= butterfly_index_d;
    end
  end

`ifndef SYNTHESIS
  initial begin
    assert (DataWidth == 16)
      else $fatal(1, "fft_core currently expects DataWidth=16");
    assert (TwiddleWidth == 16)
      else $fatal(1, "fft_core currently expects TwiddleWidth=16");
    assert (fft_length_supported(FftLength))
      else $fatal(1, "fft_core supports FftLength in {2,4,8,16}");
    assert ((ScalingMode == FftScaleNone) || (ScalingMode == FftScaleEachStage))
      else $fatal(1, "fft_core supports scaling modes 0=none and 1=each-stage");
  end
`endif

endmodule
