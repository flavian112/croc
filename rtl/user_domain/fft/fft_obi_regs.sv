// Copyright (c) 2026 ETH Zurich and University of Bologna.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0
//
// Authors:
// - Flavian Kaufmann
// - Thanu Kanagalingam

// OBI subordinate register file for the FFT accelerator.
//
// Presents the memory-mapped register map to the CPU, drives write-decoded
// strobes to the transfer controller, and muxes read-data from status inputs.
// Always grants immediately; response appears one cycle after the request.

module fft_obi_regs
  import croc_pkg::*;
(
  input  logic clk_i,
  input  logic rst_ni,

  input  sbr_obi_req_t obi_sbr_req_i,
  output sbr_obi_rsp_t obi_sbr_rsp_o,

  // Config outputs (to transfer controller)
  output logic [31:0] src_addr_o,
  output logic [31:0] dst_addr_o,
  output logic        irq_en_o,

  // Write-decoded strobes (to transfer controller)
  output logic        ctrl_start_write_o,
  output logic        status_done_clear_o,
  output logic        status_error_clear_o,

  // Status inputs (from transfer controller, for register reads)
  input  logic        busy_i,
  input  logic        done_i,
  input  logic        error_i,
  input  logic [31:0] last_cycles_i,
  input  logic [31:0] config_value_i
);

  typedef enum logic [5:0] {
    RegCtrl    = 6'h00,
    RegStatus  = 6'h01,
    RegSrcAddr = 6'h02,
    RegDstAddr = 6'h03,
    RegIrqCtrl = 6'h04,
    RegConfig  = 6'h05,
    RegCycles  = 6'h06
  } reg_addr_e;

  logic                                   sbr_req_q;
  logic [31:0]                            sbr_addr_q;
  logic                                   sbr_we_q;
  logic [$bits(obi_sbr_req_i.a.aid)-1:0] sbr_aid_q;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      sbr_req_q  <= 1'b0;
      sbr_addr_q <= '0;
      sbr_we_q   <= 1'b0;
      sbr_aid_q  <= '0;
    end else begin
      sbr_req_q  <= obi_sbr_req_i.req;
      sbr_addr_q <= obi_sbr_req_i.a.addr;
      sbr_we_q   <= obi_sbr_req_i.a.we;
      sbr_aid_q  <= obi_sbr_req_i.a.aid;
    end
  end

  assign obi_sbr_rsp_o.gnt          = 1'b1;
  assign obi_sbr_rsp_o.rvalid       = sbr_req_q;
  assign obi_sbr_rsp_o.r.rid        = sbr_aid_q;
  assign obi_sbr_rsp_o.r.err        = 1'b0;
  assign obi_sbr_rsp_o.r.r_optional = '0;

  always_comb begin
    obi_sbr_rsp_o.r.rdata = 32'h0;
    if (sbr_req_q && !sbr_we_q) begin
      unique case (reg_addr_e'(sbr_addr_q[7:2]))
        RegCtrl:    obi_sbr_rsp_o.r.rdata = 32'h0;
        RegStatus:  obi_sbr_rsp_o.r.rdata = {29'h0, error_i, done_i, busy_i};
        RegSrcAddr: obi_sbr_rsp_o.r.rdata = src_addr_o;
        RegDstAddr: obi_sbr_rsp_o.r.rdata = dst_addr_o;
        RegIrqCtrl: obi_sbr_rsp_o.r.rdata = {31'h0, irq_en_o};
        RegConfig:  obi_sbr_rsp_o.r.rdata = config_value_i;
        RegCycles:  obi_sbr_rsp_o.r.rdata = last_cycles_i;
        default:    obi_sbr_rsp_o.r.rdata = 32'h0;
      endcase
    end
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      src_addr_o <= '0;
      dst_addr_o <= '0;
      irq_en_o   <= 1'b0;
    end else if (obi_sbr_req_i.req && obi_sbr_req_i.a.we) begin
      unique case (reg_addr_e'(obi_sbr_req_i.a.addr[7:2]))
        RegSrcAddr: if (!busy_i) src_addr_o <= {obi_sbr_req_i.a.wdata[31:2], 2'b00};
        RegDstAddr: if (!busy_i) dst_addr_o <= {obi_sbr_req_i.a.wdata[31:2], 2'b00};
        RegIrqCtrl: irq_en_o   <= obi_sbr_req_i.a.wdata[0];
        default: ;
      endcase
    end
  end

  // Decoded write-strobe signals consumed by the transfer controller.
  // ctrl_start_write_o is the raw CTRL.START write; the controller gates it on
  // its own idle state to produce the actual start_pulse.
  assign ctrl_start_write_o = obi_sbr_req_i.req
                            & obi_sbr_req_i.a.we
                            & (reg_addr_e'(obi_sbr_req_i.a.addr[7:2]) == RegCtrl)
                            & obi_sbr_req_i.a.wdata[0];

  assign status_done_clear_o = obi_sbr_req_i.req
                             & obi_sbr_req_i.a.we
                             & (reg_addr_e'(obi_sbr_req_i.a.addr[7:2]) == RegStatus)
                             & obi_sbr_req_i.a.wdata[1];

  assign status_error_clear_o = obi_sbr_req_i.req
                              & obi_sbr_req_i.a.we
                              & (reg_addr_e'(obi_sbr_req_i.a.addr[7:2]) == RegStatus)
                              & obi_sbr_req_i.a.wdata[2];

`ifndef SYNTHESIS
  property p_word_aligned;
    @(posedge clk_i) obi_sbr_req_i.req |-> obi_sbr_req_i.a.addr[1:0] == 2'b00;
  endproperty
  assert property (p_word_aligned)
    else $error("fft_obi_regs: unaligned access addr=0x%08x", obi_sbr_req_i.a.addr);
`endif

endmodule
