// Lockbox unlock FSM: one-cycle full-width password check, failed-attempt counter and lockout.
module lbx_auth_fsm (
  input  logic        clk_i,
  input  logic        rst_ni,
  input  logic [31:0] otp_passwd_i,
  input  logic        pw_valid_i,
  input  logic [31:0] pw_data_i,
  input  logic        relock_i,
  output logic [2:0]  auth_state_o,
  output logic [1:0]  fail_count_o,
  output logic        lockout_pulse_o
);

  lbx_pkg::auth_state_e state_q, state_d;
  logic [1:0] fail_count_q, fail_count_d;
  logic       match_q;

  always_comb begin
    state_d      = state_q;
    fail_count_d = fail_count_q;
    case (state_q)
      lbx_pkg::LOCKED:   if (pw_valid_i) state_d = lbx_pkg::CHECK;
      lbx_pkg::CHECK: begin
        if (match_q) begin
          state_d      = lbx_pkg::UNLOCKED;
          fail_count_d = 2'd0;  // SR-06: the counter clears only on success or reset
        end else begin
          fail_count_d = fail_count_q + 2'd1;
          state_d      = lbx_pkg::LOCKED;
          // SR-06: failure number MAX_FAILS forces LOCKOUT
          if (32'(fail_count_d) == lbx_pkg::MAX_FAILS) state_d = lbx_pkg::LOCKOUT;
        end
      end
      lbx_pkg::UNLOCKED: if (relock_i) state_d = lbx_pkg::LOCKED;
      // SR-06, SR-07: only reset leaves LOCKOUT, and every unused encoding resolves to it
      default:           state_d = lbx_pkg::LOCKOUT;
    endcase
  end

  // SR-04: secure reset values, state LOCKED and fail counter zero
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      state_q      <= lbx_pkg::LOCKED;
      fail_count_q <= 2'd0;
      match_q      <= 1'b0;
    end else begin
      state_q      <= state_d;
      fail_count_q <= fail_count_d;
      // SR-05: full-width compare in one cycle; only the match bit is stored, never the password
      if (state_q == lbx_pkg::LOCKED && pw_valid_i) match_q <= (pw_data_i == otp_passwd_i);
    end
  end

  assign auth_state_o    = state_q;
  assign fail_count_o    = fail_count_q;
  assign lockout_pulse_o = (state_d == lbx_pkg::LOCKOUT) && (state_q != lbx_pkg::LOCKOUT);

endmodule
