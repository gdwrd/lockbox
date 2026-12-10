// Lockbox APB register block: access checks, CTRL/STATUS/DATA_IN registers and the read mux.
module lbx_regs (
  input  logic        clk_i,
  input  logic        rst_ni,
  input  logic        psel_i,
  input  logic        penable_i,
  input  logic        pwrite_i,
  // verilator lint_off UNUSEDSIGNAL
  input  logic [2:0]  pprot_i,
  // verilator lint_on UNUSEDSIGNAL
  input  logic [7:0]  paddr_i,
  input  logic [31:0] pwdata_i,
  output logic [31:0] prdata_o,
  output logic        pready_o,
  output logic        pslverr_o,
  input  logic [2:0]  auth_state_i,
  input  logic [1:0]  fail_count_i,
  input  logic [31:0] data_out_i,
  input  logic        busy_i,
  input  logic        done_i,
  input  logic        key_valid_i,
  output logic        pw_valid_o,
  output logic [31:0] pw_data_o,
  output logic        relock_o,
  output logic [3:0]  key_we_o,
  output logic [31:0] key_wdata_o,
  output logic [31:0] data_in_o,
  output logic        start_o,
  output logic        clear_o,
  output logic [31:0] status_o
);

  logic        access, priv, unlocked;
  logic        ctrl_ok, pw_ok, key_ok, din_ok;
  logic        mapped, wr_ok, wr_en, ctrl_we, lock_set;
  logic        key_lock_q;
  logic [31:0] data_in_q, rdata;

  assign access   = psel_i & penable_i;
  assign priv     = pprot_i[0];
  assign unlocked = auth_state_i == lbx_pkg::UNLOCKED;

  // Write-allowed terms, one per register, evaluated in the access cycle.
  assign ctrl_ok = (!pwdata_i[lbx_pkg::CTRL_START] || (key_valid_i && !busy_i))
                && (!pwdata_i[lbx_pkg::CTRL_KEY_LOCK] || (priv && unlocked))
                && (!pwdata_i[lbx_pkg::CTRL_CLEAR] || priv);
  assign pw_ok   = priv && auth_state_i == lbx_pkg::LOCKED;
  assign key_ok  = priv && unlocked && !key_lock_q;  // SR-02: privileged, UNLOCKED, KEY_LOCK clear
  assign din_ok  = !busy_i;

  always_comb begin
    case (paddr_i)
      lbx_pkg::ADDR_CTRL:     wr_ok = ctrl_ok;
      lbx_pkg::ADDR_PASSWORD: wr_ok = pw_ok;
      lbx_pkg::ADDR_KEY0,
      lbx_pkg::ADDR_KEY1,
      lbx_pkg::ADDR_KEY2,
      lbx_pkg::ADDR_KEY3:     wr_ok = key_ok;
      lbx_pkg::ADDR_DATA_IN:  wr_ok = din_ok;
      default:                wr_ok = 1'b0;  // STATUS, DATA_OUT and unmapped addresses
    endcase
  end

  always_comb begin
    mapped = 1'b1;
    case (paddr_i)
      lbx_pkg::ADDR_STATUS:   rdata = status_o;
      lbx_pkg::ADDR_DATA_IN:  rdata = data_in_q;
      lbx_pkg::ADDR_DATA_OUT: rdata = done_i ? data_out_i : '0;  // SR-12: finished result only
      lbx_pkg::ADDR_CTRL:     rdata = '0;
      lbx_pkg::ADDR_PASSWORD: rdata = '0;
      lbx_pkg::ADDR_KEY0,
      lbx_pkg::ADDR_KEY1,
      lbx_pkg::ADDR_KEY2,
      lbx_pkg::ADDR_KEY3:     rdata = '0;  // SR-01: key registers always read zero
      default: begin
        mapped = 1'b0;
        rdata  = '0;
      end
    endcase
  end

  // SR-11: a rejected write raises pslverr_o and every update and pulse below is gated off.
  assign wr_en     = access && pwrite_i && wr_ok;
  assign pslverr_o = access && (!mapped || (pwrite_i && !wr_ok));
  assign prdata_o  = (access && !pwrite_i) ? rdata : '0;
  assign pready_o  = 1'b1;

  assign ctrl_we    = wr_en && paddr_i == lbx_pkg::ADDR_CTRL;
  assign start_o    = ctrl_we && pwdata_i[lbx_pkg::CTRL_START];
  assign clear_o    = ctrl_we && pwdata_i[lbx_pkg::CTRL_CLEAR];
  assign lock_set   = ctrl_we && pwdata_i[lbx_pkg::CTRL_KEY_LOCK];
  assign relock_o   = lock_set || clear_o;
  assign pw_valid_o = wr_en && paddr_i == lbx_pkg::ADDR_PASSWORD;
  assign key_we_o   = {4{wr_en}} & {paddr_i == lbx_pkg::ADDR_KEY3, paddr_i == lbx_pkg::ADDR_KEY2,
                                    paddr_i == lbx_pkg::ADDR_KEY1, paddr_i == lbx_pkg::ADDR_KEY0};
  assign pw_data_o   = pwdata_i;
  assign key_wdata_o = pwdata_i;
  assign data_in_o   = data_in_q;
  assign status_o    = {22'b0, fail_count_i, 1'b0, auth_state_i, key_lock_q, key_valid_i, done_i,
                        busy_i};

  // SR-04: secure reset values. SR-03: KEY_LOCK is sticky until reset, it has no clear path.
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      key_lock_q <= 1'b0;
      data_in_q  <= '0;
    end else begin
      if (lock_set) key_lock_q <= 1'b1;
      if (wr_en && paddr_i == lbx_pkg::ADDR_DATA_IN) data_in_q <= pwdata_i;
    end
  end

endmodule
