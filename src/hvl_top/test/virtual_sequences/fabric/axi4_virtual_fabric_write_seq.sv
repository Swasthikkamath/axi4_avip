`ifndef AXI4_VIRTUAL_FABRIC_WRITE_SEQ_INCLUDED_
`define AXI4_VIRTUAL_FABRIC_WRITE_SEQ_INCLUDED_

//--------------------------------------------------------------------------------------------
// Class: axi4_virtual_fabric_write_seq
// Writes from all the masters in parallel, every write misses and is merged into the refilled line
//--------------------------------------------------------------------------------------------
class axi4_virtual_fabric_write_seq extends axi4_virtual_fabric_base_seq;
  `uvm_object_utils(axi4_virtual_fabric_write_seq)

  //-------------------------------------------------------
  // Externally defined Tasks and Functions
  //-------------------------------------------------------
  extern function new(string name = "axi4_virtual_fabric_write_seq");
  extern task body();
endclass : axi4_virtual_fabric_write_seq

//--------------------------------------------------------------------------------------------
// Construct: new
// Initialises new memory for the object
//
// Parameters:
//  name - axi4_virtual_fabric_write_seq
//--------------------------------------------------------------------------------------------
function axi4_virtual_fabric_write_seq::new(string name = "axi4_virtual_fabric_write_seq");
  super.new(name);
endfunction : new

//--------------------------------------------------------------------------------------------
// Task - body
// Runs the slave responders in the background and drives the masters
//--------------------------------------------------------------------------------------------
task axi4_virtual_fabric_write_seq::body();
  super.body();

  `uvm_info(get_type_name(), $sformatf("Starting FABRIC WRITE | masters=%0d slaves=%0d wr_size=%s wr_burst=%s",
            NO_OF_MASTERS, NO_OF_SLAVES, writeTranSize.name(), writeBurstType.name()), UVM_LOW)

  //slave write and read responders keep running in the background
  start_slave_write_responders();
  start_slave_read_responders();

  start_all_masters(WRITE);

endtask : body

`endif
