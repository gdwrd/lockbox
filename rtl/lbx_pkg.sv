// Lockbox shared definitions: register map, unlock states, debug map and cipher constants.
package lbx_pkg;

  // APB register offsets
  localparam logic [7:0] ADDR_CTRL     = 8'h00;
  localparam logic [7:0] ADDR_STATUS   = 8'h04;
  localparam logic [7:0] ADDR_PASSWORD = 8'h08;
  localparam logic [7:0] ADDR_KEY0     = 8'h0C;
  localparam logic [7:0] ADDR_KEY1     = 8'h10;
  localparam logic [7:0] ADDR_KEY2     = 8'h14;
  localparam logic [7:0] ADDR_KEY3     = 8'h18;
  localparam logic [7:0] ADDR_DATA_IN  = 8'h1C;
  localparam logic [7:0] ADDR_DATA_OUT = 8'h20;

  // CTRL bit positions
  localparam int unsigned CTRL_START    = 0;
  localparam int unsigned CTRL_KEY_LOCK = 1;
  localparam int unsigned CTRL_CLEAR    = 2;

  // Unlock FSM states. The four unused encodings resolve to LOCKOUT.
  typedef enum logic [2:0] {
    LOCKED   = 3'b001,
    CHECK    = 3'b010,
    UNLOCKED = 3'b100,
    LOCKOUT  = 3'b111
  } auth_state_e;

  // Debug port addresses. All other addresses read zero.
  localparam logic [3:0] DBG_ADDR_STATUS = 4'h0;
  localparam logic [3:0] DBG_ADDR_STEPS  = 4'h1;
  localparam logic [3:0] DBG_ADDR_ID     = 4'h2;

  localparam logic [31:0] DESIGN_ID = 32'h4C42_0100;  // "LB", version 1.0

  localparam int unsigned MAX_FAILS  = 3;             // failures that force LOCKOUT, at most 3
  localparam int unsigned LFSR_STEPS = 32;            // keystream steps per operation
  localparam logic [31:0] LFSR_TAPS  = 32'h8020_0003; // Galois taps: x^32 + x^22 + x^2 + x + 1
  localparam logic [31:0] LFSR_SEED  = 32'h5A5A_A5A5; // used when the key words XOR to zero

endpackage
