`ifndef AXI4_VIRTUAL_BACK_TO_BACK_WRITE_SEQ_INCLUDED_
`define AXI4_VIRTUAL_BACK_TO_BACK_WRITE_SEQ_INCLUDED_

//--------------------------------------------------------------------------------------------
// Class: axi4_virtual_back_to_back_write_seq
// Creates and starts the master write and slave write responder sequences
//--------------------------------------------------------------------------------------------
class axi4_virtual_back_to_back_write_seq extends axi4_virtual_back_to_back_base_seq;
  `uvm_object_utils(axi4_virtual_back_to_back_write_seq)

  //Variable: axi4_master_write_seq_h
  //One master write sequence handle per master agent
  axi4_master_base_seq axi4_master_write_seq_h[];

  //-------------------------------------------------------
  // Externally defined Tasks and Functions
  //-------------------------------------------------------
  extern function new(string name = "axi4_virtual_back_to_back_write_seq");
  extern task body();
endclass : axi4_virtual_back_to_back_write_seq

//--------------------------------------------------------------------------------------------
// Construct: new
// Initialises new memory for the object
//
// Parameters:
//  name - axi4_virtual_back_to_back_write_seq
//--------------------------------------------------------------------------------------------
function axi4_virtual_back_to_back_write_seq::new(string name = "axi4_virtual_back_to_back_write_seq");
  super.new(name);
endfunction : new

//--------------------------------------------------------------------------------------------
// Task - body
// Runs all slave responders in the background and drives write on every master
//--------------------------------------------------------------------------------------------
task axi4_virtual_back_to_back_write_seq::body();
  super.body();

  //A write miss reads the line from the slave, the test sets only the write transfer type
  readTransferType = (writeTransferType == OUTSTANDING_WRITE) ? OUTSTANDING_READ : NON_OUTSTANDING_READ;

  axi4_master_write_seq_h = new[p_sequencer.axi4_master_write_seqr_arr_h.size()];
  foreach (axi4_master_write_seq_h[m]) begin
    axi4_master_write_seq_h[m] = axi4_master_base_seq::type_id::create($sformatf("axi4_master_write_seq_h[%0d]", m));
    axi4_master_write_seq_h[m].writeTranSize     = writeTranSize;
    axi4_master_write_seq_h[m].writeTransferType = writeTransferType;
    axi4_master_write_seq_h[m].writeBurstType    = writeBurstType;
    axi4_master_write_seq_h[m].writeOrRead       = WRITE;
  end

  `uvm_info(get_type_name(), $sformatf("Starting BACK-TO-BACK WRITE | size=%s burst=%s type=%s",
            writeTranSize.name(), writeBurstType.name(), writeTransferType.name()), UVM_LOW)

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

endtask : body

`endif
