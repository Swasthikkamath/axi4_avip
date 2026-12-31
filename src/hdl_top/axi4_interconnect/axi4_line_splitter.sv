//--------------------------------------------------------------------------------------------
// Module : axi4_line_splitter
// Between the decoder and the cache, one write and one read path per slave port.
//
// The cache looks up one line per request. A burst of a master can touch several lines, and
// at 1024 bits even one beat touches two lines of 64 bytes. This module cuts every burst at
// the line boundaries and sends one request per line to the cache, in address order. So each
// line gets its own hit or miss, and only the missing lines are fetched from the slave. The
// master still sees one burst with one RLAST, or one write response.
//
// The cache bus is never wider than a line. When the bus of the master is wider, a beat is
// also cut into parts of the cache bus width.
//
// A request only goes to the cache when it cannot block there on the master :
//   write : after its first data beat has arrived. Then every older write of this master has
//           delivered its data, so the rest of the data can always follow
//   read  : the data of a whole line is taken into a buffer before the master sees it
// Without this, two bursts of one master on two slave ports could wait for each other.
//
// Only INCR bursts are cut. FIXED and WRAP are not supported by the cache, they are passed
// on and reported there.
//--------------------------------------------------------------------------------------------
module axi4_line_splitter #(
  parameter int NO_OF_SLAVES     = 2,
  parameter int ADDRESS_WIDTH    = 32,
  parameter int DATA_WIDTH       = 32,
  parameter int CACHE_DATA_WIDTH = 32,
  parameter int EXT_ID_WIDTH     = 6,
  parameter int CACHE_LINE_SIZE  = 64,
  parameter int ATTR_WIDTH       = 13
)(
  input  logic aclk,
  input  logic aresetn,

  // From the decoder, width of the master bus
  input  logic [NO_OF_SLAVES-1:0]       up_awvalid,
  output logic [NO_OF_SLAVES-1:0]       up_awready,
  input  logic [EXT_ID_WIDTH-1:0]       up_awid    [NO_OF_SLAVES],
  input  logic [ADDRESS_WIDTH-1:0]      up_awaddr  [NO_OF_SLAVES],
  input  logic [7:0]                    up_awlen   [NO_OF_SLAVES],
  input  logic [2:0]                    up_awsize  [NO_OF_SLAVES],
  input  logic [1:0]                    up_awburst [NO_OF_SLAVES],
  input  logic [3:0]                    up_awcache [NO_OF_SLAVES],
  input  logic [ATTR_WIDTH-1:0]         up_awattr  [NO_OF_SLAVES],

  input  logic [NO_OF_SLAVES-1:0]       up_wvalid,
  output logic [NO_OF_SLAVES-1:0]       up_wready,
  input  logic [DATA_WIDTH-1:0]         up_wdata   [NO_OF_SLAVES],
  input  logic [(DATA_WIDTH/8)-1:0]     up_wstrb   [NO_OF_SLAVES],

  output logic [NO_OF_SLAVES-1:0]       up_bvalid,
  input  logic [NO_OF_SLAVES-1:0]       up_bready,
  output logic [EXT_ID_WIDTH-1:0]       up_bid     [NO_OF_SLAVES],
  output logic [1:0]                    up_bresp   [NO_OF_SLAVES],

  input  logic [NO_OF_SLAVES-1:0]       up_arvalid,
  output logic [NO_OF_SLAVES-1:0]       up_arready,
  input  logic [EXT_ID_WIDTH-1:0]       up_arid    [NO_OF_SLAVES],
  input  logic [ADDRESS_WIDTH-1:0]      up_araddr  [NO_OF_SLAVES],
  input  logic [7:0]                    up_arlen   [NO_OF_SLAVES],
  input  logic [2:0]                    up_arsize  [NO_OF_SLAVES],
  input  logic [1:0]                    up_arburst [NO_OF_SLAVES],
  input  logic [3:0]                    up_arcache [NO_OF_SLAVES],
  input  logic [ATTR_WIDTH-1:0]         up_arattr  [NO_OF_SLAVES],

  output logic [NO_OF_SLAVES-1:0]       up_rvalid,
  input  logic [NO_OF_SLAVES-1:0]       up_rready,
  output logic [EXT_ID_WIDTH-1:0]       up_rid     [NO_OF_SLAVES],
  output logic [DATA_WIDTH-1:0]         up_rdata   [NO_OF_SLAVES],
  output logic [(DATA_WIDTH/8)-1:0]     up_rlanes  [NO_OF_SLAVES],   // lanes that belong to the beat
  output logic [1:0]                    up_rresp   [NO_OF_SLAVES],
  output logic [NO_OF_SLAVES-1:0]       up_rlast,

  // To the cache, one line per request
  output logic [NO_OF_SLAVES-1:0]       line_awvalid,
  input  logic [NO_OF_SLAVES-1:0]       line_awready,
  output logic [EXT_ID_WIDTH-1:0]       line_awid    [NO_OF_SLAVES],
  output logic [ADDRESS_WIDTH-1:0]      line_awaddr  [NO_OF_SLAVES],
  output logic [7:0]                    line_awlen   [NO_OF_SLAVES],
  output logic [2:0]                    line_awsize  [NO_OF_SLAVES],
  output logic [1:0]                    line_awburst [NO_OF_SLAVES],
  output logic [3:0]                    line_awcache [NO_OF_SLAVES],
  output logic [ATTR_WIDTH-1:0]         line_awattr  [NO_OF_SLAVES],

  output logic [NO_OF_SLAVES-1:0]       line_wvalid,
  input  logic [NO_OF_SLAVES-1:0]       line_wready,
  output logic [CACHE_DATA_WIDTH-1:0]     line_wdata [NO_OF_SLAVES],
  output logic [(CACHE_DATA_WIDTH/8)-1:0] line_wstrb [NO_OF_SLAVES],
  output logic [NO_OF_SLAVES-1:0]       line_wlast,

  input  logic [NO_OF_SLAVES-1:0]       line_bvalid,
  output logic [NO_OF_SLAVES-1:0]       line_bready,
  input  logic [1:0]                    line_bresp   [NO_OF_SLAVES],

  output logic [NO_OF_SLAVES-1:0]       line_arvalid,
  input  logic [NO_OF_SLAVES-1:0]       line_arready,
  output logic [EXT_ID_WIDTH-1:0]       line_arid    [NO_OF_SLAVES],
  output logic [ADDRESS_WIDTH-1:0]      line_araddr  [NO_OF_SLAVES],
  output logic [7:0]                    line_arlen   [NO_OF_SLAVES],
  output logic [2:0]                    line_arsize  [NO_OF_SLAVES],
  output logic [1:0]                    line_arburst [NO_OF_SLAVES],
  output logic [3:0]                    line_arcache [NO_OF_SLAVES],
  output logic [ATTR_WIDTH-1:0]         line_arattr  [NO_OF_SLAVES],

  input  logic [NO_OF_SLAVES-1:0]       line_rvalid,
  output logic [NO_OF_SLAVES-1:0]       line_rready,
  input  logic [CACHE_DATA_WIDTH-1:0]     line_rdata  [NO_OF_SLAVES],
  input  logic [(CACHE_DATA_WIDTH/8)-1:0] line_rlanes [NO_OF_SLAVES],
  input  logic [1:0]                    line_rresp   [NO_OF_SLAVES]
);

  localparam int UP_BYTES   = DATA_WIDTH / 8;
  localparam int LINE_BYTES = CACHE_DATA_WIDTH / 8;                 // bytes of one part at most
  localparam logic [2:0] LINE_BUS_SIZE = 3'($clog2(LINE_BYTES));
  localparam logic [1:0] INCR = 2'b01;
  // Read buffer : a line, or a whole beat when a beat is wider than a line
  localparam int BUF_BYTES  = (UP_BYTES > CACHE_LINE_SIZE) ? UP_BYTES : CACHE_LINE_SIZE;

  // =========================================================================
  // ADDRESS HELPERS
  // A part is what one beat on the cache bus carries. It is the whole beat of the
  // master, unless that beat is wider than the cache bus
  // =========================================================================
  function automatic logic [2:0] get_part_size(input logic [2:0] size);
    return (size > LINE_BUS_SIZE) ? LINE_BUS_SIZE : size;
  endfunction

  // Parts of a burst. An unaligned first beat can start in a later part
  function automatic logic [15:0] get_part_count(
    input logic [ADDRESS_WIDTH-1:0] addr,
    input logic [7:0]               len,
    input logic [2:0]               size
  );
    logic [2:0]  part_size;
    logic [2:0]  ratio;
    logic [15:0] skip;
    part_size = get_part_size(size);
    ratio     = size - part_size;
    skip      = 16'(addr >> part_size) & ((16'd1 << ratio) - 16'd1);
    return ((16'(len) + 16'd1) << ratio) - skip;
  endfunction

  // Parts from this address to the end of its line
  function automatic logic [15:0] get_parts_in_line(
    input logic [ADDRESS_WIDTH-1:0] addr,
    input logic [2:0]               part_size
  );
    logic [15:0] offset;
    offset = 16'(addr % CACHE_LINE_SIZE) >> part_size;
    return (16'(CACHE_LINE_SIZE) >> part_size) - offset;
  endfunction

  // Address after a beat or a part of this size
  function automatic logic [ADDRESS_WIDTH-1:0] get_next_addr(
    input logic [ADDRESS_WIDTH-1:0] addr,
    input logic [2:0]               size
  );
    return ((addr >> size) + 1'b1) << size;
  endfunction

  // 1 when the part at this address is the last part of its beat
  function automatic logic is_last_part(
    input logic [ADDRESS_WIDTH-1:0] addr,
    input logic [2:0]               size
  );
    logic [ADDRESS_WIDTH-1:0] next_addr;
    next_addr = get_next_addr(addr, get_part_size(size));
    return (next_addr & ((ADDRESS_WIDTH'(1) << size) - 1'b1)) == '0;
  endfunction

  // One response for several : an error wins, EXOKAY only when every one is EXOKAY.
  // Start with EXOKAY
  function automatic logic [1:0] merge_resp(input logic [1:0] a, input logic [1:0] b);
    if (a[1] || b[1]) return (a > b) ? a : b;
    return a & b;
  endfunction

  generate
    for (genvar s = 0; s < NO_OF_SLAVES; s++) begin : G_PORT

      // =====================================================================
      // WRITE
      // =====================================================================
      typedef enum logic [2:0] {W_IDLE, W_ADDR, W_DATA, W_RESP, W_DONE} w_state_t;
      w_state_t                 w_state;
      logic [ADDRESS_WIDTH-1:0] w_addr;        // current part
      logic [15:0]              w_left;        // parts left in the burst
      logic [15:0]              w_line_left;   // parts left in the line
      logic [15:0]              w_line_parts;  // parts of the next line request
      logic [EXT_ID_WIDTH-1:0]  w_id;
      logic [2:0]               w_size;
      logic [2:0]               w_part_size;
      logic [1:0]               w_burst;
      logic [3:0]               w_cache;
      logic [ATTR_WIDTH-1:0]    w_attr;
      logic [1:0]               w_resp;
      // One beat of the master, held until its last part is in the cache
      logic                     w_buf_valid;
      logic [DATA_WIDTH-1:0]    w_buf_data;
      logic [UP_BYTES-1:0]      w_buf_strb;
      logic                     w_part_done;
      logic                     w_buf_pop;
      int                       w_lane;        // first lane of the part on the master bus

      assign w_part_size = get_part_size(w_size);
      assign w_part_done = line_wvalid[s] && line_wready[s];
      assign w_buf_pop   = w_part_done && is_last_part(w_addr, w_size);
      assign w_lane      = (int'(w_addr % UP_BYTES) / LINE_BYTES) * LINE_BYTES;

      always_comb begin
        w_line_parts = get_parts_in_line(w_addr, w_part_size);
        if (w_burst != INCR || w_left < w_line_parts) w_line_parts = w_left;
      end

      assign up_awready[s]   = (w_state == W_IDLE);
      assign up_wready[s]    = (w_state != W_IDLE) && (w_state != W_DONE) && (!w_buf_valid || w_buf_pop);
      assign up_bvalid[s]    = (w_state == W_DONE);
      assign up_bid[s]       = w_id;
      assign up_bresp[s]     = w_resp;

      assign line_awvalid[s] = (w_state == W_ADDR) && w_buf_valid;
      assign line_awid[s]    = w_id;
      assign line_awaddr[s]  = w_addr;
      assign line_awlen[s]   = 8'(w_line_parts - 16'd1);
      assign line_awsize[s]  = w_part_size;
      assign line_awburst[s] = w_burst;
      assign line_awcache[s] = w_cache;
      assign line_awattr[s]  = w_attr;
      assign line_wvalid[s]  = (w_state == W_DATA) && w_buf_valid;
      assign line_wdata[s]   = w_buf_data[8*w_lane +: CACHE_DATA_WIDTH];
      assign line_wstrb[s]   = w_buf_strb[w_lane +: LINE_BYTES];
      assign line_wlast[s]   = (w_line_left == 16'd1);
      assign line_bready[s]  = (w_state == W_RESP);

      always_ff @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
          w_state     <= W_IDLE;
          w_addr      <= '0;
          w_left      <= '0;
          w_line_left <= '0;
          w_id        <= '0;
          w_size      <= '0;
          w_burst     <= INCR;
          w_cache     <= '0;
          w_attr      <= '0;
          w_resp      <= '0;
          w_buf_valid <= 1'b0;
          w_buf_data  <= '0;
          w_buf_strb  <= '0;
        end else begin
          if (up_wvalid[s] && up_wready[s]) begin
            w_buf_valid <= 1'b1;
            w_buf_data  <= up_wdata[s];
            w_buf_strb  <= up_wstrb[s];
          end
          else if (w_buf_pop)
            w_buf_valid <= 1'b0;

          case (w_state)
            W_IDLE:
              if (up_awvalid[s]) begin
                w_state <= W_ADDR;
                w_addr  <= up_awaddr[s];
                w_left  <= get_part_count(up_awaddr[s], up_awlen[s], up_awsize[s]);
                w_id    <= up_awid[s];
                w_size  <= up_awsize[s];
                w_burst <= up_awburst[s];
                w_cache <= up_awcache[s];
                w_attr  <= up_awattr[s];
                w_resp  <= 2'b01;
              end
            W_ADDR:
              if (line_awvalid[s] && line_awready[s]) begin
                w_state     <= W_DATA;
                w_line_left <= w_line_parts;
              end
            W_DATA:
              if (w_part_done) begin
                w_addr      <= get_next_addr(w_addr, w_part_size);
                w_left      <= w_left - 16'd1;
                w_line_left <= w_line_left - 16'd1;
                if (line_wlast[s]) w_state <= W_RESP;
              end
            W_RESP:
              if (line_bvalid[s]) begin
                w_resp  <= merge_resp(w_resp, line_bresp[s]);
                w_state <= (w_left == 16'd0) ? W_DONE : W_ADDR;
              end
            W_DONE:
              if (up_bready[s]) w_state <= W_IDLE;
            default: w_state <= W_IDLE;
          endcase
        end
      end

      // =====================================================================
      // READ
      // =====================================================================
      typedef enum logic [1:0] {R_IDLE, R_ADDR, R_FILL, R_SEND} r_state_t;
      r_state_t                 r_state;
      logic [ADDRESS_WIDTH-1:0] r_addr;        // next part to fetch
      logic [15:0]              r_left;        // parts left to fetch
      logic [15:0]              r_line_left;   // parts left in the line
      logic [15:0]              r_line_parts;  // parts of the next line request
      logic [ADDRESS_WIDTH-1:0] r_send_addr;   // next beat to the master
      logic [7:0]               r_send_left;   // beats after this one
      logic [EXT_ID_WIDTH-1:0]  r_id;
      logic [2:0]               r_size;
      logic [2:0]               r_part_size;
      logic [1:0]               r_burst;
      logic [3:0]               r_cache;
      logic [ATTR_WIDTH-1:0]    r_attr;
      logic [1:0]               r_resp;
      logic [8*BUF_BYTES-1:0]   r_buf;
      int                       r_fill_byte;   // buffer byte of lane 0 of the cache bus
      int                       r_send_byte;   // buffer byte of lane 0 of the master bus

      assign r_part_size = get_part_size(r_size);
      assign r_fill_byte = (int'(r_addr      % BUF_BYTES) / LINE_BYTES) * LINE_BYTES;
      assign r_send_byte = (int'(r_send_addr % BUF_BYTES) / UP_BYTES)   * UP_BYTES;

      always_comb begin
        r_line_parts = get_parts_in_line(r_addr, r_part_size);
        if (r_burst != INCR || r_left < r_line_parts) r_line_parts = r_left;
      end

      assign up_arready[s]   = (r_state == R_IDLE);
      assign up_rvalid[s]    = (r_state == R_SEND);
      assign up_rid[s]       = r_id;
      assign up_rdata[s]     = r_buf[8*r_send_byte +: DATA_WIDTH];
      assign up_rresp[s]     = r_resp;
      assign up_rlast[s]     = (r_state == R_SEND) && (r_send_left == 8'd0);

      // Lanes of the beat. An unaligned first beat has no data below its address
      always_comb begin
        int first_lane;
        int end_lane;
        first_lane = int'(r_send_addr % UP_BYTES);
        end_lane   = ((first_lane >> r_size) + 1) << r_size;
        for (int b = 0; b < UP_BYTES; b++)
          up_rlanes[s][b] = (b >= first_lane) && (b < end_lane);
      end

      assign line_arvalid[s] = (r_state == R_ADDR);
      assign line_arid[s]    = r_id;
      assign line_araddr[s]  = r_addr;
      assign line_arlen[s]   = 8'(r_line_parts - 16'd1);
      assign line_arsize[s]  = r_part_size;
      assign line_arburst[s] = r_burst;
      assign line_arcache[s] = r_cache;
      assign line_arattr[s]  = r_attr;
      assign line_rready[s]  = (r_state == R_FILL);

      always_ff @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
          r_state     <= R_IDLE;
          r_addr      <= '0;
          r_left      <= '0;
          r_line_left <= '0;
          r_send_addr <= '0;
          r_send_left <= '0;
          r_id        <= '0;
          r_size      <= '0;
          r_burst     <= INCR;
          r_cache     <= '0;
          r_attr      <= '0;
          r_resp      <= '0;
          r_buf       <= '0;
        end else begin
          case (r_state)
            R_IDLE:
              if (up_arvalid[s]) begin
                r_state     <= R_ADDR;
                r_addr      <= up_araddr[s];
                r_left      <= get_part_count(up_araddr[s], up_arlen[s], up_arsize[s]);
                r_send_addr <= up_araddr[s];
                r_send_left <= up_arlen[s];
                r_id        <= up_arid[s];
                r_size      <= up_arsize[s];
                r_burst     <= up_arburst[s];
                r_cache     <= up_arcache[s];
                r_attr      <= up_arattr[s];
                r_resp      <= 2'b01;
              end
            R_ADDR:
              if (line_arready[s]) begin
                r_state     <= R_FILL;
                r_line_left <= r_line_parts;
              end
            R_FILL:
              if (line_rvalid[s]) begin
                for (int b = 0; b < LINE_BYTES; b++)
                  if (line_rlanes[s][b])
                    r_buf[8*(r_fill_byte + b) +: 8] <= line_rdata[s][8*b +: 8];
                r_resp      <= merge_resp(r_resp, line_rresp[s]);
                r_addr      <= get_next_addr(r_addr, r_part_size);
                r_left      <= r_left - 16'd1;
                r_line_left <= r_line_left - 16'd1;
                // A beat wider than the line needs the next line before it is complete
                if (r_line_left == 16'd1)
                  r_state <= is_last_part(r_addr, r_size) ? R_SEND : R_ADDR;
              end
            R_SEND:
              if (up_rready[s]) begin
                r_send_addr <= get_next_addr(r_send_addr, r_size);
                r_send_left <= r_send_left - 8'd1;
                if (r_send_left == 8'd0)
                  r_state <= R_IDLE;
                else if (get_next_addr(r_send_addr, r_size) == r_addr) begin
                  // Every fetched beat is sent
                  r_state <= R_ADDR;
                  r_resp  <= 2'b01;
                end
              end
            default: r_state <= R_IDLE;
          endcase
        end
      end

      // =====================================================================
      // NOT ALLOWED TO BE CUT
      // AXI does not allow a non modifiable or an exclusive request to be split. The
      // data is still right, but the slave sees one request per line, so it is reported.
      // =====================================================================
      always_ff @(posedge aclk) begin
        if (aresetn) begin
          if (up_awvalid[s] && up_awready[s] && up_awburst[s] == INCR &&
              (!up_awcache[s][1] || up_awattr[s][ATTR_WIDTH-1 -: 2] == 2'b01) &&
              get_part_count(up_awaddr[s], up_awlen[s], up_awsize[s]) >
              get_parts_in_line(up_awaddr[s], get_part_size(up_awsize[s])))
            $error("Write on port %0d is non modifiable or exclusive and does not fit in one line : addr=%0h len=%0d size=%0d",
                   s, up_awaddr[s], up_awlen[s], up_awsize[s]);
          if (up_arvalid[s] && up_arready[s] && up_arburst[s] == INCR &&
              (!up_arcache[s][1] || up_arattr[s][ATTR_WIDTH-1 -: 2] == 2'b01) &&
              get_part_count(up_araddr[s], up_arlen[s], up_arsize[s]) >
              get_parts_in_line(up_araddr[s], get_part_size(up_arsize[s])))
            $error("Read on port %0d is non modifiable or exclusive and does not fit in one line : addr=%0h len=%0d size=%0d",
                   s, up_araddr[s], up_arlen[s], up_arsize[s]);
        end
      end

    end : G_PORT
  endgenerate

endmodule
