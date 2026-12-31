`ifndef AXI4_FABRIC_MASTER_TX_INCLUDED_
`define AXI4_FABRIC_MASTER_TX_INCLUDED_

//--------------------------------------------------------------------------------------------
// Class: axi4_fabric_master_tx
// Master transaction limited to what the interconnect fabric supports. Replaces
// axi4_master_tx through a factory override in b2b mode.
//  - the address reaches every slave window : [0 : NO_OF_SLAVES*2**SLAVE_MEMORY_SIZE-1]
//  - the size is at most the bus width, the address is aligned to the size
//  - INCR bursts over any number of 64 byte cache lines, inside 4 KB. Device and exclusive
//    requests stay inside one line, AXI does not allow to cut them
//  - write back, read and write allocate attributes. axi4_fabric_cache_master_tx drives
//    the other AxCACHE values
// The id is limited to the local id by awid_c0 and arid_c0 of axi4_master_tx.
//--------------------------------------------------------------------------------------------
class axi4_fabric_master_tx extends axi4_master_tx;
  `uvm_object_utils(axi4_fabric_master_tx)

  //Constraint : awaddr_c0
  //Same name as in axi4_master_tx, so it replaces the 1 to 1023 range of that class
  constraint awaddr_c0 {awaddr < NO_OF_SLAVES*(2**SLAVE_MEMORY_SIZE);}

  //Constraint : araddr_c0
  //Same name as in axi4_master_tx, so it replaces the 1 to 1023 range of that class
  constraint araddr_c0 {araddr < NO_OF_SLAVES*(2**SLAVE_MEMORY_SIZE);}

  //Constraint : aw_fabric_c
  //Aligned to the size. A burst can touch several cache lines, but it stays inside 4 KB
  constraint aw_fabric_c {
    int'(awsize) <= $clog2(STROBE_WIDTH);
    (awaddr & ((32'd1 << awsize) - 1)) == 0;
    int'(awaddr[11:0]) + ((int'(awlen) + 1) << awsize) <= 4096;
    //AXI does not allow the fabric to cut these at a line boundary
    (!awcache[1] || awlock == WRITE_EXCLUSIVE_ACCESS) ->
      (int'(awaddr[FABRIC_CACHE_OFFSET_BITS-1:0]) + ((int'(awlen) + 1) << awsize) <= FABRIC_CACHE_LINE_BYTES);
    //FIXED and WRAP are not supported by the fabric, it steps one word per beat for them
    (awburst != WRITE_INCR) ->
      (int'(awaddr[FABRIC_CACHE_OFFSET_BITS-1:0]) / (FABRIC_CACHE_DATA_WIDTH/8) + int'(awlen) <
       FABRIC_CACHE_LINE_BYTES / (FABRIC_CACHE_DATA_WIDTH/8));
  }

  //Constraint : ar_fabric_c
  //Aligned to the size. A burst can touch several cache lines, but it stays inside 4 KB
  constraint ar_fabric_c {
    int'(arsize) <= $clog2(STROBE_WIDTH);
    (araddr & ((32'd1 << arsize) - 1)) == 0;
    int'(araddr[11:0]) + ((int'(arlen) + 1) << arsize) <= 4096;
    //AXI does not allow the fabric to cut these at a line boundary
    (!arcache[1] || arlock == READ_EXCLUSIVE_ACCESS) ->
      (int'(araddr[FABRIC_CACHE_OFFSET_BITS-1:0]) + ((int'(arlen) + 1) << arsize) <= FABRIC_CACHE_LINE_BYTES);
    //FIXED and WRAP are not supported by the fabric, it steps one word per beat for them
    (arburst != READ_INCR) ->
      (int'(araddr[FABRIC_CACHE_OFFSET_BITS-1:0]) / (FABRIC_CACHE_DATA_WIDTH/8) + int'(arlen) <
       FABRIC_CACHE_LINE_BYTES / (FABRIC_CACHE_DATA_WIDTH/8));
  }

  //Constraint : cache_attribute_c
  constraint cache_attribute_c {awcache == WRITE_BACK_ALLOCATE; arcache == READ_BACK_ALLOCATE;}

  //-------------------------------------------------------
  // Externally defined Tasks and Functions
  //-------------------------------------------------------
  extern function new(string name = "axi4_fabric_master_tx");
endclass : axi4_fabric_master_tx

//--------------------------------------------------------------------------------------------
// Construct: new
// Initialises new memory for the object
//
// Parameters:
//  name - axi4_fabric_master_tx
//--------------------------------------------------------------------------------------------
function axi4_fabric_master_tx::new(string name = "axi4_fabric_master_tx");
  super.new(name);
endfunction : new

`endif
