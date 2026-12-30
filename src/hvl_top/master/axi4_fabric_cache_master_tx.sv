`ifndef AXI4_FABRIC_CACHE_MASTER_TX_INCLUDED_
`define AXI4_FABRIC_CACHE_MASTER_TX_INCLUDED_

//--------------------------------------------------------------------------------------------
// Class: axi4_fabric_cache_master_tx
// Fabric transaction with every legal AxCACHE value : device, non cacheable, write through
// and write back, each with and without allocate.
// The addresses stay in 4 cache sets, so that requests meet on the same lines. This gives
// hits, and forwarded requests that find a clean or a dirty copy in the cache.
// With 2 or more slaves a set is also asked for more lines than it has ways, which gives
// evictions. The 4 KB of one slave fit in the cache, so one slave has no evictions.
//--------------------------------------------------------------------------------------------
class axi4_fabric_cache_master_tx extends axi4_fabric_master_tx;
  `uvm_object_utils(axi4_fabric_cache_master_tx)

  //Constraint : cache_attribute_c
  //Same name as in axi4_fabric_master_tx, so it replaces the write back only constraint
  //Write back with allocate has more weight, the other values need lines to meet
  constraint cache_attribute_c {
    awcache dist {WRITE_BACK_ALLOCATE := 6,         WRITE_BACK_WRITE_ALLOCATE := 3,
                  WRITE_BACK_NO_ALLOCATE := 2,      WRITE_THROUGH_NO_ALLOCATE := 2,
                  WRITE_THROUGH_WRITE_ALLOCATE := 2, WRITE_THROUGH_READ_WRITE_ALLOCATE := 2,
                  WRITE_BUFFERABLE := 1,            WRITE_MODIFIABLE := 1,
                  WRITE_OTHER_ALLOCATE := 1,        WRITE_ALLOCATE := 1};
    arcache dist {READ_BACK_ALLOCATE := 6,          READ_BACK_READ_ALLOCATE := 3,
                  READ_BACK_NO_ALLOCATE := 2,       READ_THROUGH_NO_ALLOCATE := 2,
                  READ_THROUGH_READ_ALLOCATE := 2,  READ_THROUGH_READ_WRITE_ALLOCATE := 2,
                  READ_BUFFERABLE := 1,             READ_MODIFIABLE := 1,
                  READ_OTHER_ALLOCATE := 1,         READ_ALLOCATE := 1};
  }

  //Constraint : aw_cache_set_c, ar_cache_set_c
  //Address bits 9 to 4 select the set
  constraint aw_cache_set_c {awaddr[9:6] == 0;}
  constraint ar_cache_set_c {araddr[9:6] == 0;}

  //-------------------------------------------------------
  // Externally defined Tasks and Functions
  //-------------------------------------------------------
  extern function new(string name = "axi4_fabric_cache_master_tx");
endclass : axi4_fabric_cache_master_tx

//--------------------------------------------------------------------------------------------
// Construct: new
// Initialises new memory for the object
//
// Parameters:
//  name - axi4_fabric_cache_master_tx
//--------------------------------------------------------------------------------------------
function axi4_fabric_cache_master_tx::new(string name = "axi4_fabric_cache_master_tx");
  super.new(name);
endfunction : new

`endif
