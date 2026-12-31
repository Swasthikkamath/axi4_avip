`ifndef AXI4_L3_CACHE_SCOREBOARD_INCLUDED_
`define AXI4_L3_CACHE_SCOREBOARD_INCLUDED_

//--------------------------------------------------------------------------------------------
// Class: axi4_fabric_line
// One cache line that a burst needs. tx is the part of the burst in this line, with the
// address, length, size and write data that a forwarded request has at the slave
//--------------------------------------------------------------------------------------------
class axi4_fabric_line;
  bit [ADDRESS_WIDTH-1:0] addr;            // start of the line
  axi4_master_tx          tx;
  bit                     refilled;        // the slave was asked for the whole line
  bit                     forwarded;       // the slave got this part as the master sent it
  bit                     maybe_forwarded; // the slave got a write that can be this one or a write back
  bit                     forward_done;    // the slave accepted the forwarded write
  bit                     shared_read;     // a slave read can be for this line or for another burst
  int                     pending;         // slave requests for this line without the last response
  bit                     evicted;         // a write back made room for this line
  bit                     exact;           // only one result was possible for the lookup
  bit [1:0]               resp;            // response of the slave, OKAY without slave access
endclass : axi4_fabric_line

//--------------------------------------------------------------------------------------------
// Class: axi4_fabric_write_byte
// Value that a write gives to one byte. done stays 0 until an OKAY response
//--------------------------------------------------------------------------------------------
class axi4_fabric_write_byte;
  bit [7:0] value;
  time      start;
  time      done;
endclass : axi4_fabric_write_byte

//--------------------------------------------------------------------------------------------
// Class: axi4_fabric_burst
// Burst of a master, from its address handshake to its last response
//--------------------------------------------------------------------------------------------
class axi4_fabric_burst;
  axi4_master_tx         tx;
  bit                    is_write;
  int                    master;
  int                    slave;
  int                    id;
  time                   start;
  int                    beats;            // data beats seen at the master
  bit                    data_done;        // last write data beat seen
  axi4_fabric_line       lines[$];
  axi4_fabric_write_byte bytes[$];
endclass : axi4_fabric_burst

//--------------------------------------------------------------------------------------------
// Class: axi4_fabric_line_state
// What the packets prove about one line of the cache
//--------------------------------------------------------------------------------------------
class axi4_fabric_line_state;
  bit  maybe;                              // can be in the cache
  bit  sure;                               // is in the cache
  bit  dirty;                              // is in the cache and newer than the slave
  bit  maybe_dirty;
  time gone_time;                          // left the cache
  time held_time;                          // last time its way could not be used
  time fill_time;
  time wb_time;
endclass : axi4_fabric_line_state

//--------------------------------------------------------------------------------------------
// Class: axi4_scoreboard
// Scoreboard of the interconnect fabric. It uses only the packets of the master and slave
// monitors and the address map, no signal inside the fabric.
//
//  Routing     : a request at a slave must have an address of that slave, and must belong to
//                an open request of the master in its ID
//  Arbitration : a master that was waiting must not be passed by a master with a lower QoS,
//                or with the same QoS and a later round robin turn
//  Cache       : a line that is read from the slave is a miss, a line that is not is a hit.
//                A miss is wrong when the line has to be in the cache, a hit is wrong when it
//                cannot be. Which clean line a full set drops is not visible at the slave, so
//                those lines become "maybe" and either result is accepted until a packet shows
//                more. LINE_SUMMARY tells how many results were exact
//  Data        : a read returns the last completed write, or a write that overlaps it
//--------------------------------------------------------------------------------------------
class axi4_scoreboard extends uvm_scoreboard;
  `uvm_component_utils(axi4_scoreboard)

  localparam int LINE_BYTES      = FABRIC_CACHE_LINE_BYTES;
  localparam int AXI_DATA_BYTES  = DATA_WIDTH / 8;
  // Beats of a whole line at the slave. On a bus wider than a line it is one beat, that
  // uses only the lanes of the line
  localparam int LINE_BEAT_BYTES = FABRIC_CACHE_DATA_WIDTH / 8;
  localparam int LINE_BEAT_SIZE  = $clog2(LINE_BEAT_BYTES);
  localparam int WORDS_PER_LINE  = LINE_BYTES / LINE_BEAT_BYTES;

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

  // Address handshake at a slave port of the fabric, in order
  typedef struct {
    time t;
    time decided;                          // the fabric chose this master at this time or later
    int  master;
    int  qos;
    int  last_master;                      // granted before this one, -1 for none
  } grant_s;

  // Request that a slave works on
  typedef enum {SLAVE_IDLE, SLAVE_REFILL, SLAVE_FORWARD, SLAVE_WRITE_BACK, SLAVE_UNKNOWN} slave_request_e;
  typedef struct {
    slave_request_e         kind;
    axi4_fabric_burst       burst;
    axi4_fabric_line        line;
    bit [ADDRESS_WIDTH-1:0] addr;
    int                     ext_id;
    int                     len;
    int                     beats;
    time                    since;         // oldest request that can have caused it
    bit                     ambiguous;     // write back or forwarded write
  } slave_request_s;

  //-------------------------------------------------------
  // Open bursts
  //-------------------------------------------------------
  axi4_fabric_burst open_bursts[$];
  axi4_fabric_burst wr_resp_order[int][int][$];    // [master][id], oldest first
  axi4_fabric_burst rd_resp_order[int][int][$];
  axi4_fabric_burst wr_data_order[int][$];         // [master], write data not complete

  slave_request_s   slave_rd[NO_OF_SLAVES];
  slave_request_s   slave_wr[NO_OF_SLAVES];
  axi4_slave_tx     forward_wdata[NO_OF_SLAVES];

  //-------------------------------------------------------
  // Cache lines and memory
  //-------------------------------------------------------
  axi4_fabric_line_state  line_state[bit [ADDRESS_WIDTH-1:0]];
  bit [ADDRESS_WIDTH-1:0] set_lines[int][$];       // lines of a set that were ever used
  time                    set_change_time[int];
  axi4_fabric_write_byte  memory[bit [ADDRESS_WIDTH-1:0]][$];

  //-------------------------------------------------------
  // Arbitration
  //-------------------------------------------------------
  grant_s wr_grants[NO_OF_SLAVES][$];
  grant_s rd_grants[NO_OF_SLAVES][$];
  time    wr_done_time[NO_OF_SLAVES];      // last response of the previous burst
  time    rd_done_time[NO_OF_SLAVES];
  int     rr_write_violations;
  int     rr_read_violations;
  int     rr_write_grants;
  int     rr_read_grants;

  //-------------------------------------------------------
  // Statistics
  //-------------------------------------------------------
  int l3_total_read_hits;
  int l3_total_read_misses;
  int l3_total_write_hits;
  int l3_total_write_misses;
  int l3_writebacks_to_memory;
  int l3_writeback_errors;
  int lines_exact;                         // results that could only be hit or only be miss
  int lines_either;                        // results where both were possible
  int line_multi_bursts;                   // bursts that needed more than one line
  int routes_checked;
  int route_errors;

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

  int axi4_master_tx_awaddr_count[NO_OF_MASTERS];
  int axi4_master_tx_wdata_count[NO_OF_MASTERS];
  int axi4_master_tx_bresp_count[NO_OF_MASTERS];
  int axi4_master_tx_araddr_count[NO_OF_MASTERS];
  int axi4_master_tx_rdata_count[NO_OF_MASTERS];
  int axi4_slave_tx_awaddr_count[NO_OF_SLAVES];
  int axi4_slave_tx_wdata_count[NO_OF_SLAVES];
  int axi4_slave_tx_bresp_count[NO_OF_SLAVES];
  int axi4_slave_tx_araddr_count[NO_OF_SLAVES];
  int axi4_slave_tx_rdata_count[NO_OF_SLAVES];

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

  bit [ADDRESS_WIDTH-1:0] SLAVE_START_ADDR[];
  bit [ADDRESS_WIDTH-1:0] SLAVE_END_ADDR[];

  axi4_env_config         axi4_env_cfg_h;
  axi4_slave_agent_config axi4_slave_agent_cfg_h[];

  //-------------------------------------------------------
  // Externally defined Tasks and Functions
  //-------------------------------------------------------
  extern function new(string name = "axi4_scoreboard", uvm_component parent = null);
  extern virtual function void build_phase(uvm_phase phase);
  extern virtual task run_phase(uvm_phase phase);
  extern virtual function void check_phase(uvm_phase phase);
  extern virtual function void report_phase(uvm_phase phase);

  // One task per channel of the masters and slaves
  extern virtual task master_address(int m, axi4_master_tx tx, bit is_write);
  extern virtual task master_write_data(int m, axi4_master_tx tx);
  extern virtual task master_write_response(int m, axi4_master_tx tx);
  extern virtual task master_read_data(int m, axi4_master_tx tx);
  extern virtual task slave_write_address(int s, axi4_slave_tx tx);
  extern virtual task slave_write_data(int s, axi4_slave_tx tx);
  extern virtual task slave_write_response(int s, axi4_slave_tx tx);
  extern virtual task slave_read_address(int s, axi4_slave_tx tx);
  extern virtual task slave_read_data(int s, axi4_slave_tx tx);

  // Address map, attributes and beats
  extern virtual function int get_slave_index(logic[ADDRESS_WIDTH-1:0] addr);
  extern virtual function void check_route(string channel, int s_idx, bit [ADDRESS_WIDTH-1:0] addr, int ext_id);
  extern virtual function axi_cache_policy_s axi_decode_cache_policy(bit [3:0] axcache, bit is_read);
  extern virtual function bit axi_line_access(bit [3:0] axcache, bit is_read);
  extern virtual function axi_cache_policy_s burst_policy(axi4_fabric_burst burst);
  extern virtual function bit allocates(axi4_fabric_burst burst);
  extern virtual function bit [ADDRESS_WIDTH-1:0] get_line_base_addr(bit [ADDRESS_WIDTH-1:0] addr);
  extern virtual function int get_set(bit [ADDRESS_WIDTH-1:0] addr);
  extern virtual function bit [ADDRESS_WIDTH-1:0] beat_addr(bit [ADDRESS_WIDTH-1:0] addr, int len, int size, int burst_type, int beat);
  extern virtual function bit [1:0] merge_resp(bit [1:0] a, bit [1:0] b);

  // Bursts and their lines
  extern virtual function void split_burst(axi4_fabric_burst burst);
  extern virtual function axi4_fabric_line find_line(axi4_fabric_burst burst, bit [ADDRESS_WIDTH-1:0] addr);
  extern virtual function void close_burst(axi4_fabric_burst burst);
  extern virtual function void finish_line(axi4_fabric_burst burst, axi4_fabric_line line);

  // Cache lines
  extern virtual function axi4_fabric_line_state get_state(bit [ADDRESS_WIDTH-1:0] line_addr);
  extern virtual function void line_gone(bit [ADDRESS_WIDTH-1:0] line_addr);
  extern virtual function void settle_set(int set);
  extern virtual function bit open_write_back_write(bit [ADDRESS_WIDTH-1:0] line_addr);
  extern virtual function void check_missed(axi4_fabric_burst burst, axi4_fabric_line line);
  extern virtual function void start_refill(axi4_fabric_burst burst, axi4_fabric_line line);

  // Data
  extern virtual function void write_byte(axi4_fabric_burst burst, bit [ADDRESS_WIDTH-1:0] addr, bit [7:0] value);
  extern virtual function bit byte_is_legal(bit [ADDRESS_WIDTH-1:0] addr, bit [7:0] value, time since);

  // Arbitration
  extern virtual function void check_arbitration(int s, int m, bit is_write, int qos, time waiting_since);

  // Fields of a forwarded request or a refill, compared with the request of the master
  extern virtual task axi4_write_address_comparison(input axi4_master_tx exp_tx, input axi4_slave_tx act_tx, input int master_id, input int slave_id);
  extern virtual task axi4_write_data_comparison(input axi4_master_tx exp_tx, input axi4_slave_tx act_tx, input int master_id, input int slave_id);
  extern virtual task axi4_write_response_comparison(input axi4_master_tx exp_tx, input axi4_slave_tx act_tx, input int master_id, input int slave_id);
  extern virtual task axi4_read_address_comparison(input axi4_master_tx exp_tx, input axi4_slave_tx act_tx, input int master_id, input int slave_id);

endclass : axi4_scoreboard

//--------------------------------------------------------------------------------------------
// Construct: new
//--------------------------------------------------------------------------------------------
function axi4_scoreboard::new(string name = "axi4_scoreboard", uvm_component parent = null);
  super.new(name, parent);
endfunction : new

//--------------------------------------------------------------------------------------------
// Function: build_phase
//--------------------------------------------------------------------------------------------
function void axi4_scoreboard::build_phase(uvm_phase phase);
  super.build_phase(phase);

  axi4_master_read_address_analysis_fifo = new[NO_OF_MASTERS];
  axi4_master_read_data_analysis_fifo = new[NO_OF_MASTERS];
  axi4_master_write_address_analysis_fifo = new[NO_OF_MASTERS];
  axi4_master_write_data_analysis_fifo = new[NO_OF_MASTERS];
  axi4_master_write_response_analysis_fifo = new[NO_OF_MASTERS];
  axi4_slave_read_address_analysis_fifo = new[NO_OF_SLAVES];
  axi4_slave_read_data_analysis_fifo = new[NO_OF_SLAVES];
  axi4_slave_write_address_analysis_fifo = new[NO_OF_SLAVES];
  axi4_slave_write_data_analysis_fifo = new[NO_OF_SLAVES];
  axi4_slave_write_response_analysis_fifo = new[NO_OF_SLAVES];
  axi4_slave_agent_cfg_h = new[NO_OF_SLAVES];
  SLAVE_START_ADDR       = new[NO_OF_SLAVES];
  SLAVE_END_ADDR         = new[NO_OF_SLAVES];

  for(int i = 0; i < NO_OF_MASTERS; i++) begin
    axi4_master_read_address_analysis_fifo[i] = new($sformatf("axi4_master_read_address_analysis_fifo[%0d]", i), this);
    axi4_master_read_data_analysis_fifo[i] = new($sformatf("axi4_master_read_data_analysis_fifo[%0d]", i), this);
    axi4_master_write_address_analysis_fifo[i] = new($sformatf("axi4_master_write_address_analysis_fifo[%0d]", i), this);
    axi4_master_write_data_analysis_fifo[i] = new($sformatf("axi4_master_write_data_analysis_fifo[%0d]", i), this);
    axi4_master_write_response_analysis_fifo[i] = new($sformatf("axi4_master_write_response_analysis_fifo[%0d]", i), this);
  end
  for(int i = 0; i < NO_OF_SLAVES; i++) begin
    axi4_slave_read_address_analysis_fifo[i] = new($sformatf("axi4_slave_read_address_analysis_fifo[%0d]", i), this);
    axi4_slave_read_data_analysis_fifo[i] = new($sformatf("axi4_slave_read_data_analysis_fifo[%0d]", i), this);
    axi4_slave_write_address_analysis_fifo[i] = new($sformatf("axi4_slave_write_address_analysis_fifo[%0d]", i), this);
    axi4_slave_write_data_analysis_fifo[i] = new($sformatf("axi4_slave_write_data_analysis_fifo[%0d]", i), this);
    axi4_slave_write_response_analysis_fifo[i] = new($sformatf("axi4_slave_write_response_analysis_fifo[%0d]", i), this);

    if(!uvm_config_db#(axi4_slave_agent_config)::get(this, "", $sformatf("axi4_slave_agent_config[%0d]", i), axi4_slave_agent_cfg_h[i])) begin
      `uvm_fatal("FATAL_SA_AGENT_CONFIG", $sformatf("Couldn't get axi4_slave_agent_config[%0d] from config_db", i))
    end
    SLAVE_START_ADDR[i] = axi4_slave_agent_cfg_h[i].min_address;
    SLAVE_END_ADDR[i]   = axi4_slave_agent_cfg_h[i].max_address;
  end
endfunction : build_phase

//--------------------------------------------------------------------------------------------
// Task: run_phase
// One thread per channel. The fabric has a register between a request and everything that it
// causes, so what a packet depends on was always seen at an earlier clock
//--------------------------------------------------------------------------------------------
task axi4_scoreboard::run_phase(uvm_phase phase);
  for(int i = 0; i < NO_OF_MASTERS; i++) begin
    automatic int k = i;
    fork
      forever begin
        axi4_master_tx tx;
        axi4_master_write_address_analysis_fifo[k].get(tx);
        master_address(k, tx, 1);
      end
      forever begin
        axi4_master_tx tx;
        axi4_master_write_data_analysis_fifo[k].get(tx);
        master_write_data(k, tx);
      end
      forever begin
        axi4_master_tx tx;
        axi4_master_write_response_analysis_fifo[k].get(tx);
        master_write_response(k, tx);
      end
      forever begin
        axi4_master_tx tx;
        axi4_master_read_address_analysis_fifo[k].get(tx);
        master_address(k, tx, 0);
      end
      forever begin
        axi4_master_tx tx;
        axi4_master_read_data_analysis_fifo[k].get(tx);
        master_read_data(k, tx);
      end
    join_none
  end
  for(int i = 0; i < NO_OF_SLAVES; i++) begin
    automatic int k = i;
    fork
      forever begin
        axi4_slave_tx tx;
        axi4_slave_write_address_analysis_fifo[k].get(tx);
        slave_write_address(k, tx);
      end
      forever begin
        axi4_slave_tx tx;
        axi4_slave_write_data_analysis_fifo[k].get(tx);
        slave_write_data(k, tx);
      end
      forever begin
        axi4_slave_tx tx;
        axi4_slave_write_response_analysis_fifo[k].get(tx);
        slave_write_response(k, tx);
      end
      forever begin
        axi4_slave_tx tx;
        axi4_slave_read_address_analysis_fifo[k].get(tx);
        slave_read_address(k, tx);
      end
      forever begin
        axi4_slave_tx tx;
        axi4_slave_read_data_analysis_fifo[k].get(tx);
        slave_read_data(k, tx);
      end
    join_none
  end
endtask : run_phase

//--------------------------------------------------------------------------------------------
// ADDRESS MAP, ATTRIBUTES AND BEATS
//--------------------------------------------------------------------------------------------

//--------------------------------------------------------------------------------------------
// Function: get_slave_index
// Slave that owns the address, -1 for none
//--------------------------------------------------------------------------------------------
function int axi4_scoreboard::get_slave_index(logic[ADDRESS_WIDTH-1:0] addr);
  for(int i = 0; i < NO_OF_SLAVES; i++) begin
    if(addr >= SLAVE_START_ADDR[i] && addr <= SLAVE_END_ADDR[i]) begin
      return i;
    end
  end
  return -1;
endfunction : get_slave_index

//--------------------------------------------------------------------------------------------
// Function: check_route
// The slave monitor that saw the request has to be the one of the slave that owns the address
//--------------------------------------------------------------------------------------------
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

//--------------------------------------------------------------------------------------------
// Function: axi_decode_cache_policy
// AxCACHE. The reserved values, cacheable but not modifiable, are handled like non cacheable
//--------------------------------------------------------------------------------------------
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

//--------------------------------------------------------------------------------------------
// Function: axi_line_access
// 1 when the slave gets a whole line instead of the request of the master
//--------------------------------------------------------------------------------------------
function bit axi4_scoreboard::axi_line_access(bit [3:0] axcache, bit is_read);
  axi_cache_policy_s policy;
  policy = axi_decode_cache_policy(axcache, is_read);
  if(is_read)
    return policy.cacheable && policy.read_allocate;
  return policy.write_back && policy.write_allocate;
endfunction : axi_line_access

//--------------------------------------------------------------------------------------------
// Function: burst_policy
//--------------------------------------------------------------------------------------------
function axi4_scoreboard::axi_cache_policy_s axi4_scoreboard::burst_policy(axi4_fabric_burst burst);
  return burst.is_write ? axi_decode_cache_policy(burst.tx.awcache, 0) : axi_decode_cache_policy(burst.tx.arcache, 1);
endfunction : burst_policy

//--------------------------------------------------------------------------------------------
// Function: allocates
// 1 when a miss of this burst brings the line into the cache
//--------------------------------------------------------------------------------------------
function bit axi4_scoreboard::allocates(axi4_fabric_burst burst);
  axi_cache_policy_s policy;
  policy = burst_policy(burst);
  return policy.cacheable && (burst.is_write ? policy.write_allocate : policy.read_allocate);
endfunction : allocates

//--------------------------------------------------------------------------------------------
// Function: get_line_base_addr
//--------------------------------------------------------------------------------------------
function bit [ADDRESS_WIDTH-1:0] axi4_scoreboard::get_line_base_addr(bit [ADDRESS_WIDTH-1:0] addr);
  return addr - addr % LINE_BYTES;
endfunction : get_line_base_addr

//--------------------------------------------------------------------------------------------
// Function: get_set
//--------------------------------------------------------------------------------------------
function int axi4_scoreboard::get_set(bit [ADDRESS_WIDTH-1:0] addr);
  return int'((addr / LINE_BYTES) % FABRIC_CACHE_SETS);
endfunction : get_set

//--------------------------------------------------------------------------------------------
// Function: beat_addr
// Address of a beat. Only the first beat can be unaligned
//--------------------------------------------------------------------------------------------
function bit [ADDRESS_WIDTH-1:0] axi4_scoreboard::beat_addr(bit [ADDRESS_WIDTH-1:0] addr, int len, int size, int burst_type, int beat);
  bit [ADDRESS_WIDTH-1:0] next_addr;
  bit [ADDRESS_WIDTH-1:0] wrap_bytes;
  if(beat == 0 || burst_type == 0)
    return addr;
  next_addr = ((addr >> size) + beat) << size;
  if(burst_type == 2) begin
    wrap_bytes = (len + 1) << size;
    next_addr  = addr - addr % wrap_bytes + next_addr % wrap_bytes;
  end
  return next_addr;
endfunction : beat_addr

//--------------------------------------------------------------------------------------------
// Function: merge_resp
// One response for several : an error wins, EXOKAY only when every one is EXOKAY
//--------------------------------------------------------------------------------------------
function bit [1:0] axi4_scoreboard::merge_resp(bit [1:0] a, bit [1:0] b);
  if(a[1] || b[1])
    return (a > b) ? a : b;
  return a & b;
endfunction : merge_resp

//--------------------------------------------------------------------------------------------
// BURSTS AND THEIR LINES
//--------------------------------------------------------------------------------------------

//--------------------------------------------------------------------------------------------
// Function: split_burst
// Lists the lines that a burst touches. Each one needs its own lookup in the cache. At 1024
// bits one beat already needs two lines. FIXED and WRAP are not supported by the fabric
//--------------------------------------------------------------------------------------------
function void axi4_scoreboard::split_burst(axi4_fabric_burst burst);
  bit [ADDRESS_WIDTH-1:0] addr;
  longint                 end_addr;        // first byte after the burst
  longint                 line_end;
  int                     size, len, burst_type, part_size, parts;
  axi4_fabric_line        line;
  axi_cache_policy_s      policy;

  addr       = burst.is_write ? burst.tx.awaddr        : burst.tx.araddr;
  size       = burst.is_write ? int'(burst.tx.awsize)  : int'(burst.tx.arsize);
  len        = burst.is_write ? int'(burst.tx.awlen)   : int'(burst.tx.arlen);
  burst_type = burst.is_write ? int'(burst.tx.awburst) : int'(burst.tx.arburst);
  part_size  = (size > LINE_BEAT_SIZE) ? LINE_BEAT_SIZE : size;
  end_addr   = (longint'(addr >> size) + len + 1) << size;
  policy     = burst_policy(burst);

  while(longint'(addr) < end_addr) begin
    line_end = longint'(get_line_base_addr(addr)) + LINE_BYTES;
    if(line_end > end_addr || burst_type != 1)
      line_end = end_addr;
    parts = int'((line_end >> part_size) - (longint'(addr) >> part_size));

    line      = new();
    line.addr = get_line_base_addr(addr);
    $cast(line.tx, burst.tx.clone());
    if(burst.is_write) begin
      line.tx.awaddr = addr;
      line.tx.awlen  = parts - 1;
      $cast(line.tx.awsize, part_size);
      line.tx.wdata.delete();
      line.tx.wstrb.delete();
    end
    else begin
      line.tx.araddr = addr;
      line.tx.arlen  = parts - 1;
      $cast(line.tx.arsize, part_size);
    end
    burst.lines.push_back(line);

    void'(get_state(line.addr));
    if(burst.is_write && policy.write_back)
      line_state[line.addr].maybe_dirty = 1;

    addr = ADDRESS_WIDTH'(line_end);
    if(line_end > longint'(addr))
      break;                               // end of the address space
  end
  if(burst.lines.size() > 1)
    line_multi_bursts++;
endfunction : split_burst

//--------------------------------------------------------------------------------------------
// Function: find_line
// Line of the burst that holds the address, null for none
//--------------------------------------------------------------------------------------------
function axi4_fabric_line axi4_scoreboard::find_line(axi4_fabric_burst burst, bit [ADDRESS_WIDTH-1:0] addr);
  foreach(burst.lines[i])
    if(burst.lines[i].addr == get_line_base_addr(addr))
      return burst.lines[i];
  return null;
endfunction : find_line

//--------------------------------------------------------------------------------------------
// Function: close_burst
// The last response was seen, so every line has its final result
//--------------------------------------------------------------------------------------------
function void axi4_scoreboard::close_burst(axi4_fabric_burst burst);
  foreach(open_bursts[i])
    if(open_bursts[i] == burst) begin
      open_bursts.delete(i);
      break;
    end
  if(burst.slave != -1) begin
    if(burst.is_write) wr_done_time[burst.slave] = $time;
    else               rd_done_time[burst.slave] = $time;
  end
  foreach(burst.lines[i])
    finish_line(burst, burst.lines[i]);
endfunction : close_burst

//--------------------------------------------------------------------------------------------
// Function: finish_line
// Hit or miss of one line. Without a slave access it was a hit, and then the line has to be in
// the cache at some time between the request and its response
//--------------------------------------------------------------------------------------------
function void axi4_scoreboard::finish_line(axi4_fabric_burst burst, axi4_fabric_line line);
  axi_cache_policy_s     policy;
  axi4_fabric_line_state state;
  bit                    hit;
  bit                    alone;            // no other burst used this set in the meantime
  int                    set;
  string                 what;

  policy = burst_policy(burst);
  state  = get_state(line.addr);
  set    = get_set(line.addr);
  what   = $sformatf("M[%0d] S[%0d] %s ID=0x%0h ADDR=0x%0h line=0x%0h", burst.master, burst.slave, burst.is_write ? "write" : "read",
                     burst.id, burst.is_write ? burst.tx.awaddr : burst.tx.araddr, line.addr);

  if(line.pending != 0)
    `uvm_error("RESPONSE_TOO_EARLY", $sformatf("%s : answered while the slave still works on this line", what))

  // Non cacheable and write through requests always go to the slave
  if(!policy.cacheable || (burst.is_write && policy.write_through)) begin
    if(!line.forwarded && !line.maybe_forwarded)
      `uvm_error("NOT_FORWARDED", $sformatf("%s : answered, but the slave never received it", what))
    if(!policy.cacheable) begin
      state.held_time = $time;
      return;
    end
    // A copy in the cache is not visible here when the write does not allocate. After an
    // error the line is not read
    if(!policy.write_allocate || line.resp != 2'b00)
      return;
  end

  hit = !line.refilled && !(line.forwarded && !policy.write_through);
  if(!line.refilled && line.forwarded && !burst.is_write)
    hit = 0;

  if(hit) begin
    if(!state.maybe && state.gone_time < burst.start)
      `uvm_error("LINE_SKIPPED", $sformatf("%s : not read from the slave, but the line is not in the cache", what))
    line.exact = state.sure && state.fill_time < burst.start;

    alone = !set_change_time.exists(set) || set_change_time[set] < burst.start;
    foreach(open_bursts[i])
      for(int k = 0; k < open_bursts[i].lines.size(); k++)
        if(get_set(open_bursts[i].lines[k].addr) == set)
          alone = 0;
    if(alone && state.maybe) begin
      state.sure = 1;
      settle_set(set);
    end
    if(burst.is_write && policy.write_back) begin
      state.maybe_dirty = 1;
      if(state.sure && state.fill_time < burst.start && state.wb_time < burst.start && state.gone_time < burst.start)
        state.dirty = 1;
    end
  end

  if(line.exact) lines_exact++;
  else           lines_either++;
  if(burst.is_write) begin
    if(hit) l3_total_write_hits++;
    else    l3_total_write_misses++;
  end
  else begin
    if(hit) l3_total_read_hits++;
    else    l3_total_read_misses++;
  end
  `uvm_info("LINE_LOOKUP", $sformatf("%s : %s%s", what, hit ? "HIT" : "MISS", line.exact ? "" : ", both were possible"), UVM_LOW)
endfunction : finish_line

//--------------------------------------------------------------------------------------------
// CACHE LINES
//--------------------------------------------------------------------------------------------

//--------------------------------------------------------------------------------------------
// Function: get_state
//--------------------------------------------------------------------------------------------
function axi4_fabric_line_state axi4_scoreboard::get_state(bit [ADDRESS_WIDTH-1:0] line_addr);
  if(!line_state.exists(line_addr)) begin
    line_state[line_addr] = new();
    set_lines[get_set(line_addr)].push_back(line_addr);
  end
  return line_state[line_addr];
endfunction : get_state

//--------------------------------------------------------------------------------------------
// Function: line_gone
// The line is not in the cache any more
//--------------------------------------------------------------------------------------------
function void axi4_scoreboard::line_gone(bit [ADDRESS_WIDTH-1:0] line_addr);
  axi4_fabric_line_state state;
  state           = get_state(line_addr);
  state.maybe     = 0;
  state.sure      = 0;
  state.dirty     = 0;
  state.gone_time = $time;
  set_change_time[get_set(line_addr)] = $time;
endfunction : line_gone

//--------------------------------------------------------------------------------------------
// Function: settle_set
// When every way of the set has a known line, no other line can be in it
//--------------------------------------------------------------------------------------------
function void axi4_scoreboard::settle_set(int set);
  int                    count;
  axi4_fabric_line_state state;
  for(int i = 0; i < set_lines[set].size(); i++)
    if(line_state[set_lines[set][i]].sure)
      count++;
  if(count < FABRIC_CACHE_WAYS)
    return;
  for(int i = 0; i < set_lines[set].size(); i++) begin
    state = line_state[set_lines[set][i]];
    if(state.maybe && !state.sure) begin
      state.maybe     = 0;
      state.dirty     = 0;
      state.gone_time = $time;
    end
  end
endfunction : settle_set

//--------------------------------------------------------------------------------------------
// Function: open_write_back_write
// 1 when an open write can still make this line dirty
//--------------------------------------------------------------------------------------------
function bit axi4_scoreboard::open_write_back_write(bit [ADDRESS_WIDTH-1:0] line_addr);
  axi_cache_policy_s policy;
  foreach(open_bursts[i]) begin
    policy = burst_policy(open_bursts[i]);
    if(open_bursts[i].is_write && policy.write_back && find_line(open_bursts[i], line_addr) != null)
      return 1;
  end
  return 0;
endfunction : open_write_back_write

//--------------------------------------------------------------------------------------------
// Function: check_missed
// The slave received the request, so the cache did not have the line, or did not use it
//--------------------------------------------------------------------------------------------
function void axi4_scoreboard::check_missed(axi4_fabric_burst burst, axi4_fabric_line line);
  axi_cache_policy_s     policy;
  axi4_fabric_line_state state;
  policy = burst_policy(burst);
  state  = get_state(line.addr);
  if(policy.cacheable) begin
    if(state.sure)
      `uvm_error("NEEDLESS_MISS", $sformatf("M[%0d] S[%0d] line=0x%0h went to the slave, but it is in the cache", burst.master, burst.slave, line.addr))
    line.exact = !state.maybe;
  end
  else if(state.dirty)
    `uvm_error("WRITE_BACK_MISSING", $sformatf("M[%0d] S[%0d] non cacheable request for line=0x%0h reached the slave before the newer data of the cache", burst.master, burst.slave, line.addr))
endfunction : check_missed

//--------------------------------------------------------------------------------------------
// Function: start_refill
// The line takes a way of its set. When the set was full, one of its lines is dropped. A line
// with newer data is written back first, that is visible. A clean line is dropped silently
//--------------------------------------------------------------------------------------------
function void axi4_scoreboard::start_refill(axi4_fabric_burst burst, axi4_fabric_line line);
  bit                     used[bit [ADDRESS_WIDTH-1:0]];
  bit [ADDRESS_WIDTH-1:0] other;
  int                     set;
  axi4_fabric_line_state  state;
  axi_cache_policy_s      policy;

  set = get_set(line.addr);
  if(!line.evicted) begin
    // Every line that can have had a way when this line was looked up
    for(int i = 0; i < set_lines[set].size(); i++) begin
      other = set_lines[set][i];
      state = line_state[other];
      if(other != line.addr && (state.maybe || state.gone_time >= burst.start || state.held_time >= burst.start))
        used[other] = 1;
    end
    foreach(open_bursts[i]) begin
      policy = burst_policy(open_bursts[i]);
      if(allocates(open_bursts[i]) || !policy.cacheable)
        for(int k = 0; k < open_bursts[i].lines.size(); k++)
          if(open_bursts[i].lines[k].addr != line.addr && get_set(open_bursts[i].lines[k].addr) == set)
            used[open_bursts[i].lines[k].addr] = 1;
    end
    if(used.num() >= FABRIC_CACHE_WAYS)
      for(int i = 0; i < set_lines[set].size(); i++) begin
        state = line_state[set_lines[set][i]];
        if(!state.dirty)
          state.sure = 0;
      end
  end

  state             = get_state(line.addr);
  state.maybe       = 1;
  state.sure        = 0;
  state.dirty       = 0;
  state.maybe_dirty = open_write_back_write(line.addr);
  state.fill_time   = $time;
  set_change_time[set] = $time;
  line.refilled     = 1;
endfunction : start_refill

//--------------------------------------------------------------------------------------------
// DATA
//--------------------------------------------------------------------------------------------

//--------------------------------------------------------------------------------------------
// Function: write_byte
// Keeps the value and removes the values that no open request can still return
//--------------------------------------------------------------------------------------------
function void axi4_scoreboard::write_byte(axi4_fabric_burst burst, bit [ADDRESS_WIDTH-1:0] addr, bit [7:0] value);
  axi4_fabric_write_byte entry;
  time                   oldest;
  time                   replaced;
  oldest = $time;
  foreach(open_bursts[i])
    if(open_bursts[i].start < oldest)
      oldest = open_bursts[i].start;
  for(int i = 0; i < memory[addr].size(); i++)
    if(memory[addr][i].done != 0 && memory[addr][i].done < oldest && memory[addr][i].start > replaced)
      replaced = memory[addr][i].start;
  for(int i = memory[addr].size() - 1; i >= 0; i--)
    if(memory[addr][i].done != 0 && memory[addr][i].done < replaced)
      memory[addr].delete(i);

  entry       = new();
  entry.value = value;
  entry.start = $time;
  memory[addr].push_back(entry);
  burst.bytes.push_back(entry);
endfunction : write_byte

//--------------------------------------------------------------------------------------------
// Function: byte_is_legal
// 1 when a request that started at this time can see the value : from the last write that was
// complete before, or from a write that overlaps. A byte that was never written reads as 0
//--------------------------------------------------------------------------------------------
function bit axi4_scoreboard::byte_is_legal(bit [ADDRESS_WIDTH-1:0] addr, bit [7:0] value, time since);
  time replaced;                           // start of the newest write that was complete
  bit  written;
  if(memory.exists(addr))
    for(int i = 0; i < memory[addr].size(); i++)
      if(memory[addr][i].done != 0 && memory[addr][i].done < since) begin
        written = 1;
        if(memory[addr][i].start > replaced)
          replaced = memory[addr][i].start;
      end
  if(!written && value == 8'h00)
    return 1;
  if(memory.exists(addr))
    for(int i = 0; i < memory[addr].size(); i++)
      if(memory[addr][i].value == value && (memory[addr][i].done == 0 || memory[addr][i].done >= replaced))
        return 1;
  return 0;
endfunction : byte_is_legal

//--------------------------------------------------------------------------------------------
// ARBITRATION
//--------------------------------------------------------------------------------------------

//--------------------------------------------------------------------------------------------
// Function: check_arbitration
// Called at the address handshake of a master, with the time since when it was waiting. A
// slave takes one write and one read at a time. The fabric chooses the next master after the
// last response of the burst before, and not before that master asks. Every master that was
// already waiting at that time took part, and must not have had priority over the chosen one.
// A master that asked later, while the chosen one waited for ready, did not take part
//--------------------------------------------------------------------------------------------
function void axi4_scoreboard::check_arbitration(int s, int m, bit is_write, int qos, time waiting_since);
  grant_s grants[$];
  grant_s grant;
  int     turn, winner_turn;

  grants = is_write ? wr_grants[s] : rd_grants[s];
  for(int i = grants.size() - 1; i >= 0 && grants[i].t > waiting_since; i--) begin
    grant       = grants[i];
    if(waiting_since > grant.decided)
      continue;
    turn        = (m            - grant.last_master - 1 + NO_OF_MASTERS) % NO_OF_MASTERS;
    winner_turn = (grant.master - grant.last_master - 1 + NO_OF_MASTERS) % NO_OF_MASTERS;
    if(qos > grant.qos || (qos == grant.qos && turn < winner_turn)) begin
      if(is_write) rr_write_violations++;
      else         rr_read_violations++;
      `uvm_error(is_write ? "RR_WRITE_VIOLATION" : "RR_READ_VIOLATION",
        $sformatf("S[%0d] accepted M[%0d] QoS=%0d at %0t, but M[%0d] QoS=%0d was waiting since %0t and had priority (granted before : M[%0d])",
                  s, grant.master, grant.qos, grant.t, m, qos, waiting_since, grant.last_master))
    end
  end

  grant.t           = $time;
  grant.decided     = is_write ? wr_done_time[s] : rd_done_time[s];
  if(waiting_since > grant.decided)
    grant.decided   = waiting_since;
  grant.master      = m;
  grant.qos         = qos;
  grant.last_master = (grants.size() == 0) ? -1 : grants[$].master;
  if(is_write) begin
    wr_grants[s].push_back(grant);
    rr_write_grants++;
  end
  else begin
    rd_grants[s].push_back(grant);
    rr_read_grants++;
  end
endfunction : check_arbitration

//--------------------------------------------------------------------------------------------
// MASTER CHANNELS
//--------------------------------------------------------------------------------------------

//--------------------------------------------------------------------------------------------
// Task: master_address
//--------------------------------------------------------------------------------------------
task axi4_scoreboard::master_address(int m, axi4_master_tx tx, bit is_write);
  axi4_fabric_burst       burst;
  bit [ADDRESS_WIDTH-1:0] addr;

  if(is_write) axi4_master_tx_awaddr_count[m]++;
  else         axi4_master_tx_araddr_count[m]++;
  addr = is_write ? tx.awaddr : tx.araddr;

  burst          = new();
  burst.tx       = tx;
  burst.is_write = is_write;
  burst.master   = m;
  burst.slave    = get_slave_index(addr);
  burst.id       = is_write ? int'(tx.awid) : int'(tx.arid);
  burst.start    = $time;
  if(burst.slave == -1) begin
    `uvm_error("ADDR_DECODE", $sformatf("M[%0d] %s ADDR=0x%0h doesn't map to any slave", m, is_write ? "write" : "read", addr))
  end
  else begin
    check_arbitration(burst.slave, m, is_write, is_write ? int'(tx.awqos) : int'(tx.arqos), tx.addr_valid_time);
    split_burst(burst);
  end

  // Responses with the same ID come back in address order, write data in address order
  open_bursts.push_back(burst);
  if(is_write) begin
    wr_resp_order[m][burst.id].push_back(burst);
    wr_data_order[m].push_back(burst);
  end
  else
    rd_resp_order[m][burst.id].push_back(burst);
endtask : master_address

//--------------------------------------------------------------------------------------------
// Task: master_write_data
// Checks WLAST, and keeps the data for the lines and for the memory
//--------------------------------------------------------------------------------------------
task axi4_scoreboard::master_write_data(int m, axi4_master_tx tx);
  axi4_fabric_burst       burst;
  axi4_fabric_line        line;
  bit [ADDRESS_WIDTH-1:0] first_addr, end_addr, part_addr, part_end;
  bit [STROBE_WIDTH-1:0]  strobe;
  bit [DATA_WIDTH-1:0]    wdata;
  bit [STROBE_WIDTH-1:0]  wstrb;
  int                     size, part_size;

  axi4_master_tx_wdata_count[m]++;
  // The monitor leaves out the data of a beat with zero data and no strobe
  if(tx.wdata.size() != 0) wdata = tx.wdata[0];
  if(tx.wstrb.size() != 0) wstrb = tx.wstrb[0];
  if(!wr_data_order.exists(m) || wr_data_order[m].size() == 0) begin
    `uvm_error("MSTR_WR_DATA_NO_AW", $sformatf("M[%0d] W beat received but no write is waiting for data. WDATA=0x%0h WLAST=%0b", m, wdata, tx.wlast))
    return;
  end
  burst     = wr_data_order[m][0];
  size      = int'(burst.tx.awsize);
  part_size = (size > LINE_BEAT_SIZE) ? LINE_BEAT_SIZE : size;

  if(burst.beats <= int'(burst.tx.awlen)) begin
    first_addr = beat_addr(burst.tx.awaddr, int'(burst.tx.awlen), size, int'(burst.tx.awburst), burst.beats);
    end_addr   = ((first_addr >> size) + 1) << size;
    part_addr  = first_addr;
    do begin
      part_end = ((part_addr >> part_size) + 1) << part_size;
      strobe   = '0;
      for(int b = 0; b < (1 << part_size); b++) begin
        bit [ADDRESS_WIDTH-1:0] byte_addr;
        int                     lane;
        byte_addr = part_end - (1 << part_size) + b;
        lane      = int'(byte_addr % AXI_DATA_BYTES);
        if(wstrb[lane]) begin
          strobe[lane] = 1'b1;
          write_byte(burst, byte_addr, wdata[8*lane +: 8]);
        end
      end
      line = find_line(burst, part_addr);
      if(line != null) begin
        line.tx.wdata.push_back(wdata);
        line.tx.wstrb.push_back(strobe);
      end
      part_addr = part_end;
    end while(part_addr != end_addr);
  end
  burst.beats++;

  if(tx.wlast) begin
    if(burst.beats != int'(burst.tx.awlen) + 1)
      `uvm_error("MSTR_WLAST_EARLY", $sformatf("M[%0d] S[%0d] AWID=0x%0h WLAST at beat=%0d but AWLEN+1=%0d", m, burst.slave, burst.tx.awid, burst.beats, burst.tx.awlen + 1))
    else
      byte_data_cmp_verified_wlast_count++;
    burst.data_done = 1;
    void'(wr_data_order[m].pop_front());
  end
  else if(burst.beats > int'(burst.tx.awlen))
    `uvm_error("MSTR_WLAST_LATE", $sformatf("M[%0d] S[%0d] AWID=0x%0h beat=%0d exceeded AWLEN=%0d no WLAST", m, burst.slave, burst.tx.awid, burst.beats, burst.tx.awlen))
endtask : master_write_data

//--------------------------------------------------------------------------------------------
// Task: master_write_response
//--------------------------------------------------------------------------------------------
task axi4_scoreboard::master_write_response(int m, axi4_master_tx tx);
  axi4_fabric_burst burst;
  bit [1:0]         expected_resp;
  int               id;

  axi4_master_tx_bresp_count[m]++;
  id = int'(tx.bid);
  if(!wr_resp_order.exists(m) || !wr_resp_order[m].exists(id) || wr_resp_order[m][id].size() == 0) begin
    byte_data_cmp_failed_bid_count++;
    `uvm_error("MSTR_BRESP_NO_SLAVE", $sformatf("M[%0d] BID=0x%0h no write with this ID is open", m, id))
    return;
  end
  byte_data_cmp_verified_bid_count++;
  burst = wr_resp_order[m][id].pop_front();

  if(!burst.data_done)
    `uvm_error("BRESP_BEFORE_WLAST", $sformatf("M[%0d] S[%0d] BID=0x%0h BRESP received before WLAST", m, burst.slave, id))

  expected_resp = 2'b01;
  foreach(burst.lines[i])
    expected_resp = merge_resp(expected_resp, burst.lines[i].resp);
  if(burst.lines.size() != 0 && tx.bresp != expected_resp) begin
    byte_data_cmp_failed_bresp_count++;
    `uvm_error("MASTER_BRESP_MISMATCH", $sformatf("M[%0d] S[%0d] BID=0x%0h AWADDR=0x%0h : BRESP=0x%0h expected=0x%0h from the slave", m, burst.slave, id, burst.tx.awaddr, tx.bresp, expected_resp))
  end
  else
    byte_data_cmp_verified_bresp_count++;

  // After an error it is not known if the data was written, the old value stays legal
  if(tx.bresp != 2'b10 && tx.bresp != 2'b11)
    foreach(burst.bytes[i])
      burst.bytes[i].done = $time;
  close_burst(burst);
endtask : master_write_response

//--------------------------------------------------------------------------------------------
// Task: master_read_data
// Each byte lane of the beat, the response and RLAST
//--------------------------------------------------------------------------------------------
task axi4_scoreboard::master_read_data(int m, axi4_master_tx tx);
  axi4_fabric_burst       burst;
  axi4_fabric_line        line;
  bit [ADDRESS_WIDTH-1:0] first_addr, end_addr;
  bit [1:0]               expected_resp;
  int                     id, size, lane, beat;
  bit                     beat_ok;

  axi4_master_tx_rdata_count[m]++;
  id = int'(tx.rid);
  if(!rd_resp_order.exists(m) || !rd_resp_order[m].exists(id) || rd_resp_order[m][id].size() == 0) begin
    byte_data_cmp_failed_rid_count++;
    `uvm_error("RD_DATA_NO_SLAVE", $sformatf("M[%0d] RID=0x%0h no read with this ID is open", m, id))
    return;
  end
  byte_data_cmp_verified_rid_count++;
  burst = rd_resp_order[m][id][0];
  beat  = burst.beats;
  burst.beats++;

  if(beat <= int'(burst.tx.arlen)) begin
    size          = int'(burst.tx.arsize);
    first_addr    = beat_addr(burst.tx.araddr, int'(burst.tx.arlen), size, int'(burst.tx.arburst), beat);
    end_addr      = ((first_addr >> size) + 1) << size;
    expected_resp = 2'b01;
    foreach(burst.lines[i])
      if(burst.lines[i].addr < end_addr && burst.lines[i].addr + LINE_BYTES > first_addr)
        expected_resp = merge_resp(expected_resp, burst.lines[i].resp);

    beat_ok = 1;
    if(!expected_resp[1])
      for(bit [ADDRESS_WIDTH-1:0] a = first_addr; a != end_addr; a++) begin
        lane = int'(a % AXI_DATA_BYTES);
        if(!byte_is_legal(a, tx.rdata[0][8*lane +: 8], burst.start)) begin
          beat_ok = 0;
          `uvm_error("MASTER_RDATA_MISMATCH", $sformatf("M[%0d] S[%0d] RID=0x%0h beat=%0d ADDR=0x%0h lane=%0d RDATA=0x%0h is not the last written value, newest write=%s",
            m, burst.slave, id, beat, a, lane, tx.rdata[0][8*lane +: 8],
            memory.exists(a) && memory[a].size() > 0 ? $sformatf("0x%0h", memory[a][$].value) : "none, expected 0"))
        end
      end
    if(beat_ok) byte_data_cmp_verified_rdata_count++;
    else        byte_data_cmp_failed_rdata_count++;

    if(burst.lines.size() != 0 && tx.rresp != expected_resp) begin
      byte_data_cmp_failed_rresp_count++;
      `uvm_error("MASTER_RRESP_MISMATCH", $sformatf("M[%0d] S[%0d] RID=0x%0h ARADDR=0x%0h beat=%0d : RRESP=0x%0h expected=0x%0h from the slave", m, burst.slave, id, burst.tx.araddr, beat, tx.rresp, expected_resp))
    end
    else if(expected_resp[1]) begin
      byte_data_cmp_failed_rresp_count++;
      `uvm_error("R_CMP_RRESP_ERROR", $sformatf("M[%0d] S[%0d] beat=%0d RRESP=0x%0h ARID=0x%0h ARADDR=0x%0h", m, burst.slave, beat, tx.rresp, id, burst.tx.araddr))
    end
    else if(tx.rresp == READ_EXOKAY && int'(burst.tx.arlock) == 0) begin
      byte_data_cmp_failed_rresp_count++;
      `uvm_error("R_CMP_RRESP_EXOKAY_ILLEGAL", $sformatf("M[%0d] S[%0d] Beat=%0d RRESP=EXOKAY but ARLOCK=NORMAL ARID=0x%0h", m, burst.slave, beat, id))
    end
    else
      byte_data_cmp_verified_rresp_count++;
  end

  if(tx.rlast != (beat == int'(burst.tx.arlen))) begin
    byte_data_cmp_failed_rlast_count++;
    `uvm_error("MASTER_RLAST_MISMATCH", $sformatf("M[%0d] S[%0d] RID=0x%0h ARADDR=0x%0h : RLAST=%0b at beat=%0d ARLEN=%0d", m, burst.slave, id, burst.tx.araddr, tx.rlast, beat, burst.tx.arlen))
  end
  else
    byte_data_cmp_verified_rlast_count++;

  if(tx.rlast) begin
    void'(rd_resp_order[m][id].pop_front());
    close_burst(burst);
  end
endtask : master_read_data

//--------------------------------------------------------------------------------------------
// SLAVE CHANNELS
//--------------------------------------------------------------------------------------------

//--------------------------------------------------------------------------------------------
// Task: slave_write_address
// A write at a slave is a forwarded write, or the write back of a line that has to make room
// or that a non cacheable request needs. The ID is the one of the request that caused it
//--------------------------------------------------------------------------------------------
task axi4_scoreboard::slave_write_address(int s, axi4_slave_tx tx);
  axi4_fabric_burst       fwd_burst, wb_burst;
  axi4_fabric_line        fwd_line, wb_line;
  axi4_fabric_line        line;
  axi4_fabric_line_state  state;
  axi_cache_policy_s      policy;
  slave_request_s         request;
  bit [ADDRESS_WIDTH-1:0] line_addr;
  int                     ext_id, wb_causes;
  bit                     whole_line, same_shape, write_back;

  axi4_slave_tx_awaddr_count[s]++;
  ext_id    = int'(tx.awid);
  line_addr = get_line_base_addr(tx.awaddr);
  check_route("Write", s, tx.awaddr, ext_id);
  if(slave_wr[s].kind != SLAVE_IDLE)
    `uvm_error("AW_SLAVE_BUSY", $sformatf("S[%0d] AWADDR=0x%0h received before the last write was answered", s, tx.awaddr))

  whole_line = tx.awaddr == line_addr && int'(tx.awlen) == WORDS_PER_LINE - 1 &&
               int'(tx.awsize) == LINE_BEAT_SIZE && int'(tx.awburst) == 1 && int'(tx.awcache) == 0;

  request.since = $time;
  foreach(open_bursts[i]) begin
    if(open_bursts[i].master != ext_id >> ID_WIDTH || open_bursts[i].id != ext_id % (1 << ID_WIDTH))
      continue;
    policy = burst_policy(open_bursts[i]);
    for(int k = 0; k < open_bursts[i].lines.size(); k++) begin
      line = open_bursts[i].lines[k];
      if(open_bursts[i].is_write && line.addr == line_addr && !line.forwarded && fwd_line == null &&
         !axi_line_access(open_bursts[i].tx.awcache, 0)) begin
        fwd_burst = open_bursts[i];
        fwd_line  = line;
      end
      if(!line.evicted && !line.refilled && !line.forwarded && get_set(line.addr) == get_set(line_addr) &&
         ((line.addr == line_addr) ? !policy.cacheable : allocates(open_bursts[i]))) begin
        wb_burst = open_bursts[i];
        wb_line  = line;
        wb_causes++;
        if(open_bursts[i].start < request.since)
          request.since = open_bursts[i].start;
      end
    end
  end

  state = get_state(line_addr);
  if(fwd_line != null)
    same_shape = tx.awaddr == fwd_line.tx.awaddr && int'(tx.awlen) == int'(fwd_line.tx.awlen) &&
                 int'(tx.awsize) == int'(fwd_line.tx.awsize) && int'(tx.awcache) == int'(fwd_line.tx.awcache);
  // Both are possible only for a device write of a whole line that may be in the cache. The
  // write back comes first
  write_back = whole_line && wb_causes > 0 && (fwd_line == null || !same_shape || state.dirty);

  request.addr   = tx.awaddr;
  request.ext_id = ext_id;
  request.len    = int'(tx.awlen);
  if(write_back) begin
    request.kind  = SLAVE_WRITE_BACK;
    request.burst = wb_burst;
    request.line  = wb_line;
    l3_writebacks_to_memory++;
    if(!state.maybe && state.gone_time < request.since)
      `uvm_error("WRITE_BACK_UNEXPECTED", $sformatf("S[%0d] write back of line=0x%0h that is not in the cache", s, line_addr))
    else if(!state.maybe_dirty)
      `uvm_error("WRITE_BACK_CLEAN", $sformatf("S[%0d] write back of line=0x%0h that no master wrote", s, line_addr))
    line_gone(line_addr);
    state.wb_time     = $time;
    state.maybe_dirty = open_write_back_write(line_addr);
    // With one possible cause it is known which refill needs no other way
    if(wb_causes == 1)
      wb_line.evicted = 1;
  end
  else if(fwd_line != null) begin
    request.kind      = SLAVE_FORWARD;
    request.burst     = fwd_burst;
    request.line      = fwd_line;
    request.ambiguous = whole_line && wb_causes > 0 && state.maybe && state.maybe_dirty;
    policy = burst_policy(fwd_burst);
    if(!request.ambiguous) begin
      axi4_write_address_comparison(fwd_line.tx, tx, fwd_burst.master, s);
      if(fwd_line.tx.wdata.size() != int'(fwd_line.tx.awlen) + 1)
        `uvm_error("FORWARD_BEFORE_DATA", $sformatf("S[%0d] M[%0d] AWADDR=0x%0h forwarded before the master sent the data", s, fwd_burst.master, tx.awaddr))
      // A write through write also goes to the slave when the line is in the cache
      if(!policy.write_through)
        check_missed(fwd_burst, fwd_line);
      fwd_line.forwarded = 1;
    end
    if(!policy.write_through)
      line_gone(line_addr);
    if(!policy.cacheable)
      state.held_time = $time;
    // When this was the write back, the forwarded write still follows and is checked then
    if(request.ambiguous)
      fwd_line.maybe_forwarded = 1;
  end
  else begin
    request.kind = SLAVE_UNKNOWN;
    route_errors++;
    `uvm_error("WR_ADDR_NO_MATCH", $sformatf("S[%0d] AWADDR=0x%0h AWLEN=%0d with the ID of M[%0d] ID=0x%0h is no write back and no open write of this master",
      s, tx.awaddr, tx.awlen, ext_id >> ID_WIDTH, ext_id % (1 << ID_WIDTH)))
  end
  if(request.line != null)
    request.line.pending++;
  slave_wr[s]      = request;
  forward_wdata[s] = axi4_slave_tx::type_id::create("forward_wdata");
endtask : slave_write_address

//--------------------------------------------------------------------------------------------
// Task: slave_write_data
//--------------------------------------------------------------------------------------------
task axi4_scoreboard::slave_write_data(int s, axi4_slave_tx tx);
  bit [ADDRESS_WIDTH-1:0] lane0_addr;
  bit [ADDRESS_WIDTH-1:0] a;
  bit                     lane_used;

  axi4_slave_tx_wdata_count[s]++;
  if(slave_wr[s].kind == SLAVE_IDLE) begin
    `uvm_error("SLV_WR_DATA_NO_AW", $sformatf("S[%0d] WDATA=0x%0h WLAST=%0b without a write address", s, tx.wdata[0], tx.wlast))
    return;
  end

  if(slave_wr[s].kind == SLAVE_WRITE_BACK || slave_wr[s].ambiguous) begin
    lane0_addr = slave_wr[s].addr + slave_wr[s].beats * LINE_BEAT_BYTES;
    lane0_addr = lane0_addr - lane0_addr % AXI_DATA_BYTES;
    for(int lane = 0; lane < AXI_DATA_BYTES; lane++) begin
      a         = lane0_addr + lane;
      lane_used = get_line_base_addr(a) == slave_wr[s].addr;
      // A write back sends every byte of the line and nothing else
      if(slave_wr[s].kind == SLAVE_WRITE_BACK && tx.wstrb[0][lane] != lane_used)
        `uvm_error("WB_STRB_MISMATCH", $sformatf("S[%0d] beat=%0d ADDR=0x%0h lane=%0d WSTRB=%0b, line=0x%0h", s, slave_wr[s].beats, a, lane, tx.wstrb[0][lane], slave_wr[s].addr))
      if(tx.wstrb[0][lane] && lane_used && !byte_is_legal(a, tx.wdata[0][8*lane +: 8], slave_wr[s].since)) begin
        byte_data_cmp_failed_wdata_count++;
        `uvm_error("WB_DATA_MISMATCH", $sformatf("S[%0d] beat=%0d ADDR=0x%0h lane=%0d WDATA=0x%0h is not the last written value", s, slave_wr[s].beats, a, lane, tx.wdata[0][8*lane +: 8]))
      end
    end
  end
  else begin
    forward_wdata[s].wdata.push_back(tx.wdata[0]);
    forward_wdata[s].wstrb.push_back(tx.wstrb[0]);
  end
  slave_wr[s].beats++;

  if(tx.wlast != (slave_wr[s].beats == slave_wr[s].len + 1)) begin
    byte_data_cmp_failed_wlast_count++;
    `uvm_error("SLV_WLAST_MISMATCH", $sformatf("S[%0d] AWADDR=0x%0h WLAST=%0b at beat %0d of %0d", s, slave_wr[s].addr, tx.wlast, slave_wr[s].beats, slave_wr[s].len + 1))
  end

  if(tx.wlast && slave_wr[s].kind == SLAVE_FORWARD && !slave_wr[s].ambiguous) begin
    forward_wdata[s].wlast = 1;
    if(forward_wdata[s].wdata.size() != slave_wr[s].line.tx.wdata.size())
      `uvm_error("FWD_WLAST_COUNT", $sformatf("S[%0d] AWADDR=0x%0h forwarded write has %0d beats, the master sent %0d", s, slave_wr[s].addr, forward_wdata[s].wdata.size(), slave_wr[s].line.tx.wdata.size()))
    else
      axi4_write_data_comparison(slave_wr[s].line.tx, forward_wdata[s], slave_wr[s].burst.master, s);
  end
endtask : slave_write_data

//--------------------------------------------------------------------------------------------
// Task: slave_write_response
//--------------------------------------------------------------------------------------------
task axi4_scoreboard::slave_write_response(int s, axi4_slave_tx tx);
  axi4_fabric_line line;

  axi4_slave_tx_bresp_count[s]++;
  if(slave_wr[s].kind == SLAVE_IDLE || slave_wr[s].beats != slave_wr[s].len + 1)
    `uvm_error("SLV_BRESP_UNEXPECTED", $sformatf("S[%0d] BID=0x%0h BRESP=0x%0h without a complete write", s, tx.bid, tx.bresp))
  if(slave_wr[s].kind != SLAVE_IDLE && int'(tx.bid) != slave_wr[s].ext_id)
    `uvm_error("SLV_BID_MISMATCH", $sformatf("S[%0d] BID=0x%0h but AWID=0x%0h", s, tx.bid, slave_wr[s].ext_id))

  line = slave_wr[s].line;
  if(line != null) begin
    line.pending--;
    if(int'(tx.bresp) != 0)
      line.resp = tx.bresp;
    if(slave_wr[s].kind == SLAVE_FORWARD) begin
      axi4_write_response_comparison(slave_wr[s].line.tx, tx, slave_wr[s].burst.master, s);
      line.forward_done = 1;
    end
    else if(int'(tx.bresp) != 0) begin
      l3_writeback_errors++;
      `uvm_error("WB_BRESP_ERROR", $sformatf("S[%0d] write back of line=0x%0h BRESP=0x%0h", s, slave_wr[s].addr, tx.bresp))
    end
  end
  slave_wr[s].kind      = SLAVE_IDLE;
  slave_wr[s].line      = null;
  slave_wr[s].burst     = null;
  slave_wr[s].ambiguous = 0;
endtask : slave_write_response

//--------------------------------------------------------------------------------------------
// Task: slave_read_address
// A read at a slave is the refill of a whole line, or a forwarded read. The master in its ID
// must have an open request for this slave and line
//--------------------------------------------------------------------------------------------
task axi4_scoreboard::slave_read_address(int s, axi4_slave_tx tx);
  axi4_fabric_burst  burst;
  axi4_fabric_line   line, candidate;
  axi_cache_policy_s policy;
  slave_request_s    request;
  int                ext_id;
  bit                fits, line_fits;

  axi4_slave_tx_araddr_count[s]++;
  ext_id = int'(tx.arid);
  check_route("Read", s, tx.araddr, ext_id);
  if(slave_rd[s].kind != SLAVE_IDLE)
    `uvm_error("AR_SLAVE_BUSY", $sformatf("S[%0d] ARADDR=0x%0h received before the last read was answered", s, tx.araddr))

  // A slave port of the fabric has at most one read and one write open. The refill of a write
  // starts after its data, and after the answer to a write through
  foreach(open_bursts[i]) begin
    if(open_bursts[i].slave != s || open_bursts[i].master != ext_id >> ID_WIDTH ||
       open_bursts[i].id != ext_id % (1 << ID_WIDTH))
      continue;
    candidate = find_line(open_bursts[i], tx.araddr);
    if(candidate == null || candidate.refilled)
      continue;
    policy = burst_policy(open_bursts[i]);
    if(open_bursts[i].is_write ? (!allocates(open_bursts[i]) || candidate.tx.wdata.size() != int'(candidate.tx.awlen) + 1 ||
                                  (policy.write_through && !candidate.forward_done))
                               : candidate.forwarded)
      continue;
    // Expected request : the whole line, or the part that the master reads
    if(allocates(open_bursts[i]))
      fits = tx.araddr == candidate.addr && int'(tx.arlen) == WORDS_PER_LINE - 1 &&
             int'(tx.arsize) == LINE_BEAT_SIZE && int'(tx.arcache) == 0;
    else
      fits = tx.araddr == candidate.tx.araddr && int'(tx.arlen) == int'(candidate.tx.arlen) &&
             int'(tx.arsize) == int'(candidate.tx.arsize) && int'(tx.arcache) == int'(candidate.tx.arcache);
    if(line != null && fits && line_fits) begin
      line.shared_read      = 1;
      candidate.shared_read = 1;
    end
    if(line == null || (fits && !line_fits) || (fits == line_fits && !open_bursts[i].is_write)) begin
      burst     = open_bursts[i];
      line      = candidate;
      line_fits = fits;
    end
  end

  request.addr   = tx.araddr;
  request.ext_id = ext_id;
  request.len    = int'(tx.arlen);
  request.burst  = burst;
  request.line   = line;
  if(line == null) begin
    request.kind = SLAVE_UNKNOWN;
    route_errors++;
    `uvm_error("NO_MASTER_REQUEST", $sformatf("S[%0d] received a read ADDR=0x%0h with the ID of M[%0d] ID=0x%0h, but this master has no open request that needs this line from this slave",
      s, tx.araddr, ext_id >> ID_WIDTH, ext_id % (1 << ID_WIDTH)))
  end
  else begin
    if(!burst.is_write)
      axi4_read_address_comparison(line.tx, tx, burst.master, s);
    else if(tx.araddr != line.addr || int'(tx.arlen) != WORDS_PER_LINE - 1 || int'(tx.arsize) != LINE_BEAT_SIZE || int'(tx.arburst) != 1)
      `uvm_error("REFILL_ADDR_MISMATCH", $sformatf("S[%0d] M[%0d] refill of a write ARADDR=0x%0h ARLEN=%0d ARSIZE=%0d ARBURST=%0d, expected the whole line=0x%0h ARLEN=%0d ARSIZE=%0d",
        s, burst.master, tx.araddr, tx.arlen, tx.arsize, tx.arburst, line.addr, WORDS_PER_LINE - 1, LINE_BEAT_SIZE))

    check_missed(burst, line);
    if(allocates(burst)) begin
      request.kind = SLAVE_REFILL;
      start_refill(burst, line);
    end
    else begin
      request.kind   = SLAVE_FORWARD;
      line.forwarded = 1;
      line_gone(line.addr);
    end
  end
  if(line != null)
    line.pending++;
  slave_rd[s] = request;
endtask : slave_read_address

//--------------------------------------------------------------------------------------------
// Task: slave_read_data
//--------------------------------------------------------------------------------------------
task axi4_scoreboard::slave_read_data(int s, axi4_slave_tx tx);
  axi4_fabric_line       line;
  axi4_fabric_line_state state;
  axi_cache_policy_s     policy;

  axi4_slave_tx_rdata_count[s]++;
  if(slave_rd[s].kind == SLAVE_IDLE) begin
    `uvm_error("SLV_RD_UNEXPECTED", $sformatf("S[%0d] RID=0x%0h read data without a read address", s, tx.rid))
    return;
  end
  if(int'(tx.rid) != slave_rd[s].ext_id)
    `uvm_error("SLV_RID_MISMATCH", $sformatf("S[%0d] RID=0x%0h but ARID=0x%0h", s, tx.rid, slave_rd[s].ext_id))

  line = slave_rd[s].line;
  slave_rd[s].beats++;
  if(int'(tx.rresp) != 0) begin
    if(line != null)
      line.resp = tx.rresp;
    // EXOKAY is legal for a forwarded exclusive read
    if(!(int'(tx.rresp) == 1 && slave_rd[s].kind == SLAVE_FORWARD))
      `uvm_error("REFILL_RRESP_ERROR", $sformatf("S[%0d] ARADDR=0x%0h beat=%0d RRESP=0x%0h", s, slave_rd[s].addr, slave_rd[s].beats, tx.rresp))
  end
  if(tx.rlast != (slave_rd[s].beats == slave_rd[s].len + 1))
    `uvm_error("REFILL_BEAT_COUNT", $sformatf("S[%0d] ARADDR=0x%0h RLAST=%0b at beat %0d of %0d", s, slave_rd[s].addr, tx.rlast, slave_rd[s].beats, slave_rd[s].len + 1))

  if(tx.rlast) begin
    if(line != null)
      line.pending--;
    if(slave_rd[s].kind == SLAVE_REFILL) begin
      if(line.resp != 2'b00)
        line_gone(line.addr);              // the cache does not keep it
      else begin
        state           = get_state(line.addr);
        state.sure      = 1;
        state.fill_time = $time;
        policy          = burst_policy(slave_rd[s].burst);
        if(slave_rd[s].burst.is_write && policy.write_back) begin
          state.dirty       = 1;
          state.maybe_dirty = 1;
        end
        // It is not known which of the two bursts came first
        if(line.shared_read) begin
          state.sure        = 0;
          state.dirty       = 0;
          state.maybe_dirty = 1;
        end
        settle_set(get_set(line.addr));
      end
    end
    slave_rd[s].kind  = SLAVE_IDLE;
    slave_rd[s].line  = null;
    slave_rd[s].burst = null;
  end
endtask : slave_read_data

//--------------------------------------------------------------------------------------------
// FIELD COMPARISONS
//--------------------------------------------------------------------------------------------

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

//--------------------------------------------------------------------------------------------
// Function: check_phase
//--------------------------------------------------------------------------------------------
function void axi4_scoreboard::check_phase(uvm_phase phase);
  super.check_phase(phase);
  foreach(open_bursts[i])
    `uvm_warning("BURST_NOT_COMPLETE", $sformatf("M[%0d] %s ID=0x%0h ADDR=0x%0h has no last response at the end of the test",
      open_bursts[i].master, open_bursts[i].is_write ? "write" : "read", open_bursts[i].id, open_bursts[i].is_write ? open_bursts[i].tx.awaddr : open_bursts[i].tx.araddr))
endfunction : check_phase

//--------------------------------------------------------------------------------------------
// Function: report_phase
//--------------------------------------------------------------------------------------------
function void axi4_scoreboard::report_phase(uvm_phase phase);
  super.report_phase(phase);
  `uvm_info("ROUTE_SUMMARY", $sformatf("Requests on the right slave=%0d, routing errors=%0d", routes_checked, route_errors), UVM_NONE)
  `uvm_info("ARBITRATION_SUMMARY", $sformatf("Write grants=%0d violations=%0d | read grants=%0d violations=%0d",
    rr_write_grants, rr_write_violations, rr_read_grants, rr_read_violations), UVM_NONE)
  `uvm_info("LINE_SUMMARY", $sformatf("Cache lines with one possible result=%0d, with both possible=%0d, bursts over more than one line=%0d | read hit=%0d miss=%0d | write hit=%0d miss=%0d | write backs=%0d",
    lines_exact, lines_either, line_multi_bursts, l3_total_read_hits, l3_total_read_misses,
    l3_total_write_hits, l3_total_write_misses, l3_writebacks_to_memory), UVM_NONE)
endfunction : report_phase

`endif
