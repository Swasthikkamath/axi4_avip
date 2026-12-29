`ifndef AXI4_FABRIC_MASTER_SEQ_INCLUDED_
`define AXI4_FABRIC_MASTER_SEQ_INCLUDED_

//--------------------------------------------------------------------------------------------
// Class: axi4_fabric_master_seq
// Master sequence for the interconnect. It is the axi4_master_base_seq with
//  - one transaction for each cache line given by the virtual sequence in lineAddrQueue
//  - only transfers that the cache supports: 32 bit aligned beats, INCR, inside one 16 byte
//    line, write back read and write allocate
//  - response count kept per instance, as the static counters of the base sequence can not be
//    shared by masters running in parallel
//--------------------------------------------------------------------------------------------
class axi4_fabric_master_seq extends axi4_master_base_seq;
  `uvm_object_utils(axi4_fabric_master_seq)

  //Variable: lineAddrQueue
  //Address of the cache lines to access, in order
  bit [ADDRESS_WIDTH-1:0] lineAddrQueue[$];

  //Variable: numGotResp
  //Number of responses received by this sequence
  int numGotResp;

  //-------------------------------------------------------
  // Externally defined Tasks and Functions
  //-------------------------------------------------------
  extern function new(string name = "axi4_fabric_master_seq");
  extern task body();
endclass : axi4_fabric_master_seq

//--------------------------------------------------------------------------------------------
// Construct: new
// Initializes the axi4_fabric_master_seq class object
//
// Parameters:
//  name - axi4_fabric_master_seq
//--------------------------------------------------------------------------------------------
function axi4_fabric_master_seq::new(string name = "axi4_fabric_master_seq");
  super.new(name);
endfunction : new

//--------------------------------------------------------------------------------------------
// Task: body
// Drives one write or read for each entry of lineAddrQueue and waits for all the responses.
// super.body() is not called as it would run the 1 to 1 stimulus
//--------------------------------------------------------------------------------------------
task axi4_fabric_master_seq::body();
  set_response_queue_depth(-1);
  numGotResp = 0;

  foreach(lineAddrQueue[i]) begin
    automatic int id;
    automatic bit [ADDRESS_WIDTH-1:0] lineAddr = lineAddrQueue[i];

    req = axi4_master_tx::type_id::create("req");
    start_item(req);

    if(writeOrRead == WRITE) begin
      if(!req.randomize() with {req.awsize == writeTranSize;
                                req.tx_type == writeOrRead;
                                req.transfer_type == writeTransferType;
                                req.awburst == writeBurstType;
                                req.awid < 2**ID_WIDTH;
                                req.awcache == WRITE_BACK_ALLOCATE;
                                req.awqos == 0;
                                req.awaddr[ADDRESS_WIDTH-1:4] == lineAddr[ADDRESS_WIDTH-1:4];
                                req.awaddr[1:0] == 0;
                                req.awlen inside {0,1,3};
                                req.awaddr[3:2] + req.awlen <= 3;
                                foreach(wdata[j]) wdata[j] != 0;}) begin
        `uvm_fatal(get_type_name(), $sformatf("Randomization failed for WRITE axi4_master_tx (line=0x%0h size=%s burst=%s type=%s)",
                   lineAddr, writeTranSize.name(), writeBurstType.name(), writeTransferType.name()))
      end
    end
    else begin
      if(!req.randomize() with {req.arsize == readTranSize;
                                req.tx_type == writeOrRead;
                                req.transfer_type == readTransferType;
                                req.arburst == readBurstType;
                                req.arid < 2**ID_WIDTH;
                                req.arcache == READ_BACK_ALLOCATE;
                                req.arqos == 0;
                                req.araddr[ADDRESS_WIDTH-1:4] == lineAddr[ADDRESS_WIDTH-1:4];
                                req.araddr[1:0] == 0;
                                req.arlen inside {0,1,3};
                                req.araddr[3:2] + req.arlen <= 3;}) begin
        `uvm_fatal(get_type_name(), $sformatf("Randomization failed for READ axi4_master_tx (line=0x%0h size=%s burst=%s type=%s)",
                   lineAddr, readTranSize.name(), readBurstType.name(), readTransferType.name()))
      end
    end

    finish_item(req);
    id = req.get_transaction_id();

    fork
      begin
        RSP rsp;
        get_response(rsp,id);
        numGotResp++;
        `uvm_info(get_type_name(), $sformatf("%s response received, count = %0d", writeOrRead.name(), numGotResp), UVM_MEDIUM)
      end
    join_none
  end

  wait(numGotResp == lineAddrQueue.size());
endtask : body

`endif
