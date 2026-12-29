`ifndef AXI4_VIRTUAL_FABRIC_BASE_SEQ_INCLUDED_
`define AXI4_VIRTUAL_FABRIC_BASE_SEQ_INCLUDED_

//--------------------------------------------------------------------------------------------
// Class: axi4_virtual_fabric_base_seq
// Extends the axi4_virtual_base_seq with what the back to back virtual sequences do for one
// master and one slave, done here for every agent connected to the interconnect
//--------------------------------------------------------------------------------------------
class axi4_virtual_fabric_base_seq extends axi4_virtual_base_seq;
  `uvm_object_utils(axi4_virtual_fabric_base_seq)

  //Geometry of the cache in the interconnect: 64 sets, 4 ways, 16 bytes per line
  localparam int CACHE_LINE_BYTES = 16;
  localparam int CACHE_SETS       = 64;
  localparam int CACHE_WAYS       = 4;

  //Every slave gets its own range of cache sets, the first set of each range is left unused.
  // - the cache writes a dirty line back to the slave of the request that evicts it, so lines
  //   of different slaves should not compete for a set
  // - the cache looks up address 0 while write data is transferred, so line 0 should not be cached
  localparam int SETS_PER_SLAVE = CACHE_SETS/NO_OF_SLAVES;

  //-------------------------------------------------------
  // Externally defined Tasks and Functions
  //-------------------------------------------------------
  extern function new(string name = "axi4_virtual_fabric_base_seq");
  extern function bit [ADDRESS_WIDTH-1:0] get_line_addr(int slave, int setIndex, int tagIndex);
  extern virtual function void get_master_lines(int master, ref bit [ADDRESS_WIDTH-1:0] lines[$]);
  extern task start_slave_write_responders();
  extern task start_slave_read_responders();
  extern task start_master_write(int master);
  extern task start_master_read(int master);
  extern task start_all_masters(tx_type_e writeOrRead);
endclass : axi4_virtual_fabric_base_seq

//--------------------------------------------------------------------------------------------
// Construct: new
// Initialises new memory for the object
//
// Parameters:
//  name - axi4_virtual_fabric_base_seq
//--------------------------------------------------------------------------------------------
function axi4_virtual_fabric_base_seq::new(string name = "axi4_virtual_fabric_base_seq");
  super.new(name);
endfunction : new

//--------------------------------------------------------------------------------------------
// Function: get_line_addr
// Returns the address of a cache line
//
// Parameters:
//  slave    - slave that holds the line
//  setIndex - set, counted inside the range of the slave: 0 to SETS_PER_SLAVE-2
//  tagIndex - lines with the same setIndex and another tagIndex compete for the same set
//--------------------------------------------------------------------------------------------
function bit [ADDRESS_WIDTH-1:0] axi4_virtual_fabric_base_seq::get_line_addr(int slave, int setIndex, int tagIndex);
  return slave * (2**SLAVE_MEMORY_SIZE)
         + tagIndex * CACHE_SETS * CACHE_LINE_BYTES
         + (slave * SETS_PER_SLAVE + 1 + setIndex) * CACHE_LINE_BYTES;
endfunction : get_line_addr

//--------------------------------------------------------------------------------------------
// Function: get_master_lines
// Lines accessed by a master: MASTER_TRANSACTION_WRITE_ISSUE_COUNT lines that alternate
// between the slaves. No line is shared with another master and all of them fit in the cache
//
// Parameters:
//  master - number of the master
//  lines  - returned line addresses
//--------------------------------------------------------------------------------------------
function void axi4_virtual_fabric_base_seq::get_master_lines(int master, ref bit [ADDRESS_WIDTH-1:0] lines[$]);
  int setsUsed      = SETS_PER_SLAVE - 1;
  int linesPerSlave = (MASTER_TRANSACTION_WRITE_ISSUE_COUNT + NO_OF_SLAVES - 1)/NO_OF_SLAVES;

  if(NO_OF_MASTERS * linesPerSlave > setsUsed * CACHE_WAYS) begin
    `uvm_fatal(get_type_name(), $sformatf("%0d lines for each of the %0d masters do not fit in the cache",
               linesPerSlave, NO_OF_MASTERS))
  end

  lines.delete();
  for(int i=0; i<MASTER_TRANSACTION_WRITE_ISSUE_COUNT; i++) begin
    int lineIndex = master * linesPerSlave + i/NO_OF_SLAVES;
    lines.push_back(get_line_addr(i%NO_OF_SLAVES, lineIndex%setsUsed, lineIndex/setsUsed));
  end
endfunction : get_master_lines

//--------------------------------------------------------------------------------------------
// Task: start_slave_write_responders
// Keeps a write responder running in the background on every slave, for the write backs
//--------------------------------------------------------------------------------------------
task axi4_virtual_fabric_base_seq::start_slave_write_responders();
  for(int i=0; i<NO_OF_SLAVES; i++) begin
    automatic int slave = i;
    fork
      begin : SLAVE_WRITE_RESP
        axi4_slave_base_seq axi4_slave_write_seq_h;
        forever begin
          axi4_slave_write_seq_h = axi4_slave_base_seq::type_id::create("axi4_slave_write_seq_h");
          axi4_slave_write_seq_h.writeOrRead       = WRITE;
          axi4_slave_write_seq_h.writeTransferType = NON_OUTSTANDING_WRITE;
          axi4_slave_write_seq_h.start(p_sequencer.axi4_slave_write_seqr_arr_h[slave]);
        end
      end
    join_none
  end
endtask : start_slave_write_responders

//--------------------------------------------------------------------------------------------
// Task: start_slave_read_responders
// Keeps a read responder running in the background on every slave, for the cache refills
//--------------------------------------------------------------------------------------------
task axi4_virtual_fabric_base_seq::start_slave_read_responders();
  for(int i=0; i<NO_OF_SLAVES; i++) begin
    automatic int slave = i;
    fork
      begin : SLAVE_READ_RESP
        axi4_slave_base_seq axi4_slave_read_seq_h;
        forever begin
          axi4_slave_read_seq_h = axi4_slave_base_seq::type_id::create("axi4_slave_read_seq_h");
          axi4_slave_read_seq_h.writeOrRead      = READ;
          axi4_slave_read_seq_h.readTransferType = NON_OUTSTANDING_READ;
          axi4_slave_read_seq_h.start(p_sequencer.axi4_slave_read_seqr_arr_h[slave]);
        end
      end
    join_none
  end
endtask : start_slave_read_responders

//--------------------------------------------------------------------------------------------
// Task: start_master_write
// Writes all the lines of one master
//
// Parameters:
//  master - number of the master
//--------------------------------------------------------------------------------------------
task axi4_virtual_fabric_base_seq::start_master_write(int master);
  axi4_fabric_master_seq axi4_master_write_seq_h;
  axi4_master_write_seq_h = axi4_fabric_master_seq::type_id::create($sformatf("axi4_master_write_seq_h[%0d]",master));

  axi4_master_write_seq_h.writeTranSize     = writeTranSize;
  axi4_master_write_seq_h.writeTransferType = writeTransferType;
  axi4_master_write_seq_h.writeBurstType    = writeBurstType;
  axi4_master_write_seq_h.writeOrRead       = WRITE;
  get_master_lines(master, axi4_master_write_seq_h.lineAddrQueue);

  axi4_master_write_seq_h.start(p_sequencer.axi4_master_write_seqr_arr_h[master]);
endtask : start_master_write

//--------------------------------------------------------------------------------------------
// Task: start_master_read
// Reads all the lines of one master
//
// Parameters:
//  master - number of the master
//--------------------------------------------------------------------------------------------
task axi4_virtual_fabric_base_seq::start_master_read(int master);
  axi4_fabric_master_seq axi4_master_read_seq_h;
  axi4_master_read_seq_h = axi4_fabric_master_seq::type_id::create($sformatf("axi4_master_read_seq_h[%0d]",master));

  axi4_master_read_seq_h.readTranSize     = readTranSize;
  axi4_master_read_seq_h.readTransferType = readTransferType;
  axi4_master_read_seq_h.readBurstType    = readBurstType;
  axi4_master_read_seq_h.writeOrRead      = READ;
  get_master_lines(master, axi4_master_read_seq_h.lineAddrQueue);

  axi4_master_read_seq_h.start(p_sequencer.axi4_master_read_seqr_arr_h[master]);
endtask : start_master_read

//--------------------------------------------------------------------------------------------
// Task: start_all_masters
// Runs the writes or the reads of all the masters in parallel and waits for all of them.
// The outer fork join keeps "wait fork" from waiting for the slave responders
//
// Parameters:
//  writeOrRead - transfers to start
//--------------------------------------------------------------------------------------------
task axi4_virtual_fabric_base_seq::start_all_masters(tx_type_e writeOrRead);
  fork
    begin
      for(int i=0; i<NO_OF_MASTERS; i++) begin
        automatic int master = i;
        fork
          begin
            if(writeOrRead == WRITE)
              start_master_write(master);
            else
              start_master_read(master);
          end
        join_none
      end
      wait fork;
    end
  join
endtask : start_all_masters

`endif
