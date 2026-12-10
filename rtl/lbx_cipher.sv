// Lockbox cipher: write-only key store, zeroisation and LFSR keystream data path.
// The key has no output port; the LFSR load is the only place it is read.
module lbx_cipher (
  input  logic        clk_i,
  input  logic        rst_ni,
  input  logic        lc_debug_en_i,
  input  logic        lockout_pulse_i,
  input  logic [3:0]  key_we_i,
  input  logic [31:0] key_wdata_i,
  input  logic [31:0] data_in_i,
  input  logic        start_i,
  input  logic        clear_i,
  output logic [31:0] data_out_o,
  output logic        busy_o,
  output logic        done_o,
  output logic        key_valid_o,
  output logic [5:0]  step_count_o
);

  logic [127:0] key_q;
  logic [3:0]   key_set_q;
  logic [31:0]  lfsr_q, lfsr_d, key_xor, data_out_q;
  logic [5:0]   step_count_q;
  logic         busy_q, done_q, lc_debug_en_q, zeroise, last_step;

  // SR-08: zeroise on CLEAR, on entry to LOCKOUT and on a rising lc_debug_en_i
  assign zeroise   = clear_i | lockout_pulse_i | (lc_debug_en_i & ~lc_debug_en_q);
  assign key_xor   = key_q[31:0] ^ key_q[63:32] ^ key_q[95:64] ^ key_q[127:96];
  assign lfsr_d    = (lfsr_q >> 1) ^ (lfsr_q[0] ? lbx_pkg::LFSR_TAPS : 32'h0);
  assign last_step = step_count_q == 6'(lbx_pkg::LFSR_STEPS - 1);

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      // SR-04: key, flags and all cipher state reset to zero
      lc_debug_en_q <= 1'b0;
      key_q         <= '0;
      key_set_q     <= '0;
      lfsr_q        <= '0;
      step_count_q  <= '0;
      data_out_q    <= '0;
      busy_q        <= 1'b0;
      done_q        <= 1'b0;
    end else begin
      lc_debug_en_q <= lc_debug_en_i;
      if (zeroise) begin
        // SR-08, SR-12: zeroise wipes the key, the LFSR and DATA_OUT, and overrides all else
        key_q        <= '0;
        key_set_q    <= '0;
        lfsr_q       <= '0;
        step_count_q <= '0;
        data_out_q   <= '0;
        busy_q       <= 1'b0;
        done_q       <= 1'b0;
      end else begin
        for (int i = 0; i < 4; i++) begin
          if (key_we_i[i]) begin
            key_q[32*i +: 32] <= key_wdata_i;
            key_set_q[i]      <= 1'b1;
          end
        end
        if (start_i) begin
          // Fallback seed keeps the LFSR from sticking at zero
          lfsr_q       <= (key_xor == '0) ? lbx_pkg::LFSR_SEED : key_xor;
          step_count_q <= '0;
          data_out_q   <= '0;
          busy_q       <= 1'b1;
          done_q       <= 1'b0;
        end else if (busy_q) begin
          lfsr_q       <= lfsr_d;
          step_count_q <= step_count_q + 6'd1;
          if (last_step) begin
            data_out_q <= data_in_i ^ lfsr_d;  // SR-12: DATA_OUT carries only the finished result
            busy_q     <= 1'b0;
            done_q     <= 1'b1;
          end
        end
      end
    end
  end

  assign data_out_o   = data_out_q;
  assign busy_o       = busy_q;
  assign done_o       = done_q;
  assign key_valid_o  = &key_set_q;
  assign step_count_o = step_count_q;

endmodule
