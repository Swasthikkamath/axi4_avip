`ifndef AXI4_BACK_TO_BACK_LINE_CHECK_TEST_INCLUDED_
`define AXI4_BACK_TO_BACK_LINE_CHECK_TEST_INCLUDED_

//--------------------------------------------------------------------------------------------
// Class: axi4_back_to_back_line_check_test
// Read hit, read miss, write hit and write miss on every line of a request. The scoreboard
// checks each lookup, this test also checks that the number of hits and misses is the one
// written down in axi4_virtual_back_to_back_line_check_seq
//--------------------------------------------------------------------------------------------
class axi4_back_to_back_line_check_test extends axi4_base_test;
  `uvm_component_utils(axi4_back_to_back_line_check_test)

  //Variable : axi4_virtual_line_check_seq_h
  axi4_virtual_back_to_back_line_check_seq axi4_virtual_line_check_seq_h;

  //-------------------------------------------------------
  // Externally defined Tasks and Functions
  //-------------------------------------------------------
  extern function new(string name = "axi4_back_to_back_line_check_test", uvm_component parent = null);
  extern virtual task run_phase(uvm_phase phase);
  extern virtual function void check_phase(uvm_phase phase);
  extern function void check_count(string what, int actual, int expected);

endclass : axi4_back_to_back_line_check_test

//--------------------------------------------------------------------------------------------
// Construct: new
//
// Parameters:
//  name - axi4_back_to_back_line_check_test
//  parent - parent under which this component is created
//--------------------------------------------------------------------------------------------
function axi4_back_to_back_line_check_test::new(string name = "axi4_back_to_back_line_check_test",
                                 uvm_component parent = null);
  super.new(name, parent);
endfunction : new

//--------------------------------------------------------------------------------------------
// Task: run_phase
//
// Parameters:
//  phase - uvm phase
//--------------------------------------------------------------------------------------------
task axi4_back_to_back_line_check_test::run_phase(uvm_phase phase);
  axi4_virtual_line_check_seq_h = axi4_virtual_back_to_back_line_check_seq::type_id::create("axi4_virtual_line_check_seq_h");
  phase.raise_objection(this);
  axi4_virtual_line_check_seq_h.start(axi4_env_h.axi4_virtual_seqr_h);
  #200ns;   // the scoreboard finishes the last request
  phase.drop_objection(this);
endtask : run_phase

//--------------------------------------------------------------------------------------------
// Function: check_phase
//--------------------------------------------------------------------------------------------
function void axi4_back_to_back_line_check_test::check_phase(uvm_phase phase);
  super.check_phase(phase);
  check_count("read hits",    axi4_env_h.axi4_scoreboard_h.l3_total_read_hits,    axi4_virtual_line_check_seq_h.expected_read_hits);
  check_count("read misses",  axi4_env_h.axi4_scoreboard_h.l3_total_read_misses,  axi4_virtual_line_check_seq_h.expected_read_misses);
  check_count("write hits",   axi4_env_h.axi4_scoreboard_h.l3_total_write_hits,   axi4_virtual_line_check_seq_h.expected_write_hits);
  check_count("write misses", axi4_env_h.axi4_scoreboard_h.l3_total_write_misses, axi4_virtual_line_check_seq_h.expected_write_misses);
endfunction : check_phase

//--------------------------------------------------------------------------------------------
// Function: check_count
//--------------------------------------------------------------------------------------------
function void axi4_back_to_back_line_check_test::check_count(string what, int actual, int expected);
  if(actual != expected)
    `uvm_error("LINE_CHECK_COUNT", $sformatf("%s : %0d lines, expected %0d", what, actual, expected))
  else
    `uvm_info("LINE_CHECK_COUNT", $sformatf("%s : %0d lines as expected", what, actual), UVM_NONE)
endfunction : check_count

`endif
