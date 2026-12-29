`ifndef AXI4_VIRTUAL_BACK_TO_BACK_BASE_SEQ_INCLUDED_
`define AXI4_VIRTUAL_BACK_TO_BACK_BASE_SEQ_INCLUDED_

//--------------------------------------------------------------------------------------------
// Class: axi4_virtual_back_to_back_base_seq
// Slave responders shared by the back to back virtual sequences
//--------------------------------------------------------------------------------------------
class axi4_virtual_back_to_back_base_seq extends axi4_virtual_base_seq;
  `uvm_object_utils(axi4_virtual_back_to_back_base_seq)

  //-------------------------------------------------------
  // Externally defined Tasks and Functions
  //-------------------------------------------------------
  extern function new(string name = "axi4_virtual_back_to_back_base_seq");
  extern virtual function void setup_slave_response_mode();
  extern virtual task start_slave_responders();
endclass : axi4_virtual_back_to_back_base_seq

//--------------------------------------------------------------------------------------------
// Construct: new
// Initialises new memory for the object
//
// Parameters:
//  name - axi4_virtual_back_to_back_base_seq
//--------------------------------------------------------------------------------------------
function axi4_virtual_back_to_back_base_seq::new(string name = "axi4_virtual_back_to_back_base_seq");
  super.new(name);
endfunction : new

//--------------------------------------------------------------------------------------------
// Function - setup_slave_response_mode
// The outstanding tests select RESP_OUT_OF_ORDER for slave 0. In that mode the slave driver
// proxy holds its first response until activeTransactionCapacity requests are waiting, but
// the fabric does not keep that many requests open towards one slave, so the slave would
// never answer. The slaves respond in order behind the fabric.
//--------------------------------------------------------------------------------------------
function void axi4_virtual_back_to_back_base_seq::setup_slave_response_mode();
  foreach(env_cfg_h.axi4_slave_agent_cfg_h[s]) begin
    if(env_cfg_h.axi4_slave_agent_cfg_h[s].slave_response_mode == RESP_OUT_OF_ORDER) begin
      `uvm_info(get_type_name(), $sformatf("Slave[%0d] : RESP_OUT_OF_ORDER replaced by RESP_IN_ORDER behind the fabric", s), UVM_NONE)
      env_cfg_h.axi4_slave_agent_cfg_h[s].slave_response_mode = RESP_IN_ORDER;
    end
  end
endfunction : setup_slave_response_mode

//--------------------------------------------------------------------------------------------
// Task - start_slave_responders
// Starts one write and one read responder per slave and returns, the responders keep running
// Both are needed in every test : a write miss makes the cache read the line from the slave,
// and a read miss can make it write a dirty line back
//--------------------------------------------------------------------------------------------
task axi4_virtual_back_to_back_base_seq::start_slave_responders();

  setup_slave_response_mode();

  foreach (p_sequencer.axi4_slave_write_seqr_arr_h[s]) begin
    automatic int si = s;
    fork
      forever begin
        axi4_slave_base_seq seq;
        seq = axi4_slave_base_seq::type_id::create($sformatf("slave_wr_seq_%0d", si));
        seq.writeOrRead       = WRITE;
        seq.writeTransferType = writeTransferType;
        seq.start(p_sequencer.axi4_slave_write_seqr_arr_h[si]);
      end
    join_none
  end

  foreach (p_sequencer.axi4_slave_read_seqr_arr_h[s]) begin
    automatic int si = s;
    fork
      forever begin
        axi4_slave_base_seq seq;
        seq = axi4_slave_base_seq::type_id::create($sformatf("slave_rd_seq_%0d", si));
        seq.writeOrRead      = READ;
        seq.readTransferType = readTransferType;
        seq.start(p_sequencer.axi4_slave_read_seqr_arr_h[si]);
      end
    join_none
  end

endtask : start_slave_responders

`endif
