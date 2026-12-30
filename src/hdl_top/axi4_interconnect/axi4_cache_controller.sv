module axi_cache_controller #(
  parameter int NO_OF_SLAVES    = 2,
  parameter int ADDRESS_WIDTH   = 32,
  parameter int DATA_WIDTH      = 32,
  parameter int ID_WIDTH        = 4,
  parameter int MASTER_BITS     = 2,
  parameter int EXT_ID_WIDTH    = ID_WIDTH + MASTER_BITS,
  parameter int SLAVE_MEM_SIZE  = 12,

  // Cache parameters
  parameter int CACHE_LINE_SIZE = 16,
  parameter int NUM_SETS        = 64,
  parameter int ASSOCIATIVITY   = 4,
  parameter int NUM_MSHR        = 4,

  // Attributes that are only passed on : {lock[1:0], prot[2:0], qos[3:0], region[3:0]}
  localparam int ATTR_WIDTH     = 13
)(
  input  logic aclk,
  input  logic aresetn,

  // WRITE ADDRESS (input from interconnect)
  input  logic [NO_OF_SLAVES-1:0]       cache_awvalid,
  output logic [NO_OF_SLAVES-1:0]       cache_awready,
  input  logic [EXT_ID_WIDTH-1:0]       cache_awid    [NO_OF_SLAVES],
  input  logic [ADDRESS_WIDTH-1:0]      cache_awaddr  [NO_OF_SLAVES],
  input  logic [7:0]                    cache_awlen   [NO_OF_SLAVES],
  input  logic [2:0]                    cache_awsize  [NO_OF_SLAVES],
  input  logic [1:0]                    cache_awburst [NO_OF_SLAVES],
  input  logic [3:0]                    cache_awcache [NO_OF_SLAVES],
  input  logic [ATTR_WIDTH-1:0]         cache_awattr  [NO_OF_SLAVES],

  // WRITE DATA (input from interconnect)
  input  logic [NO_OF_SLAVES-1:0]       cache_wvalid,
  output logic [NO_OF_SLAVES-1:0]       cache_wready,
  input  logic [DATA_WIDTH-1:0]         cache_wdata   [NO_OF_SLAVES],
  input  logic [(DATA_WIDTH/8)-1:0]     cache_wstrb   [NO_OF_SLAVES],
  input  logic [NO_OF_SLAVES-1:0]       cache_wlast,

  // WRITE RESPONSE (output to interconnect)
  output logic [NO_OF_SLAVES-1:0]       cache_bvalid,
  input  logic [NO_OF_SLAVES-1:0]       cache_bready,
  output logic [EXT_ID_WIDTH-1:0]       cache_bid     [NO_OF_SLAVES],
  output logic [1:0]                    cache_bresp   [NO_OF_SLAVES],

  // READ ADDRESS (input from interconnect)
  input  logic [NO_OF_SLAVES-1:0]       cache_arvalid,
  output logic [NO_OF_SLAVES-1:0]       cache_arready,
  input  logic [EXT_ID_WIDTH-1:0]       cache_arid    [NO_OF_SLAVES],
  input  logic [ADDRESS_WIDTH-1:0]      cache_araddr  [NO_OF_SLAVES],
  input  logic [7:0]                    cache_arlen   [NO_OF_SLAVES],
  input  logic [2:0]                    cache_arsize  [NO_OF_SLAVES],
  input  logic [1:0]                    cache_arburst [NO_OF_SLAVES],
  input  logic [3:0]                    cache_arcache [NO_OF_SLAVES],
  input  logic [ATTR_WIDTH-1:0]         cache_arattr  [NO_OF_SLAVES],

  // READ DATA (output to interconnect)
  output logic [NO_OF_SLAVES-1:0]       cache_rvalid,
  input  logic [NO_OF_SLAVES-1:0]       cache_rready,
  output logic [DATA_WIDTH-1:0]         cache_rdata   [NO_OF_SLAVES],
  output logic [EXT_ID_WIDTH-1:0]       cache_rid     [NO_OF_SLAVES],
  output logic [1:0]                    cache_rresp   [NO_OF_SLAVES],
  output logic [NO_OF_SLAVES-1:0]       cache_rlast,

  // WRITE ADDRESS (to slave)
  output logic [NO_OF_SLAVES-1:0]       s_awvalid,
  input  logic [NO_OF_SLAVES-1:0]       s_awready,
  output logic [ADDRESS_WIDTH-1:0]      s_awaddr  [NO_OF_SLAVES],
  output logic [EXT_ID_WIDTH-1:0]       s_awid    [NO_OF_SLAVES],
  output logic [7:0]                    s_awlen   [NO_OF_SLAVES],
  output logic [2:0]                    s_awsize  [NO_OF_SLAVES],
  output logic [1:0]                    s_awburst [NO_OF_SLAVES],
  output logic [3:0]                    s_awcache [NO_OF_SLAVES],
  output logic [ATTR_WIDTH-1:0]         s_awattr  [NO_OF_SLAVES],

  // WRITE DATA (to slave)
  output logic [NO_OF_SLAVES-1:0]       s_wvalid,
  input  logic [NO_OF_SLAVES-1:0]       s_wready,
  output logic [DATA_WIDTH-1:0]         s_wdata   [NO_OF_SLAVES],
  output logic [(DATA_WIDTH/8)-1:0]     s_wstrb   [NO_OF_SLAVES],
  output logic [NO_OF_SLAVES-1:0]       s_wlast,

  // WRITE RESPONSE (from slave)
  input  logic [NO_OF_SLAVES-1:0]       s_bvalid,
  output logic [NO_OF_SLAVES-1:0]       s_bready,
  input  logic [1:0]                    s_bresp   [NO_OF_SLAVES],
  input  logic [EXT_ID_WIDTH-1:0]       s_bid     [NO_OF_SLAVES],

  // READ ADDRESS (to slave)
  output logic [NO_OF_SLAVES-1:0]       s_arvalid,
  input  logic [NO_OF_SLAVES-1:0]       s_arready,
  output logic [ADDRESS_WIDTH-1:0]      s_araddr  [NO_OF_SLAVES],
  output logic [EXT_ID_WIDTH-1:0]       s_arid    [NO_OF_SLAVES],
  output logic [7:0]                    s_arlen   [NO_OF_SLAVES],
  output logic [2:0]                    s_arsize  [NO_OF_SLAVES],
  output logic [1:0]                    s_arburst [NO_OF_SLAVES],
  output logic [3:0]                    s_arcache [NO_OF_SLAVES],
  output logic [ATTR_WIDTH-1:0]         s_arattr  [NO_OF_SLAVES],

  // READ DATA (from slave)
  input  logic [NO_OF_SLAVES-1:0]       s_rvalid,
  output logic [NO_OF_SLAVES-1:0]       s_rready,
  input  logic [DATA_WIDTH-1:0]         s_rdata   [NO_OF_SLAVES],
  input  logic [EXT_ID_WIDTH-1:0]       s_rid     [NO_OF_SLAVES],
  input  logic [1:0]                    s_rresp   [NO_OF_SLAVES],
  input  logic [NO_OF_SLAVES-1:0]       s_rlast
);

  // =========================================================================
  // DERIVED PARAMETERS
  // =========================================================================
  // At least one bit, so that one slave also works
  localparam int SLAVE_IDX_BITS   = (NO_OF_SLAVES > 1) ? $clog2(NO_OF_SLAVES) : 1;
  localparam int OFFSET_BITS      = $clog2(CACHE_LINE_SIZE);
  localparam int INDEX_BITS       = $clog2(NUM_SETS);
  localparam int TAG_BITS         = ADDRESS_WIDTH - OFFSET_BITS - INDEX_BITS;
  localparam int WORDS_PER_LINE   = CACHE_LINE_SIZE / (DATA_WIDTH / 8);
  localparam int WORD_OFFSET_BITS = $clog2(WORDS_PER_LINE);

  // =========================================================================
  // INTERNAL SIGNAL ALIASES
  // =========================================================================
  logic [ADDRESS_WIDTH-1:0]    rd_req_addr  [NO_OF_SLAVES];
  logic [EXT_ID_WIDTH-1:0]     rd_req_id    [NO_OF_SLAVES];
  logic                        wr_req_valid [NO_OF_SLAVES];
  logic [ADDRESS_WIDTH-1:0]    wr_req_addr  [NO_OF_SLAVES];
  logic [EXT_ID_WIDTH-1:0]     wr_req_id    [NO_OF_SLAVES];
  logic                        wr_req_ready [NO_OF_SLAVES];
  logic                        wr_data_valid[NO_OF_SLAVES];
  logic                        wr_data_last [NO_OF_SLAVES];
  logic [DATA_WIDTH-1:0]       wr_data      [NO_OF_SLAVES];
  logic [(DATA_WIDTH/8)-1:0]   wr_strb      [NO_OF_SLAVES];

  always_comb begin
    for (int m = 0; m < NO_OF_SLAVES; m++) begin
      rd_req_addr[m]   = cache_araddr[m];
      rd_req_id[m]     = cache_arid[m];
      wr_req_valid[m]  = cache_awvalid[m];
      wr_req_addr[m]   = cache_awaddr[m];
      wr_req_id[m]     = cache_awid[m];
      wr_data_valid[m] = cache_wvalid[m];
      wr_data_last[m]  = cache_wlast[m];
      wr_data[m]       = cache_wdata[m];
      wr_strb[m]       = cache_wstrb[m];
    end
  end

  // =========================================================================
  // CACHE POLICY DECODE
  //
  //   AxCACHE              hit                          miss
  //   000x device          write back and drop the      forward, not cached
  //   001x non cacheable     line, then forward
  //   write back read      from the line                refill if ARCACHE[2], else forward
  //   write back write     into the line, dirty         refill if AWCACHE[3], else forward
  //   write through read   from the line                refill if ARCACHE[2], else forward
  //   write through write  forward and update the line  forward, then refill if AWCACHE[3]
  //
  // A forwarded request reaches the slave as the master sent it, and its response
  // is the response of the slave. The reserved values, cacheable but not
  // modifiable, are forwarded like non cacheable.
  // =========================================================================
  typedef struct packed {
    logic write_back;
    logic write_through;
    logic read_allocate;
    logic write_allocate;
    logic cacheable;
    logic device;
    logic modifiable;
    logic bufferable;
  } axi_cache_policy_s;

  axi_cache_policy_s wr_policy [NO_OF_SLAVES];
  axi_cache_policy_s rd_policy [NO_OF_SLAVES];

  function automatic axi_cache_policy_s axi_decode_cache_policy(
    input logic [3:0] axcache,
    input logic       is_read
  );
    axi_cache_policy_s p;
    p = '{default: '0};
    p.bufferable = axcache[0];
    p.modifiable = axcache[1];
    if (axcache == 4'b0000 || axcache == 4'b0001) begin
      p.device     = 1'b1;
      p.modifiable = 1'b0;
      return p;
    end
    if (axcache[3:2] == 2'b00 || !axcache[1]) begin
      p.cacheable = 1'b0;
      return p;
    end
    p.cacheable = 1'b1;
    case (axcache)
      4'b1010, 4'b0110, 4'b1110: p.write_through = 1'b1;
      4'b1011, 4'b0111, 4'b1111: p.write_back    = 1'b1;
      default:                    p.write_through = 1'b1;
    endcase
    if (is_read) p.read_allocate  = axcache[2];
    else         p.write_allocate = axcache[3];
    return p;
  endfunction

  always_comb begin
    for (int s = 0; s < NO_OF_SLAVES; s++) begin
      wr_policy[s] = axi_decode_cache_policy(cache_awcache[s], 1'b0);
      rd_policy[s] = axi_decode_cache_policy(cache_arcache[s], 1'b1);
    end
  end

  // =========================================================================
  // SLAVE ADDRESS DECODE
  // =========================================================================
  function automatic logic [SLAVE_IDX_BITS-1:0] decode_slave(
    input logic [ADDRESS_WIDTH-1:0] addr_in
  );
    logic [SLAVE_IDX_BITS-1:0] slave_id;
    slave_id = '1;
    for (int i = 0; i < NO_OF_SLAVES; i++) begin
      if (addr_in >= (i * (1 << SLAVE_MEM_SIZE)) &&
          addr_in <  ((i + 1) * (1 << SLAVE_MEM_SIZE))) begin
        slave_id = i;
        break;
      end
    end
    return slave_id;
  endfunction

  // =========================================================================
  // MSHR STRUCTURE
  // =========================================================================
  typedef struct {
    logic valid;
    logic is_write;
    logic done;
    logic [SLAVE_IDX_BITS-1:0]   master;
    logic [ADDRESS_WIDTH-1:0]           addr;
    logic [INDEX_BITS-1:0]              index;
    logic [TAG_BITS-1:0]                tag;
    logic [$clog2(ASSOCIATIVITY)-1:0]   way;
    logic [SLAVE_IDX_BITS-1:0]    slave;
    logic [7:0]                         beat;
    logic [EXT_ID_WIDTH-1:0]            axi_id;
    logic needs_writeback;
    logic [DATA_WIDTH-1:0]              wdata_buf   [WORDS_PER_LINE];
    logic [(DATA_WIDTH/8)-1:0]          wstrb_buf   [WORDS_PER_LINE];
    logic [7:0]                         wbeat_count;
    logic [1:0]  resp_code;
    logic ar_sent;
    logic wb_done;
    logic wb_error;
    logic wlast_seen;
    logic [7:0] arlen;     // AxLEN of the request, read or write
    // What the request needs
    logic fwd;             // goes to the slave as it is
    logic fwd_done;        // forwarded write answered by the slave
    logic alloc;           // fills the line into way
    logic inval;           // way holds a copy that is dropped, after its write back
    logic update;          // way holds a copy that also takes the write data
    logic [2:0]            axsize;
    logic [1:0]            axburst;
    logic [3:0]            axcache;
    logic [ATTR_WIDTH-1:0] axattr;
  } mshr_t;

  // The same decision at the accept, before it is stored in an MSHR
  typedef struct packed {
    logic fwd;
    logic alloc;
    logic inval;
    logic update;
    logic [$clog2(ASSOCIATIVITY)-1:0] way;
  } plan_t;

  plan_t rd_plan [NO_OF_SLAVES];
  plan_t wr_plan [NO_OF_SLAVES];

  mshr_t mshr [NUM_MSHR];

  logic [$clog2(NUM_MSHR)-1:0] active_r_mshr  [NO_OF_SLAVES];
  logic                         active_r_valid [NO_OF_SLAVES];

  // Refill read address being offered to each slave. Registered, so that the
  // address stays stable from arvalid to arready
  logic [$clog2(NUM_MSHR)-1:0] ar_req_mshr    [NO_OF_SLAVES];
  logic                         ar_req_valid   [NO_OF_SLAVES];

  // =========================================================================
  // ADDRESS DECODE FUNCTIONS
  // =========================================================================
  function automatic logic [TAG_BITS-1:0] get_tag(
    input logic [ADDRESS_WIDTH-1:0] addr
  );
    return addr[ADDRESS_WIDTH-1 : OFFSET_BITS+INDEX_BITS];
  endfunction

  function automatic logic [INDEX_BITS-1:0] get_index(
    input logic [ADDRESS_WIDTH-1:0] addr
  );
    return addr[OFFSET_BITS+INDEX_BITS-1 : OFFSET_BITS];
  endfunction

  function automatic logic [OFFSET_BITS-1:0] get_offset(
    input logic [ADDRESS_WIDTH-1:0] addr
  );
    return addr[OFFSET_BITS-1:0];
  endfunction

  function automatic logic [$clog2(WORDS_PER_LINE)-1:0] get_word_index(
    input logic [ADDRESS_WIDTH-1:0] addr
  );
    logic [OFFSET_BITS-1:0] byte_offset;
    byte_offset = get_offset(addr);
    return byte_offset[OFFSET_BITS-1 : $clog2(DATA_WIDTH/8)];
  endfunction

  // Size a burst steps with inside the line. An INCR burst steps with its AxSIZE, so
  // several beats of a narrow burst use the same word. FIXED and WRAP are not
  // supported by the line, they step one word per beat
  function automatic logic [2:0] get_step_size(
    input logic [2:0] size,
    input logic [1:0] burst
  );
    return (burst == 2'b01) ? size : 3'($clog2(DATA_WIDTH/8));
  endfunction

  // Address of a beat, the first beat can be unaligned
  function automatic logic [ADDRESS_WIDTH-1:0] get_beat_addr(
    input logic [ADDRESS_WIDTH-1:0] addr,
    input logic [2:0]               step_size,
    input logic [7:0]               beat
  );
    if (beat == 0) return addr;
    return ((addr >> step_size) + beat) << step_size;
  endfunction

  // Byte lanes that belong to a beat. All lanes when the beat is as wide as the bus
  function automatic logic [(DATA_WIDTH/8)-1:0] get_beat_lanes(
    input logic [ADDRESS_WIDTH-1:0] addr,
    input logic [2:0]               step_size,
    input logic [7:0]               beat
  );
    logic [ADDRESS_WIDTH-1:0]       beat_addr;
    logic [(DATA_WIDTH/8)-1:0]      lanes;
    int                             first_lane;
    beat_addr  = get_beat_addr(addr, step_size, beat);
    first_lane = (int'(beat_addr[OFFSET_BITS-1:0]) % (DATA_WIDTH/8)) >> step_size << step_size;
    for (int b = 0; b < DATA_WIDTH/8; b++)
      lanes[b] = (b >= first_lane) && (b < first_lane + (1 << step_size));
    return lanes;
  endfunction

  // Lanes a read beat drives. An unaligned first beat has no data below its address
  function automatic logic [(DATA_WIDTH/8)-1:0] get_read_lanes(
    input logic [ADDRESS_WIDTH-1:0] addr,
    input logic [2:0]               step_size,
    input logic [7:0]               beat
  );
    logic [(DATA_WIDTH/8)-1:0]      lanes;
    lanes = get_beat_lanes(addr, step_size, beat);
    if (beat == 0)
      for (int b = 0; b < DATA_WIDTH/8; b++)
        if (b < int'(addr[OFFSET_BITS-1:0]) % (DATA_WIDTH/8)) lanes[b] = 1'b0;
    return lanes;
  endfunction

  // =========================================================================
  // ADDRESS BREAKDOWN SIGNALS
  // =========================================================================
  logic [TAG_BITS-1:0]               rd_tag      [NO_OF_SLAVES];
  logic [INDEX_BITS-1:0]             rd_index    [NO_OF_SLAVES];
  logic [$clog2(WORDS_PER_LINE)-1:0] rd_word_idx [NO_OF_SLAVES];
  logic [$clog2(ASSOCIATIVITY)-1:0]  rd_hit_way  [NO_OF_SLAVES];
  logic [7:0] rd_beat_count [NO_OF_SLAVES];   //for read data beat count tracking
    logic [ADDRESS_WIDTH-1:0]          rd_hit_addr_latched [NO_OF_SLAVES];
  logic [7:0]                        rd_hit_arlen_latched[NO_OF_SLAVES];
  logic [2:0]                        rd_hit_step_latched [NO_OF_SLAVES];
  logic [(DATA_WIDTH/8)-1:0]         rd_lanes     [NO_OF_SLAVES];   // valid lanes of the read beat
  logic [DATA_WIDTH-1:0]             rd_data_hold [NO_OF_SLAVES];   // read data of the previous beat
  logic [EXT_ID_WIDTH-1:0]           rd_hit_id_latched   [NO_OF_SLAVES];
  logic [$clog2(ASSOCIATIVITY)-1:0]  rd_hit_way_latched  [NO_OF_SLAVES];

  logic [TAG_BITS-1:0]               wr_tag      [NO_OF_SLAVES];
  logic [INDEX_BITS-1:0]             wr_index    [NO_OF_SLAVES];
  logic [$clog2(WORDS_PER_LINE)-1:0] wr_word_idx [NO_OF_SLAVES];
  logic [$clog2(ASSOCIATIVITY)-1:0]  wr_hit_way  [NO_OF_SLAVES];

  genvar gm;
  generate
    for (gm = 0; gm < NO_OF_SLAVES; gm++) begin : G_RD_ADDR_DECODE
      always_comb begin
        rd_tag[gm]      = get_tag(rd_req_addr[gm]);
        rd_index[gm]    = get_index(rd_req_addr[gm]);
        rd_word_idx[gm] = get_word_index(rd_req_addr[gm]);
      end
    end
  endgenerate

  generate
    for (gm = 0; gm < NO_OF_SLAVES; gm++) begin : G_WR_ADDR_DECODE
      always_comb begin
        wr_tag[gm]      = get_tag(wr_req_addr[gm]);
        wr_index[gm]    = get_index(wr_req_addr[gm]);
        wr_word_idx[gm] = get_word_index(wr_req_addr[gm]);
      end
    end
  endgenerate

  // =========================================================================
  // CACHE MEMORY ARRAYS
  // =========================================================================
  logic [TAG_BITS-1:0]   tag_array   [NUM_SETS][ASSOCIATIVITY];
  logic [DATA_WIDTH-1:0] data_array  [NUM_SETS][ASSOCIATIVITY][WORDS_PER_LINE];
  logic                  valid_array [NUM_SETS][ASSOCIATIVITY];
  logic                  dirty_array [NUM_SETS][ASSOCIATIVITY];
  logic [7:0]            lru_counter [NUM_SETS][ASSOCIATIVITY];

  // =========================================================================
  // HIT/MISS AND RESPONSE SIGNALS
  // =========================================================================
  // hit  : served by the line alone
  // miss : needs an MSHR, for a refill, a forward or both
  logic rd_cache_hit  [NO_OF_SLAVES];
  logic rd_cache_miss [NO_OF_SLAVES];
  logic wr_cache_hit  [NO_OF_SLAVES];
  logic wr_cache_miss [NO_OF_SLAVES];

  logic                     rd_data_valid [NO_OF_SLAVES];
  logic                     rd_data_last  [NO_OF_SLAVES];
  logic [DATA_WIDTH-1:0]    rd_cache_data [NO_OF_SLAVES];
  logic [1:0]               rd_resp       [NO_OF_SLAVES];
  logic [EXT_ID_WIDTH-1:0]  rd_data_id    [NO_OF_SLAVES];

  logic                     wr_complete   [NO_OF_SLAVES];
  logic                     wr_resp_valid [NO_OF_SLAVES];
  logic [1:0]               wr_resp       [NO_OF_SLAVES];
  logic [EXT_ID_WIDTH-1:0]  wr_resp_id    [NO_OF_SLAVES];

  logic [EXT_ID_WIDTH-1:0]  wr_hit_id     [NO_OF_SLAVES];
  
  logic [7:0]               wr_hit_beat   [NO_OF_SLAVES];   // beat of the burst, from 0

  // =========================================================================
  // WRITE DATA OWNERSHIP
  // =========================================================================
  logic [NO_OF_SLAVES-1:0] w_locked;      // one bit per slave port
  logic [NO_OF_SLAVES-1:0] r_locked;
  logic [EXT_ID_WIDTH-1:0] w_locked_id [NO_OF_SLAVES];  // one id per slave port
  logic [ADDRESS_WIDTH-1:0] wr_latched_addr [NO_OF_SLAVES];
  logic [2:0]               wr_latched_step [NO_OF_SLAVES];
  logic w_locked_was_hit [NO_OF_SLAVES];
  // Write hit in progress : attributes captured at the AW handshake, because the
  // decoder drives cache_awaddr back to 0 in the next cycle
  logic [$clog2(ASSOCIATIVITY)-1:0] wr_latched_way [NO_OF_SLAVES];
  logic wr_hit_active    [NO_OF_SLAVES];   // data or response phase of a write hit
  logic wr_hit_resp_pend [NO_OF_SLAVES];   // last beat written, response not yet accepted
  logic rd_hit_active    [NO_OF_SLAVES];   // data phase of a read hit, set from the AR handshake to rlast

  always_comb begin
    for (int m = 0; m < NO_OF_SLAVES; m++)
      wr_hit_active[m] = w_locked[m] && w_locked_was_hit[m];
  end
  
  logic                        wr_data_valid_g [NO_OF_SLAVES];
  logic                        wr_data_last_g  [NO_OF_SLAVES];
  logic [DATA_WIDTH-1:0]       wr_data_g       [NO_OF_SLAVES];
  logic [(DATA_WIDTH/8)-1:0]   wr_strb_g       [NO_OF_SLAVES];

  // =========================================================================
  // WB FSM STATE
  // =========================================================================
  typedef enum logic [1:0] {
    WB_IDLE, WB_AW, WB_W, WB_RESP
  } wb_state_t;

  wb_state_t                         wb_state;
  logic                              wb_active;
  logic                              wb_fwd;      // forwarded write, not a write back
  logic [$clog2(NUM_MSHR)-1:0]       wb_mshr_id;
  logic [SLAVE_IDX_BITS-1:0]   wb_slave;
  logic [7:0]                        wb_beat;
  logic                              wb_last;

  always_comb begin
    wb_last = wb_fwd ? (wb_beat == mshr[wb_mshr_id].arlen)
                     : (int'(wb_beat) == WORDS_PER_LINE-1);
  end

  // =========================================================================
  // WRITE BACK TARGET  (combinational)
  //
  // The victim line can belong to another slave than the request that evicts it,
  // so the slave is decoded from the address of the victim line. A forwarded
  // write goes to the slave of the request.
  // =========================================================================
  always_comb begin
    if (wb_fwd)
      wb_slave = mshr[wb_mshr_id].slave;
    else
      wb_slave = decode_slave({tag_array[mshr[wb_mshr_id].index][mshr[wb_mshr_id].way],
                               mshr[wb_mshr_id].index, {OFFSET_BITS{1'b0}}});
  end

  // =========================================================================
  // MSHR FULL FLAG  (combinational)
  // =========================================================================
  logic mshr_full;
  always_comb begin
    mshr_full = 1'b1;
    for (int i = 0; i < NUM_MSHR; i++)
      if (!mshr[i].valid) mshr_full = 1'b0;
  end

  // =========================================================================
  // REQUEST LOOKUP AND ACCEPT  (combinational)
  //
  // Only one request, read or write, on any port, is accepted per cycle. The
  // lookup result, the victim way and the ready all come from this block, so a
  // request that sees ready is always either a hit or gets an MSHR. A request that
  // is forwarded also takes an MSHR, so two requests to one line never overlap,
  // whatever their attributes are.
  //
  // A request waits, with ready low, while
  //   - an MSHR holds the same line, from its allocation to its response
  //   - an MSHR owns the way the request hits, that line is being replaced
  //   - a write hit is in progress in the same set
  //   - it would change or drop a line that a read hit is still sending
  //   - it needs an MSHR or a way and none is free, or its victim is a line that a
  //     read hit is still sending
  // Each of these ends without help from the waiting request.
  // =========================================================================
  logic rd_ready [NO_OF_SLAVES];

  always_comb begin
    bit                               accepted;
    int                               p;
    bit                               is_write;
    bit                               request;
    bit                               tag_hit;
    bit                               victim_found;
    bit                               stall;
    bit                               line_only;
    axi_cache_policy_s                policy;
    plan_t                            plan;
    logic [INDEX_BITS-1:0]            idx;
    logic [TAG_BITS-1:0]              tag;
    logic [$clog2(ASSOCIATIVITY)-1:0] hit_way;
    logic [$clog2(ASSOCIATIVITY)-1:0] victim_way;
    logic [ASSOCIATIVITY-1:0]         way_owned;
    logic [7:0]                       max_lru;

    accepted = 1'b0;
    for (int m = 0; m < NO_OF_SLAVES; m++) begin
      rd_ready[m]      = 1'b0;
      rd_cache_hit[m]  = 1'b0;
      rd_cache_miss[m] = 1'b0;
      rd_hit_way[m]    = '0;
      rd_plan[m]       = '0;
      wr_req_ready[m]  = 1'b0;
      wr_cache_hit[m]  = 1'b0;
      wr_cache_miss[m] = 1'b0;
      wr_hit_way[m]    = '0;
      wr_plan[m]       = '0;
    end

    // Reads first, then writes, lowest port first
    for (int c = 0; c < 2*NO_OF_SLAVES; c++) begin
      p        = c % NO_OF_SLAVES;
      is_write = (c >= NO_OF_SLAVES);
      if (is_write) begin
        request = wr_req_valid[p] && !w_locked[p];
        idx     = wr_index[p];
        tag     = wr_tag[p];
        policy  = wr_policy[p];
      end else begin
        request = cache_arvalid[p] && !r_locked[p];
        idx     = rd_index[p];
        tag     = rd_tag[p];
        policy  = rd_policy[p];
      end

      // Tag compare
      tag_hit = 1'b0;
      hit_way = '0;
      for (int w = 0; w < ASSOCIATIVITY; w++) begin
        if (!tag_hit && valid_array[idx][w] && tag_array[idx][w] == tag) begin
          tag_hit = 1'b1;
          hit_way = w[$clog2(ASSOCIATIVITY)-1:0];
        end
      end

      // Lines and ways held by the MSHRs, and write hits in this set
      stall     = 1'b0;
      way_owned = '0;
      for (int i = 0; i < NUM_MSHR; i++) begin
        if (mshr[i].valid && mshr[i].index == idx) begin
          if (mshr[i].alloc || mshr[i].inval || mshr[i].update) way_owned[mshr[i].way] = 1'b1;
          if (mshr[i].tag == tag) stall = 1'b1;
        end
      end
      if (tag_hit && way_owned[hit_way]) stall = 1'b1;
      for (int m = 0; m < NO_OF_SLAVES; m++)
        if (wr_hit_active[m] && get_index(wr_latched_addr[m]) == idx) stall = 1'b1;

      // Victim : an invalid way first, else the least recently used way
      victim_found = 1'b0;
      victim_way   = '0;
      max_lru      = '0;
      for (int w = 0; w < ASSOCIATIVITY; w++) begin
        if (!victim_found && !valid_array[idx][w] && !way_owned[w]) begin
          victim_found = 1'b1;
          victim_way   = w[$clog2(ASSOCIATIVITY)-1:0];
        end
      end
      if (!victim_found) begin
        for (int w = 0; w < ASSOCIATIVITY; w++) begin
          if (!way_owned[w] && lru_counter[idx][w] >= max_lru) begin
            victim_found = 1'b1;
            victim_way   = w[$clog2(ASSOCIATIVITY)-1:0];
            max_lru      = lru_counter[idx][w];
          end
        end
      end

      // What the request needs, see CACHE POLICY DECODE
      line_only   = tag_hit && policy.cacheable && !(is_write && policy.write_through);
      plan        = '0;
      plan.inval  = tag_hit && !policy.cacheable;
      plan.update = tag_hit && policy.cacheable && is_write && policy.write_through;
      plan.alloc  = !tag_hit && policy.cacheable &&
                    (is_write ? policy.write_allocate : policy.read_allocate);
      plan.fwd    = !line_only && (!plan.alloc || (is_write && policy.write_through));
      plan.way    = tag_hit ? hit_way : victim_way;

      // Read hits in progress
      for (int m = 0; m < NO_OF_SLAVES; m++) begin
        if (rd_hit_active[m] && get_index(rd_hit_addr_latched[m]) == idx) begin
          if (tag_hit && (is_write || plan.inval) && rd_hit_way_latched[m] == hit_way) stall = 1'b1;
          if (plan.alloc && rd_hit_way_latched[m] == victim_way)                       stall = 1'b1;
        end
      end
      if (!line_only && mshr_full)       stall = 1'b1;
      if (plan.alloc && !victim_found)   stall = 1'b1;

      if (request && !stall && !accepted) begin
        accepted = 1'b1;
        if (is_write) begin
          wr_req_ready[p]  = 1'b1;
          wr_cache_hit[p]  = line_only;
          wr_cache_miss[p] = !line_only;
          wr_hit_way[p]    = hit_way;
          wr_plan[p]       = plan;
        end else begin
          rd_ready[p]      = 1'b1;
          rd_cache_hit[p]  = line_only;
          rd_cache_miss[p] = !line_only;
          rd_hit_way[p]    = hit_way;
          rd_plan[p]       = plan;
        end
      end
    end
  end

  always_comb begin
    for (int m = 0; m < NO_OF_SLAVES; m++) begin
      cache_arready[m] = rd_ready[m];
      cache_awready[m] = wr_req_ready[m];
    end
  end

  always_comb begin
  for (int m = 0; m < NO_OF_SLAVES; m++)
    cache_wready[m] = w_locked[m] && !wr_hit_resp_pend[m];
  end

  // =========================================================================
  // GATED WRITE SIGNALS  (combinational)
  // =========================================================================
  always_comb begin
  for (int m = 0; m < NO_OF_SLAVES; m++) begin
    if (w_locked[m]) begin
      wr_data_valid_g[m] = cache_wvalid[m];
      wr_data_last_g[m]  = wr_data_last[m];
      wr_data_g[m]       = wr_data[m];
      wr_strb_g[m]       = wr_strb[m];
    end else begin
      wr_data_valid_g[m] = 1'b0;
      wr_data_last_g[m]  = 1'b0;
      wr_data_g[m]       = '0;
      wr_strb_g[m]       = '0;
    end
  end
end

  // =========================================================================
  // BLOCK A — w_locked, w_owner
  // =========================================================================
  always_ff @(posedge aclk or negedge aresetn) begin
  if (!aresetn) begin
    for (int m = 0; m < NO_OF_SLAVES; m++) begin
      w_locked[m]    <= 1'b0;
      w_locked_id[m] <= '0;
      wr_latched_addr[m]   <= '0;
      wr_latched_step[m]   <= '0;
      wr_latched_way[m]    <= '0;
      w_locked_was_hit[m]  <= 1'b0;
      wr_hit_resp_pend[m]  <= 1'b0;
    end
  end else begin
    for (int m = 0; m < NO_OF_SLAVES; m++) begin
      // Lock when handshake happens on this slave port
      if (!w_locked[m] && wr_req_valid[m] && wr_req_ready[m]) begin    //only for starting first transaction on that slave port.
        w_locked[m]    <= 1'b1;
        w_locked_id[m] <= cache_awid[m];
        wr_latched_addr[m]  <= cache_awaddr[m];
        wr_latched_step[m]  <= get_step_size(cache_awsize[m], cache_awburst[m]);
        wr_latched_way[m]   <= wr_hit_way[m];
        w_locked_was_hit[m] <= wr_cache_hit[m];  // ← was it a hit or miss?
        $display("(Non blocking) w_locked=1 id=%0h",cache_awid[m]);
      end
      // Write hit : last beat taken, hold the response until bready
      if (wr_hit_active[m] && wr_data_valid_g[m] && wr_data_last_g[m] && cache_wready[m])
        wr_hit_resp_pend[m] <= 1'b1;
      // Release when transaction completes on this slave port
      if (w_locked[m] && (wr_complete[m] || wr_hit_resp_pend[m]) && cache_bready[m]) begin
        w_locked[m]    <= 1'b0;
        w_locked_id[m] <= '0;
        w_locked_was_hit[m] <= 1'b0;
        wr_hit_resp_pend[m] <= 1'b0;
        $display("(Non blocking) w_locked=0 id=0");
        for (int i = 0; i < NUM_MSHR; i++) begin     //Immediately check for any pending write MSHR on same slave port
          if (mshr[i].valid && mshr[i].is_write && int'(mshr[i].master) == m && !mshr[i].wlast_seen && mshr[i].axi_id != w_locked_id[m]) begin
            w_locked[m]    <= 1'b1;
            w_locked_id[m] <= mshr[i].axi_id;
            break;
        end
       end
    end
  end
end
  end

  always_ff @(posedge aclk or negedge aresetn) begin  //added new BLOCK A_R
    if (!aresetn) begin
      for (int m = 0; m < NO_OF_SLAVES; m++)
        r_locked[m] <= 1'b0;
    end else begin
      for (int m = 0; m < NO_OF_SLAVES; m++) begin
        // Set on AR handshake — mirrors Block A set condition
        if (!r_locked[m] && cache_arvalid[m] && cache_arready[m]) begin
          r_locked[m] <= 1'b1;
          $display("(Non blocking) r_locked=1 master=%0d araddr=0x%0h",
                   m, cache_araddr[m]);
        end
        // Clear on R accepted — mirrors Block A: w_locked && wr_complete
        // wr_complete = bvalid && bready
        // rd_complete = rvalid && rready
        if (r_locked[m] && cache_rvalid[m] && cache_rready[m] && cache_rlast[m]) begin
          r_locked[m] <= 1'b0;
          $display("(Non blocking) r_locked=0 master=%0d", m);
        end
 
      end
    end
  end
// =========================================================================
  // BLOCK A_R2 — Latch hit-path AR attributes at the exact accept cycle.
  // cache_araddr/arlen/arid are only valid combinationally during the single
  // cycle rd_active_master[s] is granted — they revert to '0 the very next
  // cycle. The hit-generation logic below needs these values for the ENTIRE
  // multi-beat burst, so latch them here, exactly like the miss path already
  // does via the MSHR.
  // =========================================================================
  always_ff @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      for (int s = 0; s < NO_OF_SLAVES; s++) begin
        rd_hit_addr_latched[s]  <= '0;
        rd_hit_arlen_latched[s] <= '0;
        rd_hit_step_latched[s]  <= '0;
        rd_hit_id_latched[s]    <= '0;
        rd_hit_way_latched[s]   <= '0;
        rd_hit_active[s]        <= 1'b0;
      end
    end else begin
      for (int s = 0; s < NO_OF_SLAVES; s++) begin
        if (rd_cache_hit[s] && cache_arvalid[s] && cache_arready[s]) begin
          rd_hit_addr_latched[s]  <= cache_araddr[s];
          rd_hit_arlen_latched[s] <= cache_arlen[s];
          rd_hit_step_latched[s]  <= get_step_size(cache_arsize[s], cache_arburst[s]);
          rd_hit_id_latched[s]    <= cache_arid[s];
          rd_hit_way_latched[s]   <= rd_hit_way[s];
          rd_hit_active[s]        <= 1'b1;
          $display("[RD_HIT_LATCH] time=%0t slave=%0d addr=0x%0h arlen=%0d id=0x%0h way=%0d",
                    $time, s, cache_araddr[s], cache_arlen[s], cache_arid[s], rd_hit_way[s]);
        end
        else if (rd_hit_active[s] && cache_rvalid[s] && cache_rready[s] && cache_rlast[s])
          rd_hit_active[s] <= 1'b0;
      end
    end
  end
  // =========================================================================
  // BLOCK B — wr_hit_id[]
  // =========================================================================
  always_ff @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      for (int m = 0; m < NO_OF_SLAVES; m++)begin
        wr_hit_id[m] <= '0;
        wr_hit_beat[m] <= '0;
      end
    end else begin
      for (int m = 0; m < NO_OF_SLAVES; m++) begin
        if (cache_awvalid[m] && cache_awready[m]) begin
          wr_hit_id[m] <= cache_awid[m];
          wr_hit_beat[m] <= '0;
        end
        else if (wr_data_valid_g[m] && cache_wready[m] && w_locked[m])
          wr_hit_beat[m] <= wr_hit_beat[m] + 1'b1;
        end
    end
  end

  // =========================================================================
  // BLOCK C — lru_counter[]
  // =========================================================================
  always_ff @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      for (int s = 0; s < NUM_SETS; s++)
        for (int w = 0; w < ASSOCIATIVITY; w++)
          lru_counter[s][w] <= '0;
    end else begin
      for (int m = 0; m < NO_OF_SLAVES; m++) begin
        // Once per read hit, at the AR handshake. The accept rule keeps two
        // updates of one set out of the same cycle
        if (rd_cache_hit[m]) begin
          for (int w = 0; w < ASSOCIATIVITY; w++)
            if (lru_counter[rd_index[m]][w] < 8'hFF)
              lru_counter[rd_index[m]][w] <= lru_counter[rd_index[m]][w] + 1;
          lru_counter[rd_index[m]][rd_hit_way[m]] <= 8'h00;
        end
        // Once per write through hit, at the AW handshake
        if (wr_cache_miss[m] && wr_plan[m].update) begin
          for (int w = 0; w < ASSOCIATIVITY; w++)
            if (lru_counter[wr_index[m]][w] < 8'hFF)
              lru_counter[wr_index[m]][w] <= lru_counter[wr_index[m]][w] + 1;
          lru_counter[wr_index[m]][wr_plan[m].way] <= 8'h00;
        end
      end
      for (int m = 0; m < NO_OF_SLAVES; m++) begin
        if (wr_hit_active[m] && wr_data_valid_g[m] && wr_data_last_g[m] && cache_wready[m]) begin
          for (int w = 0; w < ASSOCIATIVITY; w++)
            if (lru_counter[get_index(wr_latched_addr[m])][w] < 8'hFF)
              lru_counter[get_index(wr_latched_addr[m])][w] <= lru_counter[get_index(wr_latched_addr[m])][w] + 1;
          lru_counter[get_index(wr_latched_addr[m])][wr_latched_way[m]] <= 8'h00;
        end
      end
    end
  end

  // =========================================================================
  // BLOCK D — wb_state, wb_active, wb_fwd, wb_mshr_id, wb_beat  (FSM control only)
  //
  // Every write to a slave : the write back of a dirty line, and a forwarded write
  // once all its data is in the MSHR. An MSHR that needs both writes back first.
  //
  // mshr field writes that were previously here (needs_writeback, wb_done,
  // wb_error, resp_code) are now in BLOCK E.
  // dirty_array write that was previously here is now in BLOCK F.
  // =========================================================================
  always_ff @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      wb_state   <= WB_IDLE;
      wb_active  <= 1'b0;
      wb_fwd     <= 1'b0;
      wb_mshr_id <= '0;
      wb_beat    <= '0;
    end else begin
      case (wb_state)
        WB_IDLE: begin
          wb_active <= 1'b0;
          wb_beat   <= '0;
          for (int i = 0; i < NUM_MSHR; i++) begin
            if (mshr[i].valid && mshr[i].needs_writeback && !mshr[i].wb_done) begin
              $display("In WB IDLE state and made wb_active using NBA");
              wb_mshr_id <= i[$clog2(NUM_MSHR)-1:0];
              wb_state   <= WB_AW;
              wb_active  <= 1'b1;
              wb_fwd     <= 1'b0;
              break;
            end
            if (mshr[i].valid && mshr[i].is_write && mshr[i].fwd &&
                !mshr[i].fwd_done && mshr[i].wlast_seen) begin
              wb_mshr_id <= i[$clog2(NUM_MSHR)-1:0];
              wb_state   <= WB_AW;
              wb_active  <= 1'b1;
              wb_fwd     <= 1'b1;
              break;
            end
          end
        end
        WB_AW: begin
          if (s_awready[wb_slave]) begin
            $display("In WB ADDRESS state and received s_awready,moving to WB_W");
            wb_state <= WB_W;
            wb_beat  <= '0;
          end
        end
        WB_W: begin
          if (s_wready[wb_slave]) begin
            $display("In WB WRITE DATA state and received s_wready,moving to WB_RESP");
            if (wb_last)
              wb_state <= WB_RESP;
            else
              wb_beat <= wb_beat + 1'b1;
          end
        end
        WB_RESP: begin
          if (s_bvalid[wb_slave]) begin
            wb_state  <= WB_IDLE;
            wb_active <= 1'b0;
          end
        end
        default: wb_state <= WB_IDLE;
      endcase
    end
  end

  // =========================================================================
  // BLOCK E — mshr[], active_r_mshr[], active_r_valid[]
  //
  // Sole owner of every mshr field and active_r_* signal.
  // Sub-sections in priority order:
  //   E-1  Cleanup  (retire done entries)
  //   E-2  WB_RESP mshr updates  (wb_done, wb_error, resp_code, needs_writeback)
  //   E-3  Refill read address, ar_req_* and active_r_* tracking
  //   E-4  Read data fill  (beat counter, resp_code on error, done on rlast)
  //   E-5  Write-miss data capture  (wdata_buf, wstrb_buf, wbeat_count)
  //   E-6  MSHR allocation  (read miss, then write miss)
  // =========================================================================
  always_ff @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      for (int i = 0; i < NUM_MSHR; i++) begin
        mshr[i].valid           <= 1'b0;
        mshr[i].is_write        <= 1'b0;
        mshr[i].done            <= 1'b0;
        mshr[i].ar_sent         <= 1'b0;
        mshr[i].wb_done         <= 1'b0;
        mshr[i].wb_error        <= 1'b0;
        mshr[i].master          <= '0;
        mshr[i].addr            <= '0;
        mshr[i].index           <= '0;
        mshr[i].tag             <= '0;
        mshr[i].way             <= '0;
        mshr[i].slave           <= '0;
        mshr[i].beat            <= '0;
        mshr[i].axi_id          <= '0;
        mshr[i].needs_writeback <= 1'b0;
        mshr[i].resp_code       <= 2'b00;
        mshr[i].wbeat_count     <= '0;
        mshr[i].wlast_seen <= 1'b0;
        mshr[i].arlen           <= '0;
        mshr[i].fwd             <= 1'b0;
        mshr[i].fwd_done        <= 1'b0;
        mshr[i].alloc           <= 1'b0;
        mshr[i].inval           <= 1'b0;
        mshr[i].update          <= 1'b0;
        mshr[i].axsize          <= '0;
        mshr[i].axburst         <= '0;
        mshr[i].axcache         <= '0;
        mshr[i].axattr          <= '0;
        for (int wb = 0; wb < WORDS_PER_LINE; wb++) begin
          mshr[i].wdata_buf[wb] <= '0;
          mshr[i].wstrb_buf[wb] <= '0;
        end
      end
      for (int s = 0; s < NO_OF_SLAVES; s++) begin
        active_r_valid[s] <= 1'b0;
        active_r_mshr[s]  <= '0;
        ar_req_valid[s]   <= 1'b0;
        ar_req_mshr[s]    <= '0;
      end
    end else begin

      // E-1: CLEANUP — retire completed MSHRs
      for (int i = 0; i < NUM_MSHR; i++) begin
        int m;
        m = int'(mshr[i].master);
        if (mshr[i].done &&
            ((mshr[i].is_write  && wr_resp_valid[m] && cache_bready[m]) ||
             (!mshr[i].is_write && rd_data_valid[m] && cache_rready[m] && mshr[i].arlen==rd_beat_count[m]))) begin
          if (mshr[i].is_write) begin
            $display("[CACHE_LINE_FINAL_DATA] time=%0t mshr=%0d set=%0d way=%0d tag=0x%0h",$time, i, mshr[i].index, mshr[i].way, mshr[i].tag);
            for (int wb = 0; wb < WORDS_PER_LINE; wb++)
                $display("  word[%0d] = 0x%0h", wb, data_array[mshr[i].index][mshr[i].way][wb]);
          end
          mshr[i].valid   <= 1'b0;
          mshr[i].done    <= 1'b0;
          mshr[i].ar_sent <= 1'b0;
          mshr[i].wb_done <= 1'b0;
          mshr[i].wlast_seen  <= 1'b0;   // ← add
          mshr[i].wbeat_count <= '0;     // ← add
          mshr[i].way <= '0;   // ← add this
          mshr[i].needs_writeback <= 1'b0;  // ← add this too
          for (int wb = 0; wb < WORDS_PER_LINE; wb++) begin
           mshr[i].wdata_buf[wb] <= '0;  // ← add
           mshr[i].wstrb_buf[wb] <= '0;
          end
        end
      end

      // E-2: WB_RESP mshr field updates
      if (wb_state == WB_RESP && s_bvalid[wb_slave] && wb_fwd) begin
        // Forwarded write. The line is only refilled after an OKAY
        mshr[wb_mshr_id].fwd_done <= 1'b1;
        if (s_bresp[wb_slave] != 2'b00)
          mshr[wb_mshr_id].resp_code <= s_bresp[wb_slave];
        if (!mshr[wb_mshr_id].alloc || s_bresp[wb_slave] != 2'b00)
          mshr[wb_mshr_id].done <= 1'b1;
      end
      else if (wb_state == WB_RESP && s_bvalid[wb_slave]) begin
        if (s_bresp[wb_slave] == 2'b00) begin
          mshr[wb_mshr_id].needs_writeback <= 1'b0;
          mshr[wb_mshr_id].wb_done         <= 1'b1;
          mshr[wb_mshr_id].wb_error        <= 1'b0;
        end else begin
          mshr[wb_mshr_id].wb_done         <= 1'b1;
          mshr[wb_mshr_id].wb_error        <= 1'b1;
          mshr[wb_mshr_id].resp_code       <= s_bresp[wb_slave];
        end
      end

      // E-3: Read address of a refill or a forwarded read, one read outstanding per slave.
      // A write miss is refilled only after its last data beat, so the write
      // buffer is complete when the refill data is merged with it. A forwarded write
      // is refilled only after the slave has answered it, so the refill reads the new data.
      for (int s = 0; s < NO_OF_SLAVES; s++) begin
        if (ar_req_valid[s]) begin
          if (s_arready[s]) begin
            mshr[ar_req_mshr[s]].ar_sent <= 1'b1;
            ar_req_valid[s]              <= 1'b0;
            active_r_valid[s]            <= 1'b1;
            active_r_mshr[s]             <= ar_req_mshr[s];
            $display("[%0t] CACHE_AR_SENT: mshr=%0d slave=%0d addr=0x%0h id=%0h",$time, ar_req_mshr[s], s, s_araddr[s], s_arid[s]);
          end
        end
        else if (!active_r_valid[s]) begin
          for (int i = 0; i < NUM_MSHR; i++) begin
            if (mshr[i].valid && !mshr[i].ar_sent && !mshr[i].done &&
                int'(mshr[i].slave) == s &&
                (!mshr[i].needs_writeback || mshr[i].wb_done) &&
                (!mshr[i].is_write || (mshr[i].wlast_seen && mshr[i].alloc &&
                                       (!mshr[i].fwd || mshr[i].fwd_done)))) begin
              ar_req_valid[s] <= 1'b1;
              ar_req_mshr[s]  <= i[$clog2(NUM_MSHR)-1:0];
              break;
            end
          end
        end
      end

      // E-4: Read data fill, beat counter, error capture, done on rlast
      for (int s = 0; s < NO_OF_SLAVES; s++) begin
        if (active_r_valid[s]) begin
          int i;
          i = int'(active_r_mshr[s]);
          if (mshr[i].valid && s_rvalid[s] && s_rid[s] == mshr[i].axi_id) begin
            $display("[%0t] CACHE R_BEAT: slave=%0d mshr=%0d | beat=%0d rlast=%0b",$time,s,i,mshr[i].beat,s_rlast[s]);
            mshr[i].beat <= mshr[i].beat + 1'b1;
            // Forwarded read : the data stays in the MSHR, not in the cache
            if (!mshr[i].alloc) begin
              automatic logic [$clog2(WORDS_PER_LINE)-1:0] word;
              automatic logic [2:0]                        step_size;
              automatic logic [(DATA_WIDTH/8)-1:0]         lanes;
              step_size  = get_step_size(mshr[i].axsize, mshr[i].axburst);
              word  = get_word_index(get_beat_addr(mshr[i].addr, step_size, mshr[i].beat));
              lanes = get_beat_lanes(mshr[i].addr, step_size, mshr[i].beat);
              // Only the lanes of this beat, the other lanes hold no valid data
              for (int b = 0; b < DATA_WIDTH/8; b++)
                if (lanes[b]) mshr[i].wdata_buf[word][8*b +: 8] <= s_rdata[s][8*b +: 8];
            end
            if (s_rresp[s] != 2'b00)
              mshr[i].resp_code <= s_rresp[s];
            if (s_rlast[s]) begin
              mshr[i].done      <= 1'b1;
              active_r_valid[s] <= 1'b0;
            end
          end
        end
      end

// E-5: Write-miss data capture
for (int i = 0; i < NUM_MSHR; i++) begin
  if (mshr[i].valid && mshr[i].is_write && !mshr[i].wlast_seen) begin
    int m;
    m = int'(mshr[i].master);
    // Each MSHR listens to its own master port directly
    // No w_owner/w_locked check needed for miss path
    if (wr_data_valid_g[m] && cache_wready[m] && mshr[i].axi_id == w_locked_id[m]) begin
      automatic logic [$clog2(WORDS_PER_LINE)-1:0] widx;
      widx = get_word_index(get_beat_addr(mshr[i].addr,
                                          get_step_size(mshr[i].axsize, mshr[i].axburst),
                                          mshr[i].wbeat_count));
      // Byte by byte, the beats of a narrow burst share a word
      for (int b = 0; b < DATA_WIDTH/8; b++)
        if (wr_strb_g[m][b]) begin
          mshr[i].wdata_buf[widx][8*b +: 8] <= wr_data_g[m][8*b +: 8];
          mshr[i].wstrb_buf[widx][b]        <= 1'b1;
        end
      $display("[WBUF_COLLECT] time=%0t mshr=%0d widx=%0d wdata=0x%0h wstrb=0x%0h beat_count=%0d",
               $time, i, widx, wr_data_g[m], wr_strb_g[m], mshr[i].wbeat_count);
      if (!wr_data_last_g[m])
        mshr[i].wbeat_count <= mshr[i].wbeat_count + 1;
      if (wr_data_last_g[m])
        mshr[i].wlast_seen <= 1'b1;
    end
  end
end

      // E-6: MSHR allocation. The accept rule lets at most one miss through per
      // cycle, and only when an MSHR and a victim way are free.
      for (int m = 0; m < NO_OF_SLAVES; m++) begin
          if (rd_cache_miss[m]) begin
            for (int i = 0; i < NUM_MSHR; i++) begin
              if (!mshr[i].valid) begin
                mshr[i].valid           <= 1'b1;
                mshr[i].is_write        <= 1'b0;
                mshr[i].master          <= SLAVE_IDX_BITS'(m);
                mshr[i].addr            <= rd_req_addr[m];
                mshr[i].index           <= rd_index[m];
                mshr[i].tag             <= rd_tag[m];
                mshr[i].way             <= rd_plan[m].way;
                mshr[i].slave           <= decode_slave(rd_req_addr[m]);
                mshr[i].beat            <= '0;
                mshr[i].axi_id          <= rd_req_id[m];
                mshr[i].arlen           <= cache_arlen[m];
                mshr[i].axsize          <= cache_arsize[m];
                mshr[i].axburst         <= cache_arburst[m];
                mshr[i].axcache         <= cache_arcache[m];
                mshr[i].axattr          <= cache_arattr[m];
                mshr[i].fwd             <= rd_plan[m].fwd;
                mshr[i].fwd_done        <= 1'b0;
                mshr[i].alloc           <= rd_plan[m].alloc;
                mshr[i].inval           <= rd_plan[m].inval;
                mshr[i].update          <= rd_plan[m].update;
                mshr[i].done            <= 1'b0;
                mshr[i].ar_sent         <= 1'b0;
                mshr[i].wb_done         <= 1'b0;
                mshr[i].wb_error        <= 1'b0;
                mshr[i].resp_code       <= 2'b00;
                mshr[i].wbeat_count     <= '0;
                mshr[i].wlast_seen      <= 1'b0;
                mshr[i].needs_writeback <= (rd_plan[m].alloc || rd_plan[m].inval) &&
                                           valid_array[rd_index[m]][rd_plan[m].way] &&
                                           dirty_array[rd_index[m]][rd_plan[m].way];
                for (int wb = 0; wb < WORDS_PER_LINE; wb++) begin
                  mshr[i].wdata_buf[wb] <= '0;
                  mshr[i].wstrb_buf[wb] <= '0;
                end
                $display("[%0t] CACHE_MSHR_ALLOC: port=%0d mshr=%0d addr=%0h index=%0d tag=%0h way=%0d write=0 victim_dirty=%0b fwd=%0b alloc=%0b",
                         $time, m, i, rd_req_addr[m], rd_index[m], rd_tag[m], rd_plan[m].way,
                         valid_array[rd_index[m]][rd_plan[m].way] && dirty_array[rd_index[m]][rd_plan[m].way], rd_plan[m].fwd, rd_plan[m].alloc);
                break;
              end
            end
          end
          if (wr_cache_miss[m]) begin
            for (int i = 0; i < NUM_MSHR; i++) begin
              if (!mshr[i].valid) begin
                mshr[i].valid           <= 1'b1;
                mshr[i].is_write        <= 1'b1;
                mshr[i].master          <= SLAVE_IDX_BITS'(m);
                mshr[i].addr            <= wr_req_addr[m];
                mshr[i].index           <= wr_index[m];
                mshr[i].tag             <= wr_tag[m];
                mshr[i].way             <= wr_plan[m].way;
                mshr[i].slave           <= decode_slave(wr_req_addr[m]);
                mshr[i].beat            <= '0;
                mshr[i].axi_id          <= wr_req_id[m];
                mshr[i].arlen           <= cache_awlen[m];
                mshr[i].axsize          <= cache_awsize[m];
                mshr[i].axburst         <= cache_awburst[m];
                mshr[i].axcache         <= cache_awcache[m];
                mshr[i].axattr          <= cache_awattr[m];
                mshr[i].fwd             <= wr_plan[m].fwd;
                mshr[i].fwd_done        <= 1'b0;
                mshr[i].alloc           <= wr_plan[m].alloc;
                mshr[i].inval           <= wr_plan[m].inval;
                mshr[i].update          <= wr_plan[m].update;
                mshr[i].done            <= 1'b0;
                mshr[i].ar_sent         <= 1'b0;
                mshr[i].wb_done         <= 1'b0;
                mshr[i].wb_error        <= 1'b0;
                mshr[i].resp_code       <= 2'b00;
                mshr[i].wbeat_count     <= '0;
                mshr[i].wlast_seen      <= 1'b0;
                mshr[i].needs_writeback <= (wr_plan[m].alloc || wr_plan[m].inval) &&
                                           valid_array[wr_index[m]][wr_plan[m].way] &&
                                           dirty_array[wr_index[m]][wr_plan[m].way];
                for (int wb = 0; wb < WORDS_PER_LINE; wb++) begin
                  mshr[i].wdata_buf[wb] <= '0;
                  mshr[i].wstrb_buf[wb] <= '0;
                end
                $display("[%0t] CACHE_MSHR_ALLOC: port=%0d mshr=%0d addr=%0h index=%0d tag=%0h way=%0d write=1 victim_dirty=%0b fwd=%0b alloc=%0b",
                         $time, m, i, wr_req_addr[m], wr_index[m], wr_tag[m], wr_plan[m].way,
                         valid_array[wr_index[m]][wr_plan[m].way] && dirty_array[wr_index[m]][wr_plan[m].way], wr_plan[m].fwd, wr_plan[m].alloc);
                break;
              end
            end
          end
      end

    end // else
  end // BLOCK E

  // =========================================================================
  // BLOCK F — tag_array[], valid_array[], dirty_array[], data_array[]
  //
  // Sole owner of all cache memory arrays.
  // Sub-sections:
  //   F-1  WB_RESP dirty clear
  //   F-2  Write-hit byte update  (data_array, dirty_array)
  //   F-3  Read data line fill    (data_array, tag_array, valid_array, dirty_array)
  //   F-4  Copies found by a forwarded request  (dropped or updated)
  // =========================================================================
  always_ff @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      for (int s = 0; s < NUM_SETS; s++) begin
        for (int w = 0; w < ASSOCIATIVITY; w++) begin
          valid_array[s][w] <= 1'b0;
          dirty_array[s][w] <= 1'b0;
          tag_array[s][w]   <= '0;
          for (int b = 0; b < WORDS_PER_LINE; b++)
            data_array[s][w][b] <= '0;
        end
      end
    end else begin

      // F-1: WB_RESP — clear dirty bit after successful writeback
      if (wb_state == WB_RESP && s_bvalid[wb_slave] && !wb_fwd) begin
        if (s_bresp[wb_slave] == 2'b00) begin
          dirty_array[mshr[wb_mshr_id].index]
                     [mshr[wb_mshr_id].way] <= 1'b0;
        end
      end

      // F-2: Write-hit byte update
     for (int m = 0; m < NO_OF_SLAVES; m++) begin
         if (wr_hit_active[m] && wr_data_valid_g[m] && cache_wready[m]) begin
           automatic logic [$clog2(WORDS_PER_LINE)-1:0] hit_word;
           $display("[%0t] inside write hit byte update slave_port=%0d w_locked=%0b w_locked_id=%0h",$time, m, w_locked[m], w_locked_id[m]);
           hit_word = get_word_index(get_beat_addr(wr_latched_addr[m], wr_latched_step[m], wr_hit_beat[m]));
          for (int b = 0; b < (DATA_WIDTH/8); b++) begin
            if (wr_strb_g[m][b]) begin
              data_array[get_index(wr_latched_addr[m])][wr_latched_way[m]][hit_word][8*b +: 8] <=  wr_data_g[m][8*b +: 8];
            end
            if ((b % 4 == 3)) begin
              $display("WRITE HIT WORD WRITE (bytes %0d-%0d): old=%0h new=%0h",b-3, b,data_array[get_index(wr_latched_addr[m])][wr_latched_way[m]][hit_word][32*(b/4) +: 32],wr_data_g[m][32*(b/4) +: 32]);
            end
        end
          dirty_array[get_index(wr_latched_addr[m])][wr_latched_way[m]] <= 1'b1;
      end
    end

      // F-3: Read data line fill
      for (int s = 0; s < NO_OF_SLAVES; s++) begin
        if (active_r_valid[s]) begin
          int i;
          i = int'(active_r_mshr[s]);
          if (mshr[i].valid && mshr[i].alloc && s_rvalid[s] &&
               s_rid[s][ID_WIDTH-1:0] == mshr[i].axi_id[ID_WIDTH-1:0]) begin // s_rid[s] == mshr[i].axi_id
            // Write word-by-word using mshr beat (read from E-4 which increments it)
            // Use current beat value before E-4 increments it this cycle
            data_array[mshr[i].index][mshr[i].way][mshr[i].beat[$clog2(WORDS_PER_LINE)-1:0]] <= s_rdata[s];
            $display("[REFILL_STORE] time=%0t mshr=%0d slave=%0d slave_id=%h mshr_id=%h set=%0d way=%0d beat=%0d rdata=0x%0h rlast=%0b",
                     $time, i, s,s_rid[s],mshr[i].axi_id,mshr[i].index, mshr[i].way, mshr[i].beat, s_rdata[s], s_rlast[s]);
            
            if (s_rlast[s]) begin
              $display(" inside if s_rlast[s] mshr[i].resp_code == %b ",mshr[i].resp_code);
              if (mshr[i].resp_code == 2'b00) begin
                $display("at time %0t :mshr[i].resp_code == 2'b00 and making valid_array[mshr[i].index][mshr[i].way] <= 1'b1; ",$time);
                tag_array  [mshr[i].index][mshr[i].way] <= mshr[i].tag;
                valid_array[mshr[i].index][mshr[i].way] <= 1'b1;
                if (mshr[i].is_write) begin
                   $display("[PRE_MERGE_CHECK] mshr=%0d wbeat_count=%0d wlast_seen=%0b", 
             i, mshr[i].wbeat_count, mshr[i].wlast_seen);
                  for (int wb = 0; wb < WORDS_PER_LINE; wb++) begin
                    for (int b = 0; b < DATA_WIDTH/8; b++) begin
                      if (mshr[i].wstrb_buf[wb][b])
                        data_array[mshr[i].index][mshr[i].way][wb][8*b +: 8]
                          <= mshr[i].wdata_buf[wb][8*b +: 8];
                       
                    end
                     $display("[WBUF_MERGE] time=%0t mshr=%0d word=%0d wdata=0x%0h wstrb=0x%0h -> cache[%0d][%0d][%0d]",
                       $time, i, wb, mshr[i].wdata_buf[wb], mshr[i].wstrb_buf[wb],
                       mshr[i].index, mshr[i].way, wb);
                  end
                  // Write through data is already in the slave
                  dirty_array[mshr[i].index][mshr[i].way] <= !mshr[i].fwd;
                  $display("[DIRTY_SET] time=%0t dirty_array written for set=%0d way=%0d | mshr=%0d valid=%0b is_write=%0b tag=%h axi_id=%h beat=%0d resp=%0b",$time,mshr[i].index,mshr[i].way,i,mshr[i].valid,mshr[i].is_write,mshr[i].tag,mshr[i].axi_id,mshr[i].beat,mshr[i].resp_code);
                end else begin
                  dirty_array[mshr[i].index][mshr[i].way] <= 1'b0;
                  $display("[PRE_MERGE_CHECK_ELSE] mshr=%0d wbeat_count=%0d wlast_seen=%0b", 
             i, mshr[i].wbeat_count, mshr[i].wlast_seen);
                end
              end
            end
          end
        end
      end

      // F-4: Copies found by a forwarded request
      for (int i = 0; i < NUM_MSHR; i++) begin
        // Non cacheable : drop the copy. needs_writeback falls when a dirty copy
        // has been written back with OKAY, after an error the copy is kept
        if (mshr[i].valid && mshr[i].inval && !mshr[i].needs_writeback)
          valid_array[mshr[i].index][mshr[i].way] <= 1'b0;
      end
      // Write through hit : the copy takes the data once the slave has it. A copy
      // that was dirty stays dirty, its other bytes are not in the slave yet
      if (wb_state == WB_RESP && s_bvalid[wb_slave] && wb_fwd &&
          mshr[wb_mshr_id].update && s_bresp[wb_slave] == 2'b00) begin
        for (int wb = 0; wb < WORDS_PER_LINE; wb++)
          for (int b = 0; b < DATA_WIDTH/8; b++)
            if (mshr[wb_mshr_id].wstrb_buf[wb][b])
              data_array[mshr[wb_mshr_id].index][mshr[wb_mshr_id].way][wb][8*b +: 8]
                <= mshr[wb_mshr_id].wdata_buf[wb][8*b +: 8];
      end

    end // else
  end // BLOCK F

  // =========================================================================
  // WRITE AXI DOWNSTREAM, write back or forwarded write  (combinational)
  // =========================================================================
  always_comb begin
    s_awvalid = '0;
    s_awaddr  = '{default:'0};
    s_awid    = '{default:'0};
    s_awlen   = '{default:'0};
    s_awsize  = '{default:3'b010};
    s_awburst = '{default:2'b01};
    s_awcache = '{default:'0};
    s_awattr  = '{default:'0};
    s_wvalid  = '0;
    s_wdata   = '{default:'0};
    s_wstrb   = '{default:{(DATA_WIDTH/8){1'b1}}};
    s_wlast   = '0;
    s_bready  = '1;
    if (wb_active) begin
      int sid, idx, way;
      sid = int'(wb_slave);
      idx = int'(mshr[wb_mshr_id].index);
      way = int'(mshr[wb_mshr_id].way);
      case (wb_state)
        WB_AW: begin
          s_awvalid[sid] = 1'b1;
          s_awaddr[sid]  = {tag_array[idx][way], idx[INDEX_BITS-1:0],
                            {OFFSET_BITS{1'b0}}};
          s_awid[sid]    = mshr[wb_mshr_id].axi_id;
          s_awlen[sid]   = 8'(WORDS_PER_LINE - 1);
          if (wb_fwd) begin
            s_awaddr[sid]  = mshr[wb_mshr_id].addr;
            s_awlen[sid]   = mshr[wb_mshr_id].arlen;
            s_awsize[sid]  = mshr[wb_mshr_id].axsize;
            s_awburst[sid] = mshr[wb_mshr_id].axburst;
            s_awcache[sid] = mshr[wb_mshr_id].axcache;
            s_awattr[sid]  = mshr[wb_mshr_id].axattr;
          end
          $display("[%0t] WB_AW -> SLAVE=%0d AWADDR=%h AWID=%0d AWLEN=%0d AWSIZE=%0d AWBURST=%0d",$time,sid,s_awaddr[sid],s_awid[sid],s_awlen[sid],s_awsize[sid],s_awburst[sid]);
        end
        WB_W: begin
          s_wvalid[sid] = 1'b1;
          s_wdata[sid]  = data_array[idx][way][wb_beat[$clog2(WORDS_PER_LINE)-1:0]];
          s_wlast[sid]  = wb_last;
          if (wb_fwd) begin
            automatic logic [$clog2(WORDS_PER_LINE)-1:0] word;
            automatic logic [2:0]                        step_size;
            step_size = get_step_size(mshr[wb_mshr_id].axsize, mshr[wb_mshr_id].axburst);
            word = get_word_index(get_beat_addr(mshr[wb_mshr_id].addr, step_size, wb_beat));
            s_wdata[sid] = mshr[wb_mshr_id].wdata_buf[word];
            // The word can hold the bytes of several beats, send those of this beat
            s_wstrb[sid] = mshr[wb_mshr_id].wstrb_buf[word] &
                           get_beat_lanes(mshr[wb_mshr_id].addr, step_size, wb_beat);
          end
          $display("[%0t] WB_W  -> SLAVE=%0d WDATA=%h WSTRB=%h WLAST=%0b BEAT=%0d",$time,sid,s_wdata[sid],s_wstrb[sid],s_wlast[sid],wb_beat);
        end
        default: ;
      endcase
    end
  end

  // =========================================================================
  // AXI READ ADDRESS DOWNSTREAM  (combinational)
  // =========================================================================
  always_comb begin
    s_arvalid = '0;
    s_araddr  = '{default:'0};
    s_arlen   = '{default:'0};
    s_arid    = '{default:'0};
    s_arsize  = '{default:3'b010};
    s_arburst = '{default:2'b01};
    s_arcache = '{default:'0};
    s_arattr  = '{default:'0};
    for (int s = 0; s < NO_OF_SLAVES; s++) begin
      if (ar_req_valid[s]) begin
        s_arvalid[s] = 1'b1;
        s_araddr[s]  = {mshr[ar_req_mshr[s]].addr[ADDRESS_WIDTH-1:OFFSET_BITS],
                        {OFFSET_BITS{1'b0}}};
        s_arlen[s]   = 8'(WORDS_PER_LINE - 1);
        s_arid[s]    = mshr[ar_req_mshr[s]].axi_id;
        if (!mshr[ar_req_mshr[s]].alloc) begin
          // Forwarded read
          s_araddr[s]  = mshr[ar_req_mshr[s]].addr;
          s_arlen[s]   = mshr[ar_req_mshr[s]].arlen;
          s_arsize[s]  = mshr[ar_req_mshr[s]].axsize;
          s_arburst[s] = mshr[ar_req_mshr[s]].axburst;
          s_arcache[s] = mshr[ar_req_mshr[s]].axcache;
          s_arattr[s]  = mshr[ar_req_mshr[s]].axattr;
        end
      end
    end
  end

  // =========================================================================
  // AXI READ READY DOWNSTREAM  (combinational)
  // =========================================================================
  always_comb begin
    s_rready = '0;
    for (int s = 0; s < NO_OF_SLAVES; s++)
      if (active_r_valid[s]) s_rready[s] = 1'b1;
  end

  always_ff @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
        for (int m = 0; m < NO_OF_SLAVES; m++) begin
            rd_beat_count[m] <= '0;
            rd_data_hold[m]  <= '0;
        end
    end else begin
        for (int m = 0; m < NO_OF_SLAVES; m++) begin
            if (cache_rvalid[m] && cache_rready[m]) begin
              // Kept for the next beat, every burst starts from 0
              rd_data_hold[m] <= cache_rlast[m] ? '0 : cache_rdata[m];
              $display("READ DATA HANDSHAKE rvalid=%0d rready=%0d slave=%0d",cache_rvalid[m],cache_rready[m],m);
              if (cache_rlast[m]) begin
                  rd_beat_count[m] <= '0; // reset after last beat
                  $display("Resetting rd_beat_count to 0 on rlast");
              end
                else begin
                  rd_beat_count[m] <= rd_beat_count[m] + 1;
                  $display("READ BEAT COUNT=%0d for slave=%0d",rd_beat_count[m],m);
                end
            end
        end
    end
end
  
  // =========================================================================
  // READ RESPONSE GENERATION  (combinational)
  // =========================================================================
  always_comb begin
    for (int m = 0; m < NO_OF_SLAVES; m++) begin
      rd_data_valid[m] = 1'b0;
      rd_data_last[m]  = 1'b0;
      rd_cache_data[m] = '0;
      rd_lanes[m]      = '0;
      rd_resp[m]       = 2'b00;
      rd_data_id[m]    = '0;
    end
    for (int i = 0; i < NUM_MSHR; i++) begin
    if (mshr[i].valid && mshr[i].done && !mshr[i].is_write) begin
    int m;
    automatic logic [$clog2(WORDS_PER_LINE)-1:0] cur_word;
    m         = int'(mshr[i].master);
    cur_word  = get_word_index(get_beat_addr(mshr[i].addr,
                                             get_step_size(mshr[i].axsize, mshr[i].axburst),
                                             rd_beat_count[m]));   // walk the cache line

    rd_data_valid[m] = 1'b1;
    rd_data_last[m]  = (rd_beat_count[m] == mshr[i].arlen);  // last when count hits arlen
    rd_data_id[m]    = mshr[i].axi_id;
    rd_resp[m]       = mshr[i].resp_code;
    rd_cache_data[m] = mshr[i].alloc ? data_array[mshr[i].index][mshr[i].way][cur_word]
                                     : mshr[i].wdata_buf[cur_word];   // forwarded read
    rd_lanes[m]      = get_read_lanes(mshr[i].addr,
                                      get_step_size(mshr[i].axsize, mshr[i].axburst),
                                      rd_beat_count[m]);

    $display("[%0t] RGEN(miss): master=%0d beat=%0d/%0d word=%0d rdata=0x%0h rlast=%0b",$time, m, rd_beat_count[m], mshr[i].arlen, cur_word, rd_cache_data[m], rd_data_last[m]);
  end
end
    for (int m = 0; m < NO_OF_SLAVES; m++) begin
      // Read hit : from the cycle after the AR handshake until rlast is accepted
      if (rd_hit_active[m]) begin
       automatic logic [$clog2(WORDS_PER_LINE)-1:0] cur_word;
       cur_word  = get_word_index(get_beat_addr(rd_hit_addr_latched[m], rd_hit_step_latched[m],
                                                rd_beat_count[m]));   // walk the cache line

       rd_data_valid[m] = 1'b1;
       rd_data_last[m]  = (rd_beat_count[m] == rd_hit_arlen_latched[m]);  // last when count hits latched arlen
       rd_resp[m]       = 2'b00;
       rd_data_id[m]    = rd_hit_id_latched[m];

       $display("[RGEN_HIT_ID_CHECK] time=%0t slave_port=%0d rd_data_id=0x%0h rd_hit_id_latched=0x%0h",
          $time, m, rd_data_id[m], rd_hit_id_latched[m]);
       rd_cache_data[m] = data_array[get_index(rd_hit_addr_latched[m])][rd_hit_way_latched[m]][cur_word];
       rd_lanes[m]      = get_read_lanes(rd_hit_addr_latched[m], rd_hit_step_latched[m], rd_beat_count[m]);

       $display("[%0t] RGEN(hit): master=%0d beat=%0d/%0d word=%0d rdata=0x%0h rlast=%0b",
                 $time, m, rd_beat_count[m], rd_hit_arlen_latched[m], cur_word, rd_cache_data[m], rd_data_last[m]);
  end
  end
end

  always_comb begin
    for (int m = 0; m < NO_OF_SLAVES; m++) begin
      cache_rvalid[m] = rd_data_valid[m];
      cache_rlast[m]  = rd_data_last[m];
      // A beat changes only its own lanes, the others keep the data of the earlier beats
      for (int b = 0; b < DATA_WIDTH/8; b++)
        cache_rdata[m][8*b +: 8] = rd_lanes[m][b] ? rd_cache_data[m][8*b +: 8]
                                                  : rd_data_hold[m][8*b +: 8];
      cache_rresp[m]  = rd_resp[m];
      cache_rid[m]    = rd_data_id[m];
    end
  end

  // =========================================================================
  // WRITE RESPONSE GENERATION  (combinational)
  // =========================================================================
  always_comb begin
    for (int m = 0; m < NO_OF_SLAVES; m++) begin
      wr_complete[m]   = 1'b0;
      wr_resp_valid[m] = 1'b0;
      wr_resp[m]       = 2'b00;
      wr_resp_id[m]    = '0;
    end
    for (int i = 0; i < NUM_MSHR; i++) begin
      if (mshr[i].valid && mshr[i].done && mshr[i].is_write ) begin   
        int m;
        m = int'(mshr[i].master);
        if (w_locked[m] && mshr[i].axi_id == w_locked_id[m]) 
          wr_complete[m]   = 1'b1;  //only set wr_complete based on w_locked
        wr_resp_valid[m] = 1'b1;
        wr_resp[m]       = mshr[i].resp_code;
        wr_resp_id[m]    = mshr[i].axi_id;
        $display("%0t inisde WRITE RESPONSE GENERATION  : if (mshr[i].valid && mshr[i].done && mshr[i].is_write) making wr_complete[m] = 1'b1;);  master = %d ",$time,m);
  end
end
    // Write hit : response held from the cycle after wlast until bready.
    // w_locked is released in BLOCK A on the B handshake.
    for (int m = 0; m < NO_OF_SLAVES; m++) begin
      if (wr_hit_resp_pend[m]) begin
        wr_resp_valid[m] = 1'b1;
        wr_resp[m]       = 2'b00;
        wr_resp_id[m]    = wr_hit_id[m];
        $display("%0t inside WRITE RESPONSE GENERATION: hit path wr_hit_resp_pend slave_port=%0d id=0x%0h", $time, m, wr_hit_id[m]);
      end
    end
  end

  always_comb begin
    for (int m = 0; m < NO_OF_SLAVES; m++) begin
      cache_bvalid[m] = wr_resp_valid[m];
      cache_bresp[m]  = wr_resp[m];
      cache_bid[m]    = wr_resp_id[m];
    end
  end

  // =========================================================================
  // UNSUPPORTED BURST
  //
  // The cache and the MSHR data buffer hold one line, so a request must be INCR
  // and stay inside one line. Anything else is reported and not hidden.
  // =========================================================================
  always_ff @(posedge aclk) begin
    if (aresetn) begin
      for (int m = 0; m < NO_OF_SLAVES; m++) begin
        if (cache_awvalid[m] && cache_awready[m] &&
            (cache_awburst[m] != 2'b01 || int'(wr_word_idx[m]) + int'(cache_awlen[m]) >= WORDS_PER_LINE))
          $error("Write on port %0d is not an INCR burst inside one line : addr=%0h len=%0d burst=%0b",
                 m, cache_awaddr[m], cache_awlen[m], cache_awburst[m]);
        if (cache_arvalid[m] && cache_arready[m] &&
            (cache_arburst[m] != 2'b01 || int'(rd_word_idx[m]) + int'(cache_arlen[m]) >= WORDS_PER_LINE))
          $error("Read on port %0d is not an INCR burst inside one line : addr=%0h len=%0d burst=%0b",
                 m, cache_araddr[m], cache_arlen[m], cache_arburst[m]);
      end
    end
  end

endmodule
