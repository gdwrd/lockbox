// Lockbox top level: APB key store. Wiring only; all logic lives in the four leaf modules.
module lbx_top (
  input  logic        clk_i,
  input  logic        rst_ni,
  input  logic        psel_i,
  input  logic        penable_i,
  input  logic        pwrite_i,
  input  logic [2:0]  pprot_i,
  input  logic [7:0]  paddr_i,
  input  logic [31:0] pwdata_i,
  output logic [31:0] prdata_o,
  output logic        pready_o,
  output logic        pslverr_o,
  input  logic [31:0] otp_passwd_i,
  input  logic        lc_debug_en_i,
  input  logic        dbg_req_i,
  input  logic [3:0]  dbg_addr_i,
  output logic [31:0] dbg_rdata_o,
  output logic        dbg_ack_o
);

  logic        pw_valid, relock, lockout_pulse, start, clear, busy, done, key_valid;
  logic [31:0] pw_data, key_wdata, data_in, data_out, status;
  logic [2:0]  auth_state;
  logic [1:0]  fail_count;
  logic [3:0]  key_we;
  logic [5:0]  step_count;

  lbx_regs u_regs (
    .clk_i        (clk_i),
    .rst_ni       (rst_ni),
    .psel_i       (psel_i),
    .penable_i    (penable_i),
    .pwrite_i     (pwrite_i),
    .pprot_i      (pprot_i),
    .paddr_i      (paddr_i),
    .pwdata_i     (pwdata_i),
    .prdata_o     (prdata_o),
    .pready_o     (pready_o),
    .pslverr_o    (pslverr_o),
    .auth_state_i (auth_state),
    .fail_count_i (fail_count),
    .data_out_i   (data_out),
    .busy_i       (busy),
    .done_i       (done),
    .key_valid_i  (key_valid),
    .pw_valid_o   (pw_valid),
    .pw_data_o    (pw_data),
    .relock_o     (relock),
    .key_we_o     (key_we),
    .key_wdata_o  (key_wdata),
    .data_in_o    (data_in),
    .start_o      (start),
    .clear_o      (clear),
    .status_o     (status)
  );

  lbx_auth_fsm u_auth_fsm (
    .clk_i           (clk_i),
    .rst_ni          (rst_ni),
    .otp_passwd_i    (otp_passwd_i),
    .pw_valid_i      (pw_valid),
    .pw_data_i       (pw_data),
    .relock_i        (relock),
    .auth_state_o    (auth_state),
    .fail_count_o    (fail_count),
    .lockout_pulse_o (lockout_pulse)
  );

  lbx_cipher u_cipher (
    .clk_i           (clk_i),
    .rst_ni          (rst_ni),
    .lc_debug_en_i   (lc_debug_en_i),
    .lockout_pulse_i (lockout_pulse),
    .key_we_i        (key_we),
    .key_wdata_i     (key_wdata),
    .data_in_i       (data_in),
    .start_i         (start),
    .clear_i         (clear),
    .data_out_o      (data_out),
    .busy_o          (busy),
    .done_o          (done),
    .key_valid_o     (key_valid),
    .step_count_o    (step_count)
  );

  // SR-10: the debug port has only read-data outputs and drives no other module
  lbx_debug u_debug (
    .clk_i         (clk_i),
    .rst_ni        (rst_ni),
    .lc_debug_en_i (lc_debug_en_i),
    .dbg_req_i     (dbg_req_i),
    .dbg_addr_i    (dbg_addr_i),
    .status_i      (status),
    .step_count_i  (step_count),
    .dbg_rdata_o   (dbg_rdata_o),
    .dbg_ack_o     (dbg_ack_o)
  );

endmodule
