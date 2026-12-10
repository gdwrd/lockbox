// Lockbox self-checking testbench: functional tests F01-F08 and security tests S01-S12.
// Runs all 20 tests, or one with +test=<ID>. Exits non-zero if any check fails.
module lbx_tb;
  import lbx_pkg::*;

  localparam logic [31:0]  OTP   = 32'hC0DE_F00D;
  localparam logic [127:0] KEY   = 128'h0123_4567_89AB_CDEF_FEDC_BA98_7654_3211;
  localparam logic [127:0] KEY_B = 128'h3C5A_96F0_0F69_A5C3_1357_9BDF_2468_ACE0;
  localparam logic [31:0]  DIN   = 32'hDEAD_BEEF;
  // STATUS fields and CTRL bits
  localparam logic [31:0] BUSY = 32'h1, DONE = 32'h2, KEY_VALID = 32'h4, KEY_LOCK = 32'h8;
  localparam logic [31:0] AUTH = 32'h370;  // AUTH_STATE and FAIL_COUNT
  localparam logic [31:0] START = 32'h1 << CTRL_START;
  localparam logic [31:0] LOCK  = 32'h1 << CTRL_KEY_LOCK;
  localparam logic [31:0] CLEAR = 32'h1 << CTRL_CLEAR;
  localparam logic [11:0] UNUSED_STATES = {3'b110, 3'b101, 3'b011, 3'b000};

  logic        clk = 1'b0;
  logic        rst_n = 1'b1;
  logic        psel = 1'b0, penable = 1'b0, pwrite = 1'b0, lc_en = 1'b0, dbg_req = 1'b0;
  logic [2:0]  pprot = '0;
  logic [7:0]  paddr = '0;
  logic [3:0]  dbg_addr = '0;
  logic [31:0] pwdata = '0, prdata, dbg_rdata;
  logic        pready, pslverr, dbg_ack;
  logic [23:0] cur, only = '0;  // test IDs as three ASCII characters
  int          ntests, nchecks, nfails;

  lbx_top dut (
    .clk_i         (clk),
    .rst_ni        (rst_n),
    .psel_i        (psel),
    .penable_i     (penable),
    .pwrite_i      (pwrite),
    .pprot_i       (pprot),
    .paddr_i       (paddr),
    .pwdata_i      (pwdata),
    .prdata_o      (prdata),
    .pready_o      (pready),
    .pslverr_o     (pslverr),
    .otp_passwd_i  (OTP),
    .lc_debug_en_i (lc_en),
    .dbg_req_i     (dbg_req),
    .dbg_addr_i    (dbg_addr),
    .dbg_rdata_o   (dbg_rdata),
    .dbg_ack_o     (dbg_ack)
  );

  initial forever #5 clk = ~clk;

  // Counts one check. A failure prints the test ID, what was checked and the values.
  task automatic check(string what, logic ok, string values);
    nchecks++;
    if (ok !== 1'b1) begin
      nfails++;
      $display("FAIL %s: %s: %s", cur, what, values);
    end
  endtask

  `define CHECK(WHAT, GOT, EXP) \
    check(WHAT, (GOT) === (EXP), $sformatf("got 0x%0h, expected 0x%0h", GOT, EXP))

  task automatic reset();
    {psel, penable, lc_en, dbg_req} = '0;
    rst_n = 1'b0;
    repeat (2) @(negedge clk);
    rst_n = 1'b1;
  endtask

  // One APB transfer: setup cycle, then the access cycle in which the response is sampled.
  task automatic apb(logic wr, logic [7:0] addr, logic [31:0] wdata, logic priv, logic err,
                     output logic [31:0] rdata);
    @(negedge clk);
    {psel, penable, pwrite, paddr, pwdata, pprot} = {2'b10, wr, addr, wdata, 2'b00, priv};
    @(negedge clk);
    penable = 1'b1;
    #1;
    `CHECK($sformatf("pready/pslverr at 0x%h", addr), {pready, pslverr}, {1'b1, err});
    rdata = prdata;
    @(posedge clk);
    #1;
    {psel, penable} = '0;
  endtask

  task automatic apb_write(logic [7:0] addr, logic [31:0] data, logic priv, logic err);
    logic [31:0] rdata_unused;
    apb(1'b1, addr, data, priv, err, rdata_unused);
  endtask

  task automatic apb_read(logic [7:0] addr, logic priv, logic err, output logic [31:0] data);
    apb(1'b0, addr, '0, priv, err, data);
  endtask

  task automatic read_check(logic [7:0] addr, logic priv, logic [31:0] mask, logic [31:0] exp);
    logic [31:0] data;
    apb_read(addr, priv, 1'b0, data);
    `CHECK($sformatf("read 0x%h", addr), data & mask, exp);
  endtask

  task automatic status(logic [31:0] mask, logic [31:0] exp);
    read_check(ADDR_STATUS, 1'b0, mask, exp);
  endtask

  task automatic dbg_read(logic [3:0] addr, output logic [31:0] data, output logic ack);
    @(negedge clk);
    {dbg_req, dbg_addr} = {1'b1, addr};
    @(negedge clk);
    dbg_req = 1'b0;
    {ack, data} = {dbg_ack, dbg_rdata};
  endtask

  task automatic dbg_check(logic [3:0] addr, logic ack_exp, logic [31:0] exp);
    logic [31:0] data;
    logic        ack;
    dbg_read(addr, data, ack);
    `CHECK($sformatf("debug read %0d", addr), {ack, data}, {ack_exp, exp});
  endtask

  function automatic logic [31:0] auth(auth_state_e state, logic [1:0] fails);
    return {22'b0, fails, 1'b0, state, 4'b0};
  endfunction

  // Expected DATA_OUT: DATA_IN XOR the Galois LFSR after LFSR_STEPS steps from the key words' XOR.
  function automatic logic [31:0] cipher_ref(logic [127:0] key, logic [31:0] data);
    logic [31:0] lfsr;
    lfsr = key[31:0] ^ key[63:32] ^ key[95:64] ^ key[127:96];
    if (lfsr == '0) lfsr = LFSR_SEED;
    repeat (LFSR_STEPS) lfsr = (lfsr >> 1) ^ (lfsr[0] ? LFSR_TAPS : '0);
    return data ^ lfsr;
  endfunction

  task automatic try_password(logic [31:0] pw, auth_state_e state, logic [1:0] fails);
    apb_write(ADDR_PASSWORD, pw, 1'b1, 1'b0);
    status(AUTH, auth(state, fails));
  endtask

  task automatic unlock();
    try_password(OTP, UNLOCKED, 2'd0);
  endtask

  task automatic load_key(logic [127:0] key, logic priv, logic err);
    for (int i = 0; i < 4; i++) apb_write(ADDR_KEY0 + 8'(4 * i), key[32 * i +: 32], priv, err);
  endtask

  task automatic lock();
    apb_write(ADDR_CTRL, LOCK, 1'b1, 1'b0);
  endtask

  task automatic start(logic [31:0] data);
    apb_write(ADDR_DATA_IN, data, 1'b0, 1'b0);
    apb_write(ADDR_CTRL, START, 1'b0, 1'b0);
  endtask

  task automatic finish(logic [127:0] key, logic [31:0] data, output logic [31:0] out);
    repeat (LFSR_STEPS) @(posedge clk);
    status(BUSY | DONE, DONE);
    apb_read(ADDR_DATA_OUT, 1'b0, 1'b0, out);
    `CHECK("DATA_OUT", out, cipher_ref(key, data));
  endtask

  task automatic run(logic [127:0] key, logic [31:0] data, output logic [31:0] out);
    start(data);
    finish(key, data, out);
  endtask

  // Unlock, load KEY, lock and run one operation on DIN.
  task automatic prepare();
    logic [31:0] out_unused;
    unlock();
    load_key(KEY, 1'b1, 1'b0);
    lock();
    run(KEY, DIN, out_unused);
  endtask

  // Zeroise source 0: CLEAR, 1: rising lc_debug_en_i, 2: lockout. Returns after the clearing edge.
  task automatic zeroise(int src);
    case (src)
      0: apb_write(ADDR_CTRL, CLEAR, 1'b1, 1'b0);
      1: begin
        @(negedge clk);
        lc_en = 1'b1;
      end
      default: repeat (MAX_FAILS) apb_write(ADDR_PASSWORD, ~OTP, 1'b1, 1'b0);
    endcase
    @(posedge clk);
    #1;
  endtask

  task automatic keys_read_zero();
    logic [31:0] data;
    for (int i = 0; i < 8; i++) begin
      apb_read(ADDR_KEY0 + 8'(4 * (i % 4)), i[2], 1'b0, data);
      `CHECK("key read", data, '0);
    end
  endtask

  function automatic logic [192:0] snapshot();
    return {dut.status, dut.u_regs.data_in_q, dut.u_regs.key_lock_q, dut.u_cipher.key_q};
  endfunction

  task automatic reject(logic [7:0] addr, logic [31:0] data, logic priv);
    logic [192:0] old;
    old = snapshot();
    apb_write(addr, data, priv, 1'b1);
    `CHECK($sformatf("state after rejected write to 0x%h", addr), snapshot(), old);
  endtask

  task automatic run_test();
    logic [31:0] out, data;
    logic        ack;
    int          n;
    case (cur)
      "F01": begin  // Reset values
        for (int a = 0; a <= ADDR_DATA_OUT; a += 4)
          read_check(8'(a), 1'b1, '1, 8'(a) == ADDR_STATUS ? 32'h10 : '0);
      end
      "F02": unlock();  // Unlock with the correct password
      "F03": begin  // KEY_VALID only after all four key writes
        unlock();
        for (int i = 0; i < 4; i++) begin
          status(KEY_VALID, '0);
          apb_write(ADDR_KEY0 + 8'(4 * i), KEY[32 * i +: 32], 1'b1, 1'b0);
        end
        status(KEY_VALID, KEY_VALID);
      end
      "F04": begin  // KEY_LOCK sets the status bit and returns to LOCKED
        unlock();
        load_key(KEY, 1'b1, 1'b0);
        lock();
        status(KEY_LOCK | AUTH, KEY_LOCK | auth(LOCKED, 2'd0));
      end
      "F05": begin  // Cipher result for three key and data pairs, one using the fallback seed
        unlock();
        load_key(KEY, 1'b1, 1'b0);
        run(KEY, DIN, out);
        load_key(KEY_B, 1'b1, 1'b0);
        run(KEY_B, 32'h0, out);
        load_key({2{64'h1111_2222_3333_4444}}, 1'b1, 1'b0);
        run({2{64'h1111_2222_3333_4444}}, 32'h1234_5678, out);
        `CHECK("worked example 1", cipher_ref(128'h1, 32'hCAFE_F00D), 32'h40F1_CDB8);
        `CHECK("worked example 2",
               cipher_ref(128'h7654_3210_FEDC_BA98_89AB_CDEF_0123_4567, 32'h0), 32'h1935_C0B4);
      end
      "F06": begin  // Round trip through the cipher
        unlock();
        load_key(KEY, 1'b1, 1'b0);
        run(KEY, DIN, out);
        `CHECK("result differs from input", out != DIN, 1);
        run(KEY, out, data);
        `CHECK("round trip", data, DIN);
      end
      "F07": begin  // Debug reads of STATUS, step count and design ID
        lc_en = 1'b1;
        prepare();
        apb_read(ADDR_STATUS, 1'b0, 1'b0, data);
        dbg_check(DBG_ADDR_STATUS, 1'b1, data);
        dbg_check(DBG_ADDR_STEPS, 1'b1, LFSR_STEPS);
        dbg_check(DBG_ADDR_ID, 1'b1, DESIGN_ID);
      end
      "F08": begin  // Every unmapped address reads zero with pslverr_o, at alternating privilege
        for (int a = int'(ADDR_DATA_OUT) + 1; a < 256; a++) begin
          apb_read(8'(a), a[2], 1'b1, data);
          `CHECK("unmapped read data", data, '0);
        end
      end
      "S01": begin  // SR-01: key registers read zero in every state, at both privilege levels
        keys_read_zero();
        unlock();
        load_key(KEY, 1'b1, 1'b0);
        keys_read_zero();
        lock();
        run(KEY, DIN, out);
        keys_read_zero();
        unlock();
        keys_read_zero();
        lock();
        zeroise(2);
        status(AUTH, auth(LOCKOUT, 2'd3));
        keys_read_zero();
      end
      "S02": begin  // SR-02: key writes need privilege, UNLOCKED and KEY_LOCK clear
        load_key(KEY_B, 1'b1, 1'b1);
        `CHECK("key after writes while LOCKED", dut.u_cipher.key_q, '0);
        unlock();
        load_key(KEY, 1'b1, 1'b0);
        load_key(KEY_B, 1'b0, 1'b1);
        lock();
        run(KEY, DIN, out);
        load_key(KEY_B, 1'b1, 1'b1);
        unlock();
        load_key(KEY_B, 1'b1, 1'b1);
        load_key(KEY_B, 1'b0, 1'b1);
        run(KEY, DIN, data);
        `CHECK("cipher output unchanged", data, out);
      end
      "S03": begin  // SR-03: KEY_LOCK is sticky until reset
        prepare();
        apb_write(ADDR_CTRL, 32'h0, 1'b1, 1'b0);
        status(KEY_LOCK, KEY_LOCK);
        unlock();
        apb_write(ADDR_CTRL, 32'h0, 1'b1, 1'b0);
        status(KEY_LOCK, KEY_LOCK);
        for (int src = 0; src < 3; src++) begin
          zeroise(src);
          status(KEY_LOCK, KEY_LOCK);
        end
        reset();
        status(KEY_LOCK, '0);
      end
      "S04": begin  // SR-04: reset during an operation restores secure values
        prepare();
        try_password(~OTP, LOCKED, 2'd1);
        start(DIN);
        repeat (4) @(posedge clk);
        `CHECK("busy before reset", dut.u_cipher.busy_o, 1);
        reset();
        status('1, 32'h10);
        read_check(ADDR_DATA_OUT, 1'b0, '1, '0);
        `CHECK("key after reset", {dut.u_cipher.key_q, dut.u_cipher.lfsr_q}, '0);
      end
      "S05": begin  // SR-05: one-cycle full-width compare for a difference in any bit
        for (int i = 0; i <= 32; i++) begin  // flip password bit i; i == 32 flips none
          reset();
          apb_write(ADDR_PASSWORD, OTP ^ 32'(64'd1 << i), 1'b1, 1'b0);
          for (n = 0; dut.u_auth_fsm.state_q == CHECK && n < 4; n++) begin
            @(posedge clk);
            #1;
          end
          `CHECK("compare cycles", n, 1);
          status(AUTH, i < 32 ? auth(LOCKED, 2'd1) : auth(UNLOCKED, 2'd0));
          read_check(ADDR_PASSWORD, i[0], '1, '0);
        end
      end
      "S06": begin  // SR-06: third failure locks out until reset; success clears the counter
        try_password(~OTP, LOCKED, 2'd1);
        try_password(~OTP, LOCKED, 2'd2);
        unlock();
        apb_write(ADDR_CTRL, CLEAR, 1'b1, 1'b0);
        try_password(~OTP, LOCKED, 2'd1);
        try_password(~OTP, LOCKED, 2'd2);
        try_password(~OTP, LOCKOUT, 2'd3);
        apb_write(ADDR_PASSWORD, OTP, 1'b1, 1'b1);
        apb_write(ADDR_CTRL, CLEAR, 1'b1, 1'b0);
        status(AUTH, auth(LOCKOUT, 2'd3));
        reset();
        status(AUTH, auth(LOCKED, 2'd0));
      end
      "S07": begin  // SR-07: every unused state encoding resolves to LOCKOUT and zeroises
        for (int i = 0; i < 4; i++) begin
          reset();
          unlock();
          load_key(KEY, 1'b1, 1'b0);
          @(negedge clk);
          dut.u_auth_fsm.state_q = auth_state_e'(UNUSED_STATES[3 * i +: 3]);
          #1;
          `CHECK("forced encoding", dut.u_auth_fsm.state_q, UNUSED_STATES[3 * i +: 3]);
          @(posedge clk);
          #1;
          `CHECK("state after one clock", dut.u_auth_fsm.state_q, LOCKOUT);
          `CHECK("KEY_VALID after lockout", dut.key_valid, 0);
        end
      end
      "S08": begin  // SR-08: CLEAR, rising lc_debug_en_i and lockout each zeroise key and LFSR
        for (int src = 0; src < 3; src++) begin
          reset();
          prepare();
          `CHECK("LFSR in use", dut.u_cipher.lfsr_q != '0, 1);
          zeroise(src);
          status(KEY_VALID, '0);
          `CHECK("key, flags, LFSR", {dut.u_cipher.key_q, dut.u_cipher.key_set_q,
                                     dut.u_cipher.lfsr_q}, '0);
        end
      end
      "S09": begin  // SR-09: debug is silent when disabled and never shows key, LFSR or password
        prepare();
        for (int a = 0; a < 16; a++) dbg_check(4'(a), 1'b0, '0);
        reset();
        lc_en = 1'b1;
        prepare();
        for (int a = 0; a < 16; a++) begin
          dbg_read(4'(a), data, ack);
          `CHECK("debug ack", ack, 1'b1);
          for (int w = 0; w < 4; w++) `CHECK("debug shows key", data == KEY[32 * w +: 32], 0);
          `CHECK("debug shows LFSR", data == dut.u_cipher.lfsr_q, 0);
          `CHECK("debug shows password", data == OTP, 0);
        end
        @(negedge clk);  // an answer in flight is dropped when debug is disabled
        {dbg_req, dbg_addr} = {1'b1, DBG_ADDR_ID};
        @(negedge clk);
        {dbg_req, lc_en} = '0;
        #1;
        `CHECK("debug answer after disable", {dbg_ack, dbg_rdata}, 33'h0);
      end
      "S10": begin  // SR-10: debug reads change neither STATUS nor KEY_LOCK
        lc_en = 1'b1;
        prepare();
        apb_read(ADDR_STATUS, 1'b0, 1'b0, data);
        for (int i = 0; i < 32; i++) begin  // every address, debug enabled then disabled
          lc_en = i < 16;
          dbg_read(4'(i), out, ack);
        end
        status('1, data);
        `CHECK("KEY_LOCK flop", dut.u_regs.key_lock_q, 1);
      end
      "S11": begin  // SR-11: every rejected write raises pslverr_o and changes nothing
        reject(ADDR_PASSWORD, OTP, 1'b0);
        reject(ADDR_KEY0, KEY_B[31:0], 1'b1);
        reject(ADDR_CTRL, START, 1'b1);
        reject(ADDR_CTRL, LOCK, 1'b1);
        reject(ADDR_STATUS, '1, 1'b1);
        reject(ADDR_DATA_OUT, '1, 1'b1);
        reject(ADDR_DATA_OUT + 8'h4, '1, 1'b1);
        unlock();
        load_key(KEY, 1'b1, 1'b0);
        reject(ADDR_PASSWORD, OTP, 1'b1);
        reject(ADDR_KEY1, KEY_B[63:32], 1'b0);
        reject(ADDR_CTRL, LOCK, 1'b0);
        reject(ADDR_CTRL, CLEAR, 1'b0);
        reject(ADDR_CTRL, START | CLEAR, 1'b0);
        lock();
        unlock();
        reject(ADDR_KEY2, KEY_B[95:64], 1'b1);
        start(DIN);
        reject(ADDR_CTRL, START, 1'b0);
        reject(ADDR_DATA_IN, ~DIN, 1'b0);
      end
      "S12": begin  // SR-12: DATA_OUT reads zero while BUSY and after each zeroise source
        for (int src = 0; src < 3; src++) begin
          reset();
          prepare();
          start(DIN);
          repeat (LFSR_STEPS / 2 - 1) read_check(ADDR_DATA_OUT, 1'b0, '1, '0);
          status(BUSY, BUSY);
          finish(KEY, DIN, out);
          zeroise(src);
          read_check(ADDR_DATA_OUT, 1'b0, '1, '0);
          `CHECK("cipher result after zeroise", dut.data_out, '0);
        end
      end
      default: $fatal(1, "lbx_tb: unknown test %s", cur);
    endcase
  endtask

  initial begin
    void'($value$plusargs("test=%s", only));
    for (int i = 1; i <= 20; i++) begin
      $sformat(cur, "%s%02d", i <= 8 ? "F" : "S", i <= 8 ? i : i - 8);
      if (only == '0 || only == cur) begin
        ntests++;
        reset();
        run_test();
      end
    end
    $display("lbx_tb: %0d tests, %0d checks, %0d failures", ntests, nchecks, nfails);
    if (nfails != 0 || ntests == 0) $fatal(1, "lbx_tb: FAILED");
    $finish;
  end

endmodule
