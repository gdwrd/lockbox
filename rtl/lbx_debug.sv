// Lockbox debug port: read-only access to non-secret status, gated by the lifecycle signal.
module lbx_debug (
  input  logic        clk_i,
  input  logic        rst_ni,
  input  logic        lc_debug_en_i,
  input  logic        dbg_req_i,
  input  logic [3:0]  dbg_addr_i,
  input  logic [31:0] status_i,
  input  logic [5:0]  step_count_i,
  output logic [31:0] dbg_rdata_o,
  output logic        dbg_ack_o
);

  // SR-09: only non-secret values are selectable; key, password and LFSR never reach this module
  logic [31:0] rdata_d, rdata_q;
  logic        ack_q;
  always_comb begin
    case (dbg_addr_i)
      lbx_pkg::DBG_ADDR_STATUS: rdata_d = status_i;
      lbx_pkg::DBG_ADDR_STEPS:  rdata_d = {26'd0, step_count_i};
      lbx_pkg::DBG_ADDR_ID:     rdata_d = lbx_pkg::DESIGN_ID;
      default:                  rdata_d = '0;
    endcase
  end

  // SR-10: read-only; dbg_rdata_o and dbg_ack_o are the only outputs
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      rdata_q <= '0;
      ack_q   <= 1'b0;
    end else begin
      rdata_q <= (dbg_req_i && lc_debug_en_i) ? rdata_d : '0;
      ack_q   <= dbg_req_i && lc_debug_en_i;
    end
  end

  // SR-09: answers only while lc_debug_en_i is high, in the request and the answer cycle
  assign dbg_rdata_o = lc_debug_en_i ? rdata_q : '0;
  assign dbg_ack_o   = lc_debug_en_i && ack_q;

endmodule
