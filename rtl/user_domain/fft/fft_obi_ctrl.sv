// Copyright (c) 2026 ETH Zurich and University of Bologna.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0
//
// Authors:
// - Flavian Kaufmann
// - Thanu Kanagalingam

// FFT transfer controller: sequences Fetch / Compute / Store DMA transfers.
//
// start_pulse_o is a one-cycle pulse when software writes CTRL.START=1 while
// the FSM is idle; connect it to fft_core.start_i.
//
// The Fetch phase issues FftLength read requests to src_addr, streams each
// response word to the FFT core as a complex sample.  The Store phase issues
// FftLength write requests to dst_addr, consuming result words from the core.
// busy_o / done_o track execution state; last_cycles_o holds the cycle count
// of the previous run for software diagnostics.
//
// A-phase signals (req, addr, wdata) are latched into hold registers on the
// first ungranted cycle, ensuring OBI protocol compliance regardless of
// upstream backpressure.  Subsequent cycles replay the latched values until
// gnt is received.
//
// error_o is set sticky when any OBI response carries r.err=1.  On error the
// FSM drains any outstanding OBI responses (to keep the bus clean) and then
// returns to StateIdle without asserting done_o.  Software clears error_o via
// STATUS write-one-to-clear, or it is cleared automatically by a new START.

module fft_obi_ctrl
  import croc_pkg::*;
#(
  parameter int unsigned FftLength = 16,
  parameter int unsigned DataWidth = 16
) (
  input  logic clk_i,
  input  logic rst_ni,

  // From fft_obi_regs
  input  logic        ctrl_start_write_i,
  input  logic        status_done_clear_i,
  input  logic        status_error_clear_i,
  input  logic [31:0] src_addr_i,
  input  logic [31:0] dst_addr_i,

  // OBI manager port (DMA reads and writes)
  output mgr_obi_req_t obi_mgr_req_o,
  input  mgr_obi_rsp_t obi_mgr_rsp_i,

  // fft_core handshake (wire directly to corresponding fft_core ports)
  output logic                   start_pulse_o,
  output logic                   fft_sample_valid_o,
  output logic [2*DataWidth-1:0] fft_sample_o,
  input  logic                   fft_sample_ready_i,
  input  logic                   fft_result_valid_i,
  output logic                   fft_result_ready_o,
  input  logic [2*DataWidth-1:0] fft_result_i,

  // Status (to fft_obi_regs for STATUS / CYCLES register reads)
  output logic        busy_o,
  output logic        done_o,
  output logic        error_o,
  output logic [31:0] last_cycles_o
);

  localparam int unsigned SampleWidth = 2 * DataWidth;
  localparam int unsigned CountWidth  = $clog2(FftLength + 1);
  localparam int unsigned OffsetPad   = 32 - CountWidth - 2;
  localparam int unsigned AidWidth    = $bits(obi_mgr_req_o.a.aid);

  typedef enum logic [2:0] {
    StateIdle,
    StateFetch,
    StateCompute,
    StateStore
  } state_e;

  state_e state_q, state_d;

  logic [CountWidth-1:0] fetch_req_count_q;
  logic [CountWidth-1:0] fetch_rsp_count_q;
  logic [CountWidth-1:0] store_req_count_q;
  logic [CountWidth-1:0] store_rsp_count_q;
  logic [31:0]           fetch_byte_offset;
  logic [31:0]           store_byte_offset;
  logic [31:0]           cycle_count_q;

  // Status registers — named _q to distinguish from the _o output ports.
  logic busy_q, done_q, error_q;

  // OBI A-phase hold registers: keep req and A-phase signals stable until gnt.
  logic        fetch_a_hold_q;
  logic [31:0] fetch_a_addr_q;
  logic        store_a_hold_q;
  logic [31:0] store_a_addr_q;
  logic [31:0] store_a_wdata_q;

  logic start_pulse;
  logic transfer_complete;
  logic obi_rsp_error;
  logic fetch_drained;
  logic store_drained;

  assign start_pulse       = ctrl_start_write_i & (state_q == StateIdle);
  assign start_pulse_o     = start_pulse;
  assign fetch_byte_offset = {{OffsetPad{1'b0}}, fetch_req_count_q, 2'b00};
  assign store_byte_offset = {{OffsetPad{1'b0}}, store_req_count_q, 2'b00};
  assign transfer_complete = (state_q == StateStore)
                           && (store_rsp_count_q == (FftLength - 1))
                           && obi_mgr_rsp_i.rvalid
                           && !obi_rsp_error;
  assign obi_rsp_error  = obi_mgr_rsp_i.rvalid & obi_mgr_rsp_i.r.err;
  assign fetch_drained  = error_q && (fetch_rsp_count_q == fetch_req_count_q);
  assign store_drained  = error_q && (store_rsp_count_q == store_req_count_q);

  assign fft_sample_valid_o = (state_q == StateFetch) && obi_mgr_rsp_i.rvalid
                            && !error_q && !obi_rsp_error;
  assign fft_sample_o       = obi_mgr_rsp_i.r.rdata[SampleWidth-1:0];
  assign fft_result_ready_o = (state_q == StateStore) && obi_mgr_req_o.req && obi_mgr_rsp_i.gnt;

  assign busy_o  = busy_q;
  assign done_o  = done_q;
  assign error_o = error_q;

  // ---------------------------------------------------------------------------
  // FSM next-state
  // ---------------------------------------------------------------------------

  always_comb begin
    state_d = state_q;
    unique case (state_q)
      StateIdle: begin
        if (start_pulse) state_d = StateFetch;
      end
      StateFetch: begin
        if      (fetch_drained)                                                  state_d = StateIdle;
        else if (fetch_rsp_count_q == (FftLength - 1) && obi_mgr_rsp_i.rvalid) state_d = StateCompute;
      end
      StateCompute: begin
        if      (error_q)            state_d = StateIdle;
        else if (fft_result_valid_i) state_d = StateStore;
      end
      StateStore: begin
        if (store_drained || transfer_complete) state_d = StateIdle;
      end
      default: state_d = StateIdle;
    endcase
  end

  // ---------------------------------------------------------------------------
  // State, counters, and status registers
  // ---------------------------------------------------------------------------

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      state_q           <= StateIdle;
      fetch_req_count_q <= '0;
      fetch_rsp_count_q <= '0;
      store_req_count_q <= '0;
      store_rsp_count_q <= '0;
      busy_q            <= 1'b0;
      done_q            <= 1'b0;
      error_q           <= 1'b0;
    end else begin
      state_q <= state_d;

      unique case (state_q)
        StateIdle: begin
          if (start_pulse) begin
            fetch_req_count_q <= '0;
            fetch_rsp_count_q <= '0;
            store_req_count_q <= '0;
            store_rsp_count_q <= '0;
            busy_q            <= 1'b1;
            done_q            <= 1'b0;
            error_q           <= 1'b0;
          end else begin
            if (status_done_clear_i)  done_q  <= 1'b0;
            if (status_error_clear_i) error_q <= 1'b0;
          end
        end

        StateFetch: begin
          if (obi_mgr_req_o.req && obi_mgr_rsp_i.gnt && (fetch_req_count_q < FftLength))
            fetch_req_count_q <= fetch_req_count_q + 1'b1;
          if (obi_mgr_rsp_i.rvalid && (fetch_rsp_count_q < FftLength))
            fetch_rsp_count_q <= fetch_rsp_count_q + 1'b1;
          if (obi_rsp_error) error_q <= 1'b1;
          if (fetch_drained)  busy_q  <= 1'b0;
        end

        StateCompute: begin
          if (error_q) busy_q <= 1'b0;
        end

        StateStore: begin
          if (obi_mgr_req_o.req && obi_mgr_rsp_i.gnt && (store_req_count_q < FftLength))
            store_req_count_q <= store_req_count_q + 1'b1;
          if (obi_mgr_rsp_i.rvalid && (store_rsp_count_q < FftLength))
            store_rsp_count_q <= store_rsp_count_q + 1'b1;
          if (obi_rsp_error) error_q <= 1'b1;
          if (store_drained) begin
            busy_q <= 1'b0;
          end else if (transfer_complete) begin
            busy_q <= 1'b0;
            done_q <= 1'b1;
          end
        end

        default: ;
      endcase
    end
  end

  // ---------------------------------------------------------------------------
  // Cycle performance counter
  // ---------------------------------------------------------------------------

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      cycle_count_q <= '0;
      last_cycles_o <= '0;
    end else if (start_pulse) begin
      cycle_count_q <= '0;
    end else if (transfer_complete) begin
      cycle_count_q <= cycle_count_q + 1'b1;
      last_cycles_o <= cycle_count_q + 1'b1;
    end else if (busy_q) begin
      cycle_count_q <= cycle_count_q + 1'b1;
    end
  end

  // ---------------------------------------------------------------------------
  // OBI A-phase hold registers
  // ---------------------------------------------------------------------------
  // On the first cycle a request is not granted, latch the A-phase signals and
  // assert hold.  While hold is set the DMA mux replays the latched values,
  // keeping req and A-phase stable until gnt arrives.

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      fetch_a_hold_q  <= 1'b0;
      fetch_a_addr_q  <= '0;
      store_a_hold_q  <= 1'b0;
      store_a_addr_q  <= '0;
      store_a_wdata_q <= '0;
    end else begin
      unique case (state_q)
        StateFetch: begin
          if (obi_mgr_req_o.req && !obi_mgr_rsp_i.gnt && !fetch_a_hold_q) begin
            fetch_a_hold_q <= 1'b1;
            fetch_a_addr_q <= src_addr_i + fetch_byte_offset;
          end else if (obi_mgr_rsp_i.gnt) begin
            fetch_a_hold_q <= 1'b0;
          end
        end
        StateStore: begin
          if (obi_mgr_req_o.req && !obi_mgr_rsp_i.gnt && !store_a_hold_q) begin
            store_a_hold_q  <= 1'b1;
            store_a_addr_q  <= dst_addr_i + store_byte_offset;
            store_a_wdata_q <= fft_result_i;
          end else if (obi_mgr_rsp_i.gnt) begin
            store_a_hold_q <= 1'b0;
          end
        end
        default: begin
          fetch_a_hold_q <= 1'b0;
          store_a_hold_q <= 1'b0;
        end
      endcase
    end
  end

  // ---------------------------------------------------------------------------
  // OBI manager DMA interface
  // ---------------------------------------------------------------------------

  always_comb begin
    obi_mgr_req_o      = '0;
    obi_mgr_req_o.a.be = 4'hF;

    unique case (state_q)
      StateFetch: begin
        if (fetch_a_hold_q) begin
          // Replay latched A-phase until gnt.
          obi_mgr_req_o.req    = 1'b1;
          obi_mgr_req_o.a.we   = 1'b0;
          obi_mgr_req_o.a.addr = fetch_a_addr_q;
          obi_mgr_req_o.a.aid  = AidWidth'(fetch_req_count_q);
        end else if ((fetch_req_count_q < FftLength) && fft_sample_ready_i && !error_q) begin
          obi_mgr_req_o.req    = 1'b1;
          obi_mgr_req_o.a.we   = 1'b0;
          obi_mgr_req_o.a.addr = src_addr_i + fetch_byte_offset;
          obi_mgr_req_o.a.aid  = AidWidth'(fetch_req_count_q);
        end
      end

      StateStore: begin
        if (store_a_hold_q) begin
          // Replay latched A-phase until gnt.
          obi_mgr_req_o.req     = 1'b1;
          obi_mgr_req_o.a.we    = 1'b1;
          obi_mgr_req_o.a.addr  = store_a_addr_q;
          obi_mgr_req_o.a.wdata = store_a_wdata_q;
          obi_mgr_req_o.a.aid   = AidWidth'(store_req_count_q);
        end else if ((store_req_count_q < FftLength) && fft_result_valid_i && !error_q) begin
          obi_mgr_req_o.req     = 1'b1;
          obi_mgr_req_o.a.we    = 1'b1;
          obi_mgr_req_o.a.addr  = dst_addr_i + store_byte_offset;
          obi_mgr_req_o.a.wdata = fft_result_i;
          obi_mgr_req_o.a.aid   = AidWidth'(store_req_count_q);
        end
      end

      default: ;
    endcase
  end

`ifndef SYNTHESIS
  generate if (AidWidth > 0) begin : gen_aid_assertions
    property p_fetch_rid_match;
      @(posedge clk_i) disable iff (!rst_ni)
      (state_q == StateFetch) && obi_mgr_rsp_i.rvalid |->
      obi_mgr_rsp_i.r.rid == AidWidth'(fetch_rsp_count_q);
    endproperty
    assert property (p_fetch_rid_match)
      else $error("fft_obi_ctrl: fetch r.rid=%0d expected=%0d",
                  obi_mgr_rsp_i.r.rid, fetch_rsp_count_q);

    property p_store_rid_match;
      @(posedge clk_i) disable iff (!rst_ni)
      (state_q == StateStore) && obi_mgr_rsp_i.rvalid |->
      obi_mgr_rsp_i.r.rid == AidWidth'(store_rsp_count_q);
    endproperty
    assert property (p_store_rid_match)
      else $error("fft_obi_ctrl: store r.rid=%0d expected=%0d",
                  obi_mgr_rsp_i.r.rid, store_rsp_count_q);
  end endgenerate
`endif

endmodule
