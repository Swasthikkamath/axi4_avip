`ifndef AXI4_VIRTUAL_BACK_TO_BACK_LINE_CHECK_SEQ_INCLUDED_
`define AXI4_VIRTUAL_BACK_TO_BACK_LINE_CHECK_SEQ_INCLUDED_

//--------------------------------------------------------------------------------------------
// Class: axi4_fabric_directed_seq
// One write or read of a given number of bytes, returns after its response
//--------------------------------------------------------------------------------------------
class axi4_fabric_directed_seq extends uvm_sequence #(axi4_master_tx);
  `uvm_object_utils(axi4_fabric_directed_seq)

  tx_type_e               writeOrRead;
  bit [ADDRESS_WIDTH-1:0] address;
  int                     bytes;
  int                     size;      // AxSIZE

  extern function new(string name = "axi4_fabric_directed_seq");
  extern task body();
endclass : axi4_fabric_directed_seq

//--------------------------------------------------------------------------------------------
// Construct: new
//--------------------------------------------------------------------------------------------
function axi4_fabric_directed_seq::new(string name = "axi4_fabric_directed_seq");
  super.new(name);
endfunction : new

//--------------------------------------------------------------------------------------------
// Task - body
//--------------------------------------------------------------------------------------------
task axi4_fabric_directed_seq::body();
  int beats;
  RSP response;
  beats = bytes >> size;

  req = axi4_master_tx::type_id::create("req");
  start_item(req);
  if(writeOrRead == WRITE) begin
    if(!req.randomize() with {req.tx_type       == WRITE;
                              req.transfer_type == NON_OUTSTANDING_WRITE;
                              req.awburst       == WRITE_INCR;
                              req.awaddr        == local::address;
                              int'(req.awsize)  == local::size;
                              int'(req.awlen)   == local::beats - 1;})
      `uvm_fatal(get_type_name(), $sformatf("Randomization failed for WRITE addr=0x%0h bytes=%0d size=%0d", address, bytes, size))
  end
  else begin
    if(!req.randomize() with {req.tx_type       == READ;
                              req.transfer_type == NON_OUTSTANDING_READ;
                              req.arburst       == READ_INCR;
                              req.araddr        == local::address;
                              int'(req.arsize)  == local::size;
                              int'(req.arlen)   == local::beats - 1;})
      `uvm_fatal(get_type_name(), $sformatf("Randomization failed for READ addr=0x%0h bytes=%0d size=%0d", address, bytes, size))
  end
  finish_item(req);
  get_response(response, req.get_transaction_id());
endtask : body

//--------------------------------------------------------------------------------------------
// Class: axi4_virtual_back_to_back_line_check_seq
// Master 0 sends requests of 64 and 128 bytes to slave 0, one after the other, on an empty
// cache. A line is 64 bytes, so a request of 128 bytes needs two lookups. At 1024 bits that
// is one beat, at 32 bits it is 32 beats. The result of every lookup is known :
//
//    request                        first line   second line
//    read   64 bytes at base+0x000  miss
//    read  128 bytes at base+0x000  hit          miss
//    read  128 bytes at base+0x000  hit          hit
//    write 128 bytes at base+0x000  hit          hit
//    read  128 bytes at base+0x000  hit          hit         reads the written data
//    write  64 bytes at base+0x080  miss
//    write 128 bytes at base+0x080  hit          miss
//    read  128 bytes at base+0x080  hit          hit         reads the written data
//    write 128 bytes at base+0x100  miss         miss
//    read  128 bytes at base+0x100  hit          hit         reads the written data
//    read  128 bytes at base+0x1C0  miss         miss        crosses a 128 byte boundary
//    read  128 bytes at base+0x1C0  hit          hit
//--------------------------------------------------------------------------------------------
class axi4_virtual_back_to_back_line_check_seq extends axi4_virtual_back_to_back_base_seq;
  `uvm_object_utils(axi4_virtual_back_to_back_line_check_seq)

  // Sum of the table above
  int expected_read_hits    = 11;
  int expected_read_misses  = 4;
  int expected_write_hits   = 3;
  int expected_write_misses = 4;

  bit [ADDRESS_WIDTH-1:0] base = 'h1000;

  extern function new(string name = "axi4_virtual_back_to_back_line_check_seq");
  extern task send(tx_type_e writeOrRead, int offset, int bytes);
  extern task body();
endclass : axi4_virtual_back_to_back_line_check_seq

//--------------------------------------------------------------------------------------------
// Construct: new
//--------------------------------------------------------------------------------------------
function axi4_virtual_back_to_back_line_check_seq::new(string name = "axi4_virtual_back_to_back_line_check_seq");
  super.new(name);
endfunction : new

//--------------------------------------------------------------------------------------------
// Task - send
// Uses the widest beats that the bus and the alignment of the address allow
//--------------------------------------------------------------------------------------------
task axi4_virtual_back_to_back_line_check_seq::send(tx_type_e writeOrRead, int offset, int bytes);
  axi4_fabric_directed_seq seq;
  seq = axi4_fabric_directed_seq::type_id::create("seq");
  seq.writeOrRead = writeOrRead;
  seq.address     = base + offset;
  seq.bytes       = bytes;
  seq.size        = $clog2(STROBE_WIDTH);
  while((1 << seq.size) > bytes || seq.address % (1 << seq.size) != 0)
    seq.size--;
  `uvm_info(get_type_name(), $sformatf("%s %0d bytes at 0x%0h, AxSIZE=%0d", writeOrRead.name(), bytes, seq.address, seq.size), UVM_LOW)
  if(writeOrRead == WRITE)
    seq.start(p_sequencer.axi4_master_write_seqr_arr_h[0]);
  else
    seq.start(p_sequencer.axi4_master_read_seqr_arr_h[0]);
endtask : send

//--------------------------------------------------------------------------------------------
// Task - body
//--------------------------------------------------------------------------------------------
task axi4_virtual_back_to_back_line_check_seq::body();
  super.body();
  writeTransferType = NON_OUTSTANDING_WRITE;
  readTransferType  = NON_OUTSTANDING_READ;
  start_slave_responders();

  send(READ,  'h000,  64);
  send(READ,  'h000, 128);
  send(READ,  'h000, 128);
  send(WRITE, 'h000, 128);
  send(READ,  'h000, 128);
  send(WRITE, 'h080,  64);
  send(WRITE, 'h080, 128);
  send(READ,  'h080, 128);
  send(WRITE, 'h100, 128);
  send(READ,  'h100, 128);
  send(READ,  'h1C0, 128);
  send(READ,  'h1C0, 128);
endtask : body

`endif
