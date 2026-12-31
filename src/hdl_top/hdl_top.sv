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
    if(NO_OF_MASTERS < 1) begin : CHECK_NO_OF_MASTERS
      $error("NO_OF_MASTERS=%0d : the fabric needs at least 1 master", NO_OF_MASTERS);
    end
    if(NO_OF_SLAVES < 1) begin : CHECK_NO_OF_SLAVES
      $error("NO_OF_SLAVES=%0d : the fabric needs at least 1 slave", NO_OF_SLAVES);
    end
    if(DATA_WIDTH < 32 || DATA_WIDTH > 1024 || (DATA_WIDTH & (DATA_WIDTH-1)) != 0) begin : CHECK_DATA_WIDTH
      $error("DATA_WIDTH=%0d : the fabric supports 32, 64, 128, 256, 512 and 1024 bits", DATA_WIDTH);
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

`ifdef AXI_MODE_b2b
  //-------------------------------------------------------
  // Back to back : N master interfaces and M slave interfaces
  // with the interconnect fabric between them
  //-------------------------------------------------------
  axi4_if master_if [NO_OF_MASTERS] (.aclk(aclk), .aresetn(aresetn));
  axi4_if slave_if  [NO_OF_SLAVES]  (.aclk(aclk), .aresetn(aresetn));

  axi_interconnect_cache #(
    .NO_OF_MASTERS (NO_OF_MASTERS),
    .NO_OF_SLAVES  (NO_OF_SLAVES),
    .ADDRESS_WIDTH (ADDRESS_WIDTH),
    .DATA_WIDTH    (DATA_WIDTH),
    .ID_WIDTH      (ID_WIDTH),
    .SLAVE_MEM_SIZE(SLAVE_MEMORY_SIZE),
    .CACHE_LINE_SIZE(FABRIC_CACHE_LINE_BYTES),
    .NUM_SETS      (FABRIC_CACHE_SETS),
    .ASSOCIATIVITY (FABRIC_CACHE_WAYS)
  ) axi_interconnect (
    .aclk     (aclk),
    .aresetn  (aresetn),
    .master_if(master_if),
    .slave_if (slave_if)
  );

  // Arbitration and line request view for the fabric scoreboard, observation only
  axi4_fabric_arb_if arb_if (.aclk(aclk), .aresetn(aresetn));

  initial begin
    uvm_config_db#(virtual axi4_fabric_arb_if)::set(null, "*", "axi4_fabric_arb_if", arb_if);
  end

  genvar i;
  generate
    for (i=0; i<NO_OF_MASTERS; i++) begin : MASTER_BFM
      axi4_master_agent_bfm #(.MASTER_ID(i)) axi4_master_agent_bfm_h(master_if[i]);
      // Not driven by the fabric
      assign master_if[i].buser = '0;
      assign master_if[i].ruser = '0;
      assign arb_if.awvalid[i] = axi_interconnect.m_awvalid[i];
      assign arb_if.awaddr[i]  = axi_interconnect.m_awaddr[i];
      assign arb_if.awqos[i]   = axi_interconnect.m_awqos[i];
      assign arb_if.arvalid[i] = axi_interconnect.m_arvalid[i];
      assign arb_if.araddr[i]  = axi_interconnect.m_araddr[i];
      assign arb_if.arqos[i]   = axi_interconnect.m_arqos[i];
    end
    for (i=0; i<NO_OF_SLAVES; i++) begin : SLAVE_BFM
      axi4_slave_agent_bfm #(.SLAVE_ID(i)) axi4_slave_agent_bfm_h(slave_if[i]);
      // Not driven by the fabric
      assign slave_if[i].awuser   = '0;
      assign slave_if[i].wuser    = '0;
      assign slave_if[i].aruser   = '0;
      assign arb_if.wr_grant_valid[i]  = (axi_interconnect.u_ic.wr_active_master[i] != -1);
      assign arb_if.wr_grant_master[i] = axi_interconnect.u_ic.wr_active_master[i];
      assign arb_if.rd_grant_valid[i]  = (axi_interconnect.u_ic.rd_active_master[i] != -1);
      assign arb_if.rd_grant_master[i] = axi_interconnect.u_ic.rd_active_master[i];
      // Line requests, between the line splitter and the cache
      assign arb_if.line_aw[i]      = axi_interconnect.line_awvalid[i] && axi_interconnect.line_awready[i];
      assign arb_if.line_w[i]       = axi_interconnect.line_wvalid[i] && axi_interconnect.line_wready[i];
      assign arb_if.line_b[i]       = axi_interconnect.line_bvalid[i] && axi_interconnect.line_bready[i];
      assign arb_if.line_ar[i]      = axi_interconnect.line_arvalid[i] && axi_interconnect.line_arready[i];
      assign arb_if.line_r[i]       = axi_interconnect.line_rvalid[i] && axi_interconnect.line_rready[i];
      assign arb_if.line_aw_hit[i]  = axi_interconnect.u_cache.wr_cache_hit[i];
      assign arb_if.line_ar_hit[i]  = axi_interconnect.u_cache.rd_cache_hit[i];
      assign arb_if.line_awid[i]    = axi_interconnect.line_awid[i];
      assign arb_if.line_awaddr[i]  = axi_interconnect.line_awaddr[i];
      assign arb_if.line_awlen[i]   = axi_interconnect.line_awlen[i];
      assign arb_if.line_awsize[i]  = axi_interconnect.line_awsize[i];
      assign arb_if.line_wlast[i]   = axi_interconnect.line_wlast[i];
      assign arb_if.line_wdata[i]   = axi_interconnect.line_wdata[i];
      assign arb_if.line_wstrb[i]   = axi_interconnect.line_wstrb[i];
      assign arb_if.line_bid[i]     = axi_interconnect.line_bid[i];
      assign arb_if.line_bresp[i]   = axi_interconnect.line_bresp[i];
      assign arb_if.line_arid[i]    = axi_interconnect.line_arid[i];
      assign arb_if.line_araddr[i]  = axi_interconnect.line_araddr[i];
      assign arb_if.line_arlen[i]   = axi_interconnect.line_arlen[i];
      assign arb_if.line_arsize[i]  = axi_interconnect.line_arsize[i];
      assign arb_if.line_rlast[i]   = axi_interconnect.line_rlast[i];
      assign arb_if.line_rid[i]     = axi_interconnect.line_rid[i];
      assign arb_if.line_rdata[i]   = axi_interconnect.line_rdata[i];
      assign arb_if.line_rresp[i]   = axi_interconnect.line_rresp[i];
    end
  endgenerate
`else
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
`endif

  //-------------------------------------------------------
  // Protocol assertions
  // A bind by type reaches every instance of that type, so it is written once
  // here and not inside the agent bfm, where N agents would bind it N times
  //-------------------------------------------------------
  bind axi4_master_monitor_bfm master_assertions M_A (.aclk(aclk),
                                                      .aresetn(aresetn),
                                                      .awid(awid),
                                                      .awaddr(awaddr),
                                                      .awlen(awlen),
                                                      .awsize(awsize),
                                                      .awburst(awburst),
                                                      .awlock(awlock),
                                                      .awcache(awcache),
                                                      .awprot(awprot),
                                                      .awvalid(awvalid),
                                                      .awready(awready),
                                                      .wdata(wdata),
                                                      .wstrb(wstrb),
                                                      .wlast(wlast),
                                                      .wuser(wuser),
                                                      .wvalid(wvalid),
                                                      .wready(wready),
                                                      .bid(bid),
                                                      .buser(buser),
                                                      .bvalid(bvalid),
                                                      .bready(bready),
                                                      .bresp(bresp),
                                                      .arid(arid),
                                                      .araddr(araddr),  
                                                      .arlen(arlen),   
                                                      .arsize(arsize), 
                                                      .arburst(arburst), 
                                                      .arlock(arlock),  
                                                      .arcache(arcache), 
                                                      .arprot(arprot),
                                                      .arqos(arqos),   
                                                      .arregion(arregion), 
                                                      .aruser(aruser),  
                                                      .arvalid(arvalid), 
                                                      .arready(arready),
                                                      .rid(rid),
                                                      .rdata(rdata),
                                                      .rresp(rresp),
                                                      .rlast(rlast),
                                                      .ruser(ruser),
                                                      .rvalid(rvalid),
                                                      .rready(rready)
                                                    );

  bind axi4_slave_monitor_bfm slave_assertions S_A (.aclk(aclk),
                                                   .aresetn(aresetn),
                                                   .awid(awid),
                                                   .awaddr(awaddr),
                                                   .awlen(awlen),
                                                   .awsize(awsize),
                                                   .awburst(awburst),
                                                   .awlock(awlock),
                                                   .awcache(awcache),
                                                   .awprot(awprot),
                                                   .awvalid(awvalid),
                                                   .awready(awready),
                                                   .wdata(wdata),
                                                   .wstrb(wstrb),
                                                   .wlast(wlast),
                                                   .wuser(wuser),
                                                   .wvalid(wvalid),
                                                   .wready(wready),
                                                   .bid(bid),
                                                   .buser(buser),
                                                   .bvalid(bvalid),
                                                   .bready(bready),
                                                   .bresp(bresp),
                                                   .arid(arid),
                                                   .araddr(araddr),  
                                                   .arlen(arlen),   
                                                   .arsize(arsize), 
                                                   .arburst(arburst), 
                                                   .arlock(arlock),  
                                                   .arcache(arcache), 
                                                   .arprot(arprot),
                                                   .arqos(arqos),   
                                                   .arregion(arregion), 
                                                   .aruser(aruser),  
                                                   .arvalid(arvalid), 
                                                   .arready(arready),
                                                   .rid(rid),
                                                   .rdata(rdata),
                                                   .rresp(rresp),
                                                   .rlast(rlast),
                                                   .ruser(ruser),
                                                   .rvalid(rvalid),
                                                   .rready(rready)
                                                  );

endmodule : hdl_top

`endif

