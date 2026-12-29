`ifndef AXI4_VIRTUAL_FABRIC_WRITE_BACK_SEQ_INCLUDED_
`define AXI4_VIRTUAL_FABRIC_WRITE_BACK_SEQ_INCLUDED_

//--------------------------------------------------------------------------------------------
// Class: axi4_virtual_fabric_write_back_seq
// Each master writes and reads back more lines of a set than the cache has ways, so dirty
// lines are written back to the slaves and fetched again
//--------------------------------------------------------------------------------------------
class axi4_virtual_fabric_write_back_seq extends axi4_virtual_fabric_base_seq;
  `uvm_object_utils(axi4_virtual_fabric_write_back_seq)

  //-------------------------------------------------------
  // Externally defined Tasks and Functions
  //-------------------------------------------------------
  extern function new(string name = "axi4_virtual_fabric_write_back_seq");
  extern virtual function void get_master_lines(int master, ref bit [ADDRESS_WIDTH-1:0] lines[$]);
  extern task body();
endclass : axi4_virtual_fabric_write_back_seq

//--------------------------------------------------------------------------------------------
// Construct: new
// Initialises new memory for the object
//
// Parameters:
//  name - axi4_virtual_fabric_write_back_seq
//--------------------------------------------------------------------------------------------
function axi4_virtual_fabric_write_back_seq::new(string name = "axi4_virtual_fabric_write_back_seq");
  super.new(name);
endfunction : new

//--------------------------------------------------------------------------------------------
// Function: get_master_lines
// All the lines of each slave that share one cache set. Every master uses another set
//
// Parameters:
//  master - number of the master
//  lines  - returned line addresses
//--------------------------------------------------------------------------------------------
function void axi4_virtual_fabric_write_back_seq::get_master_lines(int master, ref bit [ADDRESS_WIDTH-1:0] lines[$]);
  int tagsPerSlave = (2**SLAVE_MEMORY_SIZE)/(CACHE_SETS*CACHE_LINE_BYTES);

  lines.delete();
  for(int slave=0; slave<NO_OF_SLAVES; slave++) begin
    for(int tagIndex=0; tagIndex<tagsPerSlave; tagIndex++) begin
      lines.push_back(get_line_addr(slave, master, tagIndex));
    end
  end
endfunction : get_master_lines

//--------------------------------------------------------------------------------------------
// Task - body
// Runs the slave responders in the background and drives the masters
//--------------------------------------------------------------------------------------------
task axi4_virtual_fabric_write_back_seq::body();
  super.body();

  `uvm_info(get_type_name(), $sformatf("Starting FABRIC WRITE BACK | masters=%0d slaves=%0d wr_size=%s wr_burst=%s rd_size=%s rd_burst=%s",
            NO_OF_MASTERS, NO_OF_SLAVES, writeTranSize.name(), writeBurstType.name(), readTranSize.name(), readBurstType.name()), UVM_LOW)

  //slave write and read responders keep running in the background
  start_slave_write_responders();
  start_slave_read_responders();

  //one master at a time: the cache accepts an address during a write back without allocating
  //an mshr for it, so there should be no other traffic while a line is evicted
  for(int i=0; i<NO_OF_MASTERS; i++) begin
    start_master_write(i);
    start_master_read(i);
  end

endtask : body

`endif
