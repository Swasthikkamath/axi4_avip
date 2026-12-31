`ifndef AXI4_FABRIC_ARB_IF_INCLUDED_
`define AXI4_FABRIC_ARB_IF_INCLUDED_

//--------------------------------------------------------------------------------------------
// Interface : axi4_fabric_arb_if
// Read only view of the fabric arbitration for the fabric scoreboard.
// The address monitors only see accepted requests. To judge an arbitration decision the
// scoreboard also has to know which masters were waiting, and with which QoS.
// The line requests are the requests between the line splitter and the cache, one per cache
// line. They show which lines a burst looked up, when, and whether the cache had them.
//--------------------------------------------------------------------------------------------
interface axi4_fabric_arb_if(input logic aclk, input logic aresetn);

  import axi4_globals_pkg::*;

  // Requests, one entry per master
  logic [NO_OF_MASTERS-1:0]                    awvalid;
  logic [NO_OF_MASTERS-1:0][ADDRESS_WIDTH-1:0] awaddr;
  logic [NO_OF_MASTERS-1:0][3:0]               awqos;
  logic [NO_OF_MASTERS-1:0]                    arvalid;
  logic [NO_OF_MASTERS-1:0][ADDRESS_WIDTH-1:0] araddr;
  logic [NO_OF_MASTERS-1:0][3:0]               arqos;

  // Grants, one entry per slave port
  logic [NO_OF_SLAVES-1:0]       wr_grant_valid;
  logic [NO_OF_SLAVES-1:0][31:0] wr_grant_master;
  logic [NO_OF_SLAVES-1:0]       rd_grant_valid;
  logic [NO_OF_SLAVES-1:0][31:0] rd_grant_master;

  // Accepted line requests, one entry per slave port. hit : served by the line alone
  logic [NO_OF_SLAVES-1:0]                                   line_aw, line_aw_hit;
  logic [NO_OF_SLAVES-1:0][EXT_ID_WIDTH-1:0]                 line_awid;
  logic [NO_OF_SLAVES-1:0][ADDRESS_WIDTH-1:0]                line_awaddr;
  logic [NO_OF_SLAVES-1:0][7:0]                              line_awlen;
  logic [NO_OF_SLAVES-1:0][2:0]                              line_awsize;
  logic [NO_OF_SLAVES-1:0]                                   line_w, line_wlast;
  logic [NO_OF_SLAVES-1:0][FABRIC_CACHE_DATA_WIDTH-1:0]      line_wdata;
  logic [NO_OF_SLAVES-1:0][(FABRIC_CACHE_DATA_WIDTH/8)-1:0]  line_wstrb;
  logic [NO_OF_SLAVES-1:0]                                   line_b;
  logic [NO_OF_SLAVES-1:0][EXT_ID_WIDTH-1:0]                 line_bid;
  logic [NO_OF_SLAVES-1:0][1:0]                              line_bresp;
  logic [NO_OF_SLAVES-1:0]                                   line_ar, line_ar_hit;
  logic [NO_OF_SLAVES-1:0][EXT_ID_WIDTH-1:0]                 line_arid;
  logic [NO_OF_SLAVES-1:0][ADDRESS_WIDTH-1:0]                line_araddr;
  logic [NO_OF_SLAVES-1:0][7:0]                              line_arlen;
  logic [NO_OF_SLAVES-1:0][2:0]                              line_arsize;
  logic [NO_OF_SLAVES-1:0]                                   line_r, line_rlast;
  logic [NO_OF_SLAVES-1:0][EXT_ID_WIDTH-1:0]                 line_rid;
  logic [NO_OF_SLAVES-1:0][FABRIC_CACHE_DATA_WIDTH-1:0]      line_rdata;
  logic [NO_OF_SLAVES-1:0][1:0]                              line_rresp;

  clocking arbCb @(posedge aclk);
    default input #1step;
    input aresetn;
    input awvalid, awaddr, awqos, arvalid, araddr, arqos;
    input wr_grant_valid, wr_grant_master, rd_grant_valid, rd_grant_master;
    input line_aw, line_aw_hit, line_awid, line_awaddr, line_awlen, line_awsize;
    input line_w, line_wlast, line_wdata, line_wstrb, line_b, line_bid, line_bresp;
    input line_ar, line_ar_hit, line_arid, line_araddr, line_arlen, line_arsize;
    input line_r, line_rlast, line_rid, line_rdata, line_rresp;
  endclocking : arbCb

endinterface : axi4_fabric_arb_if

`endif
