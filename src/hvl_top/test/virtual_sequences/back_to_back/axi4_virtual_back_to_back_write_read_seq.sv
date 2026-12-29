`ifndef AXI4_VIRTUAL_BACK_TO_BACK_WRITE_READ_SEQ_INCLUDED_
`define AXI4_VIRTUAL_BACK_TO_BACK_WRITE_READ_SEQ_INCLUDED_

//--------------------------------------------------------------------------------------------
// Class: axi4_virtual_back_to_back_write_read_seq
// Creates and starts the master write/read and slave responder sequences
//--------------------------------------------------------------------------------------------
class axi4_virtual_back_to_back_write_read_seq extends axi4_virtual_back_to_back_base_seq;
  `uvm_object_utils(axi4_virtual_back_to_back_write_read_seq)

  //Variable: axi4_master_write_seq_h
  //One master write sequence handle per master agent
  axi4_master_base_seq axi4_master_write_seq_h[];

  //Variable: axi4_master_read_seq_h
  //One master read sequence handle per master agent
  axi4_master_base_seq axi4_master_read_seq_h[];

  //-------------------------------------------------------
  // Externally defined Tasks and Functions
  //-------------------------------------------------------
  extern function new(string name = "axi4_virtual_back_to_back_write_read_seq");
  extern task body();
endclass : axi4_virtual_back_to_back_write_read_seq

//--------------------------------------------------------------------------------------------
// Construct: new
// Initialises new memory for the object
//
// Parameters:
//  name - axi4_virtual_back_to_back_write_read_seq
//--------------------------------------------------------------------------------------------
function axi4_virtual_back_to_back_write_read_seq::new(string name = "axi4_virtual_back_to_back_write_read_seq");
  super.new(name);
endfunction : new

//--------------------------------------------------------------------------------------------
// Task - body
// Runs all slave responders in the background and drives write and then read on every master
//--------------------------------------------------------------------------------------------
task axi4_virtual_back_to_back_write_read_seq::body();
  super.body();

  axi4_master_write_seq_h = new[p_sequencer.axi4_master_write_seqr_arr_h.size()];
  foreach (axi4_master_write_seq_h[m]) begin
    axi4_master_write_seq_h[m] = axi4_master_base_seq::type_id::create($sformatf("axi4_master_write_seq_h[%0d]", m));
    axi4_master_write_seq_h[m].writeTranSize     = writeTranSize;
    axi4_master_write_seq_h[m].writeTransferType = writeTransferType;
    axi4_master_write_seq_h[m].writeBurstType    = writeBurstType;
    axi4_master_write_seq_h[m].writeOrRead       = WRITE;
  end

  axi4_master_read_seq_h = new[p_sequencer.axi4_master_read_seqr_arr_h.size()];
  foreach (axi4_master_read_seq_h[m]) begin
    axi4_master_read_seq_h[m] = axi4_master_base_seq::type_id::create($sformatf("axi4_master_read_seq_h[%0d]", m));
    axi4_master_read_seq_h[m].readTranSize     = readTranSize;
    axi4_master_read_seq_h[m].readTransferType = readTransferType;
    axi4_master_read_seq_h[m].readBurstType    = readBurstType;
    axi4_master_read_seq_h[m].writeOrRead      = READ;
  end

  `uvm_info(get_type_name(), $sformatf("Starting BACK-TO-BACK WRITE+READ | wr_size=%s rd_size=%s wr_burst=%s rd_burst=%s",
            writeTranSize.name(), readTranSize.name(), writeBurstType.name(), readBurstType.name()), UVM_LOW)

  //slave write and read responders keep running in the background
  start_slave_responders();

  //write on all masters in parallel, continues when every master is done
  //The outer fork-join keeps wait fork away from the slave responders, which never end
  fork
    begin : MASTER_WRITE
      foreach (p_sequencer.axi4_master_write_seqr_arr_h[m]) begin
        automatic int mi = m;
        fork
          axi4_master_write_seq_h[mi].start(p_sequencer.axi4_master_write_seqr_arr_h[mi]);
        join_none
      end
      wait fork;
    end
  join

  //read on all masters in parallel, continues when every master is done
  //The outer fork-join keeps wait fork away from the slave responders, which never end
  fork
    begin : MASTER_READ
      foreach (p_sequencer.axi4_master_read_seqr_arr_h[m]) begin
        automatic int mi = m;
        fork
          axi4_master_read_seq_h[mi].start(p_sequencer.axi4_master_read_seqr_arr_h[mi]);
        join_none
      end
      wait fork;
    end
  join

endtask : body

`endif
