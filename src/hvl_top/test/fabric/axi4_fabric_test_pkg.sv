`ifndef AXI4_FABRIC_TEST_PKG_INCLUDED_
`define AXI4_FABRIC_TEST_PKG_INCLUDED_

//-----------------------------------------------------------------------------------------
// Package: axi4_fabric_test_pkg
// Description:
// Includes all the tests run for the interconnect fabric verification
//--------------------------------------------------------------------------------------------
package axi4_fabric_test_pkg;

  //-------------------------------------------------------
  // Import uvm package
  //-------------------------------------------------------
  `include "uvm_macros.svh"
  import uvm_pkg::*;
  import axi4_globals_pkg::*;
  import axi4_master_pkg::*;
  import axi4_slave_pkg::*;
  import axi4_env_pkg::*;
  import axi4_master_seq_pkg::*;
  import axi4_slave_seq_pkg::*;
  import axi4_fabric_vseq_pkg::*;

  //base test comes from the shared base package
  import axi4_test_base_pkg::*;

  //-------------------------------------------------------
  // Fabric tests
  //-------------------------------------------------------
  `include "axi4_fabric_write_test.sv"
  `include "axi4_fabric_read_test.sv"
  `include "axi4_fabric_write_read_test.sv"
  `include "axi4_fabric_write_back_test.sv"

endpackage : axi4_fabric_test_pkg

`endif
