`ifndef AXI4_FABRIC_ARB_IF_INCLUDED_
`define AXI4_FABRIC_ARB_IF_INCLUDED_

//--------------------------------------------------------------------------------------------
// Interface : axi4_fabric_arb_if
// Read only view of the fabric arbitration for the fabric scoreboard.
// The address monitors only see accepted requests. To judge an arbitration decision the
// scoreboard also has to know which masters were waiting, and with which QoS.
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

  clocking arbCb @(posedge aclk);
    default input #1step;
    input aresetn;
    input awvalid, awaddr, awqos, arvalid, araddr, arqos;
    input wr_grant_valid, wr_grant_master, rd_grant_valid, rd_grant_master;
  endclocking : arbCb

endinterface : axi4_fabric_arb_if

`endif
