`ifndef AXI4_VIRTUAL_FABRIC_WRITE_READ_SEQ_INCLUDED_
`define AXI4_VIRTUAL_FABRIC_WRITE_READ_SEQ_INCLUDED_

//--------------------------------------------------------------------------------------------
// Class: axi4_virtual_fabric_write_read_seq
// Writes from all the masters in parallel, then every master reads its lines back from the cache
//--------------------------------------------------------------------------------------------
class axi4_virtual_fabric_write_read_seq extends axi4_virtual_fabric_base_seq;
  `uvm_object_utils(axi4_virtual_fabric_write_read_seq)

  //-------------------------------------------------------
  // Externally defined Tasks and Functions
  //-------------------------------------------------------
  extern function new(string name = "axi4_virtual_fabric_write_read_seq");
  extern task body();
endclass : axi4_virtual_fabric_write_read_seq

//--------------------------------------------------------------------------------------------
// Construct: new
// Initialises new memory for the object
//
// Parameters:
//  name - axi4_virtual_fabric_write_read_seq
//--------------------------------------------------------------------------------------------
function axi4_virtual_fabric_write_read_seq::new(string name = "axi4_virtual_fabric_write_read_seq");
  super.new(name);
endfunction : new

//--------------------------------------------------------------------------------------------
// Task - body
// Runs the slave responders in the background and drives the masters
//--------------------------------------------------------------------------------------------
task axi4_virtual_fabric_write_read_seq::body();
  super.body();

  `uvm_info(get_type_name(), $sformatf("Starting FABRIC WRITE READ | masters=%0d slaves=%0d wr_size=%s wr_burst=%s rd_size=%s rd_burst=%s",
            NO_OF_MASTERS, NO_OF_SLAVES, writeTranSize.name(), writeBurstType.name(), readTranSize.name(), readBurstType.name()), UVM_LOW)

  //slave write and read responders keep running in the background
  start_slave_write_responders();
  start_slave_read_responders();

  //reads start after all the writes are done, parallel write read may cause data hazard
  start_all_masters(WRITE);
  start_all_masters(READ);

endtask : body

`endif
