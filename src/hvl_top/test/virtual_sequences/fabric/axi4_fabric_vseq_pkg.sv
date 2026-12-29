`ifndef AXI4_FABRIC_VSEQ_PKG_INCLUDED_
`define AXI4_FABRIC_VSEQ_PKG_INCLUDED_

//-----------------------------------------------------------------------------------------
// Package: axi4_fabric_vseq_pkg
// Description:
// Includes all the virtual sequences run by the masters and slaves of the interconnect fabric
//-------------------------------------------------------------------------------------------
package axi4_fabric_vseq_pkg;

  //-------------------------------------------------------
  // Import uvm package
  //-------------------------------------------------------
  `include "uvm_macros.svh"
  import uvm_pkg::*;
  import axi4_master_pkg::*;
  import axi4_slave_pkg::*;
  import axi4_master_seq_pkg::*;
  import axi4_slave_seq_pkg::*;
  import axi4_env_pkg::*;
  import axi4_globals_pkg::*;

  //-------------------------------------------------------
  // Importing the required virtual sequences
  //-------------------------------------------------------
  import axi4_vseq_base_pkg::*;
  `include "axi4_virtual_fabric_base_seq.sv"
  `include "axi4_virtual_fabric_write_seq.sv"
  `include "axi4_virtual_fabric_read_seq.sv"
  `include "axi4_virtual_fabric_write_read_seq.sv"
  `include "axi4_virtual_fabric_write_back_seq.sv"

endpackage : axi4_fabric_vseq_pkg

`endif
