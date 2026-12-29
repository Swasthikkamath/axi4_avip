`ifndef AXI4_FABRIC_MASTER_TX_INCLUDED_
`define AXI4_FABRIC_MASTER_TX_INCLUDED_

//--------------------------------------------------------------------------------------------
// Class: axi4_fabric_master_tx
// Master transaction limited to what the interconnect fabric supports. Replaces
// axi4_master_tx through a factory override in b2b mode.
//  - the address reaches every slave window : [0 : NO_OF_SLAVES*4096-1]
//  - 32 bit aligned beats, and a burst stays inside one 16 byte cache line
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

  //Constraint : aw_cache_line_c
  //4 byte aligned, and the last beat is in the same cache line as the first
  constraint aw_cache_line_c {awaddr[1:0] == 0; int'(awaddr[3:2]) + int'(awlen) <= 3;}

  //Constraint : ar_cache_line_c
  //4 byte aligned, and the last beat is in the same cache line as the first
  constraint ar_cache_line_c {araddr[1:0] == 0; int'(araddr[3:2]) + int'(arlen) <= 3;}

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
