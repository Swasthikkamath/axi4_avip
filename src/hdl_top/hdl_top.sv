`ifndef HDL_TOP_INCLUDED_
`define HDL_TOP_INCLUDED_

//--------------------------------------------------------------------------------------------
// Module      : HDL Top
// Description : Has a interface master and slave agent bfm.
//--------------------------------------------------------------------------------------------

module hdl_top;

  import uvm_pkg::*;
  import axi4_globals_pkg::*;
  `include "uvm_macros.svh"

  //-------------------------------------------------------
  // Elaboration checks on the topology parameters
  //-------------------------------------------------------
  generate
    // awid_e, bid_e, arid_e and rid_e have labels for 0 to 127 only
    if(EXT_ID_WIDTH > 7) begin : CHECK_EXT_ID_WIDTH
      $error("EXT_ID_WIDTH=%0d is above 7 : the id enums only cover 0 to 127", EXT_ID_WIDTH);
    end
`ifdef AXI_MODE_b2b
    if(NO_OF_MASTERS < 2) begin : CHECK_NO_OF_MASTERS
      $error("NO_OF_MASTERS=%0d : the fabric needs at least 2 masters", NO_OF_MASTERS);
    end
    if(NO_OF_SLAVES < 2) begin : CHECK_NO_OF_SLAVES
      $error("NO_OF_SLAVES=%0d : the fabric scoreboard needs at least 2 slaves", NO_OF_SLAVES);
    end
    if(DATA_WIDTH != 32) begin : CHECK_DATA_WIDTH
      $error("DATA_WIDTH=%0d : the fabric path is supported at 32 bits only", DATA_WIDTH);
    end
`endif
  endgenerate

  //-------------------------------------------------------
  // Clock Reset Initialization
  //-------------------------------------------------------
  bit aclk;
  bit aresetn;

  //-------------------------------------------------------
  // System Clock Generation
  //-------------------------------------------------------
  initial begin
    aclk = 1'b0;
    forever #10 aclk = ~aclk;
  end

  //-------------------------------------------------------
  // System Reset Generation
  // Active low reset
  //-------------------------------------------------------
  initial begin
    aresetn = 1'b1;
    #10 aresetn = 1'b0;

    repeat (1) begin
      @(posedge aclk);
    end
    aresetn = 1'b1;
  end
  
  initial begin
    $dumpfile("waveform.vcd");      // name of the VCD file
    $dumpvars(0, hdl_top);    // dump variables from the testbench top
  end

  // Variable : intf
  // axi4 Interface Instantiation
  axi4_if intf(.aclk(aclk),
               .aresetn(aresetn));
               
  //-------------------------------------------------------
  // AXI4  No of Master and Slaves Agent Instantiation
  //-------------------------------------------------------
  genvar i;
  generate
    for (i=0; i<NO_OF_MASTERS; i++) begin : axi4_master_agent_bfm
      axi4_master_agent_bfm #(.MASTER_ID(i)) axi4_master_agent_bfm_h(intf);
      defparam axi4_master_agent_bfm[i].axi4_master_agent_bfm_h.MASTER_ID = i;
    end
    for (i=0; i<NO_OF_SLAVES; i++) begin : axi4_slave_agent_bfm
      axi4_slave_agent_bfm #(.SLAVE_ID(i)) axi4_slave_agent_bfm_h(intf);
      defparam axi4_slave_agent_bfm[i].axi4_slave_agent_bfm_h.SLAVE_ID = i;
    end
  endgenerate
  
endmodule : hdl_top

`endif

