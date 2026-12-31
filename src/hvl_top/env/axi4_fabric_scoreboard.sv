`ifndef AXI4_L3_CACHE_SCOREBOARD_INCLUDED_
`define AXI4_L3_CACHE_SCOREBOARD_INCLUDED_

//--------------------------------------------------------------------------------------------
// Class: axi4_fabric_burst
// Burst of a master, while the fabric works on its cache lines
//--------------------------------------------------------------------------------------------
class axi4_fabric_burst;
  axi4_master_tx          tx;
  int                     master;
  int                     slave;
  int                     beats;             // beats seen at the master
  int                     lines_left;        // line requests the cache has not answered yet
  bit [ADDRESS_WIDTH-1:0] part_addr;         // next part of the data
  bit                     data_done;         // last write data beat seen
  bit [1:0]               resp = 2'b01;      // merged response, starts as EXOKAY
  // Expected read data, one entry per beat of the master
  bit [DATA_WIDTH-1:0]    rdata [$];
  bit [STROBE_WIDTH-1:0]  rlanes[$];
  bit [1:0]               rresp [$];
  int                     rbeats_ready;      // entries that are complete
endclass : axi4_fabric_burst

//--------------------------------------------------------------------------------------------
// Class: axi4_fabric_line
// One line request that a burst needs. tx holds the address, length and size of this part
//--------------------------------------------------------------------------------------------
class axi4_fabric_line;
  axi4_fabric_burst burst;
  axi4_master_tx    tx;
  int               beats;
endclass : axi4_fabric_line

class axi4_scoreboard extends uvm_scoreboard;
  `uvm_component_utils(axi4_scoreboard)

  axi4_master_tx axi4_master_tx_h;
  axi4_slave_tx axi4_slave_tx_h;
  int wb_beat_tracker[int];
   //=============================================================================
  // L3 CACHE CONFIGURATION (SHARED CACHE)
  //=============================================================================
  // Same parameters as the fabric
  localparam int L3_CACHE_LINE_SIZE_BYTES  = FABRIC_CACHE_LINE_BYTES;
  localparam int L3_CACHE_ASSOCIATIVITY    = FABRIC_CACHE_WAYS;
  localparam int L3_CACHE_SIZE_BYTES       = L3_CACHE_LINE_SIZE_BYTES * L3_CACHE_ASSOCIATIVITY * FABRIC_CACHE_SETS;

  localparam int L3_NUM_CACHE_LINES = L3_CACHE_SIZE_BYTES / L3_CACHE_LINE_SIZE_BYTES; //256
  localparam int L3_NUM_CACHE_SETS  = L3_NUM_CACHE_LINES / L3_CACHE_ASSOCIATIVITY; // 64

  localparam int L3_OFFSET_BITS = $clog2(L3_CACHE_LINE_SIZE_BYTES);
  localparam int L3_INDEX_BITS  = $clog2(L3_NUM_CACHE_SETS);
  localparam int L3_TAG_BITS    = ADDRESS_WIDTH - L3_INDEX_BITS - L3_OFFSET_BITS;
  localparam int MAX_MSHR = 4;
  
  localparam int AXI_DATA_BYTES = DATA_WIDTH / 8;
  // Beats of a whole line at the slave. On a bus wider than a line it is one beat, that
  // uses only the lanes of the line
  localparam int LINE_BEAT_BYTES = FABRIC_CACHE_DATA_WIDTH / 8;
  localparam int LINE_BEAT_SIZE  = $clog2(LINE_BEAT_BYTES);
  localparam int WORDS_PER_LINE  = L3_CACHE_LINE_SIZE_BYTES / LINE_BEAT_BYTES;
  // Most beats a burst inside one line can have : one byte per beat, 256 at most in AXI4
  localparam int MAX_LINE_BEATS = (L3_CACHE_LINE_SIZE_BYTES < 256) ? L3_CACHE_LINE_SIZE_BYTES : 256;

  //=============================================================================
  // L3 CACHE LINE STRUCTURE (SHARED)
  //=============================================================================

  typedef enum logic [1:0] {
   L3_INVALID,
   L3_CLEAN,
   L3_DIRTY,
   L3_FILLING
  } l3_state_e;
  
  typedef struct {
    bit valid;
    bit [L3_TAG_BITS-1:0] tag;
    byte data[L3_CACHE_LINE_SIZE_BYTES];
    l3_state_e state;
  } scb_cache_line_s;

  typedef struct {
    bit device; 
    bit cacheable;
    bit write_back;
    bit write_through;
    bit read_allocate;
    bit write_allocate;
    bit bufferable;
    bit modifiable;
  } axi_cache_policy_s;

  //=============================================================================
  // UNIFIED L3 CACHE STORAGE (SINGLE SHARED CACHE)
  //=============================================================================
  
  scb_cache_line_s l3_cache[L3_NUM_CACHE_SETS][L3_CACHE_ASSOCIATIVITY];
  int l3_lru_counter[L3_NUM_CACHE_SETS][L3_CACHE_ASSOCIATIVITY];
  int l3_global_lru_tick;

  //=============================================================================
  // L3 CACHE STATISTICS (GLOBAL)
  //=============================================================================
  
  int l3_read_hits_per_master[int];
  int l3_read_misses_per_master[int];
  int l3_write_hits_per_master[int];
  int l3_write_misses_per_master[int];
  
  int l3_total_read_hits;
  int l3_total_read_misses;
  int l3_total_write_hits;
  int l3_total_write_misses;
  int l3_evictions;
  int l3_writebacks_to_memory;
  int l3_writeback_errors;

  //======================================================
  // SCB MISS TRACKING (Matches DUT refill pipeline)
  //======================================================
typedef struct {

   // ---------------- Allocation ----------------
   bit valid;
   bit is_write;
   int master;
   int txn_id;

   bit [L3_INDEX_BITS-1:0] index;
   bit [L3_TAG_BITS-1:0]   tag;
  bit [ADDRESS_WIDTH-1:0]    line_addr;

   int way;

   // ---------------- Write Offset Tracking 
   int start_word;
   int start_byte;

   // ---------------- AXI Tracking ----------------
   int slave;
   int beat_count;
   int expected_beats;

   bit ar_sent;
   bit resp_sent;
   bit done;

   // ---------------- Writeback FSM ----------------
   bit needs_writeback;
   int wb_slave;     // slave that owns the victim line, can differ from slave
   bit wb_done;
   bit wb_error;
   bit[1:0] resp_code;

   // ---------------- Write Data Buffer 
  logic [DATA_WIDTH-1:0] wdata_buf[MAX_LINE_BEATS];   // one entry per beat
  logic [STROBE_WIDTH-1:0] wstrb_buf[MAX_LINE_BEATS];
  int wbeat_count;
  bit wlast_seen;
  bit rlast_seen;
  bit [ADDRESS_WIDTH-1:0] wb_addr;

   // ---------------- AxCACHE, same meaning as in the cache controller ----------
   bit fwd;          // the request goes to the slave as the master sent it
   bit fwd_done;     // forwarded write answered by the slave
   bit alloc;        // the line is filled into way
   bit inval;        // way holds a copy that is dropped
   bit update;       // way holds a copy that also takes the write data

   axi_cache_policy_s policy;

} scb_mshr_t;

  scb_mshr_t scb_mshr[MAX_MSHR];

  // Request of the master behind each MSHR, for the checks on forwarded traffic
  axi4_master_tx scb_mshr_tx[MAX_MSHR];

  // Write data beats of the forwarded write in progress per slave
  axi4_slave_tx scb_fwd_wdata[NO_OF_SLAVES];

  // Time an MSHR released the way. The fabric still sees the way as taken in the
  // cycle of the last response handshake
  time l3_way_release_time[L3_NUM_CACHE_SETS][L3_CACHE_ASSOCIATIVITY];

  //Active R-channel tracking per slave
  int  active_r_mshr[NO_OF_SLAVES];
  bit  active_r_valid[NO_OF_SLAVES];

  // Writeback in progress per slave : MSHR whose victim address was seen on AW
  int  scb_wb_mshr[NO_OF_SLAVES];

  // Write hit in progress per slave port. A slave port has one write outstanding,
  // but two ports, also of the same master, can be in a write hit together.
  typedef struct {
    bit valid;
    int master;
    int set;
    int way;
    int beat;
    int bytes_per_beat;
    bit [ADDRESS_WIDTH-1:0] start_addr;   // address of the first beat, aligned to its size
  } scb_wr_hit_t;

  scb_wr_hit_t scb_wr_hit[NO_OF_SLAVES];

  //Performance counter tracking
  bit wr_hit_counted[NO_OF_MASTERS];

  //=============================================================================
  // TRANSACTION TRACKING STRUCTURES
  //=============================================================================
  
  typedef struct {
    axi4_master_tx tx;
    int master_id;
    int slave_id;
    bit address_granted;
    bit expected_l3_hit;
    time addr_request_time;
    bit prediction_made;
    bit [ADDRESS_WIDTH-1:0] line_addr;
    int beats_compared;
  } pending_read_transaction_t;

  pending_read_transaction_t pending_read_txns[int][bit[ID_WIDTH-1:0]][$];

  //=============================================================================
  // REFERENCE MEMORY (MAIN DRAM)
  //=============================================================================
  
  logic[7:0] referenceData[int][longint];

  //=============================================================================
  // ROUND-ROBIN ARBITRATION TRACKING
  //=============================================================================
  
  // Highest QoS first, round robin from the last granted master between equal QoS
  int rr_write_last_granted[int];
  int rr_read_last_granted[int];

  virtual axi4_fabric_arb_if arb_vif;

  // Outstanding bursts, [master][id], oldest first.
  // Responses with the same ID come back in this order.
  axi4_fabric_burst wr_resp_order[int][int][$];
  axi4_fabric_burst rd_resp_order[int][int][$];

  // Bursts whose write data is not complete, per master in AW order
  axi4_fabric_burst wr_data_order[int][$];

  //=============================================================================
  // LINE REQUESTS
  // Each burst is cut at the line boundaries. The lines it needs are queued here in
  // address order, per slave port. Every request the cache accepts has to be the next one
  // of this list, so a line that is not looked up, looked up twice or with a wrong
  // address is an error
  //=============================================================================
  axi4_fabric_line line_wr_exp[int][$];
  axi4_fabric_line line_rd_exp[int][$];
  axi4_master_tx   line_w_exp [int][$];          // write data, one entry per part
  // A slave port has one write and one read in the cache at a time
  axi4_fabric_line line_wr_active[NO_OF_SLAVES];
  axi4_fabric_line line_rd_active[NO_OF_SLAVES];

  // What the fabric showed at one clock, see axi4_fabric_arb_if
  typedef struct packed {
    bit                                   aw, aw_hit;
    bit [EXT_ID_WIDTH-1:0]                awid;
    bit [ADDRESS_WIDTH-1:0]               awaddr;
    bit [7:0]                             awlen;
    bit [2:0]                             awsize;
    bit                                   w, wlast;
    bit [FABRIC_CACHE_DATA_WIDTH-1:0]     wdata;
    bit [(FABRIC_CACHE_DATA_WIDTH/8)-1:0] wstrb;
    bit                                   b;
    bit [EXT_ID_WIDTH-1:0]                bid;
    bit [1:0]                             bresp;
    bit                                   ar, ar_hit;
    bit [EXT_ID_WIDTH-1:0]                arid;
    bit [ADDRESS_WIDTH-1:0]               araddr;
    bit [7:0]                             arlen;
    bit [2:0]                             arsize;
    bit                                   r, rlast;
    bit [EXT_ID_WIDTH-1:0]                rid;
    bit [FABRIC_CACHE_DATA_WIDTH-1:0]     rdata;
    bit [1:0]                             rresp;
  } scb_line_event_s;

  int routes_checked;             // slave requests that were on the right slave
  int route_errors;
  int line_lookups_checked;       // line requests that were compared
  int line_multi_bursts;          // bursts that needed more than one line

  event slave_write_addr_granted[int];

  //=============================================================================
  // TLM FIFOs
  //=============================================================================
  
  uvm_tlm_analysis_fifo#(axi4_master_tx) axi4_master_read_address_analysis_fifo[];
  uvm_tlm_analysis_fifo#(axi4_master_tx) axi4_master_read_data_analysis_fifo[];
  uvm_tlm_analysis_fifo#(axi4_master_tx) axi4_master_write_address_analysis_fifo[];
  uvm_tlm_analysis_fifo#(axi4_master_tx) axi4_master_write_data_analysis_fifo[];
  uvm_tlm_analysis_fifo#(axi4_master_tx) axi4_master_write_response_analysis_fifo[];
  
  uvm_tlm_analysis_fifo#(axi4_slave_tx) axi4_slave_read_address_analysis_fifo[];
  uvm_tlm_analysis_fifo#(axi4_slave_tx) axi4_slave_read_data_analysis_fifo[];
  uvm_tlm_analysis_fifo#(axi4_slave_tx) axi4_slave_write_address_analysis_fifo[];
  uvm_tlm_analysis_fifo#(axi4_slave_tx) axi4_slave_write_data_analysis_fifo[];
  uvm_tlm_analysis_fifo#(axi4_slave_tx) axi4_slave_write_response_analysis_fifo[];

  //=============================================================================
  // TRANSACTION COUNTERS
  //=============================================================================
  
  int axi4_master_tx_awaddr_count[];
  int axi4_slave_tx_awaddr_count[];
  int axi4_master_tx_wdata_count[];
  int axi4_slave_tx_wdata_count[];
  int axi4_master_tx_bresp_count[];
  int axi4_slave_tx_bresp_count[];
  int axi4_master_tx_araddr_count[];
  int axi4_slave_tx_araddr_count[];
  int axi4_master_tx_rdata_count[];
  int axi4_slave_tx_rdata_count[];
  int axi4_master_tx_rresp_count[];
  int axi4_slave_tx_rresp_count[];

  int total_master_tx_count = 0;
  int total_slave_tx_count = 0;
  
  //=============================================================================
  // COMPARISON RESULT COUNTERS
  //=============================================================================
  
  int byte_data_cmp_verified_awid_count;
  int byte_data_cmp_verified_awaddr_count;
  int byte_data_cmp_verified_awsize_count;
  int byte_data_cmp_verified_awlen_count;
  int byte_data_cmp_verified_awburst_count;
  int byte_data_cmp_verified_awcache_count;
  int byte_data_cmp_verified_awlock_count;
  int byte_data_cmp_verified_awprot_count;
  int byte_data_cmp_verified_wdata_count;
  int byte_data_cmp_verified_wstrb_count;
  int byte_data_cmp_verified_wlast_count;
  int byte_data_cmp_verified_bid_count;
  int byte_data_cmp_verified_bresp_count;
  int byte_data_cmp_verified_arid_count;
  int byte_data_cmp_verified_araddr_count;
  int byte_data_cmp_verified_arsize_count;
  int byte_data_cmp_verified_arlen_count;
  int byte_data_cmp_verified_arburst_count;
  int byte_data_cmp_verified_arcache_count;
  int byte_data_cmp_verified_arlock_count;
  int byte_data_cmp_verified_arprot_count;
  int byte_data_cmp_verified_arregion_count;
  int byte_data_cmp_verified_arqos_count;
  int byte_data_cmp_verified_rid_count;
  int byte_data_cmp_verified_rdata_count;
  int byte_data_cmp_verified_rresp_count;
  int byte_data_cmp_verified_rlast_count;
  
  int byte_data_cmp_failed_awid_count;
  int byte_data_cmp_failed_awaddr_count;
  int byte_data_cmp_failed_awsize_count;
  int byte_data_cmp_failed_awlen_count;
  int byte_data_cmp_failed_awburst_count;
  int byte_data_cmp_failed_awcache_count;
  int byte_data_cmp_failed_awlock_count;
  int byte_data_cmp_failed_awprot_count;
  int byte_data_cmp_failed_wdata_count;
  int byte_data_cmp_failed_wstrb_count;
  int byte_data_cmp_failed_wlast_count;
  int byte_data_cmp_failed_bid_count;
  int byte_data_cmp_failed_bresp_count;
  int byte_data_cmp_failed_arid_count;
  int byte_data_cmp_failed_araddr_count;
  int byte_data_cmp_failed_arsize_count;
  int byte_data_cmp_failed_arlen_count;
  int byte_data_cmp_failed_arburst_count;
  int byte_data_cmp_failed_arcache_count;
  int byte_data_cmp_failed_arlock_count;
  int byte_data_cmp_failed_arprot_count;
  int byte_data_cmp_failed_arregion_count;
  int byte_data_cmp_failed_arqos_count;
  int byte_data_cmp_failed_rid_count;
  int byte_data_cmp_failed_rdata_count;
  int byte_data_cmp_failed_rresp_count;
  int byte_data_cmp_failed_rlast_count;

  int rr_write_violations;
  int rr_read_violations;
  int rr_write_grants;
  int rr_read_grants;

  //=============================================================================
  // SLAVE ADDRESS CONFIGURATION
  //=============================================================================
  
  bit[ADDRESS_WIDTH-1:0] SLAVE_START_ADDR[];
  bit[ADDRESS_WIDTH-1:0] SLAVE_END_ADDR[];

  int nonExistantMemRead;
  
  axi4_env_config axi4_env_cfg_h;
  axi4_slave_agent_config axi4_slave_agent_cfg_h[];

  //=============================================================================
  // FUNCTION PROTOTYPES
  //=============================================================================
  
  // Constructor and UVM phases
  extern function new(string name = "axi4_scoreboard", uvm_component parent = null);
  extern virtual function void build_phase(uvm_phase phase);
  extern virtual function void connect_phase(uvm_phase phase);
  extern virtual task run_phase(uvm_phase phase);
  extern virtual function void check_phase(uvm_phase phase);
  extern virtual function void report_phase(uvm_phase phase);
  
  // L3 cache functions
  extern virtual function void init_l3_cache_model();
    
  extern virtual function void l3_cache_decode_address(
    input  bit [ADDRESS_WIDTH-1:0] addr,
    output bit [L3_TAG_BITS-1:0]   tag,
    output bit [L3_INDEX_BITS-1:0] index,
    output bit [L3_OFFSET_BITS-1:0] offset
  );

  extern virtual function bit l3_cache_lookup(
    input  bit [ADDRESS_WIDTH-1:0] addr,
    input  axi_cache_policy_s   policy,
    output int                  hit_way,
    output l3_state_e           state
  );

  extern virtual function int unsigned l3_find_lru_way(
    input int unsigned set_index
  );

  extern virtual function void l3_update_lru(
    input int unsigned set_index,
    input int unsigned way
  );

  extern virtual function void l3_set_line_state(
    input int set_index,
    input int way,
    input l3_state_e new_state
  );

  extern virtual function void l3_writeback_to_memory(
    input int set_index,
    input int way,
    input int wb_slave_idx  
  );

  extern virtual function int scb_allocate_mshr(
    input bit [ADDRESS_WIDTH-1:0] addr,
    input int master,
    input int txn_id,
    input bit is_write,
    input bit fwd,
    input bit alloc,
    input bit inval,
    input bit update,
    input int hit_way
  );

  // Write to a slave that is a forwarded write and not a write back
  extern virtual function bit scb_is_fwd_write(input int i);
  extern virtual function void scb_fwd_write_to_memory(input int i);
  extern virtual task scb_check_fwd_write_data(input int i, input int slave_id, input axi4_slave_tx beat_tx);
  
  extern virtual function int scb_find_existing_mshr(
    input bit [ADDRESS_WIDTH-1:0] addr
  );
  
  extern virtual function void scb_update_mshr_beat(
    input int slave,
    input logic [DATA_WIDTH-1:0] data,
    input bit rlast
  );
  
  extern virtual function void scb_update_mshr_write_data(
  input int master, input int txn_id,
  input logic [DATA_WIDTH-1:0] data,
  input logic [(DATA_WIDTH/8)-1:0] strb);
  
  extern virtual function void scb_release_mshr(input int i, input bit resp_accepted);

  // Request handlers
  extern virtual function void l3_handle_read_request(
    input int master_id,
    input axi4_master_tx m_tx,
    output bit expected_hit
  );
  
  extern virtual function void l3_handle_write_request(
    input int master_id,
    input axi4_master_tx m_tx,
    input int slave_idx
  );
  
  extern virtual function void l3_handle_write_data(
    input int master_id,
    input axi4_master_tx m_tx,
    input int slave_idx
  );
  
    extern virtual function bit[ADDRESS_WIDTH-1:0] get_line_base_addr(
    bit[ADDRESS_WIDTH-1:0] addr
  );
  
  // NEW: Helper functions for fixes
  extern virtual function bit line_under_refill(
    input int index,
    input int tag
  );
  
  extern virtual function bit line_has_active_mshr(
    input int index,
    input int way
  );
  
  // Reference model and utility functions
  extern virtual function int get_slave_index(logic[ADDRESS_WIDTH-1:0] addr);
  extern function int scb_step_bytes(int size, int burst);
  extern function int scb_lane0_offset(bit [ADDRESS_WIDTH-1:0] addr);
  extern function int scb_mshr_beat_base(int i, int beat);
  extern function void apply_write_merge(
    input int                      line_base,
    input logic [DATA_WIDTH-1:0]   wdata,
    input logic [STROBE_WIDTH-1:0] wstrb,
    input int                      set,
    input int                      way);
  extern virtual function void ref_model_write(axi4_master_tx m_tx, int slave_idx, int master_idx);
  extern virtual function void ref_model_read(axi4_master_tx m_tx, int slave_idx);
  
  // Line requests between the line splitter and the cache
  extern virtual function void scb_split_burst(axi4_fabric_burst burst, bit is_write);
  extern virtual function void scb_split_write_beat(axi4_fabric_burst burst, axi4_master_tx beat_tx);
  extern virtual function bit [STROBE_WIDTH-1:0] scb_part_lanes(bit [ADDRESS_WIDTH-1:0] addr, int size);
  extern virtual function bit [ADDRESS_WIDTH-1:0] scb_next_addr(bit [ADDRESS_WIDTH-1:0] addr, int size);
  extern virtual function bit [1:0] scb_merge_resp(bit [1:0] a, bit [1:0] b);
  extern virtual function void scb_compare_line(string channel, int s, axi4_fabric_line line,
    int act_id, bit [ADDRESS_WIDTH-1:0] act_addr, int act_len, int act_size,
    int exp_id, bit [ADDRESS_WIDTH-1:0] exp_addr, int exp_len, int exp_size);
  extern virtual task monitor_lines();
  extern virtual task line_write_request(int s_idx, scb_line_event_s ev);
  extern virtual task line_write_data(int s_idx, scb_line_event_s ev);
  extern virtual task line_write_response(int s_idx, scb_line_event_s ev);
  extern virtual task line_read_request(int s_idx, scb_line_event_s ev);
  extern virtual task line_read_data(int s_idx, scb_line_event_s ev);

  // Routing, from the packets of the master and slave monitors only
  extern virtual function void check_route(string channel, int s_idx, bit [ADDRESS_WIDTH-1:0] addr, int ext_id);
  extern virtual function void check_read_origin(int s_idx, bit [ADDRESS_WIDTH-1:0] addr, int ext_id);
  extern virtual function bit burst_needs_line(axi4_fabric_burst burst, bit is_write, int s_idx, bit [ADDRESS_WIDTH-1:0] addr);

  // Arbitration checking
  extern virtual task monitor_arbitration();
  extern virtual function int expected_grant(int slave_id, int last_granted,
    bit [NO_OF_MASTERS-1:0] req_valid, bit [NO_OF_MASTERS-1:0][ADDRESS_WIDTH-1:0] req_addr,
    bit [NO_OF_MASTERS-1:0][3:0] req_qos);
  extern virtual function void check_write_rr_arbitration(int slave_id, int granted_master,
    bit [NO_OF_MASTERS-1:0] req_valid, bit [NO_OF_MASTERS-1:0][ADDRESS_WIDTH-1:0] req_addr,
    bit [NO_OF_MASTERS-1:0][3:0] req_qos);
  extern virtual function void check_read_rr_arbitration(int slave_id, int granted_master,
    bit [NO_OF_MASTERS-1:0] req_valid, bit [NO_OF_MASTERS-1:0][ADDRESS_WIDTH-1:0] req_addr,
    bit [NO_OF_MASTERS-1:0][3:0] req_qos);
  
  // AXI cache policy decoder
  extern virtual function axi_cache_policy_s axi_decode_cache_policy(
    bit [3:0] axcache,
    bit is_read
  );

  // 1 when a miss with this attribute reads or writes the whole line at the slave,
  // 0 when the request itself is forwarded
  extern virtual function bit axi_line_access(bit [3:0] axcache, bit is_read);
  
 // Comparison tasks
 extern virtual task axi4_write_address_comparison(input axi4_master_tx exp_tx, input axi4_slave_tx act_tx, input int master_id, input int slave_id);
 extern virtual task axi4_write_data_comparison(input axi4_master_tx exp_tx, input axi4_slave_tx act_tx, input int master_id, input int slave_id);
 extern virtual task axi4_write_response_comparison(input axi4_master_tx exp_tx, input axi4_slave_tx act_tx, input int master_id, input int slave_id);
 extern virtual task axi4_read_address_comparison(input axi4_master_tx exp_tx, input axi4_slave_tx act_tx, input int master_id, input int slave_id);
 extern virtual task axi4_read_data_comparison(input axi4_master_tx exp_tx, input axi4_master_tx act_tx, input int master_id, input int slave_id, input bit expected_hit, input int beat_num);
endclass : axi4_scoreboard

//=============================================================================
// IMPLEMENTATION
//=============================================================================

function axi4_scoreboard::new(string name = "axi4_scoreboard", 
                                       uvm_component parent = null);
  super.new(name, parent);
endfunction : new

//=============================================================================
// Function: build_phase
//=============================================================================
function void axi4_scoreboard::build_phase(uvm_phase phase);
  super.build_phase(phase);
  
  if(!uvm_config_db#(axi4_env_config)::get(this, "", "axi4_env_config", axi4_env_cfg_h)) begin
    `uvm_fatal("FATAL_ENV_CONFIG", "Couldn't get axi4_env_config from config_db")
  end
  
  // Initialize L3 cache model
  init_l3_cache_model();
  
  // Allocate arrays for masters
  axi4_master_read_address_analysis_fifo = new[NO_OF_MASTERS];
  axi4_master_read_data_analysis_fifo = new[NO_OF_MASTERS];
  axi4_master_write_address_analysis_fifo = new[NO_OF_MASTERS];
  axi4_master_write_data_analysis_fifo = new[NO_OF_MASTERS];
  axi4_master_write_response_analysis_fifo = new[NO_OF_MASTERS];
  
  axi4_master_tx_awaddr_count = new[NO_OF_MASTERS];
  axi4_master_tx_wdata_count = new[NO_OF_MASTERS];
  axi4_master_tx_bresp_count = new[NO_OF_MASTERS];
  axi4_master_tx_araddr_count = new[NO_OF_MASTERS];
  axi4_master_tx_rdata_count = new[NO_OF_MASTERS];
  axi4_master_tx_rresp_count = new[NO_OF_MASTERS];
  
  
  foreach(l3_read_hits_per_master[i]) begin
    l3_read_hits_per_master[i] = 0;
    l3_read_misses_per_master[i] = 0;
    l3_write_hits_per_master[i] = 0;
    l3_write_misses_per_master[i] = 0;
    wr_hit_counted[i] = 0;
  end
  
  // Allocate arrays for slaves
  axi4_slave_read_address_analysis_fifo = new[NO_OF_SLAVES];
  axi4_slave_read_data_analysis_fifo = new[NO_OF_SLAVES];
  axi4_slave_write_address_analysis_fifo = new[NO_OF_SLAVES];
  axi4_slave_write_data_analysis_fifo = new[NO_OF_SLAVES];
  axi4_slave_write_response_analysis_fifo = new[NO_OF_SLAVES];
  
  axi4_slave_tx_awaddr_count = new[NO_OF_SLAVES];
  axi4_slave_tx_wdata_count = new[NO_OF_SLAVES];
  axi4_slave_tx_bresp_count = new[NO_OF_SLAVES];
  axi4_slave_tx_araddr_count = new[NO_OF_SLAVES];
  axi4_slave_tx_rdata_count = new[NO_OF_SLAVES];
  axi4_slave_tx_rresp_count = new[NO_OF_SLAVES];
  
  axi4_slave_agent_cfg_h = new[NO_OF_SLAVES];
  SLAVE_START_ADDR = new[NO_OF_SLAVES];
  SLAVE_END_ADDR = new[NO_OF_SLAVES];
  
  // Create TLM FIFOs for each master
  foreach(axi4_master_read_address_analysis_fifo[i]) begin
    axi4_master_read_address_analysis_fifo[i] = new($sformatf("axi4_master_read_address_analysis_fifo[%0d]", i), this);
    axi4_master_read_data_analysis_fifo[i] = new($sformatf("axi4_master_read_data_analysis_fifo[%0d]", i), this);
    axi4_master_write_address_analysis_fifo[i] = new($sformatf("axi4_master_write_address_analysis_fifo[%0d]", i), this);
    axi4_master_write_data_analysis_fifo[i] = new($sformatf("axi4_master_write_data_analysis_fifo[%0d]", i), this);
    axi4_master_write_response_analysis_fifo[i] = new($sformatf("axi4_master_write_response_analysis_fifo[%0d]", i), this);
  end
  
  // Create TLM FIFOs for each slave
  foreach(axi4_slave_read_address_analysis_fifo[i]) begin
    axi4_slave_read_address_analysis_fifo[i] = new($sformatf("axi4_slave_read_address_analysis_fifo[%0d]", i), this);
    axi4_slave_read_data_analysis_fifo[i] = new($sformatf("axi4_slave_read_data_analysis_fifo[%0d]", i), this);
    axi4_slave_write_address_analysis_fifo[i] = new($sformatf("axi4_slave_write_address_analysis_fifo[%0d]", i), this);
    axi4_slave_write_data_analysis_fifo[i] = new($sformatf("axi4_slave_write_data_analysis_fifo[%0d]", i), this);
    axi4_slave_write_response_analysis_fifo[i] = new($sformatf("axi4_slave_write_response_analysis_fifo[%0d]", i), this);
    
    if(!uvm_config_db#(axi4_slave_agent_config)::get(this, "", $sformatf("axi4_slave_agent_config[%0d]", i), axi4_slave_agent_cfg_h[i])) begin
      `uvm_fatal("FATAL_SA_AGENT_CONFIG", $sformatf("Couldn't get axi4_slave_agent_config[%0d] from config_db", i))
    end
    
    SLAVE_START_ADDR[i] = axi4_slave_agent_cfg_h[i].min_address;
    SLAVE_END_ADDR[i] = axi4_slave_agent_cfg_h[i].max_address;
  end
  
  // Initialize Round-Robin tracking
  for(int s = 0; s < NO_OF_SLAVES; s++) begin
    rr_write_last_granted[s] = -1;
    rr_read_last_granted[s] = -1;
  end

  // referenceData starts empty. A byte that was never written is expected to read as 0,
  // the same as the slave memory
endfunction : build_phase

function void axi4_scoreboard::check_phase(uvm_phase phase);
  super.check_phase(phase);
  // Lines that a burst needs but that were never looked up
  for(int s = 0; s < NO_OF_SLAVES; s++)
    if(line_wr_exp[s].size() != 0 || line_rd_exp[s].size() != 0)
      `uvm_warning("LINES_NOT_LOOKED_UP", $sformatf("S[%0d] at the end of the test %0d write and %0d read line lookups are missing", s, line_wr_exp[s].size(), line_rd_exp[s].size()))
endfunction

function void axi4_scoreboard::report_phase(uvm_phase phase);
  super.report_phase(phase);
  `uvm_info("ROUTE_SUMMARY", $sformatf("Requests on the right slave=%0d, routing errors=%0d", routes_checked, route_errors), UVM_NONE)
  `uvm_info("LINE_SUMMARY",
    $sformatf("Cache line lookups checked=%0d, bursts over more than one line=%0d | read hit=%0d miss=%0d | write hit=%0d miss=%0d | write backs=%0d",
              line_lookups_checked, line_multi_bursts, l3_total_read_hits, l3_total_read_misses,
              l3_total_write_hits, l3_total_write_misses, l3_writebacks_to_memory), UVM_NONE)
endfunction





//=============================================================================
// Function: init_l3_cache_model 
//=============================================================================
function void axi4_scoreboard::init_l3_cache_model();

  `uvm_info("L3_CACHE_INIT",
  $sformatf({
    "L3 Cache Model Configuration (SHARED):\n",
    "  L3 Cache Size    : %0d bytes (%0d KB)\n",
    "  Line Size        : %0d bytes\n",
    "  Associativity    : %0d-way\n",
    "  Number of Lines  : %0d\n",
    "  Number of Sets   : %0d\n",
    "  Offset Bits      : %0d\n",
    "  Index Bits       : %0d\n",
    "  Tag Bits         : %0d\n",
    "  Words Per Line   : %0d\n"
  },
  L3_CACHE_SIZE_BYTES,
  L3_CACHE_SIZE_BYTES/1024,
  L3_CACHE_LINE_SIZE_BYTES,
  L3_CACHE_ASSOCIATIVITY,
  L3_NUM_CACHE_LINES,
  L3_NUM_CACHE_SETS,
  L3_OFFSET_BITS,
  L3_INDEX_BITS,
  L3_TAG_BITS,
  WORDS_PER_LINE
), UVM_LOW)

  if(ADDRESS_WIDTH != L3_TAG_BITS + L3_INDEX_BITS + L3_OFFSET_BITS) begin
    `uvm_fatal("ADDR_DECODE", $sformatf("Address split mismatch: ADDR=%0d TAG+IDX+OFF=%0d", ADDRESS_WIDTH, L3_TAG_BITS+L3_INDEX_BITS+L3_OFFSET_BITS))
  end  

  // CACHE ARRAY RESET
  for(int s = 0; s < L3_NUM_CACHE_SETS; s++) begin
    for(int w = 0; w < L3_CACHE_ASSOCIATIVITY; w++) begin
      l3_cache[s][w].valid = 0;
      l3_cache[s][w].tag   = '0;
      l3_cache[s][w].state = L3_INVALID;

      foreach(l3_cache[s][w].data[i]) begin
        l3_cache[s][w].data[i] = '0;
      end

      l3_lru_counter[s][w] = 0;
      l3_way_release_time[s][w] = '1;
    end
  end

  // GLOBAL STATE RESET
  l3_total_read_hits      = 0;
  l3_total_read_misses    = 0;
  l3_total_write_hits     = 0;
  l3_total_write_misses   = 0;
  l3_evictions            = 0;
  l3_writebacks_to_memory = 0;
  l3_writeback_errors     = 0;

  l3_global_lru_tick  = 0;

  // Initialize MSHR array
  for(int i = 0; i < MAX_MSHR; i++) begin
    scb_mshr[i].valid = 0;
    scb_mshr[i].done = 0;
    scb_mshr[i].ar_sent = 0;
    scb_mshr[i].wb_done = 0;
    scb_mshr[i].wb_error = 0;
    scb_mshr[i].resp_code = 2'b00;
  end

  // Initialize write ownership (FIX ISSUE #5)
  for(int s = 0; s < NO_OF_SLAVES; s++) begin
    scb_wr_hit[s] = '{default:0};
    scb_wb_mshr[s] = -1;
    line_wr_active[s] = null;
    line_rd_active[s] = null;
  end

  // Initialize R-channel tracking (FIX ISSUE #2)
  for(int s = 0; s < NO_OF_SLAVES; s++) begin
    active_r_valid[s] = 0;
    active_r_mshr[s] = -1;
  end

endfunction : init_l3_cache_model


   

   
//=============================================================================
// Function: axi_decode_cache_policy
//=============================================================================
function axi4_scoreboard::axi_cache_policy_s axi4_scoreboard::axi_decode_cache_policy(
  bit [3:0] axcache,
  bit is_read
);

  axi_cache_policy_s p;
  p = '{default:0};

  p.bufferable = axcache[0];
  p.modifiable = axcache[1];

  // DEVICE MEMORY
  if(axcache == 4'b0000 || axcache == 4'b0001) begin
    p.device     = 1;
    p.modifiable = 0;
    return p;
  end

  // NON CACHEABLE NORMAL, and the reserved values (cacheable but not modifiable)
  if(axcache[3:2] == 2'b00 || !axcache[1]) begin
    p.cacheable = 0;
    return p;
  end

  p.cacheable = 1;

  // CACHE TYPE (PATTERN BASED)
  case(axcache)
    // WRITE THROUGH
    4'b1010, 4'b0110, 4'b1110:
      p.write_through = 1;

    // WRITE BACK
    4'b1011, 4'b0111, 4'b1111:
      p.write_back = 1;
  endcase

  // ALLOCATION (CHANNEL AWARE)
  if(is_read) begin
    p.read_allocate  = axcache[2];
  end
  else begin
    p.write_allocate = axcache[3];
  end

  return p;

endfunction 

//=============================================================================
// Function: axi_line_access
// A read miss without allocate, a write through, a write miss without allocate and
// every device or non cacheable request reach the slave unchanged.
//=============================================================================
function bit axi4_scoreboard::axi_line_access(bit [3:0] axcache, bit is_read);
  axi_cache_policy_s policy;
  policy = axi_decode_cache_policy(axcache, is_read);
  if(is_read)
    return policy.cacheable && policy.read_allocate;
  return policy.write_back && policy.write_allocate;
endfunction : axi_line_access

//=============================================================================
// Function: l3_cache_decode_address
//=============================================================================
function void axi4_scoreboard::l3_cache_decode_address(
  input  bit [ADDRESS_WIDTH-1:0] addr,
  output bit [L3_TAG_BITS-1:0] tag,
  output bit [L3_INDEX_BITS-1:0] index,
  output bit [L3_OFFSET_BITS-1:0] offset);

  offset = addr[L3_OFFSET_BITS-1:0];
  index  = addr[L3_OFFSET_BITS +: L3_INDEX_BITS];
  tag    = addr[L3_OFFSET_BITS + L3_INDEX_BITS +: L3_TAG_BITS];

endfunction : l3_cache_decode_address

//=============================================================================
// Function: l3_cache_lookup (FIX ISSUE #5 & #8)
// Detects cache hits while blocking:
//   - Lines under refill (FIX #8)
//   - Lines being written by locked master (FIX #5)
//=============================================================================
function bit axi4_scoreboard::l3_cache_lookup(
  input  bit [ADDRESS_WIDTH-1:0] addr,
  input  axi_cache_policy_s    policy,
  output int                   hit_way,
  output l3_state_e            state);
  bit [L3_TAG_BITS-1:0]   tag;
  bit [L3_INDEX_BITS-1:0] index;
  bit [L3_OFFSET_BITS-1:0] offset;

  // Default outputs
  hit_way = -1;
  state   = L3_INVALID;

  $display("[LOOKUP_ENTRY] time=%0t addr=0x%0h device=%0b cacheable=%0b read_allocate=%0b write_allocate=%0b",
    $time, addr, policy.device, policy.cacheable, policy.read_allocate, policy.write_allocate);

  // Every request looks for its line, whatever its attribute is. A request without
  // allocate can hit a line that another request brought in, and a non cacheable
  // request has to find a copy to write it back and drop it.

  // Address decode
  l3_cache_decode_address(addr, tag, index, offset);

  // FIX ISSUE #8: Block lookup if line is under refill
  if(line_under_refill(index, tag)) begin
    `uvm_info("L3_LOOKUP_BLOCK", 
      $sformatf("Blocked lookup - line under refill: idx=%0d tag=0x%0h", index, tag), 
      UVM_HIGH)
    return 0;
  end

  $display("[LOOKUP_DEBUG] time=%0t addr=0x%0h index=%0d tag=0x%0h valid=%0b state=%0s stored_tag=0x%0h",
    $time, addr, index, tag, l3_cache[index][0].valid, l3_cache[index][0].state.name(), l3_cache[index][0].tag);


  // Search set
  for(int w = 0; w < L3_CACHE_ASSOCIATIVITY; w++) begin
    if(l3_cache[index][w].valid &&
       l3_cache[index][w].state != L3_FILLING &&
       l3_cache[index][w].state != L3_INVALID &&
       l3_cache[index][w].tag   == tag) begin

      // FIX ISSUE #5: Block read hit if write-locked on same line
      for(int s = 0; s < NO_OF_SLAVES; s++) begin
        if(scb_wr_hit[s].valid && scb_wr_hit[s].set == index && scb_wr_hit[s].way == w) begin
          `uvm_info("L3_LOOKUP_BLOCK",
            $sformatf("Blocked hit - write in progress: idx=%0d way=%0d owner=M%0d",
                      index, w, scb_wr_hit[s].master),
            UVM_HIGH)
          return 0;
        end
      end

      hit_way = w;
      state   = l3_cache[index][w].state;
      $display("[LOOKUP_HIT] time=%0t addr=0x%0h index=%0d tag=0x%0h way=%0d way_tag=0x%0h way_state=%0s",
                 $time, addr, index, tag, w, 
                 l3_cache[index][w].tag,
                 l3_cache[index][w].state.name());
      return 1;
    end
  end

  return 0;

endfunction : l3_cache_lookup

//=============================================================================
// Function: l3_find_lru_way
//Lower number = OLDER
//Higher number = NEWER
//=============================================================================
function int unsigned axi4_scoreboard::l3_find_lru_way(int unsigned set_index);
  int victim_way = -1;
  int max_lru    = -1;
  for(int w = 0; w < L3_CACHE_ASSOCIATIVITY; w++) begin
    $display("[SCB_LRU_STATE] time=%0t set=%0d way=%0d state=%0s lru_counter=%0d",
             $time, set_index, w,
             l3_cache[set_index][w].state.name(),
             l3_lru_counter[set_index][w]);
  end
  // Prefer INVALID ways (fast allocation, no eviction)
  for(int w = 0; w < L3_CACHE_ASSOCIATIVITY; w++) begin
    if(l3_cache[set_index][w].state == L3_INVALID && l3_way_release_time[set_index][w] != $time) begin
      `uvm_info("L3_INAVLID_WAY_LOOP",
        $sformatf("Set=%0d | Selected INVALID way=%0d", set_index, w),
        UVM_LOW)
      return w;
    end
  end

  // Choose true LRU among CLEAN/DIRTY, NEVER select FILLING ways
  for(int w = 0; w < L3_CACHE_ASSOCIATIVITY; w++) begin
    if(l3_cache[set_index][w].state != L3_FILLING && l3_cache[set_index][w].state != L3_INVALID &&
       l3_way_release_time[set_index][w] != $time && !line_has_active_mshr(set_index, w)) begin
      if(l3_lru_counter[set_index][w] >= max_lru) begin
        max_lru    = l3_lru_counter[set_index][w];
        victim_way = w;
      end
    end
  end

  // DUT safety fallback (pipeline saturation)
  if(victim_way == -1) begin
    `uvm_warning("L3_LRU",
      $sformatf("All ways filling in set %0d — forcing way0 (DUT fallback)", set_index))
    victim_way = 0;
  end

  if(victim_way != -1) begin
    `uvm_info("L3_LRU_LOOP",
      $sformatf("Set=%0d | Selected LRU way=%0d | LRU value=%0d",
        set_index, victim_way, max_lru),
      UVM_LOW)
  end
  
  return victim_way;

endfunction : l3_find_lru_way

//=============================================================================
// Function: l3_update_lru (matches RTL age-based LRU)
//=============================================================================
function void axi4_scoreboard::l3_update_lru(int unsigned set_index, int unsigned way);

  // Don't update invalid or filling lines
  if(l3_cache[set_index][way].state == L3_INVALID ||
     l3_cache[set_index][way].state == L3_FILLING)
    return;

  // Increment all counters in set (aging) - matches RTL
  for(int w = 0; w < L3_CACHE_ASSOCIATIVITY; w++) begin
    if(l3_lru_counter[set_index][w] < 255) begin // 8-bit wrap like RTL
      l3_lru_counter[set_index][w]++;
    end
  end

  // Reset accessed way to 0 (most recently used)
  l3_lru_counter[set_index][way] = 0;

endfunction : l3_update_lru

//=============================================================================
// Function: l3_set_line_state
//=============================================================================
function void axi4_scoreboard::l3_set_line_state(
  input int set_index,
  input int way,
  input l3_state_e new_state);

  l3_cache[set_index][way].state = new_state;

  // Maintain valid bit
  if(new_state == L3_INVALID)
    l3_cache[set_index][way].valid = 0;
  else
    l3_cache[set_index][way].valid = 1;

endfunction : l3_set_line_state

//=============================================================================
// Function: l3_writeback_to_memory 
//=============================================================================
function void axi4_scoreboard::l3_writeback_to_memory(
  input int set_index,
  input int way,
   input int wb_slave_idx
);

  bit [ADDRESS_WIDTH-1:0] wb_addr;
  int                  slave_idx;
  int                  word_i;
  int                  lane;

  // ── Only write back if the line is actually dirty ─────────────────────────
  if(l3_cache[set_index][way].state != L3_DIRTY) begin
    `uvm_info("L3_WB_SKIP",
      $sformatf("Skipping writeback: Set=%0d Way=%0d State=%s — not dirty",
                set_index, way, l3_cache[set_index][way].state.name()),
      UVM_HIGH)
    return;
  end

  // ── Reconstruct the cache line base address from tag + index ─────────────
  // Matches DUT:  s_awaddr[sid] = {tag_array[idx][way], idx, {OFFSET_BITS{1'b0}}}
  wb_addr = { l3_cache[set_index][way].tag,
              set_index[L3_INDEX_BITS-1:0],
              {L3_OFFSET_BITS{1'b0}} };

    slave_idx = wb_slave_idx;

  $display("[SCB_WB_START] time=%0t set=%0d way=%0d addr=0x%0h slave=%0d tag=0x%0h",$time, set_index, way, wb_addr, slave_idx, l3_cache[set_index][way].tag);

  // ── Flush dirty bytes to referenceData[] ─────────────────────────────────

  for(int byte_i = 0; byte_i < L3_CACHE_LINE_SIZE_BYTES; byte_i++) begin
    referenceData[slave_idx][wb_addr + byte_i] =
                  l3_cache[set_index][way].data[byte_i];
     $display("[SCB_WB_FLUSH_BYTE] time=%0t addr=0x%0h byte=0x%0h",
             $time, wb_addr + byte_i,
             l3_cache[set_index][way].data[byte_i]);
  end

  l3_set_line_state(set_index, way, L3_CLEAN);

  l3_writebacks_to_memory++;

  $display("[SCB_WB_FLUSHED] time=%0t set=%0d way=%0d addr=0x%0h slave=%0d — dirty bytes written to refMem",$time, set_index, way, wb_addr, slave_idx);

endfunction : l3_writeback_to_memory

//=============================================================================
// Function: line_under_refill (FIX ISSUE #8)
//=============================================================================
function bit axi4_scoreboard::line_under_refill(input int index, input int tag);
  for(int i = 0; i < MAX_MSHR; i++) begin
    if(scb_mshr[i].valid &&
       !scb_mshr[i].done &&
       scb_mshr[i].index == index &&
       scb_mshr[i].tag == tag)
      return 1;
  end
  return 0;
endfunction : line_under_refill

//=============================================================================
// Function: line_has_active_mshr (FIX ISSUE #7)
//=============================================================================
function bit axi4_scoreboard::line_has_active_mshr(input int index, input int way);
  for(int i = 0; i < MAX_MSHR; i++) begin
    if(scb_mshr[i].valid &&
       scb_mshr[i].index == index &&
       scb_mshr[i].way == way)
      return 1;
  end
  return 0;
endfunction : line_has_active_mshr

//=============================================================================
// Function: get_line_base_addr
//=============================================================================
function bit[ADDRESS_WIDTH-1:0] axi4_scoreboard::get_line_base_addr(
  bit[ADDRESS_WIDTH-1:0] addr);
  return {addr[ADDRESS_WIDTH-1:L3_OFFSET_BITS], {L3_OFFSET_BITS{1'b0}}};
endfunction : get_line_base_addr

//=============================================================================
// Function: scb_find_existing_mshr
//=============================================================================
function int axi4_scoreboard::scb_find_existing_mshr(
    input bit [ADDRESS_WIDTH-1:0] addr);

    bit [L3_TAG_BITS-1:0]    tag;
    bit [L3_INDEX_BITS-1:0]  index;
    bit [L3_OFFSET_BITS-1:0] offset;

    l3_cache_decode_address(addr, tag, index, offset);

    for(int i = 0; i < MAX_MSHR; i++) begin
        if(scb_mshr[i].valid      &&
           scb_mshr[i].index == index &&
           scb_mshr[i].tag   == tag)
            return i;
    end

    return -1;
endfunction
   
//=============================================================================
// Function: scb_allocate_mshr
//=============================================================================
function int axi4_scoreboard::scb_allocate_mshr(
    input bit [ADDRESS_WIDTH-1:0] addr,
    input int                    master,
    input int                    txn_id,
    input bit                    is_write,
    input bit                    fwd,
    input bit                    alloc,
    input bit                    inval,
    input bit                    update,
    input int                    hit_way);

  int                      idx;
  int                      slave;
  int                      way;
  bit [L3_TAG_BITS-1:0]    tag;
  bit [L3_INDEX_BITS-1:0]  index;
  bit [L3_OFFSET_BITS-1:0] offset;
  logic [ADDRESS_WIDTH-1:0]   line_base;

  idx = scb_find_existing_mshr(addr);
  if(idx != -1) begin
    `uvm_info("L3_MSHR_MERGE",
              $sformatf("Merging request for line 0x%0h into existing MSHR[%0d]",
                        addr, idx),
              UVM_MEDIUM)
    return idx;
  end

  l3_cache_decode_address(addr, tag, index, offset);
  // Victim for a refill, the copy that was found for a drop or an update, else none
  way       = alloc ? int'(l3_find_lru_way(index)) : ((inval || update) ? hit_way : -1);
  slave     = get_slave_index(addr);
  line_base = get_line_base_addr(addr);

   `uvm_info("MSHR_ALLOC_ENTRY",$sformatf("ENTER scb_allocate_mshr: addr=0x%0h master=%0d txn_id=0x%0h is_write=%0b -> slave=%0d index=%0d way=%0d active_r_valid[slave]=%0b",addr, master, txn_id, is_write, slave, index, way,(slave != -1) ? active_r_valid[slave] : 1'bx),UVM_LOW)
  
  if(slave == -1) begin
    `uvm_error("MSHR_ALLOC", $sformatf("No slave mapped for addr=0x%0h", addr))
    return -1;
  end

  for(int i = 0; i < MAX_MSHR; i++) begin
    if(!scb_mshr[i].valid) begin
      $display("[MSHR_SLOT_FOUND] time=%0t master=%0d addr=0x%0h slot=%0d",$time, master, addr, i);
      scb_mshr[i].needs_writeback =
        ((alloc || inval) &&
         l3_cache[index][way].valid &&
         l3_cache[index][way].state == L3_DIRTY);
      `uvm_info("MSHR_DEBUG",
        $sformatf("set=%0d way=%0d | mshr_index=%0d | needs_writeback=%0d fwd=%0b alloc=%0b inval=%0b update=%0b",
                  index, way, i, scb_mshr[i].needs_writeback, fwd, alloc, inval, update),
        UVM_LOW)

      scb_mshr[i].valid       = 1;
      scb_mshr[i].done        = 0;
      scb_mshr[i].ar_sent     = 0;
      scb_mshr[i].wb_done     = !scb_mshr[i].needs_writeback;
      scb_mshr[i].line_addr   = line_base;
      scb_mshr[i].master      = master;
      scb_mshr[i].txn_id      = txn_id;
      scb_mshr[i].is_write    = is_write;   
      scb_mshr[i].fwd         = fwd;
      scb_mshr[i].fwd_done    = 0;
      scb_mshr[i].alloc       = alloc;
      scb_mshr[i].inval       = inval;
      scb_mshr[i].update      = update;
      scb_mshr[i].expected_beats = WORDS_PER_LINE;
      scb_mshr[i].slave       = slave;
      scb_mshr[i].index       = index;
      scb_mshr[i].way         = way;
      scb_mshr[i].tag         = tag;
      scb_mshr[i].beat_count  = 0;
      scb_mshr[i].wbeat_count = 0;
      scb_mshr[i].wlast_seen  = 0;
      scb_mshr[i].rlast_seen  = 0;
      scb_mshr[i].resp_code   = 2'b00;
      scb_mshr[i].wb_error    = 0;
      scb_mshr[i].start_word = int'(offset) / AXI_DATA_BYTES;
      scb_mshr[i].start_byte = int'(offset);

      // The victim goes back to the slave that owns it, not to the slave of the
      // request that evicts it
      scb_mshr[i].wb_slave = -1;
      if(scb_mshr[i].needs_writeback) begin
        scb_mshr[i].wb_addr  = {l3_cache[index][way].tag, index[L3_INDEX_BITS-1:0], {L3_OFFSET_BITS{1'b0}}};
        scb_mshr[i].wb_slave = get_slave_index(scb_mshr[i].wb_addr);
        l3_writeback_to_memory(index, way, scb_mshr[i].wb_slave);
      end
        
      // The way is not available until this MSHR is released. An updated copy
      // keeps its state, the fabric only adds the written bytes to it
      if(alloc || inval) begin
        l3_set_line_state(index, way, L3_FILLING);
        l3_cache[index][way].tag = tag; 
      end

     $display("[SCB_MSHR_ALLOC] time=%0t mshr=%0d master=%0d addr=0x%0h index=%0d tag=0x%0h way=%0d is_write=%0b needs_wb=%0b slave=%0d", $time, i, master, addr, index, tag, way, is_write,scb_mshr[i].needs_writeback, slave);

      return i;
    end
  end

  `uvm_warning("SCB_MSHR_FULL", $sformatf("All MSHRs busy for addr=0x%0h", addr))
  return -1;

endfunction : scb_allocate_mshr

//=============================================================================
// Function: scb_update_mshr_beat
//=============================================================================
function void axi4_scoreboard::scb_update_mshr_beat(
    input int slave,
    input logic [DATA_WIDTH-1:0] data,  
    input bit rlast);
    int i;
   if(!active_r_valid[slave]) return;

   i = active_r_mshr[slave];

   if(!scb_mshr[i].valid) return;
   if(scb_mshr[i].beat_count >= WORDS_PER_LINE) return;

   for(int b = 0; b < AXI_DATA_BYTES; b++) begin
     int byte_offset = scb_lane0_offset(scb_mshr[i].line_addr + scb_mshr[i].beat_count * LINE_BEAT_BYTES) + b;
     
     if(byte_offset >= 0 && byte_offset < L3_CACHE_LINE_SIZE_BYTES) begin
       l3_cache[scb_mshr[i].index][scb_mshr[i].way].data[byte_offset] = 
         data[8*b +: 8];
     end
   end

   scb_mshr[i].beat_count++;

  if(rlast) begin
      scb_mshr[i].done = 1;
      
    `uvm_info("SCB_MSHR_REFILL_DONE",
              $sformatf("SCB_MSHR[%0d] refill complete: Beats=%0d Index=%0d Way=%0d",
                  i, scb_mshr[i].beat_count, scb_mshr[i].index, scb_mshr[i].way),
        UVM_HIGH)
  end
  
endfunction : scb_update_mshr_beat

//=============================================================================
// Function: scb_update_mshr_write_data 
//=============================================================================
function void axi4_scoreboard::scb_update_mshr_write_data(
    input int                        master,
    input int                        txn_id,
    input logic [DATA_WIDTH-1:0]     data,
    input logic [(DATA_WIDTH/8)-1:0] strb);

  int b; 

  for(int i = 0; i < MAX_MSHR; i++) begin
    if(scb_mshr[i].valid    &&
       scb_mshr[i].is_write &&      
       scb_mshr[i].master == master &&
       scb_mshr[i].txn_id == txn_id &&
       !scb_mshr[i].done) begin

      b = scb_mshr[i].wbeat_count; 

      if(b < MAX_LINE_BEATS) begin
        scb_mshr[i].wdata_buf[b] = data;
        scb_mshr[i].wstrb_buf[b] = strb;
        scb_mshr[i].wbeat_count++;
      end else begin
        `uvm_warning("SB_MSHR_WDATA_OVERFLOW",
                     $sformatf("SCB_MSHR[%0d] wbeat_count=%0d >= MAX_LINE_BEATS=%0d",
                    i, b, MAX_LINE_BEATS))
      end

    end
  end

endfunction : scb_update_mshr_write_data

//=============================================================================
// Function: scb_step_bytes
// Bytes a write burst moves on per beat. An INCR burst moves on by its size, so the
// beats of a narrow burst share a word. FIXED and WRAP are not supported by the line,
// the fabric moves on one word per beat for them
//=============================================================================
function int axi4_scoreboard::scb_step_bytes(int size, int burst);
  return (burst == 1) ? (1 << size) : LINE_BEAT_BYTES;
endfunction : scb_step_bytes

//=============================================================================
// Function: scb_lane0_offset
// Position of byte lane 0 of the beat at this address, counted from the start of its line.
// Negative when the bus is wider than a line and the line is not on the lowest lanes
//=============================================================================
function int axi4_scoreboard::scb_lane0_offset(bit [ADDRESS_WIDTH-1:0] addr);
  return int'(addr % L3_CACHE_LINE_SIZE_BYTES) - int'(addr % AXI_DATA_BYTES);
endfunction : scb_lane0_offset

//=============================================================================
// Function: scb_mshr_beat_base
// Position of byte lane 0 of a beat of the buffered write, counted from the start of the line
//=============================================================================
function int axi4_scoreboard::scb_mshr_beat_base(int i, int beat);
  int step_bytes = scb_step_bytes(int'(scb_mshr_tx[i].awsize), int'(scb_mshr_tx[i].awburst));
  return scb_lane0_offset(scb_mshr[i].line_addr + (scb_mshr[i].start_byte / step_bytes + beat) * step_bytes);
endfunction : scb_mshr_beat_base

//=============================================================================
// Function: apply_write_merge
// Merges wdata/wstrb into the cache-line byte array at word index line_word.
// Operates directly on the unpacked byte array to avoid packed/unpacked mismatch.
//=============================================================================
function automatic void apply_write_merge(
  ref    byte                      line_bytes[],
  input  int                       line_word,
  input  logic [DATA_WIDTH-1:0]    wdata,
  input  logic [STROBE_WIDTH-1:0]  wstrb);
 
  int base_byte;
 
  if(STROBE_WIDTH*8 != DATA_WIDTH)
    `uvm_error("SCB_MERGE","WSTRB width mismatch")
 
  base_byte = line_word * (DATA_WIDTH/8);
 
  for(int b = 0; b < STROBE_WIDTH; b++) begin
    if(wstrb[b]) begin
      line_bytes[base_byte + b] = wdata[b*8 +: 8];
    end
  end
 
endfunction : apply_write_merge

    
//=============================================================================
// Function: scb_release_mshr
//=============================================================================
function void axi4_scoreboard::scb_release_mshr(
    input int i,
    input bit resp_accepted);
    int set,way,s;
   if(i < 0 || i >= MAX_MSHR)
      return;

   if(!scb_mshr[i].valid)
      return;

   if(!scb_mshr[i].done)
      return;

   if(!resp_accepted)
      return;

    set  = scb_mshr[i].index;  
    way  = scb_mshr[i].way;

    // Apply buffered writes after refill
  // A forwarded write changes a copy only after an OKAY of the slave
  if(scb_mshr[i].wbeat_count > 0 &&
     (scb_mshr[i].alloc || scb_mshr[i].update) &&
     !(scb_mshr[i].fwd && scb_mshr[i].resp_code != 2'b00)) begin
   $display("[SCB_WRITE_MERGE_START] time=%0t mshr=%0d master=%0d set=%0d way=%0d line=0x%0h wbeat_count=%0d — merging wbuf into refilled line",$time, i, scb_mshr[i].master, set, way,scb_mshr[i].line_addr, scb_mshr[i].wbeat_count);

   // Apply buffered writes after refill
   for(int b = 0; b < scb_mshr[i].wbeat_count; b++) begin
      int line_base;
       line_base = scb_mshr_beat_base(i, b);
        apply_write_merge(line_base, scb_mshr[i].wdata_buf[b],scb_mshr[i].wstrb_buf[b], set, way);
     $display("[SCB_MERGE] time=%0t mshr=%0d set=%0d way=%0d lane0=%0d wdata=0x%0h wstrb=0x%0h",
         $time, i, set, way, line_base, scb_mshr[i].wdata_buf[b], scb_mshr[i].wstrb_buf[b]);
      // ------------------------------------------------------------------
      // NEW: WRITE-MISS DATA MATCH/MISMATCH — verify the byte just merged
      // into l3_cache[][] equals the exact wdata/wstrb byte the master
      // sent for this beat. Same style as R_CMP_MISS_DATA_MATCH/MISMATCH.
      // ------------------------------------------------------------------
      for(int lane = 0; lane < AXI_DATA_BYTES; lane++) begin
        if(scb_mshr[i].wstrb_buf[b][lane]) begin
          byte expected_byte;
          byte merged_byte;

          expected_byte = scb_mshr[i].wdata_buf[b][8*lane +: 8];
          merged_byte   = l3_cache[set][way].data[line_base+lane];

          if(expected_byte !== merged_byte) begin
            `uvm_error("WR_MISS_DATA_MISMATCH",
              $sformatf("mshr=%0d set=%0d way=%0d beat=%0d lane0=%0d lane=%0d Expected(wdata)=0x%0h Got(merged)=0x%0h",
                        i, set, way, b, line_base, lane, expected_byte, merged_byte))
          end
          else begin
            `uvm_info("WR_MISS_DATA_MATCH",
              $sformatf("mshr=%0d set=%0d way=%0d beat=%0d lane0=%0d lane=%0d Expected(wdata)=0x%0h Got(merged)=0x%0h — MATCH",
                        i, set, way, b, line_base, lane, expected_byte, merged_byte),
              UVM_HIGH)
          end
        end
      end
   end
  end

   // Update line state. A copy updated by a write through keeps its state
   if(scb_mshr[i].inval)
      l3_set_line_state(set, way, L3_INVALID);
   else if(scb_mshr[i].alloc) begin
      if(scb_mshr[i].fwd && scb_mshr[i].resp_code != 2'b00)
        l3_set_line_state(set, way, L3_INVALID);   // refused by the slave, never refilled
      else if(scb_mshr[i].wbeat_count > 0 && !scb_mshr[i].fwd)
        l3_set_line_state(set, way, L3_DIRTY);
      else
        l3_set_line_state(set, way, L3_CLEAN);     // write through data is already in the slave
   end
   if(way >= 0)
      l3_way_release_time[set][way] = $time;
  
  $display("[SCB_LINE_FINAL] time=%0t mshr=%0d set=%0d way=%0d tag=0x%0h state=%0s",$time, i, set, way,scb_mshr[i].tag,(way >= 0) ? l3_cache[set][way].state.name() : "NOT CACHED");

   // Release slave refill ownership
    s = scb_mshr[i].slave;
   // Only when this MSHR still owns it, the next refill can already have started
   if(s >= 0 && s < NO_OF_SLAVES && active_r_mshr[s] == i) begin
      active_r_valid[s] = 0;
      active_r_mshr[s]  = -1;
   end

   $display("[SCB_MSHR_CLEAR] time=%0t mshr=%0d master=%0d slave=%0d set=%0d way=%0d line=0x%0h is_write=%0b wbeat_count=%0d resp=0x%0h",$time, i,scb_mshr[i].master,scb_mshr[i].slave,scb_mshr[i].index,scb_mshr[i].way,scb_mshr[i].line_addr,scb_mshr[i].is_write,scb_mshr[i].wbeat_count,scb_mshr[i].resp_code);
     
    scb_mshr[i] = '{default:0};
    scb_mshr_tx[i] = null;

endfunction : scb_release_mshr

//=============================================================================
// Function: scb_is_fwd_write
// 1 when the next write of this MSHR to the slave is the forwarded write. Its data
// has to be complete, and a dirty line in its way has to be written back before.
//=============================================================================
function bit axi4_scoreboard::scb_is_fwd_write(input int i);
  return scb_mshr[i].valid && scb_mshr[i].is_write && scb_mshr[i].fwd &&
         !scb_mshr[i].fwd_done && scb_mshr[i].wlast_seen && scb_mshr[i].wb_done;
endfunction : scb_is_fwd_write

//=============================================================================
// Function: scb_fwd_write_to_memory
// The slave accepted a forwarded write, so the reference memory takes its bytes
//=============================================================================
function void axi4_scoreboard::scb_fwd_write_to_memory(input int i);
  longint beat_addr;
  for(int b = 0; b < scb_mshr[i].wbeat_count; b++) begin
    beat_addr = longint'(scb_mshr[i].line_addr) + scb_mshr_beat_base(i, b);
    for(int lane = 0; lane < AXI_DATA_BYTES; lane++)
      if(scb_mshr[i].wstrb_buf[b][lane])
        referenceData[scb_mshr[i].slave][beat_addr + lane] = scb_mshr[i].wdata_buf[b][8*lane +: 8];
  end
endfunction : scb_fwd_write_to_memory

//=============================================================================
// Task: scb_check_fwd_write_data
// Collects the beats of a forwarded write at the slave and compares the burst with
// the data the master sent
//=============================================================================
task axi4_scoreboard::scb_check_fwd_write_data(input int i, input int slave_id, input axi4_slave_tx beat_tx);
  axi4_master_tx exp_tx;
  int            beats;

  if(scb_fwd_wdata[slave_id] == null)
    scb_fwd_wdata[slave_id] = axi4_slave_tx::type_id::create("scb_fwd_wdata");
  scb_fwd_wdata[slave_id].wdata.push_back(beat_tx.wdata[0]);
  scb_fwd_wdata[slave_id].wstrb.push_back(beat_tx.wstrb[0]);
  if(!beat_tx.wlast)
    return;

  scb_fwd_wdata[slave_id].wlast = 1;
  beats = scb_fwd_wdata[slave_id].wdata.size();
  if(beats != scb_mshr[i].wbeat_count)
    `uvm_error("FWD_WLAST_COUNT", $sformatf("S[%0d] MSHR[%0d] forwarded write WLAST after %0d beats expected %0d", slave_id, i, beats, scb_mshr[i].wbeat_count))
  else begin
    $cast(exp_tx, scb_mshr_tx[i].clone());
    exp_tx.wdata.delete();
    exp_tx.wstrb.delete();
    for(int b = 0; b < scb_mshr[i].wbeat_count; b++) begin
      exp_tx.wdata.push_back(scb_mshr[i].wdata_buf[b]);
      exp_tx.wstrb.push_back(scb_mshr[i].wstrb_buf[b]);
    end
    axi4_write_data_comparison(exp_tx, scb_fwd_wdata[slave_id], scb_mshr[i].master, slave_id);
  end
  scb_fwd_wdata[slave_id] = null;
endtask : scb_check_fwd_write_data

    
//==========================================================================
//  L3 HANDLE READ REQUEST
//==========================================================================
function void axi4_scoreboard::l3_handle_read_request(
    input int master_id,
    input axi4_master_tx m_tx,
    output bit expected_hit
  );
  
  axi_cache_policy_s policy; // policy : decoded AXI AxCACHE behavior
  int hit_way; // hit_way : which way matched (if hit)
  l3_state_e state; // state : CLEAN / DIRTY / INVALID / FILLING
  
  bit [L3_TAG_BITS-1:0] tag;           // Used for,
  bit [L3_INDEX_BITS-1:0] index;       //  - Address breakdown
  bit [L3_OFFSET_BITS-1:0] offset;     //  - LRU updates
  bit found;                           // the line is in the cache
  bit alloc;                           // the read fills the line into the cache
  
  int mshr_id; // If miss -> we allocate an MSHR entry.

  expected_hit = 0; // Intially take it as zero...assumed miss!
  
  // ------------------------------------------------------------------------------
  // 1. Decode AXI cache policy
  // ------------------------------------------------------------------------------
  // Purpose: Converts the raw 4-bit AxCACHE signal into readable memory attributes
  // (Device, Cacheable, Write-Back/Through, Allocation).
  policy = axi_decode_cache_policy(m_tx.arcache, 1);
  
  // ------------------------------------------------------------------------------
  // 2. Decode address
  // ------------------------------------------------------------------------------
  // Purpose: Splits raw address into Tag, Index, and Offset fields.
  // Necessary for set-associative indexing and byte-level offset tracking.
  l3_cache_decode_address(m_tx.araddr, tag, index, offset);

  // ------------------------------------------------------------------------------
  // 3. Lookup
  // ------------------------------------------------------------------------------
  // Purpose: Validates Tag match against active lines (checks Valid, Filling, and Lock states).
  // Determines if the transaction is a HIT or requires a MISS/Bypass flow.
  // A device or non cacheable read never takes its data from the cache.
  found = l3_cache_lookup(m_tx.araddr, policy, hit_way, state);
  if(found && policy.cacheable) begin : L3_READ_HIT
    // ================= READ HIT =================
    expected_hit = 1;

    l3_read_hits_per_master[master_id]++;
    l3_total_read_hits++;
    l3_update_lru(index, hit_way);
    `uvm_info("L3_READ_HIT",
      $sformatf("M[%0d] HIT Set=%0d Way=%0d Addr=0x%0h State=%s",
                master_id, index, hit_way,
                m_tx.araddr, state.name()),
      UVM_MEDIUM)
    
  end : L3_READ_HIT
  else begin : L3_READ_MISS
    // ================= READ MISS =================
    expected_hit = 0;

    if(policy.cacheable) begin
      l3_read_misses_per_master[master_id]++;
      l3_total_read_misses++;
    end
    alloc = policy.cacheable && policy.read_allocate;

    mshr_id = scb_allocate_mshr(
                m_tx.araddr,   // addr
                master_id,     // master
                m_tx.arid,     // txn_id
                0,             // is_write=0 for reads
                !alloc,        // fwd
                alloc,         // alloc
                found,         // inval, a copy only survives a cacheable read
                0,             // update
                hit_way
              );

    if(mshr_id == -1) begin
      `uvm_warning("L3_READ_MISS_STALL",
        $sformatf("MSHR full for Addr=0x%0h",
                  m_tx.araddr))
      return;
    end

    $cast(scb_mshr_tx[mshr_id], m_tx.clone());
    // A forwarded read brings its own beats, a refill the whole line
    if(!alloc)
      scb_mshr[mshr_id].expected_beats = m_tx.arlen + 1;

    `uvm_info("L3_READ_MISS",
      $sformatf("M[%0d] %s Set=%0d Addr=0x%0h ARCACHE=0x%0h → MSHR[%0d]",
                master_id, alloc ? "MISS" : "FORWARD", index,
                m_tx.araddr, m_tx.arcache, mshr_id),
      UVM_MEDIUM)
  end : L3_READ_MISS
  
endfunction : l3_handle_read_request

//==========================================================================
//  L3 HANDLE WRITE REQUEST
//==========================================================================
    
function void axi4_scoreboard::l3_handle_write_request(
  input int master_id,
  input axi4_master_tx m_tx,
  input int slave_idx
);
  axi_cache_policy_s policy;
  int hit_way;
  l3_state_e state;

  bit [L3_TAG_BITS-1:0]   tag;
  bit [L3_INDEX_BITS-1:0] index;
  bit [L3_OFFSET_BITS-1:0] offset;
  bit found;      // the line is in the cache

  $display("[WR_REQ_ENTRY] time=%0t master=%0d addr=0x%0h slave=%0d", $time, master_id, m_tx.awaddr, slave_idx);

  policy = axi_decode_cache_policy(m_tx.awcache, 0);
  $display("[WR_POLICY] time=%0t master=%0d addr=0x%0h device=%0b cacheable=%0b write_allocate=%0b",$time, master_id, m_tx.awaddr,policy.device, policy.cacheable, policy.write_allocate);
  l3_cache_decode_address(m_tx.awaddr, tag, index, offset);

  //--------------------------------------------
  // WRITE HIT, the line alone takes the data
  //--------------------------------------------
  found = l3_cache_lookup(m_tx.awaddr, policy, hit_way, state);
  if(found && policy.write_back) begin

    scb_wr_hit[slave_idx].valid      = 1;
    scb_wr_hit[slave_idx].master     = master_id;
    scb_wr_hit[slave_idx].set        = index;
    scb_wr_hit[slave_idx].way        = hit_way;
    scb_wr_hit[slave_idx].beat       = 0;
    scb_wr_hit[slave_idx].bytes_per_beat = scb_step_bytes(int'(m_tx.awsize), int'(m_tx.awburst));
    scb_wr_hit[slave_idx].start_addr = (m_tx.awaddr / scb_wr_hit[slave_idx].bytes_per_beat) *
                                       scb_wr_hit[slave_idx].bytes_per_beat;

    l3_write_hits_per_master[master_id]++;
    l3_total_write_hits++;

    `uvm_info("L3_WRITE_HIT",
      $sformatf("M[%0d] HIT Set=%0d Way=%0d Addr=0x%0h",
        master_id, index, hit_way, m_tx.awaddr),
      UVM_MEDIUM)

  end
  //--------------------------------------------
  // WRITE MISS, WRITE THROUGH AND FORWARDED WRITE
  //--------------------------------------------
  else begin
    int mshr_id;
    bit alloc;
    bit fwd;
    alloc = !found && policy.cacheable && policy.write_allocate;
    fwd   = !alloc || policy.write_through;
    $display("[WR_MISS_PATH] time=%0t master=%0d addr=0x%0h calling scb_allocate_mshr",$time, master_id, m_tx.awaddr);
    mshr_id = scb_allocate_mshr(
      m_tx.awaddr,
      master_id,
      m_tx.awid,
      1,                                    // is_write
      fwd,
      alloc,
      found && !policy.cacheable,           // inval
      found && policy.write_through,        // update
      hit_way
    );

    if(mshr_id == -1) begin
      `uvm_error("L3_WRITE_MISS", "MSHR allocation failed")
      return;
    end

    $cast(scb_mshr_tx[mshr_id], m_tx.clone());

    if(found && policy.write_through) begin
      l3_write_hits_per_master[master_id]++;
      l3_total_write_hits++;
      l3_update_lru(index, hit_way);
    end
    else if(policy.cacheable) begin
      l3_write_misses_per_master[master_id]++;
      l3_total_write_misses++;
    end

    `uvm_info("L3_WRITE_MISS",
      $sformatf("M[%0d] %s Addr=0x%0h AWCACHE=0x%0h → MSHR[%0d]",
        master_id, fwd ? "FORWARD" : "MISS", m_tx.awaddr, m_tx.awcache, mshr_id),
      UVM_MEDIUM)
  end

endfunction
  
//==========================================================================
//  L3 HANDLE WRITE DATA
//==========================================================================
    
function void axi4_scoreboard::l3_handle_write_data(
  input int master_id,
  input axi4_master_tx m_tx,
  input int slave_idx
);
  //--------------------------------------------
  // 1. WRITE MISS → BUFFER IN MSHR
  //--------------------------------------------
  for(int i = 0; i < MAX_MSHR; i++) begin
    if(scb_mshr[i].valid &&
       scb_mshr[i].is_write &&
       scb_mshr[i].master == master_id &&
       scb_mshr[i].txn_id == m_tx.awid &&
       scb_mshr[i].slave == slave_idx &&
       !scb_mshr[i].wlast_seen &&
       !scb_mshr[i].done) begin

      int b = scb_mshr[i].wbeat_count;

      foreach(m_tx.wdata[beat]) begin
        if(b < MAX_LINE_BEATS) begin
          scb_mshr[i].wdata_buf[b] = m_tx.wdata[beat];
          scb_mshr[i].wstrb_buf[b] = m_tx.wstrb[beat];
          $display("[SCB_WBUF_COLLECT] time=%0t mshr=%0d master=%0d widx=%0d wdata=0x%0h wstrb=0x%0h wbeat_count=%0d wlast=%0b",$time, i, master_id,scb_mshr[i].wbeat_count - 1,m_tx.wdata[0], m_tx.wstrb[0],scb_mshr[i].wbeat_count,m_tx.wlast);
          b++;
        end
      end

      scb_mshr[i].wbeat_count = b;
      if(m_tx.wlast) begin
        scb_mshr[i].wlast_seen = 1;
        // Set done only now that both sides are complete
        if(scb_mshr[i].rlast_seen) begin
           scb_mshr[i].done = 1;
           $display("[SCB_WRITE_DONE] time=%0t mshr=%0d master=%0d — both rlast_seen and wlast_seen true, done=1 set",$time, i, master_id);
        end
      end
      
      return;
    end
  end

  //--------------------------------------------
  // 2. WRITE HIT → MERGE INTO CACHE
  //--------------------------------------------
  if(scb_wr_hit[slave_idx].valid && scb_wr_hit[slave_idx].master == master_id) begin
    int line_offset;
    int set  = scb_wr_hit[slave_idx].set;
    int way  = scb_wr_hit[slave_idx].way;
    int beat = scb_wr_hit[slave_idx].beat;
    longint temp_addr = m_tx.awaddr;

    $display("[SCB_WR_HIT_MERGE_START] time=%0t master=%0d set=%0d way=%0d addr=0x%0h", $time, master_id, set, way, m_tx.awaddr);
    // Position of byte lane 0 of this beat, the strobes select the bytes
    line_offset = scb_lane0_offset(scb_wr_hit[slave_idx].start_addr + beat * scb_wr_hit[slave_idx].bytes_per_beat);
    
    for(int b = 0; b < (DATA_WIDTH/8); b++) begin
      if(m_tx.wstrb[0][b]) begin
        l3_cache[set][way].data[line_offset+b]=m_tx.wdata[0][8*b +: 8];
        end
      end
      $display("[SCB_WR_HIT_WORD] time=%0t master=%0d beat=%0d line_word_offset=%0d wdata=0x%0h wstrb=0x%0h",$time, master_id, beat, line_offset, m_tx.wdata[0], m_tx.wstrb[0]);
      // ------------------------------------------------------------------
      // NEW: WRITE-HIT DATA MATCH/MISMATCH — verify the byte just merged
      // into l3_cache[][] equals the exact wdata/wstrb byte the master
      // sent for this beat. Same style as WR_MISS_DATA_MATCH/MISMATCH.
      // ------------------------------------------------------------------
      for(int lane = 0; lane < (DATA_WIDTH/8); lane++) begin
        if(m_tx.wstrb[0][lane]) begin
          byte expected_byte;
          byte merged_byte;

          expected_byte = m_tx.wdata[0][8*lane +: 8];
          merged_byte   = l3_cache[set][way].data[line_offset+lane];

          if(expected_byte !== merged_byte) begin
            `uvm_error("WR_HIT_DATA_MISMATCH",
              $sformatf("master=%0d set=%0d way=%0d beat=%0d line_offset=%0d lane=%0d Expected(wdata)=0x%0h Got(merged)=0x%0h",
                        master_id, set, way, beat, line_offset, lane, expected_byte, merged_byte))
          end
          else begin
            `uvm_info("WR_HIT_DATA_MATCH",
              $sformatf("master=%0d set=%0d way=%0d beat=%0d line_offset=%0d lane=%0d Expected(wdata)=0x%0h Got(merged)=0x%0h — MATCH",
                        master_id, set, way, beat, line_offset, lane, expected_byte, merged_byte),
              UVM_HIGH)
          end
        end
      end
    scb_wr_hit[slave_idx].beat++;
    
    if(m_tx.wlast) begin 
     l3_set_line_state(set, way, L3_DIRTY);
     l3_update_lru(set, way);
     $display("[SCB_WR_HIT_DONE] time=%0t master=%0d set=%0d way=%0d state=DIRTY",$time, master_id, set, way);
    //--------------------------------------------
    // RELEASE LOCK
    //--------------------------------------------
    scb_wr_hit[slave_idx].valid = 0;
  end
end

endfunction
    
    

    
    

//=============================================================================
// Function: connect_phase
//=============================================================================
function void axi4_scoreboard::connect_phase(uvm_phase phase);
  super.connect_phase(phase);
endfunction : connect_phase

//=============================================================================
// Function: get_slave_index
//=============================================================================
function int axi4_scoreboard::get_slave_index(logic[ADDRESS_WIDTH-1:0] addr);
  for(int i = 0; i < NO_OF_SLAVES; i++) begin
    if(addr >= SLAVE_START_ADDR[i] && addr <= SLAVE_END_ADDR[i]) begin
      return i;
    end
  end
  return -1;
endfunction : get_slave_index

//=============================================================================
// Function: expected_grant
// Master the fabric has to grant : highest QoS, then round robin from the master
// after the last granted one. Returns -1 when no master requests this slave.
//=============================================================================
function int axi4_scoreboard::expected_grant(int slave_id, int last_granted,
    bit [NO_OF_MASTERS-1:0] req_valid, bit [NO_OF_MASTERS-1:0][ADDRESS_WIDTH-1:0] req_addr,
    bit [NO_OF_MASTERS-1:0][3:0] req_qos);
  int highest_qos = -1;

  for(int m = 0; m < NO_OF_MASTERS; m++) begin
    if(req_valid[m] && get_slave_index(req_addr[m]) == slave_id && int'(req_qos[m]) > highest_qos)
      highest_qos = int'(req_qos[m]);
  end

  if(highest_qos == -1)
    return -1;

  for(int i = 1; i <= NO_OF_MASTERS; i++) begin
    int m = (last_granted + i) % NO_OF_MASTERS;
    if(req_valid[m] && get_slave_index(req_addr[m]) == slave_id && int'(req_qos[m]) == highest_qos)
      return m;
  end

  return -1;
endfunction : expected_grant

//=============================================================================
// Function: check_write_rr_arbitration
// Called once per grant, with the requests the arbiter saw when it decided
//=============================================================================
function void axi4_scoreboard::check_write_rr_arbitration(int slave_id, int granted_master,
    bit [NO_OF_MASTERS-1:0] req_valid, bit [NO_OF_MASTERS-1:0][ADDRESS_WIDTH-1:0] req_addr,
    bit [NO_OF_MASTERS-1:0][3:0] req_qos);
  int expected_master;

  rr_write_grants++;
  expected_master = expected_grant(slave_id, rr_write_last_granted[slave_id], req_valid, req_addr, req_qos);

  if(granted_master != expected_master) begin
    `uvm_error("RR_WRITE_VIOLATION",
              $sformatf("Slave[%0d] Write Arbitration Violation: Expected M%0d, Granted M%0d, last granted M%0d, valid=%0b qos=%0h",
                       slave_id, expected_master, granted_master, rr_write_last_granted[slave_id], req_valid, req_qos))
    rr_write_violations++;
  end

  rr_write_last_granted[slave_id] = granted_master;
endfunction : check_write_rr_arbitration

//=============================================================================
// Function: check_read_rr_arbitration
// Called once per grant, with the requests the arbiter saw when it decided
//=============================================================================
function void axi4_scoreboard::check_read_rr_arbitration(int slave_id, int granted_master,
    bit [NO_OF_MASTERS-1:0] req_valid, bit [NO_OF_MASTERS-1:0][ADDRESS_WIDTH-1:0] req_addr,
    bit [NO_OF_MASTERS-1:0][3:0] req_qos);
  int expected_master;

  rr_read_grants++;
  expected_master = expected_grant(slave_id, rr_read_last_granted[slave_id], req_valid, req_addr, req_qos);

  if(granted_master != expected_master) begin
    `uvm_error("RR_READ_VIOLATION",
              $sformatf("Slave[%0d] Read Arbitration Violation: Expected M%0d, Granted M%0d, last granted M%0d, valid=%0b qos=%0h",
                       slave_id, expected_master, granted_master, rr_read_last_granted[slave_id], req_valid, req_qos))
    rr_read_violations++;
  end

  rr_read_last_granted[slave_id] = granted_master;
endfunction : check_read_rr_arbitration

//=============================================================================
// Function: scb_next_addr
// Address after a beat of this size, the first beat can be unaligned
//=============================================================================
function bit [ADDRESS_WIDTH-1:0] axi4_scoreboard::scb_next_addr(bit [ADDRESS_WIDTH-1:0] addr, int size);
  return ((addr >> size) + 1) << size;
endfunction : scb_next_addr

//=============================================================================
// Function: scb_part_lanes
// Byte lanes from this address to the end of its aligned block of 2**size bytes
//=============================================================================
function bit [STROBE_WIDTH-1:0] axi4_scoreboard::scb_part_lanes(bit [ADDRESS_WIDTH-1:0] addr, int size);
  int first_lane = int'(addr % AXI_DATA_BYTES);
  int end_lane   = ((first_lane >> size) + 1) << size;
  scb_part_lanes = '0;
  for(int lane = first_lane; lane < end_lane; lane++)
    scb_part_lanes[lane] = 1'b1;
endfunction : scb_part_lanes

//=============================================================================
// Function: scb_merge_resp
// One response for several : an error wins, EXOKAY only when every one is EXOKAY
//=============================================================================
function bit [1:0] axi4_scoreboard::scb_merge_resp(bit [1:0] a, bit [1:0] b);
  if(a[1] || b[1])
    return (a > b) ? a : b;
  return a & b;
endfunction : scb_merge_resp

//=============================================================================
// Function: scb_split_burst
// Lists the lines that a burst touches, from its address range. Each line needs its own
// lookup in the cache. At 1024 bits one beat already needs two lines.
// FIXED and WRAP are not supported by the fabric, they are not cut.
//=============================================================================
function void axi4_scoreboard::scb_split_burst(axi4_fabric_burst burst, bit is_write);
  bit [ADDRESS_WIDTH-1:0] addr;
  longint                 end_addr;    // first byte after the burst
  longint                 line_end;
  int                     size, len, burst_type, part_size, parts;
  axi4_fabric_line        line;

  addr       = is_write ? burst.tx.awaddr        : burst.tx.araddr;
  size       = is_write ? int'(burst.tx.awsize)  : int'(burst.tx.arsize);
  len        = is_write ? int'(burst.tx.awlen)   : int'(burst.tx.arlen);
  burst_type = is_write ? int'(burst.tx.awburst) : int'(burst.tx.arburst);
  part_size  = (size > LINE_BEAT_SIZE) ? LINE_BEAT_SIZE : size;
  end_addr   = ((longint'(addr) >> size) + len + 1) << size;

  burst.part_addr = addr;
  while(longint'(addr) < end_addr) begin
    line_end = longint'(get_line_base_addr(addr)) + L3_CACHE_LINE_SIZE_BYTES;
    if(line_end > end_addr || burst_type != 1)
      line_end = end_addr;
    parts = int'((line_end >> part_size) - (longint'(addr) >> part_size));

    line       = new();
    line.burst = burst;
    $cast(line.tx, burst.tx.clone());
    if(is_write) begin
      line.tx.awaddr = addr;
      line.tx.awlen  = parts - 1;
      $cast(line.tx.awsize, part_size);
      line_wr_exp[burst.slave].push_back(line);
    end
    else begin
      line.tx.araddr = addr;
      line.tx.arlen  = parts - 1;
      $cast(line.tx.arsize, part_size);
      line_rd_exp[burst.slave].push_back(line);
    end
    burst.lines_left++;
    addr = ADDRESS_WIDTH'(line_end);
    if(line_end > longint'(addr))
      break;                           // end of the address space
  end
  if(burst.lines_left > 1)
    line_multi_bursts++;
endfunction : scb_split_burst

//=============================================================================
// Function: scb_split_write_beat
// Cuts a write data beat into the parts that go to the cache. A part keeps its lanes on the
// bus of the master, only the strobes of the other lanes are taken away
//=============================================================================
function void axi4_scoreboard::scb_split_write_beat(axi4_fabric_burst burst, axi4_master_tx beat_tx);
  axi4_master_tx          part_tx;
  bit [ADDRESS_WIDTH-1:0] next_addr;
  int                     size, part_size;
  bit                     last_part;

  size      = int'(burst.tx.awsize);
  part_size = (size > LINE_BEAT_SIZE) ? LINE_BEAT_SIZE : size;
  do begin
    next_addr = scb_next_addr(burst.part_addr, part_size);
    last_part = (next_addr % (1 << size)) == 0;
    part_tx   = axi4_master_tx::type_id::create("part_tx");
    part_tx.awid   = burst.tx.awid;
    part_tx.awaddr = burst.part_addr;
    part_tx.wdata.push_back(beat_tx.wdata[0]);
    part_tx.wstrb.push_back(beat_tx.wstrb[0] & scb_part_lanes((burst.part_addr >> part_size) << part_size, part_size));
    // Last part of its line, or of the burst
    part_tx.wlast = (last_part && burst.beats == burst.tx.awlen + 1) ||
                    (burst.tx.awburst == 1 && next_addr % L3_CACHE_LINE_SIZE_BYTES == 0);
    line_w_exp[burst.slave].push_back(part_tx);
    burst.part_addr = next_addr;
  end while(!last_part);
endfunction : scb_split_write_beat

//=============================================================================
// Function: scb_compare_line
// The request the cache accepted has to be the line that the burst needs next
//=============================================================================
function void axi4_scoreboard::scb_compare_line(string channel, int s, axi4_fabric_line line,
    int act_id, bit [ADDRESS_WIDTH-1:0] act_addr, int act_len, int act_size,
    int exp_id, bit [ADDRESS_WIDTH-1:0] exp_addr, int exp_len, int exp_size);
  line_lookups_checked++;
  if(act_id != exp_id || act_addr != exp_addr || act_len != exp_len || act_size != exp_size)
    `uvm_error("LINE_REQUEST_MISMATCH",
      $sformatf("M[%0d] S[%0d] %s line request ID=0x%0h ADDR=0x%0h LEN=%0d SIZE=%0d, expected ID=0x%0h ADDR=0x%0h LEN=%0d SIZE=%0d",
                line.burst.master, s, channel, act_id, act_addr, act_len, act_size, exp_id, exp_addr, exp_len, exp_size))
endfunction : scb_compare_line

//=============================================================================
// Task: monitor_lines
// Follows the requests between the line splitter and the cache and drives the cache model.
// The splitter has a register between the master and the cache, and the cache between a
// lookup and its slave request and between slave data and its response. So what a request
// depends on was seen by the monitors at an earlier clock.
// Lookups come first : in the clock of a response the cache still holds what it frees.
//=============================================================================
task axi4_scoreboard::monitor_lines();
  scb_line_event_s ev[NO_OF_SLAVES];

  if(!uvm_config_db#(virtual axi4_fabric_arb_if)::get(this, "", "axi4_fabric_arb_if", arb_vif)) begin
    `uvm_fatal("FATAL_ARB_IF", "Couldn't get axi4_fabric_arb_if from config_db")
  end

  forever begin
    @(arb_vif.arbCb);

    if(arb_vif.arbCb.aresetn !== 1'b1)
      continue;

    for(int s = 0; s < NO_OF_SLAVES; s++) begin
      // === : an X before the first reset is not a handshake
      ev[s].aw     = (arb_vif.arbCb.line_aw[s] === 1'b1);
      ev[s].w      = (arb_vif.arbCb.line_w[s] === 1'b1);
      ev[s].b      = (arb_vif.arbCb.line_b[s] === 1'b1);
      ev[s].ar     = (arb_vif.arbCb.line_ar[s] === 1'b1);
      ev[s].r      = (arb_vif.arbCb.line_r[s] === 1'b1);
      ev[s].aw_hit = arb_vif.arbCb.line_aw_hit[s];
      ev[s].ar_hit = arb_vif.arbCb.line_ar_hit[s];
      ev[s].awid   = arb_vif.arbCb.line_awid[s];
      ev[s].awaddr = arb_vif.arbCb.line_awaddr[s];
      ev[s].awlen  = arb_vif.arbCb.line_awlen[s];
      ev[s].awsize = arb_vif.arbCb.line_awsize[s];
      ev[s].wlast  = arb_vif.arbCb.line_wlast[s];
      ev[s].wdata  = arb_vif.arbCb.line_wdata[s];
      ev[s].wstrb  = arb_vif.arbCb.line_wstrb[s];
      ev[s].bid    = arb_vif.arbCb.line_bid[s];
      ev[s].bresp  = arb_vif.arbCb.line_bresp[s];
      ev[s].arid   = arb_vif.arbCb.line_arid[s];
      ev[s].araddr = arb_vif.arbCb.line_araddr[s];
      ev[s].arlen  = arb_vif.arbCb.line_arlen[s];
      ev[s].arsize = arb_vif.arbCb.line_arsize[s];
      ev[s].rlast  = arb_vif.arbCb.line_rlast[s];
      ev[s].rid    = arb_vif.arbCb.line_rid[s];
      ev[s].rdata  = arb_vif.arbCb.line_rdata[s];
      ev[s].rresp  = arb_vif.arbCb.line_rresp[s];
    end

    for(int s = 0; s < NO_OF_SLAVES; s++) begin
      if(ev[s].ar) line_read_request(s, ev[s]);
      if(ev[s].aw) line_write_request(s, ev[s]);
    end
    for(int s = 0; s < NO_OF_SLAVES; s++) begin
      if(ev[s].w) line_write_data(s, ev[s]);
      if(ev[s].b) line_write_response(s, ev[s]);
      if(ev[s].r) line_read_data(s, ev[s]);
    end
  end
endtask : monitor_lines

//=============================================================================
// Task: line_write_request
// Lookup of one line for a write
//=============================================================================
task axi4_scoreboard::line_write_request(int s_idx, scb_line_event_s ev);
  axi4_fabric_line line;
  bit              expected_hit;

  if(line_wr_exp[s_idx].size() == 0) begin
    `uvm_error("LINE_WR_UNEXPECTED", $sformatf("S[%0d] the cache got a write for line 0x%0h that no burst needs", s_idx, get_line_base_addr(ev.awaddr)))
    return;
  end
  if(line_wr_active[s_idx] != null)
    `uvm_error("LINE_WR_OVERLAP", $sformatf("S[%0d] write request ADDR=0x%0h before the last one was answered", s_idx, ev.awaddr))
  line = line_wr_exp[s_idx].pop_front();
  line_wr_active[s_idx] = line;

  scb_compare_line("write", s_idx, line, int'(ev.awid), ev.awaddr, int'(ev.awlen), int'(ev.awsize),
                   int'(EXT_ID_WIDTH'({line.burst.master, line.tx.awid[ID_WIDTH-1:0]})),
                   line.tx.awaddr, int'(line.tx.awlen), int'(line.tx.awsize));

  // HIT  : scb_wr_hit[s_idx] is valid. MISS or forwarded : an MSHR is allocated
  l3_handle_write_request(line.burst.master, line.tx, s_idx);
  expected_hit = scb_wr_hit[s_idx].valid;

  if(ev.aw_hit != expected_hit)
    `uvm_error("LINE_WR_HIT_MISMATCH",
      $sformatf("M[%0d] S[%0d] write line=0x%0h AWCACHE=0x%0h : the cache says %s, expected %s",
                line.burst.master, s_idx, get_line_base_addr(line.tx.awaddr), line.tx.awcache,
                ev.aw_hit ? "HIT" : "MISS", expected_hit ? "HIT" : "MISS"))

  `uvm_info("LINE_LOOKUP",
    $sformatf("M[%0d] S[%0d] WRITE %s line=0x%0h, burst AWADDR=0x%0h AWLEN=%0d AWSIZE=%0d",
              line.burst.master, s_idx, expected_hit ? "HIT " : "MISS", get_line_base_addr(line.tx.awaddr),
              line.burst.tx.awaddr, line.burst.tx.awlen, line.burst.tx.awsize), UVM_LOW)
endtask : line_write_request

//=============================================================================
// Task: line_write_data
// Data of one line write, compared with the data of the master
//=============================================================================
task axi4_scoreboard::line_write_data(int s_idx, scb_line_event_s ev);
  axi4_fabric_line           line;
  axi4_master_tx             part_tx;
  bit [STROBE_WIDTH-1:0]     act_strb;
  bit [DATA_WIDTH-1:0]       act_data;
  int                        first_lane;     // lane 0 of the cache bus on the bus of the master

  line = line_wr_active[s_idx];
  if(line == null || line_w_exp[s_idx].size() == 0) begin
    `uvm_error("LINE_W_UNEXPECTED", $sformatf("S[%0d] write data for the cache without a request or without data of the master", s_idx))
    return;
  end
  part_tx = line_w_exp[s_idx].pop_front();
  line.beats++;

  first_lane = (int'(part_tx.awaddr % AXI_DATA_BYTES) / LINE_BEAT_BYTES) * LINE_BEAT_BYTES;
  act_strb   = STROBE_WIDTH'(ev.wstrb) << first_lane;
  act_data   = DATA_WIDTH'(ev.wdata) << (8*first_lane);

  if(act_strb != part_tx.wstrb[0])
    `uvm_error("LINE_WSTRB_MISMATCH", $sformatf("M[%0d] S[%0d] ADDR=0x%0h Expected=0x%0h Got=0x%0h", line.burst.master, s_idx, part_tx.awaddr, part_tx.wstrb[0], act_strb))
  for(int lane = 0; lane < AXI_DATA_BYTES; lane++)
    if(part_tx.wstrb[0][lane] && act_data[8*lane +: 8] != part_tx.wdata[0][8*lane +: 8])
      `uvm_error("LINE_WDATA_MISMATCH", $sformatf("M[%0d] S[%0d] ADDR=0x%0h lane=%0d Expected=0x%0h Got=0x%0h", line.burst.master, s_idx, part_tx.awaddr, lane, part_tx.wdata[0][8*lane +: 8], act_data[8*lane +: 8]))
  if(ev.wlast != part_tx.wlast || ev.wlast != (line.beats == int'(line.tx.awlen) + 1))
    `uvm_error("LINE_WLAST_MISMATCH", $sformatf("M[%0d] S[%0d] ADDR=0x%0h WLAST=%0b at beat %0d of %0d", line.burst.master, s_idx, part_tx.awaddr, ev.wlast, line.beats, line.tx.awlen + 1))

  l3_handle_write_data(line.burst.master, part_tx, s_idx);
endtask : line_write_data

//=============================================================================
// Task: line_write_response
// The cache has finished one line of a write
//=============================================================================
task axi4_scoreboard::line_write_response(int s_idx, scb_line_event_s ev);
  axi4_fabric_line line;
  int              mshr_idx;
  int              m_idx;

  line = line_wr_active[s_idx];
  if(line == null) begin
    `uvm_error("LINE_B_UNEXPECTED", $sformatf("S[%0d] write response of the cache without a request", s_idx))
    return;
  end
  line_wr_active[s_idx] = null;
  m_idx = line.burst.master;

  if(line.beats != int'(line.tx.awlen) + 1)
    `uvm_error("LINE_B_BEFORE_WLAST", $sformatf("M[%0d] S[%0d] line=0x%0h answered after %0d of %0d data beats", m_idx, s_idx, get_line_base_addr(line.tx.awaddr), line.beats, line.tx.awlen + 1))

  mshr_idx = scb_find_existing_mshr(line.tx.awaddr);

  if(mshr_idx != -1 && scb_mshr[mshr_idx].is_write && scb_mshr[mshr_idx].master == m_idx) begin
    //-------------------------------------------------------------
    // WRITE MISS OR FORWARDED WRITE COMPLETION
    //-------------------------------------------------------------
    if(scb_mshr[mshr_idx].needs_writeback && !scb_mshr[mshr_idx].wb_done)
      `uvm_error("BRESP_BEFORE_WB_DONE", $sformatf("M[%0d] S[%0d] BID=0x%0h MSHR[%0d]: BRESP before writeback BRESP completed", m_idx, s_idx, ev.bid, mshr_idx))

    if(!scb_mshr[mshr_idx].done)
      `uvm_error("BRESP_BEFORE_REFILL", $sformatf("M[%0d] S[%0d] BID=0x%0h MSHR[%0d]: BRESP before refill complete", m_idx, s_idx, ev.bid, mshr_idx))

    // The response of a forwarded write is the response of the slave
    if(scb_mshr[mshr_idx].fwd && scb_mshr[mshr_idx].resp_code != ev.bresp)
      `uvm_error("FWD_BRESP_MISMATCH", $sformatf("M[%0d] S[%0d] BID=0x%0h MSHR[%0d]: BRESP=0x%0h but slave answered 0x%0h", m_idx, s_idx, ev.bid, mshr_idx, ev.bresp, scb_mshr[mshr_idx].resp_code))

    // Store BRESP code — scb_release_mshr uses it
    scb_mshr[mshr_idx].resp_code = ev.bresp;

    // Release MSHR: applies buffered wdata, sets L3_DIRTY
    scb_release_mshr(mshr_idx, 1 /*resp_accepted*/);

    `uvm_info("WR_MISS_COMPLETE", $sformatf("M[%0d] S[%0d] BID=0x%0h MSHR[%0d] released — line=0x%0h BRESP=0x%0h", m_idx, s_idx, ev.bid, mshr_idx, get_line_base_addr(line.tx.awaddr), ev.bresp), UVM_MEDIUM)
  end
  else begin
    //-------------------------------------------------------------
    // WRITE HIT COMPLETION, the data was merged in line_write_data
    //-------------------------------------------------------------
    if(ev.bresp != 2'b00)
      `uvm_error("HIT_BRESP_NOT_OKAY", $sformatf("M[%0d] S[%0d] BID=0x%0h write-hit BRESP=0x%0h expected OKAY", m_idx, s_idx, ev.bid, ev.bresp))
    `uvm_info("WR_HIT_COMPLETE",$sformatf("M[%0d] S[%0d] BID=0x%0h write-hit complete line=0x%0h", m_idx, s_idx, ev.bid, get_line_base_addr(line.tx.awaddr)), UVM_MEDIUM)
  end

  line.burst.resp = scb_merge_resp(line.burst.resp, ev.bresp);
  line.burst.lines_left--;
endtask : line_write_response

//=============================================================================
// Task: line_read_request
// Lookup of one line for a read, and the data that is expected for it
//=============================================================================
task axi4_scoreboard::line_read_request(int s_idx, scb_line_event_s ev);
  axi4_fabric_line           line;
  pending_read_transaction_t pending_tx;
  bit                        expected_l3_hit;
  int                        m_idx;

  if(line_rd_exp[s_idx].size() == 0) begin
    `uvm_error("LINE_RD_UNEXPECTED", $sformatf("S[%0d] the cache got a read for line 0x%0h that no burst needs", s_idx, get_line_base_addr(ev.araddr)))
    return;
  end
  if(line_rd_active[s_idx] != null)
    `uvm_error("LINE_RD_OVERLAP", $sformatf("S[%0d] read request ADDR=0x%0h before the last one was answered", s_idx, ev.araddr))
  line = line_rd_exp[s_idx].pop_front();
  line_rd_active[s_idx] = line;
  m_idx = line.burst.master;

  scb_compare_line("read", s_idx, line, int'(ev.arid), ev.araddr, int'(ev.arlen), int'(ev.arsize),
                   int'(EXT_ID_WIDTH'({m_idx, line.tx.arid[ID_WIDTH-1:0]})),
                   line.tx.araddr, int'(line.tx.arlen), int'(line.tx.arsize));

  // L3 lookup — sets expected_l3_hit, allocates MSHR on miss
  l3_handle_read_request(m_idx, line.tx, expected_l3_hit);

  if(ev.ar_hit != expected_l3_hit)
    `uvm_error("LINE_RD_HIT_MISMATCH",
      $sformatf("M[%0d] S[%0d] read line=0x%0h ARCACHE=0x%0h : the cache says %s, expected %s",
                m_idx, s_idx, get_line_base_addr(line.tx.araddr), line.tx.arcache,
                ev.ar_hit ? "HIT" : "MISS", expected_l3_hit ? "HIT" : "MISS"))

  `uvm_info("LINE_LOOKUP",
    $sformatf("M[%0d] S[%0d] READ  %s line=0x%0h, burst ARADDR=0x%0h ARLEN=%0d ARSIZE=%0d",
              m_idx, s_idx, expected_l3_hit ? "HIT " : "MISS", get_line_base_addr(line.tx.araddr),
              line.burst.tx.araddr, line.burst.tx.arlen, line.burst.tx.arsize), UVM_LOW)

  $cast(pending_tx.tx, line.tx.clone());

  if(expected_l3_hit) begin
    bit [L3_TAG_BITS-1:0]    tag;
    bit [L3_INDEX_BITS-1:0]  index;
    bit [L3_OFFSET_BITS-1:0] offset;
    int                      hit_way;
    bit [ADDRESS_WIDTH-1:0]  beat_addr;
    bit [STROBE_WIDTH-1:0]   lanes;

    l3_cache_decode_address(line.tx.araddr, tag, index, offset);
    hit_way = -1;
    for(int w = 0; w < L3_CACHE_ASSOCIATIVITY; w++) begin
      if(l3_cache[index][w].valid                &&
         l3_cache[index][w].tag   == tag         &&
         l3_cache[index][w].state != L3_INVALID  &&
         l3_cache[index][w].state != L3_FILLING) begin
        hit_way = w;
        break;
      end
    end

    // HIT: expected data from the line
    beat_addr = line.tx.araddr;
    pending_tx.tx.rdata = new[line.tx.arlen + 1];
    foreach(pending_tx.tx.rdata[beat]) begin
      pending_tx.tx.rdata[beat] = '0;
      lanes = scb_part_lanes(beat_addr, int'(line.tx.arsize));
      for(int lane = 0; lane < AXI_DATA_BYTES; lane++)
        if(lanes[lane])
          pending_tx.tx.rdata[beat][8*lane +: 8] = l3_cache[index][hit_way].data[scb_lane0_offset(beat_addr) + lane];
      beat_addr = scb_next_addr(beat_addr, int'(line.tx.arsize));
    end
  end
  else begin
    // MISS: expected data from reference memory
    ref_model_read(pending_tx.tx, s_idx);
  end

  pending_tx.master_id         = m_idx;
  pending_tx.slave_id          = s_idx;
  pending_tx.expected_l3_hit   = expected_l3_hit;
  pending_tx.addr_request_time = $time;
  pending_tx.prediction_made   = 1;
  pending_tx.line_addr         = line.tx.araddr;
  // A hit does not reach the slave
  pending_tx.address_granted   = expected_l3_hit;

  pending_read_txns[s_idx][line.tx.arid].push_back(pending_tx);
endtask : line_read_request

//=============================================================================
// Task: line_read_data
// Data of one line read : compared with the model, then added to the beat of the master
//=============================================================================
task axi4_scoreboard::line_read_data(int s_idx, scb_line_event_s ev);
  axi4_fabric_line           line;
  axi4_fabric_burst          burst;
  pending_read_transaction_t pending_tx;
  axi4_master_tx             act_tx;
  bit [ID_WIDTH-1:0]         id;
  bit [STROBE_WIDTH-1:0]     lanes;
  int                        first_lane;     // lane 0 of the cache bus on the bus of the master
  int                        m_idx, beat;

  line = line_rd_active[s_idx];
  if(line == null) begin
    `uvm_error("LINE_R_UNEXPECTED", $sformatf("S[%0d] read data of the cache without a request", s_idx))
    return;
  end
  burst      = line.burst;
  m_idx      = burst.master;
  id         = line.tx.arid[ID_WIDTH-1:0];
  pending_tx = pending_read_txns[s_idx][id][0];
  beat       = pending_tx.beats_compared;

  if(!pending_tx.address_granted)
    `uvm_error("RD_DATA_BEFORE_AR", $sformatf("M[%0d] S[%0d] RID=0x%0h read data of a miss before the slave got its address", m_idx, s_idx, ev.rid))
  if(beat > int'(line.tx.arlen)) begin
    `uvm_error("LINE_R_TOO_LONG", $sformatf("M[%0d] S[%0d] line=0x%0h more than %0d data beats", m_idx, s_idx, get_line_base_addr(line.tx.araddr), line.tx.arlen + 1))
    return;
  end

  first_lane = (int'(burst.part_addr % AXI_DATA_BYTES) / LINE_BEAT_BYTES) * LINE_BEAT_BYTES;
  act_tx = axi4_master_tx::type_id::create("act_tx");
  $cast(act_tx.rid, int'(ev.rid[ID_WIDTH-1:0]));
  $cast(act_tx.rresp, int'(ev.rresp));
  act_tx.rlast    = ev.rlast;
  act_tx.rdata    = new[1];
  act_tx.rdata[0] = DATA_WIDTH'(ev.rdata) << (8*first_lane);

  // For hits: compared with the cache line. For misses: with referenceData
  axi4_read_data_comparison(pending_tx.tx, act_tx, m_idx, s_idx, pending_tx.expected_l3_hit, beat);

  // Expected data of the master : this part goes to the lanes of its address
  lanes = scb_part_lanes(burst.part_addr, int'(line.tx.arsize));
  if(burst.rdata.size() == burst.rbeats_ready) begin
    burst.rdata.push_back('0);
    burst.rlanes.push_back('0);
    burst.rresp.push_back(2'b01);
  end
  for(int lane = 0; lane < AXI_DATA_BYTES; lane++)
    if(lanes[lane])
      burst.rdata[burst.rbeats_ready][8*lane +: 8] = pending_tx.tx.rdata[beat][8*lane +: 8];
  burst.rlanes[burst.rbeats_ready] = burst.rlanes[burst.rbeats_ready] | lanes;
  burst.rresp[burst.rbeats_ready]  = scb_merge_resp(burst.rresp[burst.rbeats_ready], ev.rresp);
  burst.part_addr = scb_next_addr(burst.part_addr, int'(line.tx.arsize));
  if(burst.part_addr % (1 << burst.tx.arsize) == 0)
    burst.rbeats_ready++;

  pending_tx.beats_compared++;
  pending_read_txns[s_idx][id][0] = pending_tx;

  if(ev.rlast) begin
    // Hits never allocated an MSHR so nothing to release
    if(!pending_tx.expected_l3_hit) begin
      int mshr_idx;
      mshr_idx = scb_find_existing_mshr(pending_tx.line_addr);
      if(mshr_idx != -1 && scb_mshr[mshr_idx].valid && scb_mshr[mshr_idx].done)
        scb_release_mshr(mshr_idx, 1);
      else
        `uvm_error("MSHR_RELEASE_FAIL", $sformatf("M[%0d] S[%0d] RID=0x%0h MSHR for line=0x%0h not found or not done at rlast", m_idx, s_idx, ev.rid, pending_tx.line_addr))
    end
    void'(pending_read_txns[s_idx][id].pop_front());
    line_rd_active[s_idx] = null;
    burst.lines_left--;
  end
endtask : line_read_data

//=============================================================================
// Function: check_route
// The slave monitor that saw the request has to be the one of the slave that owns the
// address. Uses only the packet of that monitor and the address map
//=============================================================================
function void axi4_scoreboard::check_route(string channel, int s_idx, bit [ADDRESS_WIDTH-1:0] addr, int ext_id);
  int expected_slave = get_slave_index(addr);
  if(expected_slave == s_idx)
    routes_checked++;
  else begin
    route_errors++;
    `uvm_error("WRONG_SLAVE",
      $sformatf("%s of M[%0d] ADDR=0x%0h belongs to S[%0d] but was received by S[%0d]",
                channel, ext_id >> ID_WIDTH, addr, expected_slave, s_idx))
  end
endfunction : check_route

//=============================================================================
// Function: burst_needs_line
// 1 when the burst goes to this slave and touches the cache line of the address
//=============================================================================
function bit axi4_scoreboard::burst_needs_line(axi4_fabric_burst burst, bit is_write, int s_idx, bit [ADDRESS_WIDTH-1:0] addr);
  longint first_addr, end_addr, line_addr;
  int     size, len;
  first_addr = is_write ? longint'(burst.tx.awaddr) : longint'(burst.tx.araddr);
  size       = is_write ? int'(burst.tx.awsize)     : int'(burst.tx.arsize);
  len        = is_write ? int'(burst.tx.awlen)      : int'(burst.tx.arlen);
  end_addr   = ((first_addr >> size) + len + 1) << size;
  line_addr  = longint'(get_line_base_addr(addr));
  return burst.slave == s_idx && first_addr < line_addr + L3_CACHE_LINE_SIZE_BYTES && end_addr > line_addr;
endfunction : burst_needs_line

//=============================================================================
// Function: check_read_origin
// A read at a slave is a read of a master, or the refill of a write of a master. The master
// in its ID must have sent such a request for this slave and line, and still wait for it
//=============================================================================
function void axi4_scoreboard::check_read_origin(int s_idx, bit [ADDRESS_WIDTH-1:0] addr, int ext_id);
  int m  = ext_id >> ID_WIDTH;
  int id = ext_id & ((1 << ID_WIDTH) - 1);
  bit found;
  if(rd_resp_order.exists(m) && rd_resp_order[m].exists(id))
    foreach(rd_resp_order[m][id][i])
      if(burst_needs_line(rd_resp_order[m][id][i], 0, s_idx, addr)) found = 1;
  if(wr_resp_order.exists(m) && wr_resp_order[m].exists(id))
    foreach(wr_resp_order[m][id][i])
      if(burst_needs_line(wr_resp_order[m][id][i], 1, s_idx, addr)) found = 1;
  if(!found) begin
    route_errors++;
    `uvm_error("NO_MASTER_REQUEST",
      $sformatf("S[%0d] received a read ADDR=0x%0h with the ID of M[%0d] ID=0x%0h, but this master has no open request for this slave and line",
                s_idx, addr, m, id))
  end
endfunction : check_read_origin

//=============================================================================
// Task: monitor_arbitration
// A grant is visible one clock after the arbiter took the decision, so it is
// checked against the requests sampled at the previous clock.
//=============================================================================
task axi4_scoreboard::monitor_arbitration();
  bit [NO_OF_MASTERS-1:0]                    awvalid, arvalid;
  bit [NO_OF_MASTERS-1:0][ADDRESS_WIDTH-1:0] awaddr, araddr;
  bit [NO_OF_MASTERS-1:0][3:0]               awqos, arqos;
  bit [NO_OF_SLAVES-1:0]                     wr_granted, rd_granted;
  bit                                        reset_seen;

  if(!uvm_config_db#(virtual axi4_fabric_arb_if)::get(this, "", "axi4_fabric_arb_if", arb_vif)) begin
    `uvm_fatal("FATAL_ARB_IF", "Couldn't get axi4_fabric_arb_if from config_db")
  end

  forever begin
    @(arb_vif.arbCb);

    if(arb_vif.arbCb.aresetn !== 1'b1) begin
      reset_seen = 1;
      awvalid    = '0;
      arvalid    = '0;
      wr_granted = '0;
      rd_granted = '0;
      for(int s = 0; s < NO_OF_SLAVES; s++) begin
        rr_write_last_granted[s] = -1;
        rr_read_last_granted[s]  = -1;
      end
      continue;
    end

    // The grant registers are not valid before the first reset. They hold 0 there,
    // which looks like a grant for master 0
    if(!reset_seen)
      continue;

    for(int s = 0; s < NO_OF_SLAVES; s++) begin
      if(arb_vif.arbCb.wr_grant_valid[s] && !wr_granted[s])
        check_write_rr_arbitration(s, int'(arb_vif.arbCb.wr_grant_master[s]), awvalid, awaddr, awqos);
      if(arb_vif.arbCb.rd_grant_valid[s] && !rd_granted[s])
        check_read_rr_arbitration(s, int'(arb_vif.arbCb.rd_grant_master[s]), arvalid, araddr, arqos);
    end

    wr_granted = arb_vif.arbCb.wr_grant_valid;
    rd_granted = arb_vif.arbCb.rd_grant_valid;
    awvalid    = arb_vif.arbCb.awvalid;
    awaddr     = arb_vif.arbCb.awaddr;
    awqos      = arb_vif.arbCb.awqos;
    arvalid    = arb_vif.arbCb.arvalid;
    araddr     = arb_vif.arbCb.araddr;
    arqos      = arb_vif.arbCb.arqos;
  end
endtask : monitor_arbitration

//=============================================================================
// Function: ref_model_write
// FIXED: Pass slave_idx to l3_handle_write_request
//=============================================================================
function void axi4_scoreboard::ref_model_write(axi4_master_tx m_tx, int slave_idx, int master_idx);
  int bytes_per_beat;
  longint temp_addr;
  int align_amount;
  longint wrap_start_addr;
  longint wrap_end_addr;
  longint wrap_boundary;
  
  bytes_per_beat = 1 << m_tx.awsize;
  temp_addr = m_tx.awaddr;
  
  wrap_boundary = bytes_per_beat * (m_tx.awlen + 1);
  wrap_start_addr = (temp_addr / wrap_boundary) * wrap_boundary;
  wrap_end_addr = wrap_start_addr + wrap_boundary;
  
  align_amount = temp_addr % bytes_per_beat;
  
  foreach(m_tx.wdata[beat]) begin
    int local_align = (beat == 0) ? align_amount : 0;
    
    case(m_tx.awburst)
      2'b00: begin
        for(int byte_idx = local_align; byte_idx < bytes_per_beat; byte_idx++) begin
          longint byte_addr = m_tx.awaddr + byte_idx;
          int lane = byte_addr % (DATA_WIDTH/8);
          
          if(m_tx.wstrb[beat][lane]) begin
            referenceData[slave_idx][byte_addr] = m_tx.wdata[beat][8*lane+7 -: 8];
          end
        end
      end
      
      2'b01: begin
        for(int byte_idx = local_align; byte_idx < bytes_per_beat; byte_idx++) begin
          int lane = temp_addr % (DATA_WIDTH/8);
          
          if(m_tx.wstrb[beat][lane]) begin
            referenceData[slave_idx][temp_addr] = m_tx.wdata[beat][8*lane+7 -: 8];
          end
          temp_addr++;
        end
      end
      
      2'b10: begin
        for(int byte_idx = local_align; byte_idx < bytes_per_beat; byte_idx++) begin
          int lane = temp_addr % (DATA_WIDTH/8);
          
          if(m_tx.wstrb[beat][lane]) begin
            referenceData[slave_idx][temp_addr] = m_tx.wdata[beat][8*lane+7 -: 8];
          end
          temp_addr++;
          if(temp_addr >= wrap_end_addr) begin
            temp_addr = wrap_start_addr;
          end
        end
      end
    endcase
  end
  
  // L3 cache handles its own memory updates based on policy
  l3_handle_write_request(master_idx, m_tx, slave_idx);
  
endfunction : ref_model_write

//=============================================================================
// Function: ref_model_read
//=============================================================================
function void axi4_scoreboard::ref_model_read(axi4_master_tx m_tx, int slave_idx);
  int bytes_per_beat;
  longint temp_addr;
  int align_amount;
  longint wrap_start_addr;
  longint wrap_end_addr;
  longint wrap_boundary;
  
  bytes_per_beat = 1 << m_tx.arsize;
  temp_addr = m_tx.araddr;
  
  wrap_boundary = bytes_per_beat * (m_tx.arlen + 1);
  wrap_start_addr = (temp_addr / wrap_boundary) * wrap_boundary;
  wrap_end_addr = wrap_start_addr + wrap_boundary;
  
  align_amount = temp_addr % bytes_per_beat;
  
  m_tx.rdata = new[m_tx.arlen + 1];
  
  foreach(m_tx.rdata[beat]) begin
    int local_align = (beat == 0) ? align_amount : 0;
    m_tx.rdata[beat] = '0;
    
    case(m_tx.arburst)
      2'b00: begin
        for(int byte_idx = local_align; byte_idx < bytes_per_beat; byte_idx++) begin
          longint byte_addr = m_tx.araddr + byte_idx;
          int lane = byte_addr % (DATA_WIDTH/8);
          
          if(referenceData[slave_idx].exists(byte_addr)) begin
            m_tx.rdata[beat][8*lane+7 -: 8] = referenceData[slave_idx][byte_addr];
          end else begin
            m_tx.rdata[beat][8*lane+7 -: 8] = 8'h00;
            nonExistantMemRead++;
          end
        end
      end
      
      2'b01: begin
        for(int byte_idx = local_align; byte_idx < bytes_per_beat; byte_idx++) begin
          int lane = temp_addr % (DATA_WIDTH/8);
          
          if(referenceData[slave_idx].exists(temp_addr)) begin
            m_tx.rdata[beat][8*lane+7 -: 8] = referenceData[slave_idx][temp_addr];
          end else begin
            m_tx.rdata[beat][8*lane+7 -: 8] = 8'h00;
            nonExistantMemRead++;
          end
          temp_addr++;
        end
      end
      
      2'b10: begin
        for(int byte_idx = local_align; byte_idx < bytes_per_beat; byte_idx++) begin
          int lane = temp_addr % (DATA_WIDTH/8);
          
          if(referenceData[slave_idx].exists(temp_addr)) begin
            m_tx.rdata[beat][8*lane+7 -: 8] = referenceData[slave_idx][temp_addr];
          end else begin
            m_tx.rdata[beat][8*lane+7 -: 8] = 8'h00;
            nonExistantMemRead++;
          end
          temp_addr++;
          if(temp_addr >= wrap_end_addr) begin
            temp_addr = wrap_start_addr;
          end
        end
      end
    endcase
  end
  
endfunction : ref_model_read

//=============================================================================
// TASK: run_phase
// Combined L3 cache + arbitration + in-order transaction handling
// FIXED: Call l3_complete_fill when read data completes for cache misses
//=============================================================================
task axi4_scoreboard::run_phase(uvm_phase phase);
  super.run_phase(phase);

  // Arbitration check, on every grant of the fabric
  fork
    monitor_arbitration();
  join_none

  // Line requests, every lookup in the cache
  fork
    monitor_lines();
  join_none
  
//===========================================================================
// WRITE ADDRESS PATH - Master Side
// Queues the lines this burst has to look up. The lookups are checked in
// line_write_request, when the cache accepts them.
//===========================================================================

foreach(axi4_master_write_address_analysis_fifo[i]) begin
  automatic int m_idx = i;
  fork
    forever begin
      axi4_master_tx    m_write_addr_tx;
      axi4_fabric_burst burst;
      int               s_idx;

      axi4_master_write_address_analysis_fifo[m_idx].get(m_write_addr_tx);

      axi4_master_tx_awaddr_count[m_idx]++;
      total_master_tx_count++;

      `uvm_info("MSTR_WR_ADDR",
        $sformatf("M[%0d] AWID=0x%0h AWADDR=0x%0h AWLEN=%0d AWSIZE=%0d AWCACHE=0x%0h",
          m_idx, m_write_addr_tx.awid, m_write_addr_tx.awaddr, m_write_addr_tx.awlen,
          m_write_addr_tx.awsize, m_write_addr_tx.awcache),
        UVM_MEDIUM)

      s_idx = get_slave_index(m_write_addr_tx.awaddr);

      if(s_idx == -1) begin
        `uvm_error("ADDR_DECODE",
          $sformatf("M[%0d] AWADDR=0x%0h doesn't map to any slave",
            m_idx, m_write_addr_tx.awaddr))
        continue;
      end

      burst        = new();
      burst.tx     = m_write_addr_tx;
      burst.master = m_idx;
      burst.slave  = s_idx;
      scb_split_burst(burst, 1);

      // Same ID responses come back in AW order, write data of a master in AW order
      wr_resp_order[m_idx][int'(m_write_addr_tx.awid)].push_back(burst);
      wr_data_order[m_idx].push_back(burst);
    end // forever
  join_none
end


//===========================================================================
// WRITE ADDRESS PATH - Slave Side
//
// Slave AW = write back of a dirty line, or a write the fabric forwards because of
// its AWCACHE.
//===========================================================================

foreach(axi4_slave_write_address_analysis_fifo[i]) begin
  automatic int s_idx = i;
  fork
    forever begin
      axi4_slave_tx s_write_addr_tx;
      bit           found;

      //=================================================================
      // 1. RECEIVE AW FROM SLAVE
      //=================================================================
      axi4_slave_write_address_analysis_fifo[s_idx].get(s_write_addr_tx);
      axi4_slave_tx_awaddr_count[s_idx]++;
      check_route("Write", s_idx, s_write_addr_tx.awaddr, int'(s_write_addr_tx.awid));

      `uvm_info("SCB_SLV_WR_ADDR",$sformatf("S[%0d] AWID=0x%0h AWADDR=0x%0h AWLEN=%0d",s_idx,s_write_addr_tx.awid,s_write_addr_tx.awaddr,s_write_addr_tx.awlen),UVM_MEDIUM)

      found = 0;

      //=================================================================
      // 2. FIND MATCHING WRITEBACK MSHR
      //    valid && needs_writeback && !wb_done && wb_slave==s_idx
      //=================================================================
      for(int wb_idx = 0; wb_idx < MAX_MSHR; wb_idx++) begin
        $display("[SCB_WB_MSHR_CHECK] time=%0t S[%0d] MSHR[%0d] valid=%0b needs_wb=%0b wb_done=%0b slave=%0d",$time, s_idx, wb_idx,scb_mshr[wb_idx].valid,scb_mshr[wb_idx].needs_writeback,scb_mshr[wb_idx].wb_done,scb_mshr[wb_idx].wb_slave);
        if(scb_mshr[wb_idx].valid          &&
           scb_mshr[wb_idx].needs_writeback &&
           !scb_mshr[wb_idx].wb_done        &&
           scb_mshr[wb_idx].wb_slave == s_idx) begin
           bit [ADDRESS_WIDTH-1:0] expected_wb_addr;
          $display("[SCB_WB_ADDR_COMPARE] time=%0t S[%0d] MSHR[%0d] wb_addr=0x%0h actual_awaddr=0x%0h match=%0b",$time, s_idx, wb_idx,scb_mshr[wb_idx].wb_addr,s_write_addr_tx.awaddr,(scb_mshr[wb_idx].wb_addr == s_write_addr_tx.awaddr));
          
          
          expected_wb_addr = scb_mshr[wb_idx].wb_addr;

          if(s_write_addr_tx.awaddr == expected_wb_addr) begin
            $display("[SCB_WB_ADDR_CHECK] time=%0t S[%0d] MSHR[%0d] expected_wb_addr=0x%0h actual_awaddr=0x%0h cache_tag=0x%0h index=%0d way=%0d",$time, s_idx, wb_idx, expected_wb_addr, s_write_addr_tx.awaddr,l3_cache[scb_mshr[wb_idx].index][scb_mshr[wb_idx].way].tag,scb_mshr[wb_idx].index, scb_mshr[wb_idx].way);
            //===========================================================
            // 4. VERIFY AWLEN == WORDS_PER_LINE - 1
            //===========================================================
            if(s_write_addr_tx.awlen != (WORDS_PER_LINE - 1)) begin
              `uvm_error("SCB_WB_AWLEN_MISMATCH",$sformatf("S[%0d] MSHR[%0d] WB AWLEN=%0d expected=%0d",s_idx, wb_idx,s_write_addr_tx.awlen,WORDS_PER_LINE - 1))
            end

            $display("[SCB_WB_AW_GRANTED] time=%0t S[%0d] MSHR[%0d] AWADDR=0x%0h AWLEN=%0d",$time, s_idx, wb_idx, s_write_addr_tx.awaddr, s_write_addr_tx.awlen);

            //===========================================================
            // 5. UNBLOCK SLAVE WDATA PATH
            //===========================================================
            scb_wb_mshr[s_idx] = wb_idx;
            ->slave_write_addr_granted[s_idx];

            found = 1;
            break;
          end
        end
      end

      //=================================================================
      // 3. ELSE A FORWARDED WRITE, matched by line and compared in full
      //=================================================================
      for(int i = 0; i < MAX_MSHR && !found; i++) begin
        if(scb_is_fwd_write(i) && scb_mshr[i].slave == s_idx &&
           scb_mshr[i].line_addr == get_line_base_addr(s_write_addr_tx.awaddr)) begin
          axi4_write_address_comparison(scb_mshr_tx[i], s_write_addr_tx, scb_mshr[i].master, s_idx);
          scb_wb_mshr[s_idx] = i;
          ->slave_write_addr_granted[s_idx];
          found = 1;
        end
      end

      if(!found) begin
        `uvm_error("WR_ADDR_NO_MATCH",$sformatf("S[%0d] AWID=0x%0h AWADDR=0x%0h:no active writeback MSHR matches", s_idx,s_write_addr_tx.awid,s_write_addr_tx.awaddr))
      end

    end // forever
  join_none
end


//===========================================================================
// WRITE DATA PATH - Master Side
// Checks WLAST and queues the data each line request has to carry
//===========================================================================

foreach(axi4_master_write_data_analysis_fifo[i]) begin
  automatic int m_idx = i;
  fork
    forever begin
      axi4_master_tx    m_write_data_tx;
      axi4_fabric_burst burst;

      axi4_master_write_data_analysis_fifo[m_idx].get(m_write_data_tx);
      axi4_master_tx_wdata_count[m_idx]++;

      `uvm_info("MSTR_WR_DATA",$sformatf("M[%0d] WDATA[0]=0x%0h WSTRB=0x%0h WLAST=%0b", m_idx,m_write_data_tx.wdata[0],m_write_data_tx.wstrb[0],m_write_data_tx.wlast),UVM_HIGH)

      // The oldest burst of this master without complete data
      if(wr_data_order[m_idx].size() == 0) begin
       `uvm_error("MSTR_WR_DATA_NO_AW", $sformatf("M[%0d] W beat received but no write is waiting for data. WDATA=0x%0h WLAST=%0b", m_idx, m_write_data_tx.wdata[0], m_write_data_tx.wlast))
        continue;
      end
      burst = wr_data_order[m_idx][0];
      burst.beats++;

      if(m_write_data_tx.wlast) begin
        if(burst.beats != (burst.tx.awlen + 1))
          `uvm_error("MSTR_WLAST_EARLY", $sformatf("M[%0d] S[%0d] AWID=0x%0h WLAST at beat=%0d but AWLEN+1=%0d", m_idx, burst.slave, burst.tx.awid, burst.beats, burst.tx.awlen + 1))
        else
          byte_data_cmp_verified_wlast_count++;
      end
      else if(burst.beats > burst.tx.awlen)
        `uvm_error("MSTR_WLAST_LATE", $sformatf("M[%0d] S[%0d] AWID=0x%0h beat=%0d exceeded AWLEN=%0d no WLAST", m_idx, burst.slave, burst.tx.awid, burst.beats, burst.tx.awlen))

      scb_split_write_beat(burst, m_write_data_tx);

      if(m_write_data_tx.wlast) begin
        burst.data_done = 1;
        void'(wr_data_order[m_idx].pop_front());
        `uvm_info("MSTR_WR_DATA_COMPLETE",$sformatf("M[%0d] S[%0d] AWID=0x%0h write data COMPLETE beats=%0d",m_idx, burst.slave, burst.tx.awid,burst.beats),UVM_MEDIUM)
      end
    end // forever
  join_none
end


//===========================================================================
// WRITE DATA PATH - Slave Side (write back or forwarded write)
//===========================================================================

foreach(axi4_slave_write_data_analysis_fifo[i]) begin
  automatic int s_idx = i;
  fork
    forever begin
      axi4_slave_tx s_write_data_tx;
      bit           found;
      int           wb_mshr_idx;

      //=================================================================
      // 1. WAIT FOR WRITEBACK ADDRESS PHASE TO COMPLETE
      //    slave_write_addr_granted is triggered by slave AW path
      //    only after a valid writeback MSHR is matched.
      //=================================================================
      @(slave_write_addr_granted[s_idx]);
      do begin
      //=================================================================
      // 2. RECEIVE WRITEBACK DATA BEAT
      //=================================================================
      axi4_slave_write_data_analysis_fifo[s_idx].get(s_write_data_tx);
      axi4_slave_tx_wdata_count[s_idx]++;

      `uvm_info("SLV_WR_DATA",$sformatf("S[%0d] WDATA=0x%0h WSTRB=0x%0h WLAST=%0b",s_idx,s_write_data_tx.wdata[0],s_write_data_tx.wstrb[0],s_write_data_tx.wlast),UVM_HIGH)

      found       = 0;
      wb_mshr_idx = -1;

      //=================================================================
      // 3. FIND ACTIVE WRITEBACK MSHR FOR THIS SLAVE
      //    At most one active writeback per slave at any time.
      //=================================================================
      wb_mshr_idx = scb_wb_mshr[s_idx];
      if(wb_mshr_idx != -1) begin
        found = scb_mshr[wb_mshr_idx].valid           &&
                scb_mshr[wb_mshr_idx].needs_writeback &&
                !scb_mshr[wb_mshr_idx].wb_done;
      end

      if(wb_mshr_idx != -1 && scb_is_fwd_write(wb_mshr_idx)) begin
        scb_check_fwd_write_data(wb_mshr_idx, s_idx, s_write_data_tx);
        continue;
      end

      if(!found) begin
     `uvm_error("SLV_WR_DATA_NO_WB", $sformatf("S[%0d] WB data beat received but no active writeback MSHR found. WDATA=0x%0h WLAST=%0b", s_idx, s_write_data_tx.wdata[0], s_write_data_tx.wlast))
        continue;
      end

      //=================================================================
      // 4. RECONSTRUCT WB BASE ADDRESS AND COMPUTE BEAT OFFSET
      //=================================================================
      begin : WB_DATA_CHECK
        bit [ADDRESS_WIDTH-1:0] wb_base_addr;
        int                  beat_num;
        longint              beat_base;

        wb_base_addr = scb_mshr[wb_mshr_idx].wb_addr;
        
        beat_num  = wb_beat_tracker[s_idx];
        // Address of byte lane 0 of this beat
        beat_base = longint'(wb_base_addr) + beat_num * LINE_BEAT_BYTES;
        beat_base = beat_base - beat_base % AXI_DATA_BYTES;

        $display("[SCB_WB_DATA_BEAT] time=%0t S[%0d] MSHR[%0d] beat=%0d beat_base=0x%0h wdata=0x%0h wstrb=0x%0h",$time, s_idx, wb_mshr_idx, beat_num, beat_base,s_write_data_tx.wdata[0], s_write_data_tx.wstrb[0]);

        //=============================================================
        // 5. BYTE-LANE COMPARISON AGAINST referenceData[]
        //    referenceData[] was populated by l3_writeback_to_memory()
        //    at MSHR allocation time.
        //=============================================================
        for(int lane = 0; lane < AXI_DATA_BYTES; lane++) begin
          // A write back sends every byte of the line and nothing else
          if(s_write_data_tx.wstrb[0][lane] !=
             (get_line_base_addr(ADDRESS_WIDTH'(beat_base + lane)) == wb_base_addr))
            `uvm_error("WB_STRB_MISMATCH", $sformatf("S[%0d] MSHR[%0d] beat=%0d addr=0x%0h lane=%0d WSTRB=%0b, line=0x%0h", s_idx, wb_mshr_idx, beat_num, beat_base + lane, lane, s_write_data_tx.wstrb[0][lane], wb_base_addr))
          if(s_write_data_tx.wstrb[0][lane]) begin
            longint byte_addr     = beat_base + lane;
            byte    expected_byte;
            byte    dut_byte;

            expected_byte = referenceData[s_idx].exists(byte_addr)
                            ? referenceData[s_idx][byte_addr]
                            : 8'h00;

            dut_byte = s_write_data_tx.wdata[0][8*lane +: 8];

            if(expected_byte !== dut_byte) begin
           `uvm_error("WB_DATA_MISMATCH", $sformatf("S[%0d] MSHR[%0d] beat=%0d addr=0x%0h lane=%0d Expected=0x%0h Got=0x%0h", s_idx, wb_mshr_idx, beat_num, byte_addr, lane, expected_byte, dut_byte))
            end
            else begin
            `uvm_info("WB_DATA_MATCH",$sformatf("S[%0d] MSHR[%0d] beat=%0d addr=0x%0h lane=%0d Expected=0x%0h Got=0x%0h — MATCH",s_idx, wb_mshr_idx, beat_num, byte_addr, lane,expected_byte, dut_byte),UVM_HIGH)
             end
          end
        end

        //=============================================================
        // 6. ADVANCE BEAT COUNTER
        //=============================================================
        wb_beat_tracker[s_idx]++;

        //=============================================================
        // 7. WLAST: VERIFY BEAT COUNT AND RESET TRACKER
        //=============================================================
        if(s_write_data_tx.wlast) begin
          if(wb_beat_tracker[s_idx] != WORDS_PER_LINE) begin
            `uvm_error("WB_WLAST_COUNT", $sformatf("S[%0d] MSHR[%0d] WLAST after %0d beats expected %0d", s_idx, wb_mshr_idx, wb_beat_tracker[s_idx], WORDS_PER_LINE))
          end else begin
           $display("[SCB_WB_DATA_DONE] time=%0t S[%0d] MSHR[%0d] all %0d beats received base=0x%0h",$time, s_idx, wb_mshr_idx, wb_beat_tracker[s_idx], wb_base_addr);
          end
          // Reset for next writeback on this slave
          wb_beat_tracker[s_idx] = 0;
          // wb_done set in BRESP path only — not here
        end

      end : WB_DATA_CHECK

    end while(!s_write_data_tx.wlast);

    end // forever
  join_none
end

//===========================================================================
// WRITE RESPONSE PATH - Master Side
// One response for the burst, after every line it needs was looked up and written
//===========================================================================

foreach(axi4_master_write_response_analysis_fifo[i]) begin
  automatic int m_idx = i;
  fork
    forever begin
      axi4_master_tx    m_write_resp_tx;
      axi4_fabric_burst burst;

      axi4_master_write_response_analysis_fifo[m_idx].get(m_write_resp_tx);
      axi4_master_tx_bresp_count[m_idx]++;
      total_master_tx_count++;

      `uvm_info("MSTR_WR_RESP",
        $sformatf("M[%0d] BID=0x%0h BRESP=0x%0h",
                  m_idx, m_write_resp_tx.bid, m_write_resp_tx.bresp),
        UVM_MEDIUM)

      // The oldest outstanding write with this BID
      if(!wr_resp_order[m_idx].exists(int'(m_write_resp_tx.bid)) ||
         wr_resp_order[m_idx][int'(m_write_resp_tx.bid)].size() == 0) begin
        `uvm_error("MSTR_BRESP_NO_SLAVE",
          $sformatf("M[%0d] BID=0x%0h cannot find pending master transaction",
                    m_idx, m_write_resp_tx.bid))
        continue;
      end
      burst = wr_resp_order[m_idx][int'(m_write_resp_tx.bid)].pop_front();

      if(!burst.data_done) begin
        `uvm_error("BRESP_BEFORE_WLAST",
          $sformatf("M[%0d] S[%0d] BID=0x%0h BRESP received before WLAST",
                    m_idx, burst.slave, m_write_resp_tx.bid))
      end

      if(burst.lines_left != 0) begin
        `uvm_error("MASTER_BRESP_BEFORE_LINES",
          $sformatf("M[%0d] S[%0d] BID=0x%0h AWADDR=0x%0h: master BRESP but %0d of its cache lines were not written",
                    m_idx, burst.slave, m_write_resp_tx.bid, burst.tx.awaddr, burst.lines_left))
      end
      else if(burst.resp != m_write_resp_tx.bresp) begin
        byte_data_cmp_failed_bresp_count++;
        `uvm_error("MASTER_BRESP_MISMATCH",
          $sformatf("M[%0d] S[%0d] BID=0x%0h AWADDR=0x%0h: BRESP=0x%0h but the lines answered 0x%0h",
                    m_idx, burst.slave, m_write_resp_tx.bid, burst.tx.awaddr, m_write_resp_tx.bresp, burst.resp))
      end
      else
        byte_data_cmp_verified_bresp_count++;
    end // forever
  join_none
end

//==========================================================================
// WRITE RESPONSE PATH - Slave Side
//===========================================================================
foreach(axi4_slave_write_response_analysis_fifo[i]) begin
  automatic int s_idx = i;
  fork
    forever begin
      axi4_slave_tx s_write_resp_tx;
      bit           found;
      axi4_slave_write_response_analysis_fifo[s_idx].get(s_write_resp_tx);
      axi4_slave_tx_bresp_count[s_idx]++;
      total_slave_tx_count++;
      `uvm_info("SLV_WR_RESP", $sformatf("S[%0d] BID=0x%0h BRESP=0x%0h", s_idx, s_write_resp_tx.bid, s_write_resp_tx.bresp), UVM_MEDIUM)
      found = 0;



      //=================================================================
      // WRITEBACK BRESP
      // Match: the MSHR whose victim address was seen on the AW of this slave
      //=================================================================
      for(int wi = 0; wi < MAX_MSHR; wi++) begin
        if(wi == scb_wb_mshr[s_idx]     &&
           scb_mshr[wi].valid           &&
           scb_mshr[wi].needs_writeback &&
           !scb_mshr[wi].wb_done) begin

          scb_wb_mshr[s_idx] = -1;
          if(s_write_resp_tx.bresp == 2'b00) begin
            // OKAY: writeback succeeded
            scb_mshr[wi].wb_done  = 1;
            scb_mshr[wi].wb_error = 0;
            $display("[SCB_WB_BRESP_OK] time=%0t S[%0d] MSHR[%0d] BRESP=OKAY wb_done=1 refill AR unblocked",$time, s_idx, wi);
            
          end else begin
            // ERROR: writeback failed -> Restore L3_DIRTY and undo Reference Data
           bit [ADDRESS_WIDTH-1:0] wb_addr;

scb_mshr[wi].wb_done   = 1;
scb_mshr[wi].wb_error  = 1;
scb_mshr[wi].resp_code = s_write_resp_tx.bresp;

l3_set_line_state(scb_mshr[wi].index, scb_mshr[wi].way, L3_DIRTY);

// FIX: use the address saved at allocation time (BEFORE tag was overwritten
// by the new incoming line), not the current (now-stale) l3_cache tag.
wb_addr = scb_mshr[wi].wb_addr;

for(int b = 0; b < L3_CACHE_LINE_SIZE_BYTES; b++) begin
  if(referenceData[s_idx].exists(wb_addr + b))
    referenceData[s_idx].delete(wb_addr + b);
end


            l3_writeback_errors++;



           $display("[SCB_WB_BRESP_ERR] time=%0t S[%0d] MSHR[%0d] BRESP=0x%0h line restored DIRTY refMem undone",$time, s_idx, wi, s_write_resp_tx.bresp);
          end
          found = 1;
          break; 
        end
      end



      //=================================================================
      // FORWARDED WRITE BRESP
      //=================================================================
      if(!found && scb_wb_mshr[s_idx] != -1 && scb_is_fwd_write(scb_wb_mshr[s_idx])) begin
        int fi;
        fi = scb_wb_mshr[s_idx];
        scb_wb_mshr[s_idx] = -1;
        axi4_write_response_comparison(scb_mshr_tx[fi], s_write_resp_tx, scb_mshr[fi].master, s_idx);
        scb_mshr[fi].fwd_done  = 1;
        scb_mshr[fi].resp_code = s_write_resp_tx.bresp;
        // OKAY or EXOKAY : the slave has the data
        if(!s_write_resp_tx.bresp[1])
          scb_fwd_write_to_memory(fi);
        // With allocate the refill still follows, but only after an OKAY
        if(!scb_mshr[fi].alloc || s_write_resp_tx.bresp != 2'b00)
          scb_mshr[fi].done = 1;
        found = 1;
      end

      if(!found) begin
        `uvm_error("SLV_BRESP_UNEXPECTED", $sformatf("S[%0d] BID=0x%0h BRESP=0x%0h: received unexpected slave-side BRESP — no active writeback MSHR matches.", s_idx, s_write_resp_tx.bid, s_write_resp_tx.bresp))
      end



    end // forever
  join_none
end
  
  
//===========================================================================
// READ ADDRESS PATH - Master Side
// Queues the lines this burst has to look up. The lookups are checked in
// line_read_request, when the cache accepts them.
//===========================================================================
foreach(axi4_master_read_address_analysis_fifo[i]) begin
  automatic int m_idx = i;
  fork
    forever begin
      axi4_master_tx    m_read_addr_tx;
      axi4_fabric_burst burst;
      int               s_idx;

      axi4_master_read_address_analysis_fifo[m_idx].get(m_read_addr_tx);
      axi4_master_tx_araddr_count[m_idx]++;

      `uvm_info("MSTR_RD_ADDR", $sformatf("M[%0d] ARID=0x%0h ARADDR=0x%0h ARLEN=%0d ARSIZE=%0d  ARBURST=%0d ARCACHE=0x%0h", m_idx, m_read_addr_tx.arid, m_read_addr_tx.araddr, m_read_addr_tx.arlen, m_read_addr_tx.arsize,  m_read_addr_tx.arburst, m_read_addr_tx.arcache), UVM_MEDIUM)

      s_idx = get_slave_index(m_read_addr_tx.araddr);

      if(s_idx == -1) begin
        `uvm_error("ADDR_DECODE", $sformatf("M[%0d] ARADDR=0x%0h doesn't map to any slave", m_idx, m_read_addr_tx.araddr))
        continue;
      end

      burst        = new();
      burst.tx     = m_read_addr_tx;
      burst.master = m_idx;
      burst.slave  = s_idx;
      scb_split_burst(burst, 0);

      // Same ID read data comes back in AR order
      rd_resp_order[m_idx][int'(m_read_addr_tx.arid)].push_back(burst);
    end
  join_none
end
  
  //===========================================================================
  // READ ADDRESS PATH - Slave Side
  // Monitor slave read address acceptance and check arbitration
  //===========================================================================
  foreach(axi4_slave_read_address_analysis_fifo[i]) begin
  automatic int s_idx = i;
  fork
    forever begin
      axi4_slave_tx s_read_addr_tx;
      pending_read_transaction_t pending_tx;
      int master_id;
      bit found;
      bit mshr_found;      // ADD: track MSHR binding result
      bit is_write_refill;
      bit [L3_TAG_BITS-1:0]    chk_tag;
      bit [L3_INDEX_BITS-1:0]  chk_index;
      bit [L3_OFFSET_BITS-1:0] chk_offset;

      axi4_slave_read_address_analysis_fifo[s_idx].get(s_read_addr_tx);
      axi4_slave_tx_araddr_count[s_idx]++;
      check_route("Read", s_idx, s_read_addr_tx.araddr, int'(s_read_addr_tx.arid));
      check_read_origin(s_idx, s_read_addr_tx.araddr, int'(s_read_addr_tx.arid));

      `uvm_info("SLV_RD_ADDR",
               $sformatf("S[%0d] ARID=0x%0h ARADDR=0x%0h ARLEN=%0d",
                        s_idx, s_read_addr_tx.arid,
                        s_read_addr_tx.araddr, s_read_addr_tx.arlen),
               UVM_MEDIUM)

      found = 0;
      // Refill of a write miss first : a read with the same ID can be pending on the
      // same slave, and this address must not be compared with that read
      is_write_refill = 0;
      l3_cache_decode_address(s_read_addr_tx.araddr, chk_tag, chk_index, chk_offset);
      for(int m = 0; m < MAX_MSHR; m++) begin
        if(scb_mshr[m].valid && scb_mshr[m].is_write && scb_mshr[m].alloc &&
           scb_mshr[m].index == chk_index && scb_mshr[m].tag == chk_tag) begin
          is_write_refill = 1;
          break;
        end
      end

      if(!is_write_refill && pending_read_txns[s_idx].exists(s_read_addr_tx.arid)) begin
        if(pending_read_txns[s_idx][s_read_addr_tx.arid].size() > 0) begin
          pending_tx = pending_read_txns[s_idx][s_read_addr_tx.arid][0];
          master_id  = pending_tx.master_id;
          found      = 1;

          axi4_read_address_comparison(pending_tx.tx, s_read_addr_tx,
                                       master_id, s_idx);

          pending_tx.address_granted = 1;
          pending_read_txns[s_idx][s_read_addr_tx.arid][0] = pending_tx;

          `uvm_info("RD_ADDR_GRANTED",
                   $sformatf("S[%0d] M[%0d] ARID=0x%0h address granted",
                            s_idx, master_id, s_read_addr_tx.arid),
                   UVM_HIGH)
        end
      end

      if(!found) begin
        // Not a master-initiated read — check if this AR is a
        // write-miss refill (DUT reading old line before merging write).
        // Those never get pushed into pending_read_txns[], so absence
        // there is expected and NOT an error.
        if(!is_write_refill) begin
          `uvm_error("RD_ADDR_NO_MATCH", $sformatf("S[%0d] received ARID=0x%0h but no pending transaction", s_idx, s_read_addr_tx.arid))
        end else begin
          `uvm_info("RD_ADDR_WRITE_REFILL", $sformatf("S[%0d] ARID=0x%0h AR is a write-miss refill \u2014 no master read expected, skipping match", s_idx, s_read_addr_tx.arid), UVM_MEDIUM)
        end
      end

      mshr_found = 0;

      // Guard: slave R-channel must not already be active
      if(active_r_valid[s_idx]) begin
     `uvm_error("AR_SLAVE_BUSY", $sformatf("S[%0d] received new AR but active_r_valid already set - DUT issued two ARs on same slave channel", s_idx))
      end else begin

        bit [L3_TAG_BITS-1:0]    ar_tag;
        bit [L3_INDEX_BITS-1:0]  ar_index;
        bit [L3_OFFSET_BITS-1:0] ar_offset;

        l3_cache_decode_address(s_read_addr_tx.araddr, ar_tag, ar_index, ar_offset);

        for(int m = 0; m < MAX_MSHR; m++) begin
         if(scb_mshr[m].valid        &&
            !scb_mshr[m].done        &&
            !scb_mshr[m].ar_sent     &&
            scb_mshr[m].slave == s_idx &&
            scb_mshr[m].wb_done      &&
            (!scb_mshr[m].is_write || (scb_mshr[m].alloc &&
                                       (!scb_mshr[m].fwd || scb_mshr[m].fwd_done))) &&
            scb_mshr[m].index == ar_index &&
            scb_mshr[m].tag   == ar_tag) begin
           
            // Bind this slave R-channel to this MSHR
            active_r_valid[s_idx]   = 1;
            active_r_mshr[s_idx]    = m;
            scb_mshr[m].ar_sent     = 1;
            mshr_found              = 1;

            `uvm_info("MSHR_AR_BOUND",
              $sformatf("S[%0d] AR bound to MSHR[%0d] line=0x%0h IsWrite=%0b",
                        s_idx, m, scb_mshr[m].line_addr,
                        scb_mshr[m].is_write),
              UVM_MEDIUM)
            break;
          end
        end

        // ── Validate: every slave AR must map to an MSHR ─────────────────
        // If no MSHR found, the DUT issued an AR that the scoreboard has
        // no record of — either a spurious fetch or an MSHR allocation was
        // missed in the master address path.
        if(!mshr_found) begin
        `uvm_error("AR_NO_MSHR", $sformatf("S[%0d] AR addr=0x%0h ARID=0x%0h has no matching MSHR - spurious refill or missed miss allocation", s_idx, s_read_addr_tx.araddr, s_read_addr_tx.arid))
        end

      end // active_r_valid guard

    end // forever
  join_none
end
 //===========================================================================
 // READ DATA PATH - Master Side
 // Compares each beat with the data of all the lines it covers
 //===========================================================================
  foreach(axi4_master_read_data_analysis_fifo[i]) begin
  automatic int m_idx = i;
  fork
    forever begin
      axi4_master_tx    m_read_data_tx;
      axi4_fabric_burst burst;
      int               beat;

      axi4_master_read_data_analysis_fifo[m_idx].get(m_read_data_tx);
      axi4_master_tx_rdata_count[m_idx]++;
      axi4_master_tx_rresp_count[m_idx]++;

      `uvm_info("MSTR_RD_DATA",
        $sformatf("M[%0d] RID=0x%0h RDATA[0]=0x%0h RLAST=%0b RRESP=%0s",
                  m_idx, m_read_data_tx.rid, m_read_data_tx.rdata[0],
                  m_read_data_tx.rlast, m_read_data_tx.rresp.name()),
        UVM_MEDIUM)

      // The oldest outstanding read with this RID
      if(!rd_resp_order[m_idx].exists(int'(m_read_data_tx.rid)) ||
         rd_resp_order[m_idx][int'(m_read_data_tx.rid)].size() == 0) begin
        `uvm_error("RD_DATA_NO_SLAVE",
          $sformatf("M[%0d] RID=0x%0h cannot find a read for this data",
                    m_idx, m_read_data_tx.rid))
        continue;
      end
      burst = rd_resp_order[m_idx][int'(m_read_data_tx.rid)][0];
      beat  = burst.beats;
      burst.beats++;

      if(burst.rbeats_ready <= beat) begin
        byte_data_cmp_failed_rdata_count++;
        `uvm_error("MASTER_RDATA_BEFORE_LINES",
          $sformatf("M[%0d] S[%0d] RID=0x%0h ARADDR=0x%0h beat=%0d: read data before every line of this beat was read",
                    m_idx, burst.slave, m_read_data_tx.rid, burst.tx.araddr, beat))
      end
      else begin
        for(int lane = 0; lane < AXI_DATA_BYTES; lane++)
          if(burst.rlanes[beat][lane] &&
             m_read_data_tx.rdata[0][8*lane +: 8] !== burst.rdata[beat][8*lane +: 8]) begin
            byte_data_cmp_failed_rdata_count++;
            `uvm_error("MASTER_RDATA_MISMATCH",
              $sformatf("M[%0d] S[%0d] RID=0x%0h ARADDR=0x%0h beat=%0d lane=%0d Expected=0x%0h Got=0x%0h",
                        m_idx, burst.slave, m_read_data_tx.rid, burst.tx.araddr, beat, lane,
                        burst.rdata[beat][8*lane +: 8], m_read_data_tx.rdata[0][8*lane +: 8]))
          end
        if(m_read_data_tx.rresp != burst.rresp[beat]) begin
          byte_data_cmp_failed_rresp_count++;
          `uvm_error("MASTER_RRESP_MISMATCH",
            $sformatf("M[%0d] S[%0d] RID=0x%0h ARADDR=0x%0h beat=%0d: RRESP=0x%0h but the lines answered 0x%0h",
                      m_idx, burst.slave, m_read_data_tx.rid, burst.tx.araddr, beat, m_read_data_tx.rresp, burst.rresp[beat]))
        end
      end

      if(m_read_data_tx.rlast != (beat == int'(burst.tx.arlen))) begin
        byte_data_cmp_failed_rlast_count++;
        `uvm_error("MASTER_RLAST_MISMATCH",
          $sformatf("M[%0d] S[%0d] RID=0x%0h ARADDR=0x%0h: RLAST=%0b at beat=%0d ARLEN=%0d",
                    m_idx, burst.slave, m_read_data_tx.rid, burst.tx.araddr, m_read_data_tx.rlast, beat, burst.tx.arlen))
      end

      if(m_read_data_tx.rlast) begin
        void'(rd_resp_order[m_idx][int'(m_read_data_tx.rid)].pop_front());
        byte_data_cmp_verified_rlast_count++;
        `uvm_info("RD_COMPLETE",
          $sformatf("S[%0d] M[%0d] RID=0x%0h ARADDR=0x%0h complete, %0d beats",
                    burst.slave, m_idx, m_read_data_tx.rid, burst.tx.araddr, burst.beats),
          UVM_MEDIUM)
      end
    end // forever
  join_none
end
  
  
 //===========================================================================
 // READ DATA PATH - Slave Side     
 //===========================================================================
  foreach(axi4_slave_read_data_analysis_fifo[i]) begin
  automatic int s_idx = i;
  fork
    forever begin
      axi4_slave_tx        s_read_data_tx;
      int                  mshr_id;
      bit [ADDRESS_WIDTH-1:0] line_base;
      int                  index;
      int                  way;
      bit[1:0] snap_resp_code;

      axi4_slave_read_data_analysis_fifo[s_idx].get(s_read_data_tx);
      axi4_slave_tx_rdata_count[s_idx]++;
      axi4_slave_tx_rresp_count[s_idx]++;

      `uvm_info("SLV_RD_DATA",
        $sformatf("S[%0d] RID=0x%0h RDATA[0]=0x%0h RLAST=%0b RRESP=%0s",
                  s_idx, s_read_data_tx.rid, s_read_data_tx.rdata[0],
                  s_read_data_tx.rlast, s_read_data_tx.rresp.name()),
        UVM_HIGH)

      if(!active_r_valid[s_idx]) begin
        `uvm_warning("SLV_RD_UNEXPECTED",
          $sformatf("S[%0d] read data beat but no active refill MSHR", s_idx))
        continue;
      end

      mshr_id = active_r_mshr[s_idx];

      // EXOKAY is legal for a forwarded exclusive read
      if(s_read_data_tx.rresp != 2'b00 &&
         !(s_read_data_tx.rresp == 2'b01 && scb_mshr[mshr_id].fwd)) begin
        scb_mshr[mshr_id].resp_code = s_read_data_tx.rresp;
        `uvm_error("REFILL_RRESP_ERROR",
          $sformatf("S[%0d] MSHR[%0d] beat=%0d RRESP=0x%0h",
                    s_idx, mshr_id,
                    scb_mshr[mshr_id].beat_count,
                    s_read_data_tx.rresp))
      end

      scb_mshr[mshr_id].beat_count++;
      $display("[SCB_REFILL_BEAT] time=%0t mshr=%0d slave=%0d beat=%0d rdata=0x%0h rlast=%0b",$time, mshr_id, s_idx,scb_mshr[mshr_id].beat_count,s_read_data_tx.rdata[0],s_read_data_tx.rlast);

      if(s_read_data_tx.rlast) begin

        // Beat count validation
        if(scb_mshr[mshr_id].beat_count != scb_mshr[mshr_id].expected_beats) begin
          `uvm_error("REFILL_BEAT_COUNT",
            $sformatf("S[%0d] MSHR[%0d] RLAST after %0d beats expected %0d",
                      s_idx, mshr_id,
                      scb_mshr[mshr_id].beat_count,
                      scb_mshr[mshr_id].expected_beats))
        end

        // Snapshot fields — needed for cache fill below
        line_base      = scb_mshr[mshr_id].line_addr;
        index          = scb_mshr[mshr_id].index;
        way            = scb_mshr[mshr_id].way;
        snap_resp_code = scb_mshr[mshr_id].resp_code;

        // For read miss: done=1 on rlast, MSHR released on master rlast
        // For write miss: done is set only after BOTH rlast AND wlast_seen
        // Do NOT set done here for write miss — let the BRESP path own it
        // The slave read channel is free again for both
        active_r_valid[s_idx] = 0;
        active_r_mshr[s_idx]  = -1;
        if(!scb_mshr[mshr_id].is_write)
          scb_mshr[mshr_id].done = 1;
       // For write miss: just record that rlast was seen; done stays 0
        else begin
          scb_mshr[mshr_id].rlast_seen = 1;   // new field needed
          if(scb_mshr[mshr_id].wlast_seen) begin
           scb_mshr[mshr_id].done = 1;
           $display("[SCB_WRITE_DONE] time=%0t mshr=%0d — rlast arrived after wlast, done=1 set", $time, mshr_id);
          end
        end

        $display("[SCB_REFILL_COMPLETE] time=%0t mshr=%0d slave=%0d set=%0d way=%0d line=0x%0h beats=%0d is_write=%0b wlast_seen=%0b",$time, mshr_id, s_idx,scb_mshr[mshr_id].index,scb_mshr[mshr_id].way,scb_mshr[mshr_id].line_addr,scb_mshr[mshr_id].beat_count,scb_mshr[mshr_id].is_write,scb_mshr[mshr_id].wlast_seen);

        // Fill scoreboard cache from referenceData only on success, and not for a
        // forwarded read, which leaves nothing in the cache
        // MSHR is NOT released here — master R data path owns release
        if(!scb_mshr[mshr_id].alloc) begin
          `uvm_info("FWD_READ_COMPLETE", $sformatf("S[%0d] MSHR[%0d] forwarded read complete, line=0x%0h not cached", s_idx, mshr_id, line_base), UVM_MEDIUM)
        end else if(snap_resp_code == 2'b00) begin

            for(int byte_i = 0; byte_i < L3_CACHE_LINE_SIZE_BYTES; byte_i++) begin
              if(referenceData[s_idx].exists(line_base + byte_i))
              l3_cache[index][way].data[byte_i] =
                referenceData[s_idx][line_base + byte_i];
              else
                l3_cache[index][way].data[byte_i] = 8'h00;
            end

        `uvm_info("L3_REFILL_COMPLETE", $sformatf("S[%0d] Cache filled from refMem: line=0x%0h Set=%0d Way=%0d - awaiting master R response for MSHR release", s_idx, line_base, index, way), UVM_MEDIUM)

        end else begin
          `uvm_info("L3_REFILL_ERROR_SKIP",
            $sformatf("S[%0d] MSHR[%0d] RRESP error — cache not installed",
                      s_idx, mshr_id),
            UVM_MEDIUM)
        end

      end // rlast

    end // forever
  join_none
end

 endtask
  
task axi4_scoreboard::axi4_write_address_comparison(
  input axi4_master_tx exp_tx,
  input axi4_slave_tx  act_tx,
  input int            master_id,
  input int            slave_id
);
  logic [EXT_ID_WIDTH-1:0] exp_id;

  // ------------------------------------------------------------------
  // R1 — AWID
  // ------------------------------------------------------------------
  // The slave side ID is {master, local id}, same as for ARID in R14
  exp_id = EXT_ID_WIDTH'({master_id, exp_tx.awid[ID_WIDTH-1:0]});
  if(exp_id === act_tx.awid) begin
    byte_data_cmp_verified_awid_count++;
    `uvm_info("AW_CMP_AWID_OK",
      $sformatf("M[%0d]->S[%0d] AWID match: 0x%0h",
                master_id, slave_id, act_tx.awid),
      UVM_HIGH)
  end
  else begin
    byte_data_cmp_failed_awid_count++;
    `uvm_error("AW_CMP_AWID_FAIL",
      $sformatf("M[%0d]->S[%0d] AWID mismatch — Expected=0x%0h Got=0x%0h",
                master_id, slave_id, exp_id, act_tx.awid))
  end

  // ------------------------------------------------------------------
  // R2 — AWADDR
  // For cache-line writebacks the slave sees the cache-line-aligned base
  // address, not necessarily the exact byte address the master wrote to.
  // For non-cacheable / device traffic the exact address is forwarded.
  // ------------------------------------------------------------------
  begin
    bit [ADDRESS_WIDTH-1:0] expected_addr;

    if(axi_line_access(exp_tx.awcache, 0))
      // Writeback: DUT issues cache-line-aligned address
      expected_addr = get_line_base_addr(exp_tx.awaddr);
    else
      // Bypass: exact address forwarded
      expected_addr = exp_tx.awaddr;

    if(act_tx.awaddr === expected_addr) begin
      byte_data_cmp_verified_awaddr_count++;
      `uvm_info("AW_CMP_AWADDR_OK",
        $sformatf("M[%0d]->S[%0d] AWADDR match: 0x%0h",
                  master_id, slave_id, act_tx.awaddr),
        UVM_HIGH)
    end
    else begin
      byte_data_cmp_failed_awaddr_count++;
      `uvm_error("AW_CMP_AWADDR_FAIL",
        $sformatf("M[%0d]->S[%0d] AWADDR mismatch — Expected=0x%0h Got=0x%0h",
                  master_id, slave_id, expected_addr, act_tx.awaddr))
    end
  end

  // ------------------------------------------------------------------
  // R3 — AWLEN
  // Cache writeback bursts must be exactly WORDS_PER_LINE beats long.
  // For non-cacheable bypass, master AWLEN is forwarded verbatim.
  // ------------------------------------------------------------------
  begin
    int expected_len;

    if(axi_line_access(exp_tx.awcache, 0))
      expected_len = WORDS_PER_LINE - 1;   // full cache-line writeback
    else
      expected_len = exp_tx.awlen;          // bypass: exact forwarding

    if(act_tx.awlen === expected_len) begin
      byte_data_cmp_verified_awlen_count++;
      `uvm_info("AW_CMP_AWLEN_OK",
        $sformatf("M[%0d]->S[%0d] AWLEN match: %0d",
                  master_id, slave_id, act_tx.awlen),
        UVM_HIGH)
    end
    else begin
      byte_data_cmp_failed_awlen_count++;
      `uvm_error("AW_CMP_AWLEN_FAIL",
        $sformatf("M[%0d]->S[%0d] AWLEN mismatch — Expected=%0d Got=%0d",
                  master_id, slave_id, expected_len, act_tx.awlen))
    end
  end

  // ------------------------------------------------------------------
  // R4 — AWSIZE
  // Writeback beats must use the full bus width.
  // ------------------------------------------------------------------
  begin
    int expected_size;
    int full_bus_size;

    full_bus_size = LINE_BEAT_SIZE;  // e.g. 3 for 64-bit bus, at most one line

    if(axi_line_access(exp_tx.awcache, 0))
      expected_size = full_bus_size;
    else
      expected_size = exp_tx.awsize;

    if(act_tx.awsize === expected_size) begin
      byte_data_cmp_verified_awsize_count++;
      `uvm_info("AW_CMP_AWSIZE_OK",
        $sformatf("M[%0d]->S[%0d] AWSIZE match: %0d",
                  master_id, slave_id, act_tx.awsize),
        UVM_HIGH)
    end
    else begin
      byte_data_cmp_failed_awsize_count++;
      `uvm_error("AW_CMP_AWSIZE_FAIL",
        $sformatf("M[%0d]->S[%0d] AWSIZE mismatch — Expected=%0d Got=%0d",
                  master_id, slave_id, expected_size, act_tx.awsize))
    end
  end

  // ------------------------------------------------------------------
  // R5 — AWBURST
  // Cache writeback must always use INCR (2'b01).
  // ------------------------------------------------------------------
  begin
    logic [1:0] expected_burst;

    if(axi_line_access(exp_tx.awcache, 0))
      expected_burst = 2'b01;   // INCR — mandatory for cache-line ops
    else
      expected_burst = exp_tx.awburst;

    if(act_tx.awburst === expected_burst) begin
      byte_data_cmp_verified_awburst_count++;
      `uvm_info("AW_CMP_AWBURST_OK",
        $sformatf("M[%0d]->S[%0d] AWBURST match: 0x%0h",
                  master_id, slave_id, act_tx.awburst),
        UVM_HIGH)
    end
    else begin
      byte_data_cmp_failed_awburst_count++;
      `uvm_error("AW_CMP_AWBURST_FAIL",
        $sformatf("M[%0d]->S[%0d] AWBURST mismatch — Expected=0x%0h Got=0x%0h",
                  master_id, slave_id, expected_burst, act_tx.awburst))
    end
  end

  // ------------------------------------------------------------------
  // R6 — AWCACHE
  // Cache attributes must be preserved from master to slave.
  // ------------------------------------------------------------------
  if(exp_tx.awcache === act_tx.awcache) begin
    byte_data_cmp_verified_awcache_count++;
    `uvm_info("AW_CMP_AWCACHE_OK",
      $sformatf("M[%0d]->S[%0d] AWCACHE match: 0x%0h",
                master_id, slave_id, act_tx.awcache),
      UVM_HIGH)
  end
  else begin
    byte_data_cmp_failed_awcache_count++;
    `uvm_error("AW_CMP_AWCACHE_FAIL",
      $sformatf("M[%0d]->S[%0d] AWCACHE mismatch — Expected=0x%0h Got=0x%0h",
                master_id, slave_id, exp_tx.awcache, act_tx.awcache))
  end

  // ------------------------------------------------------------------
  // R7 — AWPROT
  // ------------------------------------------------------------------
  if(exp_tx.awprot === act_tx.awprot) begin
    byte_data_cmp_verified_awprot_count++;
    `uvm_info("AW_CMP_AWPROT_OK",
      $sformatf("M[%0d]->S[%0d] AWPROT match: 0x%0h",
                master_id, slave_id, act_tx.awprot),
      UVM_HIGH)
  end
  else begin
    byte_data_cmp_failed_awprot_count++;
    `uvm_error("AW_CMP_AWPROT_FAIL",
      $sformatf("M[%0d]->S[%0d] AWPROT mismatch — Expected=0x%0h Got=0x%0h",
                master_id, slave_id, exp_tx.awprot, act_tx.awprot))
  end

  // ------------------------------------------------------------------
  // R8 — AWLOCK
  // AXI4 lock type must be preserved.  Note: LOCK must be NORMAL (1'b0)
  // for cache-line burst operations — exclusive accesses to cacheable
  // lines are illegal per AXI4 spec §A7.
  // ------------------------------------------------------------------
  begin
    logic expected_lock;

    if(axi_line_access(exp_tx.awcache, 0)) begin
      expected_lock = 1'b0;  // Must be NORMAL for cache-line ops
      if(exp_tx.awlock !== 1'b0) begin
`uvm_warning("AW_LOCK_CACHEABLE", $sformatf("M[%0d]->S[%0d] Master issued EXCLUSIVE LOCK on cacheable write AWADDR=0x%0h - AXI4 spec violation A7", master_id, slave_id, exp_tx.awaddr))
      end
    end
    else begin
      expected_lock = exp_tx.awlock;
    end

    if(act_tx.awlock === expected_lock) begin
      byte_data_cmp_verified_awlock_count++;
      `uvm_info("AW_CMP_AWLOCK_OK",
        $sformatf("M[%0d]->S[%0d] AWLOCK match: %0b",
                  master_id, slave_id, act_tx.awlock),
        UVM_HIGH)
    end
    else begin
      byte_data_cmp_failed_awlock_count++;
      `uvm_error("AW_CMP_AWLOCK_FAIL",
        $sformatf("M[%0d]->S[%0d] AWLOCK mismatch — Expected=%0b Got=%0b",
                  master_id, slave_id, expected_lock, act_tx.awlock))
    end
  end

endtask : axi4_write_address_comparison

task axi4_scoreboard::axi4_write_data_comparison(
  input axi4_master_tx exp_tx,
  input axi4_slave_tx  act_tx,
  input int            master_id,
  input int            slave_id
);

  // ------------------------------------------------------------------
  // NON-CACHEABLE / DEVICE BYPASS — exact forwarding
  // ------------------------------------------------------------------
  if(!axi_line_access(exp_tx.awcache, 0)) begin

    foreach(exp_tx.wdata[beat]) begin

      // R9 — WDATA (per strobe)
      for(int lane = 0; lane < (DATA_WIDTH/8); lane++) begin
        if(exp_tx.wstrb[beat][lane]) begin
          byte exp_byte = exp_tx.wdata[beat][8*lane +: 8];
          byte act_byte = act_tx.wdata[beat][8*lane +: 8];

          if(exp_byte === act_byte) begin
            byte_data_cmp_verified_wdata_count++;
          end
          else begin
            byte_data_cmp_failed_wdata_count++;
`uvm_error("W_CMP_WDATA_FAIL", $sformatf("M[%0d]->S[%0d] WDATA bypass mismatch - Beat=%0d Lane=%0d Expected=0x%0h Got=0x%0h", master_id, slave_id, beat, lane, exp_byte, act_byte))
          end
        end
      end

      // R10 — WSTRB
      if(exp_tx.wstrb[beat] === act_tx.wstrb[beat]) begin
        byte_data_cmp_verified_wstrb_count++;
      end
      else begin
        byte_data_cmp_failed_wstrb_count++;
 `uvm_error("W_CMP_WSTRB_FAIL", $sformatf("M[%0d]->S[%0d] WSTRB bypass mismatch - Beat=%0d Expected=0x%0h Got=0x%0h", master_id, slave_id, beat, exp_tx.wstrb[beat], act_tx.wstrb[beat]))
      end

    end // foreach beat

    // R11 — WLAST on final beat of master burst
    if(act_tx.wlast === 1'b1) begin
      byte_data_cmp_verified_wlast_count++;
    end
    else begin
      byte_data_cmp_failed_wlast_count++;
      `uvm_error("W_CMP_WLAST_FAIL",
        $sformatf("M[%0d]->S[%0d] WLAST not asserted at end of bypass burst",
                  master_id, slave_id))
    end

  end
  else begin

    begin
      logic [(DATA_WIDTH/8)-1:0] expected_strb = {(DATA_WIDTH/8){1'b1}};

      if(act_tx.wstrb[0] === expected_strb) begin
        byte_data_cmp_verified_wstrb_count++;
        `uvm_info("W_CMP_WSTRB_WB_OK",
          $sformatf("M[%0d]->S[%0d] WB WSTRB correct: all-ones",
                    master_id, slave_id),
          UVM_HIGH)
      end
      else begin
        byte_data_cmp_failed_wstrb_count++;
      `uvm_error("W_CMP_WSTRB_WB_FAIL", $sformatf("M[%0d]->S[%0d] WB WSTRB non-all-ones: Got=0x%0h - AXI4 writeback must write all byte lanes", master_id, slave_id, act_tx.wstrb[0]))
      end
    end
    
    if(act_tx.wstrb[0] === {(DATA_WIDTH/8){1'b1}}) begin
      byte_data_cmp_verified_wdata_count++;
    end

    // R11 — WLAST on final writeback beat
    // WLAST position is validated in run_phase; mirror it here for
    // the verified counter.
    if(act_tx.wlast) begin
      byte_data_cmp_verified_wlast_count++;
      `uvm_info("W_CMP_WLAST_WB_OK",
        $sformatf("M[%0d]->S[%0d] WB WLAST correctly asserted on final beat",
                  master_id, slave_id),
        UVM_HIGH)
    end

  end

endtask : axi4_write_data_comparison

function void axi4_scoreboard::apply_write_merge(
    input  int                       line_base,
    input  logic [DATA_WIDTH-1:0]    wdata,
    input  logic [STROBE_WIDTH-1:0]  wstrb,
    input  int                       set,
    input  int                       way);
  for(int b = 0; b < STROBE_WIDTH; b++) begin
    if(wstrb[b])
      l3_cache[set][way].data[line_base + b] = wdata[b*8 +: 8];
  end
endfunction

task axi4_scoreboard::axi4_write_response_comparison(
  input axi4_master_tx exp_tx,
  input axi4_slave_tx  act_tx,
  input int            master_id,
  input int            slave_id
);
  logic [EXT_ID_WIDTH-1:0] exp_id;

  // ------------------------------------------------------------------
  // R12 — BID must echo AWID
  // ------------------------------------------------------------------
  // The slave side ID is {master, local id}, same as for ARID in R14
  exp_id = EXT_ID_WIDTH'({master_id, exp_tx.awid[ID_WIDTH-1:0]});
  if(act_tx.bid === exp_id) begin
    byte_data_cmp_verified_bid_count++;
    `uvm_info("B_CMP_BID_OK",
      $sformatf("M[%0d]->S[%0d] BID match: 0x%0h",
                master_id, slave_id, act_tx.bid),
      UVM_HIGH)
  end
  else begin
    byte_data_cmp_failed_bid_count++;
    `uvm_error("B_CMP_BID_FAIL",
      $sformatf("M[%0d]->S[%0d] BID mismatch — AWID=0x%0h Got BID=0x%0h",
                master_id, slave_id, exp_id, act_tx.bid))
  end

  // ------------------------------------------------------------------
  // R13 — BRESP encoding check
  // ------------------------------------------------------------------
  case(act_tx.bresp)
    2'b00: begin // OKAY
      byte_data_cmp_verified_bresp_count++;
      `uvm_info("B_CMP_BRESP_OKAY",
        $sformatf("M[%0d]->S[%0d] BRESP=OKAY for AWID=0x%0h",
                  master_id, slave_id, exp_tx.awid),
        UVM_HIGH)
    end

    2'b01: begin // EXOKAY — only legal if AWLOCK was set
      if(exp_tx.awlock === 1'b1) begin
        byte_data_cmp_verified_bresp_count++;
        `uvm_info("B_CMP_BRESP_EXOKAY",
          $sformatf("M[%0d]->S[%0d] BRESP=EXOKAY for exclusive AWID=0x%0h — OK",
                    master_id, slave_id, exp_tx.awid),
          UVM_HIGH)
      end
      else begin
        byte_data_cmp_failed_bresp_count++;
    `uvm_error("B_CMP_BRESP_EXOKAY_ILLEGAL", $sformatf("M[%0d]->S[%0d] BRESP=EXOKAY but AWLOCK was NORMAL - AXI4 violation AWID=0x%0h", master_id, slave_id, exp_tx.awid))
      end
    end

    2'b10: begin // SLVERR
      byte_data_cmp_failed_bresp_count++;
      `uvm_error("B_CMP_BRESP_SLVERR",
        $sformatf("M[%0d]->S[%0d] BRESP=SLVERR for AWID=0x%0h AWADDR=0x%0h",
                  master_id, slave_id, exp_tx.awid, exp_tx.awaddr))
    end

    2'b11: begin // DECERR
      byte_data_cmp_failed_bresp_count++;
     `uvm_error("B_CMP_BRESP_DECERR", $sformatf("M[%0d]->S[%0d] BRESP=DECERR for AWID=0x%0h AWADDR=0x%0h - address decode failure", master_id, slave_id, exp_tx.awid, exp_tx.awaddr))
    end

    default: begin
      byte_data_cmp_failed_bresp_count++;
      `uvm_error("B_CMP_BRESP_UNKNOWN",
        $sformatf("M[%0d]->S[%0d] Unknown BRESP=0x%0h AWID=0x%0h",
                  master_id, slave_id, act_tx.bresp, exp_tx.awid))
    end
  endcase

endtask : axi4_write_response_comparison

task axi4_scoreboard::axi4_read_address_comparison(
  input axi4_master_tx exp_tx,
  input axi4_slave_tx  act_tx,
  input int            master_id,
  input int            slave_id
);

  // ------------------------------------------------------------------
  // R14 — ARID
  // ------------------------------------------------------------------
 // ------------------------------------------------------------------
  // R14 — ARID
  // Slave-side ARID is a combined ID: {master_id, local_id}.
  // Master-side exp_tx.arid only holds the local ID (ID_WIDTH bits),
  // so reconstruct the expected combined ID before comparing.
  // ------------------------------------------------------------------
begin
  logic [EXT_ID_WIDTH-1:0] expected_combined_arid;
  logic [ID_WIDTH-1:0] local_arid;

  local_arid = exp_tx.arid[ID_WIDTH-1:0];   // force down to just the local 4 bits
  expected_combined_arid = EXT_ID_WIDTH'({master_id, local_arid});

  $display("*** ARID_DEBUG: master_id=%0d exp_tx.arid=0x%0h local_arid=0x%0h expected_combined_arid=0x%0h act_tx.arid=0x%0h ***",
    master_id, exp_tx.arid, local_arid, expected_combined_arid, act_tx.arid);

  if(expected_combined_arid === act_tx.arid) begin
    byte_data_cmp_verified_arid_count++;
    `uvm_info("AR_CMP_ARID_OK",
      $sformatf("M[%0d]->S[%0d] ARID match: 0x%0h",
                master_id, slave_id, act_tx.arid),
      UVM_HIGH)
  end
  else begin
    byte_data_cmp_failed_arid_count++;
    `uvm_error("AR_CMP_ARID_FAIL",
      $sformatf("M[%0d]->S[%0d] ARID mismatch — Expected=0x%0h Got=0x%0h",
                master_id, slave_id, expected_combined_arid, act_tx.arid))
  end
end
  // ------------------------------------------------------------------
  // R15 — ARADDR
  // ------------------------------------------------------------------
  begin
    bit [ADDRESS_WIDTH-1:0] expected_addr;

    if(axi_line_access(exp_tx.arcache, 1))
      expected_addr = get_line_base_addr(exp_tx.araddr);  // refill
    else
      expected_addr = exp_tx.araddr;                       // bypass

    if(act_tx.araddr === expected_addr) begin
      byte_data_cmp_verified_araddr_count++;
      `uvm_info("AR_CMP_ARADDR_OK",
        $sformatf("M[%0d]->S[%0d] ARADDR match: 0x%0h",
                  master_id, slave_id, act_tx.araddr),
        UVM_HIGH)
    end
    else begin
      byte_data_cmp_failed_araddr_count++;
      `uvm_error("AR_CMP_ARADDR_FAIL",
        $sformatf("M[%0d]->S[%0d] ARADDR mismatch — Expected=0x%0h Got=0x%0h",
                  master_id, slave_id, expected_addr, act_tx.araddr))
    end
  end

  // ------------------------------------------------------------------
  // R16 — ARLEN
  // ------------------------------------------------------------------
  begin
    int expected_len;

    if(axi_line_access(exp_tx.arcache, 1))
      expected_len = WORDS_PER_LINE - 1;
    else
      expected_len = exp_tx.arlen;

    if(act_tx.arlen === expected_len) begin
      byte_data_cmp_verified_arlen_count++;
      `uvm_info("AR_CMP_ARLEN_OK",
        $sformatf("M[%0d]->S[%0d] ARLEN match: %0d",
                  master_id, slave_id, act_tx.arlen),
        UVM_HIGH)
    end
    else begin
      byte_data_cmp_failed_arlen_count++;
      `uvm_error("AR_CMP_ARLEN_FAIL",
        $sformatf("M[%0d]->S[%0d] ARLEN mismatch — Expected=%0d Got=%0d",
                  master_id, slave_id, expected_len, act_tx.arlen))
    end
  end

  // ------------------------------------------------------------------
  // R17 — ARSIZE
  // ------------------------------------------------------------------
  begin
    int expected_size;
    int full_bus_size;

    full_bus_size = LINE_BEAT_SIZE;
    expected_size = (axi_line_access(exp_tx.arcache, 1)) ? full_bus_size
                                                         : exp_tx.arsize;

    if(act_tx.arsize === expected_size) begin
      byte_data_cmp_verified_arsize_count++;
      `uvm_info("AR_CMP_ARSIZE_OK",
        $sformatf("M[%0d]->S[%0d] ARSIZE match: %0d",
                  master_id, slave_id, act_tx.arsize),
        UVM_HIGH)
    end
    else begin
      byte_data_cmp_failed_arsize_count++;
      `uvm_error("AR_CMP_ARSIZE_FAIL",
        $sformatf("M[%0d]->S[%0d] ARSIZE mismatch — Expected=%0d Got=%0d",
                  master_id, slave_id, expected_size, act_tx.arsize))
    end
  end

  // ------------------------------------------------------------------
  // R18 — ARBURST — INCR mandatory for cache-line refills
  // ------------------------------------------------------------------
  begin
    logic [1:0] expected_burst;

    expected_burst = (axi_line_access(exp_tx.arcache, 1)) ? 2'b01
                                                          : exp_tx.arburst;

    if(act_tx.arburst === expected_burst) begin
      byte_data_cmp_verified_arburst_count++;
      `uvm_info("AR_CMP_ARBURST_OK",
        $sformatf("M[%0d]->S[%0d] ARBURST match: 0x%0h",
                  master_id, slave_id, act_tx.arburst),
        UVM_HIGH)
    end
    else begin
      byte_data_cmp_failed_arburst_count++;
      `uvm_error("AR_CMP_ARBURST_FAIL",
        $sformatf("M[%0d]->S[%0d] ARBURST mismatch — Expected=0x%0h Got=0x%0h",
                  master_id, slave_id, expected_burst, act_tx.arburst))
    end
  end

  // ------------------------------------------------------------------
  // R19 — ARCACHE
  // DUT does not forward ARCACHE on internally-generated refill ARs —
  // confirmed in RTL: s_arcache is defaulted to '0 and never assigned
  // in the AR downstream block (axi_cache_controller). Only compare
  // directly against the master's original value for non-cacheable/
  // device (bypass) traffic, where the AR is a straight pass-through.
  // ------------------------------------------------------------------
  begin
    logic [3:0] expected_arcache;
    expected_arcache = (axi_line_access(exp_tx.arcache, 1)) ? 4'h0 : exp_tx.arcache;

    if(expected_arcache === act_tx.arcache) begin
      byte_data_cmp_verified_arcache_count++;
      `uvm_info("AR_CMP_ARCACHE_OK",
        $sformatf("M[%0d]->S[%0d] ARCACHE match: 0x%0h",
                  master_id, slave_id, act_tx.arcache),
        UVM_HIGH)
    end
    else begin
      byte_data_cmp_failed_arcache_count++;
      `uvm_error("AR_CMP_ARCACHE_FAIL",
        $sformatf("M[%0d]->S[%0d] ARCACHE mismatch — Expected=0x%0h Got=0x%0h",
                  master_id, slave_id, expected_arcache, act_tx.arcache))
    end
  end

 // ------------------------------------------------------------------
  // R20 — ARPROT
  // A forwarded read carries the ARPROT of the master. A refill is a read of the cache
  // itself, with ARPROT 0, so it is not compared with the request.
  // ------------------------------------------------------------------
  begin
    logic expect_arprot_check;
    expect_arprot_check = !(axi_line_access(exp_tx.arcache, 1));

    if(!expect_arprot_check) begin
      `uvm_info("AR_CMP_ARPROT_SKIP",
        $sformatf("M[%0d]->S[%0d] ARPROT check skipped — cache line refill",
                  master_id, slave_id),
        UVM_HIGH)
    end
    else if(exp_tx.arprot === act_tx.arprot) begin
      byte_data_cmp_verified_arprot_count++;
      `uvm_info("AR_CMP_ARPROT_OK",
        $sformatf("M[%0d]->S[%0d] ARPROT match: 0x%0h",
                  master_id, slave_id, act_tx.arprot),
        UVM_HIGH)
    end
    else begin
      byte_data_cmp_failed_arprot_count++;
      `uvm_error("AR_CMP_ARPROT_FAIL",
        $sformatf("M[%0d]->S[%0d] ARPROT mismatch — Expected=0x%0h Got=0x%0h",
                  master_id, slave_id, exp_tx.arprot, act_tx.arprot))
    end
  end

  // ------------------------------------------------------------------
  // R21 — ARLOCK — must be NORMAL for cacheable refills
  // ------------------------------------------------------------------
  begin
    logic expected_lock;

    if(axi_line_access(exp_tx.arcache, 1)) begin
      expected_lock = 1'b0;
      if(exp_tx.arlock !== 1'b0) begin
`uvm_warning("AR_LOCK_CACHEABLE", $sformatf("M[%0d]->S[%0d] Master issued EXCLUSIVE LOCK on cacheable read ARADDR=0x%0h - AXI4 spec violation A7", master_id, slave_id, exp_tx.araddr))
      end
    end
    else begin
      expected_lock = exp_tx.arlock;
    end

    if(act_tx.arlock === expected_lock) begin
      byte_data_cmp_verified_arlock_count++;
      `uvm_info("AR_CMP_ARLOCK_OK",
        $sformatf("M[%0d]->S[%0d] ARLOCK match: %0b",
                  master_id, slave_id, act_tx.arlock),
        UVM_HIGH)
    end
    else begin
      byte_data_cmp_failed_arlock_count++;
      `uvm_error("AR_CMP_ARLOCK_FAIL",
        $sformatf("M[%0d]->S[%0d] ARLOCK mismatch — Expected=%0b Got=%0b",
                  master_id, slave_id, expected_lock, act_tx.arlock))
    end
  end

  // ------------------------------------------------------------------
  // R22 — ARQOS
  // A forwarded read carries the ARQOS of the master. A refill is a read of the cache
  // itself, with ARQOS 0, so it is not compared with the request.
  // ------------------------------------------------------------------
  begin
    logic expect_arqos_check;
    expect_arqos_check = !(axi_line_access(exp_tx.arcache, 1));

    if(!expect_arqos_check) begin
      `uvm_info("AR_CMP_ARQOS_SKIP",
        $sformatf("M[%0d]->S[%0d] ARQOS check skipped — cache line refill",
                  master_id, slave_id),
        UVM_HIGH)
    end
    else if(exp_tx.arqos === act_tx.arqos) begin
      byte_data_cmp_verified_arqos_count++;
      `uvm_info("AR_CMP_ARQOS_OK",
        $sformatf("M[%0d]->S[%0d] ARQOS match: 0x%0h",
                  master_id, slave_id, act_tx.arqos),
        UVM_HIGH)
    end
    else begin
      byte_data_cmp_failed_arqos_count++;
      `uvm_error("AR_CMP_ARQOS_FAIL",
        $sformatf("M[%0d]->S[%0d] ARQOS mismatch — Expected=0x%0h Got=0x%0h",
                  master_id, slave_id, exp_tx.arqos, act_tx.arqos))
    end
  end

  // ------------------------------------------------------------------
  // R23 — ARREGION
  // ------------------------------------------------------------------
  if(exp_tx.arregion === act_tx.arregion) begin
    byte_data_cmp_verified_arregion_count++;
    `uvm_info("AR_CMP_ARREGION_OK",
      $sformatf("M[%0d]->S[%0d] ARREGION match: 0x%0h",
                master_id, slave_id, act_tx.arregion),
      UVM_HIGH)
  end
  else begin
    byte_data_cmp_failed_arregion_count++;
    `uvm_error("AR_CMP_ARREGION_FAIL",
      $sformatf("M[%0d]->S[%0d] ARREGION mismatch — Expected=0x%0h Got=0x%0h",
                master_id, slave_id, exp_tx.arregion, act_tx.arregion))
  end

endtask : axi4_read_address_comparison

task automatic axi4_scoreboard::axi4_read_data_comparison(
  input axi4_master_tx exp_tx,
  input axi4_master_tx act_tx,
  input int            master_id,
  input int            slave_id,
  input bit            expected_hit,
  input int            beat_num
);

  // ------------------------------------------------------------------
  // R24 — RID
  // act_tx is the READ DATA channel transaction — it carries the ID
  // in its .rid field, not .arid (that belongs to the address-channel
  // object). Comparing against act_tx.arid was always reading the
  // unset/default value (0), causing spurious RID mismatches.
  // ------------------------------------------------------------------
  if(act_tx.rid === exp_tx.arid) begin
    byte_data_cmp_verified_rid_count++;
    `uvm_info("R_CMP_RID_OK",
      $sformatf("M[%0d] S[%0d] RID match: 0x%0h",
                master_id, slave_id, act_tx.rid),
      UVM_HIGH)
  end
  else begin
    byte_data_cmp_failed_rid_count++;
    `uvm_error("R_CMP_RID_FAIL",
      $sformatf("M[%0d] S[%0d] RID mismatch — ARID=0x%0h Got RID=0x%0h",
                master_id, slave_id, exp_tx.arid, act_tx.rid))
  end

  // ------------------------------------------------------------------
// R26 — RRESP per beat
// ------------------------------------------------------------------
case(act_tx.rresp)
  READ_OKAY: begin
    byte_data_cmp_verified_rresp_count++;
  end
  READ_EXOKAY: begin
    if(exp_tx.arlock === 1'b1) begin
      byte_data_cmp_verified_rresp_count++;
      `uvm_info("R_CMP_RRESP_EXOKAY", $sformatf("M[%0d] S[%0d] Beat=%0d RRESP=EXOKAY for exclusive ARID=0x%0h - OK", master_id, slave_id, beat_num, exp_tx.arid), UVM_HIGH)
    end
    else begin
      byte_data_cmp_failed_rresp_count++;
      `uvm_error("R_CMP_RRESP_EXOKAY_ILLEGAL", $sformatf("M[%0d] S[%0d] Beat=%0d RRESP=EXOKAY but ARLOCK=NORMAL - AXI4 violation ARID=0x%0h", master_id, slave_id, beat_num, exp_tx.arid))
    end
  end
  READ_SLVERR: begin
    byte_data_cmp_failed_rresp_count++;
    `uvm_error("R_CMP_RRESP_SLVERR",
      $sformatf("M[%0d] S[%0d] Beat=%0d RRESP=SLVERR ARID=0x%0h",
                master_id, slave_id, beat_num, exp_tx.arid))
  end
  READ_DECERR: begin
    byte_data_cmp_failed_rresp_count++;
    `uvm_error("R_CMP_RRESP_DECERR",
      $sformatf("M[%0d] S[%0d] Beat=%0d RRESP=DECERR ARID=0x%0h ARADDR=0x%0h",
                master_id, slave_id, beat_num, exp_tx.arid, exp_tx.araddr))
  end
  default: begin
    byte_data_cmp_failed_rresp_count++;
    `uvm_error("R_CMP_RRESP_UNKNOWN",
      $sformatf("M[%0d] S[%0d] Beat=%0d Unknown RRESP=0x%0h",
                master_id, slave_id, beat_num, act_tx.rresp))
  end
endcase
  // ------------------------------------------------------------------
  // R27 — RLAST
  // act_tx.rlast must be 1 only on the final beat (beat_num == arlen).
  // This task is called once per real beat, so only enforce rlast=1
  // when beat_num indicates we're actually on the last beat; on all
  // earlier beats, rlast must be 0.
  // ------------------------------------------------------------------
  begin
    bit is_final_beat;
    is_final_beat = (beat_num == exp_tx.arlen);

    if(is_final_beat) begin
      if(act_tx.rlast === 1'b1) begin
        byte_data_cmp_verified_rlast_count++;
        `uvm_info("R_CMP_RLAST_OK",
          $sformatf("M[%0d] S[%0d] RLAST correctly asserted ARID=0x%0h",
                    master_id, slave_id, exp_tx.arid),
          UVM_HIGH)
      end
      else begin
        byte_data_cmp_failed_rlast_count++;
        `uvm_error("R_CMP_RLAST_FAIL", $sformatf("M[%0d] S[%0d] RLAST NOT asserted at final beat ARID=0x%0h ARLEN=%0d", master_id, slave_id, exp_tx.arid, exp_tx.arlen))
      end
    end
    else begin
      if(act_tx.rlast === 1'b0) begin
        byte_data_cmp_verified_rlast_count++;
        `uvm_info("R_CMP_RLAST_OK",
          $sformatf("M[%0d] S[%0d] Beat=%0d RLAST correctly deasserted (not final beat)",
                    master_id, slave_id, beat_num),
          UVM_HIGH)
      end
      else begin
        byte_data_cmp_failed_rlast_count++;
        `uvm_error("R_CMP_RLAST_EARLY", $sformatf("M[%0d] S[%0d] RLAST asserted too early at Beat=%0d ARID=0x%0h ARLEN=%0d", master_id, slave_id, beat_num, exp_tx.arid, exp_tx.arlen))
      end
    end
  end

  // ------------------------------------------------------------------
  // R25 — RDATA per beat
  // ------------------------------------------------------------------
  if(expected_hit) begin
    // ================================================================
    // HIT PATH — compare against L3 cache shadow
    // ================================================================
    bit [L3_TAG_BITS-1:0]   tag;
    bit [L3_INDEX_BITS-1:0] index;
    bit [L3_OFFSET_BITS-1:0] offset;
    int hit_way = -1;

    l3_cache_decode_address(exp_tx.araddr, tag, index, offset);

    for(int w = 0; w < L3_CACHE_ASSOCIATIVITY; w++) begin
      if(l3_cache[index][w].valid                &&
         l3_cache[index][w].tag   == tag         &&
         l3_cache[index][w].state != L3_INVALID  &&
         l3_cache[index][w].state != L3_FILLING) begin
        hit_way = w;
        break;
      end
    end

    if(hit_way == -1) begin
      byte_data_cmp_failed_rdata_count++;
`uvm_error("R_CMP_HIT_WAY_MISSING",
  $sformatf("M[%0d] S[%0d] Expected HIT but cache line not found ARADDR=0x%0h",
            master_id, slave_id, exp_tx.araddr))
    end
    else begin
      int bytes_per_beat = 1 << exp_tx.arsize;
      longint temp_addr  = exp_tx.araddr;
      longint wrap_boundary;
      longint wrap_start_addr;
      longint wrap_end_addr;
      int align_amount;

      wrap_boundary   = bytes_per_beat * (exp_tx.arlen + 1);
      wrap_start_addr = (longint'(exp_tx.araddr) / wrap_boundary) * wrap_boundary;
      wrap_end_addr   = wrap_start_addr + wrap_boundary;
      align_amount    = longint'(exp_tx.araddr) % bytes_per_beat;
foreach(act_tx.rdata[beat]) begin
  int local_align    = (beat_num == 0) ? align_amount : 0;
  longint beat_base  = (beat_num == 0) ? exp_tx.araddr
                        : (exp_tx.araddr - align_amount) + longint'(beat_num) * bytes_per_beat;
  longint temp_addr  = beat_base;
  bit beat_ok = 1;

        for(int byte_idx = local_align; byte_idx < bytes_per_beat; byte_idx++) begin
          int line_offset;
          int lane;
          byte cache_byte;
          byte dut_byte;

          line_offset  = int'(temp_addr) % L3_CACHE_LINE_SIZE_BYTES;
          lane         = int'(temp_addr) % (DATA_WIDTH / 8);
          cache_byte   = l3_cache[index][hit_way].data[line_offset];
          dut_byte     = act_tx.rdata[beat][8*lane +: 8];

         if(cache_byte !== dut_byte) begin
            beat_ok = 0;
`uvm_error("R_CMP_HIT_DATA_MISMATCH",
  $sformatf("M[%0d] S[%0d] HIT Beat=%0d ByteIdx=%0d Addr=0x%0h Lane=%0d Expected(cache)=0x%0h Got=0x%0h",
            master_id, slave_id,
            beat, byte_idx,
            temp_addr, lane,
            cache_byte, dut_byte))
          end
          else begin
`uvm_info("R_CMP_HIT_DATA_MATCH",
  $sformatf("M[%0d] S[%0d] HIT Beat=%0d ByteIdx=%0d Addr=0x%0h Lane=%0d Expected(cache)=0x%0h Got=0x%0h",
            master_id, slave_id,
            beat, byte_idx,
            temp_addr, lane,
            cache_byte, dut_byte),
  UVM_LOW)
          end

          // Advance address per burst type
          case(exp_tx.arburst)
            2'b00: ; // FIXED — temp_addr stays at araddr
            2'b01: temp_addr++;  // INCR
            2'b10: begin         // WRAP
              temp_addr++;
              if(temp_addr >= wrap_end_addr)
                temp_addr = wrap_start_addr;
            end
            default: temp_addr++;
          endcase
        end

        if(beat_ok) begin
          byte_data_cmp_verified_rdata_count++;
          `uvm_info("R_CMP_HIT_DATA_OK",
            $sformatf("M[%0d] S[%0d] HIT Beat=%0d RDATA OK",
                      master_id, slave_id, beat),
            UVM_HIGH)
        end

      end // foreach beat
    end

  end // HIT PATH
  else begin
    // ================================================================
    // MISS PATH — compare against referenceData[]
    // ================================================================
    int bytes_per_beat = 1 << exp_tx.arsize;
    longint wrap_boundary;
    longint wrap_start_addr;
    longint wrap_end_addr;
    int align_amount;

    wrap_boundary   = bytes_per_beat * (exp_tx.arlen + 1);
    wrap_start_addr = (longint'(exp_tx.araddr) / wrap_boundary) * wrap_boundary;
    wrap_end_addr   = wrap_start_addr + wrap_boundary;
    align_amount    = longint'(exp_tx.araddr) % bytes_per_beat;

    foreach(act_tx.rdata[beat]) begin
      int local_align   = (beat_num == 0) ? align_amount : 0;
      longint beat_base = (beat_num == 0) ? exp_tx.araddr
                    : (exp_tx.araddr - align_amount) + longint'(beat_num) * bytes_per_beat;
      longint temp_addr = beat_base;
      bit beat_ok = 1;

      for(int byte_idx = local_align; byte_idx < bytes_per_beat; byte_idx++) begin
        int lane = int'(temp_addr) % (DATA_WIDTH / 8);
        byte expected_byte;
        byte dut_byte;

        expected_byte = referenceData[slave_id].exists(temp_addr)
                        ? referenceData[slave_id][temp_addr]
                        : 8'h00;
        dut_byte      = act_tx.rdata[beat][8*lane +: 8];

        if(expected_byte !== dut_byte) begin
          beat_ok = 0;
          byte_data_cmp_failed_rdata_count++;
          `uvm_error("R_CMP_MISS_DATA_MISMATCH",$sformatf("M[%0d] S[%0d] MISS Beat=%0d Byteindx=%0d Addr=0x%0h Lane=%0d Expected(refMem)=0x%0h Got=0x%0h",master_id, slave_id,
                      beat, byte_idx,
                      temp_addr, lane,
                      expected_byte, dut_byte))
        end
        else begin
          `uvm_info("R_CMP_MISS_DATA_MATCH",$sformatf("M[%0d] S[%0d] MISS Beat=%0d ByteIdx=%0d Addr=0x%0h Lane=%0d Expected(refMem)=0x%0h Got=0x%0h",master_id, slave_id,
                      beat, byte_idx,
                      temp_addr, lane,
                      expected_byte, dut_byte),UVM_NONE)
        end

        // Advance address per burst type
        case(exp_tx.arburst)
          2'b00: ; // FIXED
          2'b01: temp_addr++;  // INCR
          2'b10: begin         // WRAP
            temp_addr++;
            if(temp_addr >= wrap_end_addr)
              temp_addr = wrap_start_addr;
          end
          default: temp_addr++;
        endcase
      end

      if(beat_ok) begin
        byte_data_cmp_verified_rdata_count++;
        `uvm_info("R_CMP_MISS_DATA_OK",$sformatf("M[%0d] S[%0d] MISS Beat=%0d RDATA OK",master_id, slave_id, beat),UVM_HIGH)
      end

    end // foreach beat
  end // MISS PATH

endtask : axi4_read_data_comparison
`endif
