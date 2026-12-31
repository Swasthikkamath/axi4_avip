`ifndef AXI4_GLOBALS_PKG_INCLUDED_
`define AXI4_GLOBALS_PKG_INCLUDED_

//--------------------------------------------------------------------------------------------
// Package: axi4_globals_pkg
// Used for storing enums, parameters and defining the structs
//--------------------------------------------------------------------------------------------
package axi4_globals_pkg;

  //-------------------------------------------------------
  // Parameters used in axi4_avip are given below
  //-------------------------------------------------------
  //Parameter: MASTER_AGENT_ACTIVE / SLAVE_AGENT_ACTIVE
  //Used to set the master and slave agents either active or passive.
  //Selected from the compile MODE via +define+AXI_MODE_<mode> (set by the makefile):
  //  slave : master drives, slave passive        -> 1, 0
  //  master  : slave responds, master passive       -> 0, 1
  //  b2b    : back-to-back, both agents active      -> 1, 1 (default)
`ifdef AXI_MODE_slave
  parameter bit MASTER_AGENT_ACTIVE = 1;
  parameter bit SLAVE_AGENT_ACTIVE  = 0;
`elsif AXI_MODE_master
  parameter bit MASTER_AGENT_ACTIVE = 0;
  parameter bit SLAVE_AGENT_ACTIVE  = 1;
`else
  parameter bit MASTER_AGENT_ACTIVE = 1;
  parameter bit SLAVE_AGENT_ACTIVE  = 1;
`endif

  //Parameter: NO_OF_MASTERS
  //Used to set number of masters required
  //  b2b : N masters talk to M slaves through the fabric, 5 by default. Override
  //        without editing this file: make compile MODE=b2b args=+B2B_MASTERS=2
  //  other modes : one interface, one master
`ifdef AXI_MODE_b2b
  `ifndef B2B_MASTERS
    `define B2B_MASTERS 5
  `endif
  parameter int NO_OF_MASTERS = `B2B_MASTERS;
`else
  parameter int NO_OF_MASTERS = 1;
`endif

  //Parameter: NO_OF_SLAVES
  //Used to set number of slaves required
  //  b2b : 2 by default. Override without editing this file, also together with the
  //        masters: make compile MODE=b2b args=+B2B_MASTERS=1+B2B_SLAVES=1
`ifdef AXI_MODE_b2b
  `ifndef B2B_SLAVES
    `define B2B_SLAVES 2
  `endif
  parameter int NO_OF_SLAVES = `B2B_SLAVES;
`else
  parameter int NO_OF_SLAVES = 1;
`endif

  //Parameter: ID_WIDTH
  //Width of the transaction id a master drives (local id)
  parameter int ID_WIDTH = 4;

  //Parameter: EXT_ID_WIDTH
  //Width of the id on the slave side of the fabric : {master_index, local_id}
  //Equal to ID_WIDTH when there is only one master
  parameter int EXT_ID_WIDTH = ID_WIDTH + $clog2(NO_OF_MASTERS);

  parameter int MASTER_TRANSACTION_WRITE_ISSUE_COUNT =65;

  parameter int MASTER_TRANSACTION_READ_ISSUE_COUNT = 65;



  //Parameter: ADDRESS_WIDTH
  //Used to set the address width to the address bus
  parameter int ADDRESS_WIDTH = 32;

  //Parameter: DATA_WIDTH
  //Used to set the data width
  //  b2b : 32 by default, 32 to 1024 bits are supported. Override without editing this
  //        file: make compile MODE=b2b args=+B2B_DATA_WIDTH=1024
`ifdef AXI_MODE_b2b
  `ifndef B2B_DATA_WIDTH
    `define B2B_DATA_WIDTH 32
  `endif
  parameter int DATA_WIDTH = `B2B_DATA_WIDTH;
`else
  parameter int DATA_WIDTH =512;
`endif

  //Parameter: SLAVE_MEMORY_SIZE
  //Sets the memory size of the slave, 2**SLAVE_MEMORY_SIZE bytes
  //  b2b : 32 KB, 8 cache lines per set and slave, more than the ways of a set. So lines
  //        are also replaced when there is only one slave
`ifdef AXI_MODE_b2b
  parameter int SLAVE_MEMORY_SIZE = 15;
`else
  parameter int SLAVE_MEMORY_SIZE = 12;
`endif

  //Parameters: FABRIC_CACHE_*
  //Shape of the shared cache in the fabric, used by the RTL, by the scoreboard and by the
  //fabric transactions. A line is 64 bytes at every bus width
  parameter int FABRIC_CACHE_LINE_BYTES  = 64;
  parameter int FABRIC_CACHE_OFFSET_BITS = $clog2(FABRIC_CACHE_LINE_BYTES);
  parameter int FABRIC_CACHE_SETS        = 64;
  parameter int FABRIC_CACHE_WAYS        = 4;

  //Parameter: FABRIC_CACHE_DATA_WIDTH
  //Bus of the cache inside the fabric. As wide as the bus, but at most one line, so a 1024
  //bit beat reaches the cache as two parts, one for each line it covers
  parameter int FABRIC_CACHE_DATA_WIDTH  = (DATA_WIDTH > 8*FABRIC_CACHE_LINE_BYTES) ?
                                           8*FABRIC_CACHE_LINE_BYTES : DATA_WIDTH;

  //Parameter: SLAVE_MEMORY_GAP
  //Sets the memory gap size of the slave
  parameter int SLAVE_MEMORY_GAP = 2;

  //Parameter: MEMORY_WIDTH
  //Sets the width it can store in each location
  parameter int MEMORY_WIDTH = 8;

  //Parameter: STROBE_WIDTH
  //Used to define the width of the strobes
  parameter int STROBE_WIDTH = (DATA_WIDTH/8);

  //Variable: MEM_ID
  //Indicates Slave Memory Depth 
  parameter int MEM_ID = 2**ADDRESS_WIDTH;

  //Variable: LENGTH
  //Indicates the length of the address write and read channels
  parameter int LENGTH = 8;

  //Variable: OUTSTANDING_FIFO_DEPTH
  //Indicates the fifo depth of outstanding transaction
  parameter int OUTSTANDING_FIFO_DEPTH = 16;
 
  parameter int FIFO_SIZE = 32;

  parameter outstanding = 1; 
  parameter writeReadOrdering = 1;
  parameter activeTransactionCapacity = 3;
 
  //-------------------------------------------------------
  // Enums used in axi4_avip are given below
  //-------------------------------------------------------
  
  //Enum: awburst_e
  //Used to declare the enum type of write burst type
  typedef enum bit [1:0] {
    WRITE_FIXED    = 2'b00,
    WRITE_INCR     = 2'b01,
    WRITE_WRAP     = 2'b10,
    WRITE_RESERVED = 2'b11
  } awburst_e;

  //Enum: arburst_e
  //Used to declare the enum type of read burst type
  typedef enum bit [1:0] {
    READ_FIXED    = 2'b00,
    READ_INCR     = 2'b01,
    READ_WRAP     = 2'b10,
    READ_RESERVED = 2'b11
  } arburst_e;

  //Enum: transfer_size_e
  //Used to declare enum type for write transfer sizes
  typedef enum bit [2:0] {
    WRITE_1_BYTE    = 3'b000,
    WRITE_2_BYTES   = 3'b001,
    WRITE_4_BYTES   = 3'b010,
    WRITE_8_BYTES   = 3'b011,
    WRITE_16_BYTES  = 3'b100,
    WRITE_32_BYTES  = 3'b101,
    WRITE_64_BYTES  = 3'b110,
    WRITE_128_BYTES = 3'b111
  } awsize_e;

  //Enum: transfer_size_e
  //Used to declare enum type for read transfer sizes
  typedef enum bit [2:0] {
    READ_1_BYTE    = 3'b000,
    READ_2_BYTES   = 3'b001,
    READ_4_BYTES   = 3'b010,
    READ_8_BYTES   = 3'b011,
    READ_16_BYTES  = 3'b100,
    READ_32_BYTES  = 3'b101,
    READ_64_BYTES  = 3'b110,
    READ_128_BYTES = 3'b111
  } arsize_e;

  //Enum: awlock_e
  //Used to declare enum type for write lock access
  typedef enum bit {
    WRITE_NORMAL_ACCESS    = 1'b0,
    WRITE_EXCLUSIVE_ACCESS = 1'b1
  } awlock_e;

  //Enum: arlock_e
  //Used to declare enum type for read lock access
  typedef enum bit {
    READ_NORMAL_ACCESS    = 1'b0,
    READ_EXCLUSIVE_ACCESS = 1'b1
  } arlock_e;

  //Enum: awcache_e
  //Used to declare enum type for write cache access
  typedef enum bit [3:0] {
    WRITE_BUFFERABLE,
    WRITE_MODIFIABLE,
    WRITE_OTHER_ALLOCATE,
    WRITE_ALLOCATE
`ifdef AXI_MODE_b2b
    // Cacheable values, for the cache of the fabric. A write allocates when bit 3 is set
    ,WRITE_THROUGH_NO_ALLOCATE         = 4'b0110
    ,WRITE_BACK_NO_ALLOCATE            = 4'b0111
    ,WRITE_THROUGH_WRITE_ALLOCATE      = 4'b1010
    ,WRITE_BACK_WRITE_ALLOCATE         = 4'b1011
    ,WRITE_THROUGH_READ_WRITE_ALLOCATE = 4'b1110
    ,WRITE_BACK_ALLOCATE               = 4'b1111
`endif
  } awcache_e;

  //Enum: arcache_e
  //Used to declare enum type for read cache access
  typedef enum bit [3:0] {
    READ_BUFFERABLE,
    READ_MODIFIABLE,
    READ_OTHER_ALLOCATE,
    READ_ALLOCATE
`ifdef AXI_MODE_b2b
    // Cacheable values, for the cache of the fabric. A read allocates when bit 2 is set
    ,READ_THROUGH_READ_ALLOCATE       = 4'b0110
    ,READ_BACK_READ_ALLOCATE          = 4'b0111
    ,READ_THROUGH_NO_ALLOCATE         = 4'b1010
    ,READ_BACK_NO_ALLOCATE            = 4'b1011
    ,READ_THROUGH_READ_WRITE_ALLOCATE = 4'b1110
    ,READ_BACK_ALLOCATE               = 4'b1111
`endif
  } arcache_e;

  //Enum: endian_e
  //Used to declare enum type for the endians
  typedef enum bit {
    BIG_ENDIAN    = 1'b0,
    LITTLE_ENDIAN = 1'b1
  } endian_e;

  //Enum: awprot_e 
  //Used to declare enum type of write protection of the transaction
  typedef enum bit [2:0] {
    WRITE_NORMAL_SECURE_DATA               = 3'b000,
    WRITE_NORMAL_SECURE_INSTRUCTION        = 3'b001,
    WRITE_NORMAL_NONSECURE_DATA            = 3'b010,
    WRITE_NORMAL_NONSECURE_INSTRUCTION     = 3'b011,
    WRITE_PRIVILEGED_SECURE_DATA           = 3'b100,
    WRITE_PRIVILEGED_SECURE_INSTRUCTION    = 3'b101,
    WRITE_PRIVILEGED_NONSECURE_DATA        = 3'b110,
    WRITE_PRIVILEGED_NONSECURE_INSTRUCTION = 3'b111
  } awprot_e;

  //Enum: arprot_e 
  //Used to declare enum type of read protection of the transaction
  typedef enum bit [2:0] {
    READ_NORMAL_SECURE_DATA               = 3'b000,
    READ_NORMAL_SECURE_INSTRUCTION        = 3'b001,
    READ_NORMAL_NONSECURE_DATA            = 3'b010,
    READ_NORMAL_NONSECURE_INSTRUCTION     = 3'b011,
    READ_PRIVILEGED_SECURE_DATA           = 3'b100,
    READ_PRIVILEGED_SECURE_INSTRUCTION    = 3'b101,
    READ_PRIVILEGED_NONSECURE_DATA        = 3'b110,
    READ_PRIVILEGED_NONSECURE_INSTRUCTION = 3'b111
  } arprot_e;

  //Enum: awid_e
  //Used to declare the enum type of write address id
  //Labels AWID_0 to AWID_127 : the slave side of the fabric sees {master_index, local_id}
  typedef enum bit [15:0] {
    AWID_[0:127] = 16'd0
  } awid_e;

  //Enum: bid_e
  //Used to declare the enum type of write response id
  //Labels BID_0 to BID_127 : the slave side of the fabric sees {master_index, local_id}
  typedef enum bit [15:0] {
    BID_[0:127] = 16'd0
  } bid_e;

  //Enum: arid_e
  //Used to declare the enum type of read address id
  //Labels ARID_0 to ARID_127 : the slave side of the fabric sees {master_index, local_id}
  typedef enum bit [15:0] {
    ARID_[0:127] = 16'd0
  } arid_e;

  //Enum: rid_e
  //Used to declare the enum type of read data/response id
  //Labels RID_0 to RID_127 : the slave side of the fabric sees {master_index, local_id}
  typedef enum bit [15:0] {
    RID_[0:127] = 16'd0
  } rid_e;

  //Enum: bresp_e
  //Used to declare the enum type of write response
  typedef enum bit [1:0] {
    WRITE_OKAY   = 2'b00,
    WRITE_EXOKAY = 2'b01,
    WRITE_SLVERR = 2'b10,
    WRITE_DECERR = 2'b11
  } bresp_e;

  //Enum: rresp_e
  //Used to declare the enum type of read response
  typedef enum bit [1:0] {
    READ_OKAY   = 2'b00,
    READ_EXOKAY = 2'b01,
    READ_SLVERR = 2'b10,
    READ_DECERR = 2'b11
  } rresp_e;

  //Enum: tx_type
  //Used to declare the type of transaction done
  typedef enum bit {
    WRITE = 1,
    READ  = 0
  } tx_type_e;

  //Enum : transfer_type_e
  //Used to the determine the type of the transfer
  typedef enum bit[1:0] {
    OUTSTANDING_WRITE      = 2'b00, 
    OUTSTANDING_READ       = 2'b01, 
    NON_OUTSTANDING_WRITE  = 2'b10, 
    NON_OUTSTANDING_READ   = 2'b11 
  }transfer_type_e;

  //Enum : transfer_type_e  
  //Used to determine the mode for score board check 
  typedef enum bit[1:0] {
    ONLY_WRITE_DATA  = 2'b00,
    ONLY_READ_DATA   = 2'b01,
    WRITE_READ_DATA  = 2'b10
  } write_read_data_mode_e;
  
  //Enum : Response_mode_e  
  //Used to determine the mode of response to send
  typedef enum bit[1:0] {
    RESP_IN_ORDER                 = 2'b00,
    RESP_OUT_OF_ORDER  = 2'b11
  } response_mode_e;

  //Used to store the awid for Qos mode

  //-------------------------------------------------------
  // Structs used in axi_avip are given below
  //-------------------------------------------------------
  
  //Struct: axi4_w_transfer_char_s
  //This struct datatype consists of all write signals which are used for seq item conversion
  typedef struct {
    //Write Address Channel Signals
    bit [EXT_ID_WIDTH-1:0] awid;
    bit [ADDRESS_WIDTH-1:0] awaddr;
    bit [7:0]               awlen;
    bit [2:0]               awsize;
    bit [1:0]               awburst;
    bit                     awlock;
    bit [3:0]               awcache;
    bit [3:0]               awqos;
    bit [3:0]               awregion;
    bit                     awuser;
    bit [2:0]               awprot;
    bit                     awvalid;
    bit                     awready;
    //Write Data Channel Signals
    bit     [2**LENGTH:0][DATA_WIDTH-1:0] wdata;
    bit [2**LENGTH:0][(DATA_WIDTH/8)-1:0] wstrb;
    bit                     [2**LENGTH:0] wuser;
    bit                                   wlast;
    //Write Response Channel Signals
    bit [EXT_ID_WIDTH-1:0] bid;
    bit [1:0] bresp;
    bit       buser;
    bit       bvalid;
    bit       tx_type; 
    int       wait_count_write_address_channel;
    int       wait_count_write_data_channel;
    int       wait_count_write_response_channel;
    int       outstanding_write_tx;
    int       no_of_wait_states;
`ifdef AXI_MODE_b2b
    // Time at which the address valid was first seen, for the arbitration check
    time      addr_valid_time;
`endif
  } axi4_write_transfer_char_s; 

  //Struct: axi4_r_transfer_char_s
  //This struct datatype consists of all read signals which are used for seq item conversion
  typedef struct {
    //Read Address Channel Signals
    bit [EXT_ID_WIDTH-1:0] arid;
    bit [ADDRESS_WIDTH-1:0] araddr;
    bit               [7:0] arlen;
    bit               [2:0] arsize;
    bit               [1:0] arburst;
    bit               [3:0] arcache;
    bit               [2:0] arprot;
    bit               [3:0] arqos;
    bit               [3:0] arregion;
    bit               [3:0] aruser;
    bit                     arlock;
    //Read Data Channel Signals
    bit [EXT_ID_WIDTH-1:0] rid;
    bit [2**LENGTH:0][DATA_WIDTH-1:0] rdata;
    bit            [2**LENGTH:0][1:0] rresp; 
    bit            [2**LENGTH:0][3:0] ruser;
    bit                               rlast;
    bit                               rvalid;
    bit                               tx_type; 
    int                               wait_count_read_address_channel;
    int                               wait_count_read_data_channel;
    int                               outstanding_read_tx;
    int                               no_of_wait_states;
`ifdef AXI_MODE_b2b
    // Time at which the address valid was first seen, for the arbitration check
    time      addr_valid_time;
`endif
  } axi4_read_transfer_char_s;

  //Struct: axi4_cfg_char_s
  //This struct datatype consists of all configurations which are used for seq item conversion
  typedef struct {
    bit [ADDRESS_WIDTH-1:0] min_address;
    bit [ADDRESS_WIDTH-1:0] max_address;
    int                     wait_count_write_address_channel;
    int                     wait_count_write_data_channel;
    int                     wait_count_write_response_channel;
    int                     wait_count_read_address_channel;
    int                     wait_count_read_data_channel;
    int                     outstanding_write_tx;
    int                     outstanding_read_tx;
  } axi4_transfer_cfg_s;

endpackage : axi4_globals_pkg

`endif

