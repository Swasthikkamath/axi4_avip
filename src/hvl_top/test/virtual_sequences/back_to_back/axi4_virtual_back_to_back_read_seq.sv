`ifndef AXI4_VIRTUAL_BACK_TO_BACK_READ_SEQ_INCLUDED_
`define AXI4_VIRTUAL_BACK_TO_BACK_READ_SEQ_INCLUDED_

//--------------------------------------------------------------------------------------------
// Class: axi4_virtual_back_to_back_read_seq
// Creates and starts the master read and slave read responder sequences
//--------------------------------------------------------------------------------------------
class axi4_virtual_back_to_back_read_seq extends axi4_virtual_back_to_back_base_seq;
  `uvm_object_utils(axi4_virtual_back_to_back_read_seq)

  //Variable: axi4_master_read_seq_h
  //One master read sequence handle per master agent
  axi4_master_base_seq axi4_master_read_seq_h[];

  //-------------------------------------------------------
  // Externally defined Tasks and Functions
  //-------------------------------------------------------
  extern function new(string name = "axi4_virtual_back_to_back_read_seq");
  extern task body();
endclass : axi4_virtual_back_to_back_read_seq

//--------------------------------------------------------------------------------------------
// Construct: new
// Initialises new memory for the object
//
// Parameters:
//  name - axi4_virtual_back_to_back_read_seq
//--------------------------------------------------------------------------------------------
function axi4_virtual_back_to_back_read_seq::new(string name = "axi4_virtual_back_to_back_read_seq");
  super.new(name);
endfunction : new

//--------------------------------------------------------------------------------------------
// Task - body
// Runs all slave responders in the background and drives read on every master
//--------------------------------------------------------------------------------------------
task axi4_virtual_back_to_back_read_seq::body();
  super.body();

  //The write responder runs too, the test sets only the read transfer type
  writeTransferType = (readTransferType == OUTSTANDING_READ) ? OUTSTANDING_WRITE : NON_OUTSTANDING_WRITE;

  axi4_master_read_seq_h = new[p_sequencer.axi4_master_read_seqr_arr_h.size()];
  foreach (axi4_master_read_seq_h[m]) begin
    axi4_master_read_seq_h[m] = axi4_master_base_seq::type_id::create($sformatf("axi4_master_read_seq_h[%0d]", m));
    axi4_master_read_seq_h[m].readTranSize     = readTranSize;
    axi4_master_read_seq_h[m].readTransferType = readTransferType;
    axi4_master_read_seq_h[m].readBurstType    = readBurstType;
    axi4_master_read_seq_h[m].writeOrRead      = READ;
  end

  `uvm_info(get_type_name(), $sformatf("Starting BACK-TO-BACK READ | size=%s burst=%s type=%s",
            readTranSize.name(), readBurstType.name(), readTransferType.name()), UVM_LOW)

  //slave write and read responders keep running in the background
  start_slave_responders();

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
