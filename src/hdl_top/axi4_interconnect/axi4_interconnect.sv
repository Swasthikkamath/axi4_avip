
`include "axi4_decoder.sv"
`include "axi4_line_splitter.sv"
`include "axi4_cache_controller.sv"

module axi_interconnect_cache #(
    parameter int NO_OF_MASTERS  = 4,
    parameter int NO_OF_SLAVES   = 2,
    parameter int ADDRESS_WIDTH  = 32,
    parameter int DATA_WIDTH     = 64,
    parameter int ID_WIDTH       = 4,
    parameter int SLAVE_MEM_SIZE = 12,      // FIX 1: was missing, interconnect needs it
    // Shared cache. The line size in bytes does not depend on the bus width
    parameter int CACHE_LINE_SIZE = 64,
    parameter int NUM_SETS        = 64,
    parameter int ASSOCIATIVITY   = 4
)(
    input  logic aclk,
    input  logic aresetn,

    // INTERFACES FROM HDL TOP
    axi4_if master_if [NO_OF_MASTERS],
    axi4_if slave_if  [NO_OF_SLAVES]
);

    localparam int MASTER_BITS  = $clog2(NO_OF_MASTERS);
    localparam int EXT_ID_WIDTH = ID_WIDTH + MASTER_BITS;
    // Attributes that are only passed on : {lock[1:0], prot[2:0], qos[3:0], region[3:0]}
    localparam int ATTR_WIDTH   = 13;
    // Bus of the cache : as wide as the fabric, but not wider than a line. A 1024 bit beat
    // covers two lines of 64 bytes, the cache takes it as two requests
    localparam int CACHE_DATA_WIDTH = (DATA_WIDTH/8 > CACHE_LINE_SIZE) ? 8*CACHE_LINE_SIZE : DATA_WIDTH;
    localparam int BUS_RATIO        = DATA_WIDTH / CACHE_DATA_WIDTH;

    // =========================================================
    // MASTER SIDE FLATTENING
    // =========================================================
    logic [NO_OF_MASTERS-1:0] m_awvalid, m_wvalid, m_arvalid, m_bready, m_rready;
    logic [ID_WIDTH-1:0]      m_awid   [NO_OF_MASTERS], m_arid [NO_OF_MASTERS];
    logic [ADDRESS_WIDTH-1:0] m_awaddr [NO_OF_MASTERS], m_araddr [NO_OF_MASTERS];
    logic [7:0]               m_awlen  [NO_OF_MASTERS], m_arlen [NO_OF_MASTERS];
    logic [2:0]               m_awsize [NO_OF_MASTERS], m_arsize [NO_OF_MASTERS];
    logic [1:0]               m_awburst[NO_OF_MASTERS], m_arburst [NO_OF_MASTERS];
    logic [3:0]               m_awcache[NO_OF_MASTERS], m_arcache [NO_OF_MASTERS];
    logic [3:0]               m_awqos  [NO_OF_MASTERS], m_arqos [NO_OF_MASTERS];
    logic [ATTR_WIDTH-1:0]    m_awattr [NO_OF_MASTERS], m_arattr [NO_OF_MASTERS];

    logic [DATA_WIDTH-1:0]      m_wdata [NO_OF_MASTERS];
    logic [(DATA_WIDTH/8)-1:0]  m_wstrb [NO_OF_MASTERS];
    logic [NO_OF_MASTERS-1:0]   m_wlast;

    logic [NO_OF_MASTERS-1:0] m_awready, m_wready, m_arready;
    logic [NO_OF_MASTERS-1:0] m_bvalid, m_rvalid, m_rlast;
    logic [ID_WIDTH-1:0]      m_bid  [NO_OF_MASTERS], m_rid [NO_OF_MASTERS];
    logic [1:0]               m_bresp[NO_OF_MASTERS], m_rresp [NO_OF_MASTERS];
    logic [DATA_WIDTH-1:0]    m_rdata[NO_OF_MASTERS];

    // CONNECT INTERFACE <-> SIGNALS
    generate
      for (genvar i = 0; i < NO_OF_MASTERS; i++) begin : GEN_M_FLAT
        assign m_awvalid[i] = master_if[i].awvalid;
        assign m_awid[i]    = master_if[i].awid;
        assign m_awaddr[i]  = master_if[i].awaddr;
        assign m_awlen[i]   = master_if[i].awlen;
        assign m_awsize[i]  = master_if[i].awsize;
        assign m_awburst[i] = master_if[i].awburst;
        assign m_awcache[i] = master_if[i].awcache;
        assign m_awqos[i]   = master_if[i].awqos;
        assign m_awattr[i]  = {master_if[i].awlock, master_if[i].awprot,
                              master_if[i].awqos,  master_if[i].awregion};

        assign m_wvalid[i]  = master_if[i].wvalid;
        assign m_wdata[i]   = master_if[i].wdata;
        assign m_wstrb[i]   = master_if[i].wstrb;
        assign m_wlast[i]   = master_if[i].wlast;

        assign m_bready[i]  = master_if[i].bready;

        assign m_arvalid[i] = master_if[i].arvalid;
        assign m_arid[i]    = master_if[i].arid;
        assign m_araddr[i]  = master_if[i].araddr;
        assign m_arlen[i]   = master_if[i].arlen;
        assign m_arsize[i]  = master_if[i].arsize;
        assign m_arburst[i] = master_if[i].arburst;
        assign m_arcache[i] = master_if[i].arcache;
        assign m_arqos[i]   = master_if[i].arqos;
        assign m_arattr[i]  = {master_if[i].arlock, master_if[i].arprot,
                              master_if[i].arqos,  master_if[i].arregion};

        assign m_rready[i]  = master_if[i].rready;

        assign master_if[i].awready = m_awready[i];
        assign master_if[i].wready  = m_wready[i];
        assign master_if[i].bvalid  = m_bvalid[i];
        assign master_if[i].bid     = m_bid[i];
        assign master_if[i].bresp   = m_bresp[i];
        assign master_if[i].arready = m_arready[i];
        assign master_if[i].rvalid  = m_rvalid[i];
        assign master_if[i].rid     = m_rid[i];
        assign master_if[i].rdata   = m_rdata[i];
        assign master_if[i].rresp   = m_rresp[i];
        assign master_if[i].rlast   = m_rlast[i];
      end
    endgenerate

    // =========================================================
    // FIX 2: Declare ALL interconnect->cache intermediate signals
    // (previously missing: awlen/size/burst/cache, wstrb/wlast,
    //  arlen/arsize/arburst/arcache)
    // =========================================================
    logic [NO_OF_SLAVES-1:0]      cache_awvalid, cache_wvalid, cache_arvalid;
    logic [NO_OF_SLAVES-1:0]      cache_awready, cache_wready, cache_arready;
    logic [NO_OF_SLAVES-1:0]      cache_bvalid,  cache_rvalid;
    logic [NO_OF_SLAVES-1:0]      cache_bready,  cache_rready;
    logic [NO_OF_SLAVES-1:0]      cache_wlast,   cache_rlast;

    logic [EXT_ID_WIDTH-1:0]      cache_awid    [NO_OF_SLAVES];
    logic [ADDRESS_WIDTH-1:0]     cache_awaddr  [NO_OF_SLAVES];
    logic [7:0]                   cache_awlen   [NO_OF_SLAVES];
    logic [2:0]                   cache_awsize  [NO_OF_SLAVES];
    logic [1:0]                   cache_awburst [NO_OF_SLAVES];
    logic [3:0]                   cache_awcache [NO_OF_SLAVES];
    logic [ATTR_WIDTH-1:0]        cache_awattr  [NO_OF_SLAVES];

    logic [DATA_WIDTH-1:0]        cache_wdata   [NO_OF_SLAVES];
    logic [(DATA_WIDTH/8)-1:0]    cache_wstrb   [NO_OF_SLAVES];

    logic [EXT_ID_WIDTH-1:0]      cache_arid    [NO_OF_SLAVES];
    logic [ADDRESS_WIDTH-1:0]     cache_araddr  [NO_OF_SLAVES];
    logic [7:0]                   cache_arlen   [NO_OF_SLAVES];
    logic [2:0]                   cache_arsize  [NO_OF_SLAVES];
    logic [1:0]                   cache_arburst [NO_OF_SLAVES];
    logic [3:0]                   cache_arcache [NO_OF_SLAVES];
    logic [ATTR_WIDTH-1:0]        cache_arattr  [NO_OF_SLAVES];

    logic [EXT_ID_WIDTH-1:0]      cache_bid     [NO_OF_SLAVES];
    logic [EXT_ID_WIDTH-1:0]      cache_rid     [NO_OF_SLAVES];
    logic [1:0]                   cache_bresp   [NO_OF_SLAVES];
    logic [DATA_WIDTH-1:0]        cache_rdata   [NO_OF_SLAVES];
    logic [(DATA_WIDTH/8)-1:0]    cache_rlanes  [NO_OF_SLAVES];
    logic [EXT_ID_WIDTH-1:0]      cache_rrid    [NO_OF_SLAVES]; // rid from cache to IC
    logic [1:0]                   cache_rresp   [NO_OF_SLAVES];

    // =========================================================
    // LINE SPLITTER <-> CACHE : one request per cache line
    // =========================================================
    logic [NO_OF_SLAVES-1:0]        line_awvalid, line_wvalid, line_arvalid;
    logic [NO_OF_SLAVES-1:0]        line_awready, line_wready, line_arready;
    logic [NO_OF_SLAVES-1:0]        line_bvalid,  line_rvalid;
    logic [NO_OF_SLAVES-1:0]        line_bready,  line_rready;
    logic [NO_OF_SLAVES-1:0]        line_wlast,   line_rlast;

    logic [EXT_ID_WIDTH-1:0]        line_awid    [NO_OF_SLAVES], line_arid    [NO_OF_SLAVES];
    logic [ADDRESS_WIDTH-1:0]       line_awaddr  [NO_OF_SLAVES], line_araddr  [NO_OF_SLAVES];
    logic [7:0]                     line_awlen   [NO_OF_SLAVES], line_arlen   [NO_OF_SLAVES];
    logic [2:0]                     line_awsize  [NO_OF_SLAVES], line_arsize  [NO_OF_SLAVES];
    logic [1:0]                     line_awburst [NO_OF_SLAVES], line_arburst [NO_OF_SLAVES];
    logic [3:0]                     line_awcache [NO_OF_SLAVES], line_arcache [NO_OF_SLAVES];
    logic [ATTR_WIDTH-1:0]          line_awattr  [NO_OF_SLAVES], line_arattr  [NO_OF_SLAVES];
    logic [CACHE_DATA_WIDTH-1:0]     line_wdata  [NO_OF_SLAVES], line_rdata   [NO_OF_SLAVES];
    logic [(CACHE_DATA_WIDTH/8)-1:0] line_wstrb  [NO_OF_SLAVES], line_rlanes  [NO_OF_SLAVES];
    logic [EXT_ID_WIDTH-1:0]        line_bid     [NO_OF_SLAVES], line_rid     [NO_OF_SLAVES];
    logic [1:0]                     line_bresp   [NO_OF_SLAVES], line_rresp   [NO_OF_SLAVES];

    // =========================================================
    // FIX 3: Declare cache->slave (s_*) signals
    // (were completely absent from the original top)
    // =========================================================
    logic [NO_OF_SLAVES-1:0]      s_awvalid, s_wvalid,  s_arvalid;
    logic [NO_OF_SLAVES-1:0]      s_awready, s_wready,  s_arready;
    logic [NO_OF_SLAVES-1:0]      s_bvalid,  s_rvalid;
    logic [NO_OF_SLAVES-1:0]      s_bready,  s_rready;
    logic [NO_OF_SLAVES-1:0]      s_wlast,   s_rlast;

    logic [EXT_ID_WIDTH-1:0]      s_awid    [NO_OF_SLAVES];
    logic [ADDRESS_WIDTH-1:0]     s_awaddr  [NO_OF_SLAVES];
    logic [7:0]                   s_awlen   [NO_OF_SLAVES];
    logic [2:0]                   s_awsize  [NO_OF_SLAVES];
    logic [1:0]                   s_awburst [NO_OF_SLAVES];
    logic [3:0]                   s_awcache [NO_OF_SLAVES];
    logic [ATTR_WIDTH-1:0]        s_awattr  [NO_OF_SLAVES];

    logic [CACHE_DATA_WIDTH-1:0]  s_wdata   [NO_OF_SLAVES];
    logic [(CACHE_DATA_WIDTH/8)-1:0] s_wstrb   [NO_OF_SLAVES];

    logic [EXT_ID_WIDTH-1:0]      s_arid    [NO_OF_SLAVES];
    logic [ADDRESS_WIDTH-1:0]     s_araddr  [NO_OF_SLAVES];
    logic [7:0]                   s_arlen   [NO_OF_SLAVES];
    logic [2:0]                   s_arsize  [NO_OF_SLAVES];
    logic [1:0]                   s_arburst [NO_OF_SLAVES];
    logic [3:0]                   s_arcache [NO_OF_SLAVES];
    logic [ATTR_WIDTH-1:0]        s_arattr  [NO_OF_SLAVES];

    logic [EXT_ID_WIDTH-1:0]      s_bid     [NO_OF_SLAVES];
    logic [1:0]                   s_bresp   [NO_OF_SLAVES];
    logic [EXT_ID_WIDTH-1:0]      s_rid     [NO_OF_SLAVES];
    logic [CACHE_DATA_WIDTH-1:0]  s_rdata   [NO_OF_SLAVES];
    logic [1:0]                   s_rresp   [NO_OF_SLAVES];

    // =========================================================
    // FIX 4: INTERCONNECT — explicit port map
    // (fixes ADDR_WIDTH vs ADDRESS_WIDTH rename, passes
    //  SLAVE_MEM_SIZE, and avoids .* silently leaving ports open)
    // =========================================================
    axi4_decoder #(
        .ID_WIDTH      (ID_WIDTH),
        .ADDR_WIDTH    (ADDRESS_WIDTH),   // FIX: submodule uses ADDR_WIDTH
        .DATA_WIDTH    (DATA_WIDTH),
        .NO_OF_MASTERS (NO_OF_MASTERS),
        .NO_OF_SLAVES  (NO_OF_SLAVES),
        .SLAVE_MEM_SIZE(SLAVE_MEM_SIZE)
    ) u_ic (
        .aclk           (aclk),
        .aresetn        (aresetn),

        // Master AW
        .m_awvalid      (m_awvalid),
        .m_awid         (m_awid),
        .m_awaddr       (m_awaddr),
        .m_awlen        (m_awlen),
        .m_awsize       (m_awsize),
        .m_awburst      (m_awburst),
        .m_awcache      (m_awcache),
        .m_awqos        (m_awqos),
        .m_awattr       (m_awattr),
        .m_awready      (m_awready),

        // Master W
        .m_wvalid       (m_wvalid),
        .m_wdata        (m_wdata),
        .m_wstrb        (m_wstrb),
        .m_wlast        (m_wlast),
        .m_wready       (m_wready),

        // Master B
        .m_bvalid       (m_bvalid),
        .m_bid          (m_bid),
        .m_bresp        (m_bresp),
        .m_bready       (m_bready),

        // Master AR
        .m_arvalid      (m_arvalid),
        .m_arid         (m_arid),
        .m_araddr       (m_araddr),
        .m_arlen        (m_arlen),
        .m_arsize       (m_arsize),
        .m_arburst      (m_arburst),
        .m_arcache      (m_arcache),
        .m_arqos        (m_arqos),
        .m_arattr       (m_arattr),
        .m_arready      (m_arready),

        // Master R
        .m_rvalid       (m_rvalid),
        .m_rid          (m_rid),
        .m_rdata        (m_rdata),
        .m_rresp        (m_rresp),
        .m_rlast        (m_rlast),
        .m_rready       (m_rready),

        // Cache AW (interconnect -> cache)
        .cache_awvalid  (cache_awvalid),
        .cache_awid     (cache_awid),
        .cache_awaddr   (cache_awaddr),
        .cache_awlen    (cache_awlen),
        .cache_awsize   (cache_awsize),
        .cache_awburst  (cache_awburst),
        .cache_awcache  (cache_awcache),
        .cache_awattr   (cache_awattr),
        .cache_awready  (cache_awready),

        // Cache W (interconnect -> cache)
        .cache_wvalid   (cache_wvalid),
        .cache_wdata    (cache_wdata),
        .cache_wstrb    (cache_wstrb),
        .cache_wlast    (cache_wlast),
        .cache_wready   (cache_wready),

        // Cache B (cache -> interconnect)
        .cache_bvalid   (cache_bvalid),
        .cache_bid      (cache_bid),
        .cache_bresp    (cache_bresp),
        .cache_bready   (cache_bready),

        // Cache AR (interconnect -> cache)
        .cache_arvalid  (cache_arvalid),
        .cache_arid     (cache_arid),
        .cache_araddr   (cache_araddr),
        .cache_arlen    (cache_arlen),
        .cache_arsize   (cache_arsize),
        .cache_arburst  (cache_arburst),
        .cache_arcache  (cache_arcache),
        .cache_arattr   (cache_arattr),
        .cache_arready  (cache_arready),

        // Cache R (cache -> interconnect)
        .cache_rvalid   (cache_rvalid),
        .cache_rid      (cache_rrid),
        .cache_rdata    (cache_rdata),
        .cache_rlanes   (cache_rlanes),
        .cache_rresp    (cache_rresp),
        .cache_rlast    (cache_rlast),
        .cache_rready   (cache_rready)
    );

    // =========================================================
    // LINE SPLITTER : a burst becomes one cache request per line
    // =========================================================
    axi4_line_splitter #(
        .NO_OF_SLAVES    (NO_OF_SLAVES),
        .ADDRESS_WIDTH   (ADDRESS_WIDTH),
        .DATA_WIDTH      (DATA_WIDTH),
        .CACHE_DATA_WIDTH(CACHE_DATA_WIDTH),
        .EXT_ID_WIDTH    (EXT_ID_WIDTH),
        .CACHE_LINE_SIZE (CACHE_LINE_SIZE),
        .ATTR_WIDTH      (ATTR_WIDTH)
    ) u_splitter (
        .aclk          (aclk),
        .aresetn       (aresetn),

        // Decoder side
        .up_awvalid    (cache_awvalid),
        .up_awready    (cache_awready),
        .up_awid       (cache_awid),
        .up_awaddr     (cache_awaddr),
        .up_awlen      (cache_awlen),
        .up_awsize     (cache_awsize),
        .up_awburst    (cache_awburst),
        .up_awcache    (cache_awcache),
        .up_awattr     (cache_awattr),
        .up_wvalid     (cache_wvalid),
        .up_wready     (cache_wready),
        .up_wdata      (cache_wdata),
        .up_wstrb      (cache_wstrb),
        .up_bvalid     (cache_bvalid),
        .up_bready     (cache_bready),
        .up_bid        (cache_bid),
        .up_bresp      (cache_bresp),
        .up_arvalid    (cache_arvalid),
        .up_arready    (cache_arready),
        .up_arid       (cache_arid),
        .up_araddr     (cache_araddr),
        .up_arlen      (cache_arlen),
        .up_arsize     (cache_arsize),
        .up_arburst    (cache_arburst),
        .up_arcache    (cache_arcache),
        .up_arattr     (cache_arattr),
        .up_rvalid     (cache_rvalid),
        .up_rready     (cache_rready),
        .up_rid        (cache_rrid),
        .up_rdata      (cache_rdata),
        .up_rlanes     (cache_rlanes),
        .up_rresp      (cache_rresp),
        .up_rlast      (cache_rlast),

        // Cache side
        .line_awvalid  (line_awvalid),
        .line_awready  (line_awready),
        .line_awid     (line_awid),
        .line_awaddr   (line_awaddr),
        .line_awlen    (line_awlen),
        .line_awsize   (line_awsize),
        .line_awburst  (line_awburst),
        .line_awcache  (line_awcache),
        .line_awattr   (line_awattr),
        .line_wvalid   (line_wvalid),
        .line_wready   (line_wready),
        .line_wdata    (line_wdata),
        .line_wstrb    (line_wstrb),
        .line_wlast    (line_wlast),
        .line_bvalid   (line_bvalid),
        .line_bready   (line_bready),
        .line_bresp    (line_bresp),
        .line_arvalid  (line_arvalid),
        .line_arready  (line_arready),
        .line_arid     (line_arid),
        .line_araddr   (line_araddr),
        .line_arlen    (line_arlen),
        .line_arsize   (line_arsize),
        .line_arburst  (line_arburst),
        .line_arcache  (line_arcache),
        .line_arattr   (line_arattr),
        .line_rvalid   (line_rvalid),
        .line_rready   (line_rready),
        .line_rdata    (line_rdata),
        .line_rlanes   (line_rlanes),
        .line_rresp    (line_rresp)
    );

    // =========================================================
    // FIX 5: CACHE CONTROLLER — explicit port map
    // (wires both the interconnect-side cache_* ports AND the
    //  slave-side s_* ports; fixes MASTER_BITS being a parameter
    //  by computing it correctly from NO_OF_MASTERS)
    // =========================================================
    axi_cache_controller #(
        .NO_OF_SLAVES  (NO_OF_SLAVES),
        .ADDRESS_WIDTH (ADDRESS_WIDTH),
        .DATA_WIDTH    (CACHE_DATA_WIDTH),
        .ID_WIDTH      (ID_WIDTH),
        .MASTER_BITS   (MASTER_BITS),       // FIX: drive from localparam, not default
        .EXT_ID_WIDTH  (EXT_ID_WIDTH),
        .SLAVE_MEM_SIZE(SLAVE_MEM_SIZE),
        .CACHE_LINE_SIZE(CACHE_LINE_SIZE),
        .NUM_SETS      (NUM_SETS),
        .ASSOCIATIVITY (ASSOCIATIVITY)
    ) u_cache (
        .aclk           (aclk),
        .aresetn        (aresetn),

        // --- Splitter-facing (upstream) ports ---
        // AW from interconnect
        .cache_awvalid  (line_awvalid),
        .cache_awready  (line_awready),
        .cache_awid     (line_awid),
        .cache_awaddr   (line_awaddr),
        .cache_awlen    (line_awlen),
        .cache_awsize   (line_awsize),
        .cache_awburst  (line_awburst),
        .cache_awcache  (line_awcache),
        .cache_awattr   (line_awattr),

        // W from interconnect
        .cache_wvalid   (line_wvalid),
        .cache_wready   (line_wready),
        .cache_wdata    (line_wdata),
        .cache_wstrb    (line_wstrb),
        .cache_wlast    (line_wlast),

        // B to interconnect
        .cache_bvalid   (line_bvalid),
        .cache_bready   (line_bready),
        .cache_bid      (line_bid),
        .cache_bresp    (line_bresp),

        // AR from interconnect
        .cache_arvalid  (line_arvalid),
        .cache_arready  (line_arready),
        .cache_arid     (line_arid),
        .cache_araddr   (line_araddr),
        .cache_arlen    (line_arlen),
        .cache_arsize   (line_arsize),
        .cache_arburst  (line_arburst),
        .cache_arcache  (line_arcache),
        .cache_arattr   (line_arattr),

        // R to interconnect
        .cache_rvalid   (line_rvalid),
        .cache_rready   (line_rready),
        .cache_rdata    (line_rdata),
        .cache_rlanes   (line_rlanes),
        .cache_rid      (line_rid),
        .cache_rresp    (line_rresp),
        .cache_rlast    (line_rlast),

        // --- Slave-facing (downstream) ports ---
        // AW to slave
        .s_awvalid      (s_awvalid),
        .s_awready      (s_awready),
        .s_awaddr       (s_awaddr),
        .s_awid         (s_awid),
        .s_awlen        (s_awlen),
        .s_awsize       (s_awsize),
        .s_awburst      (s_awburst),
        .s_awcache      (s_awcache),
        .s_awattr       (s_awattr),

        // W to slave
        .s_wvalid       (s_wvalid),
        .s_wready       (s_wready),
        .s_wdata        (s_wdata),
        .s_wstrb        (s_wstrb),
        .s_wlast        (s_wlast),

        // B from slave
        .s_bvalid       (s_bvalid),
        .s_bready       (s_bready),
        .s_bresp        (s_bresp),
        .s_bid          (s_bid),

        // AR to slave
        .s_arvalid      (s_arvalid),
        .s_arready      (s_arready),
        .s_araddr       (s_araddr),
        .s_arid         (s_arid),
        .s_arlen        (s_arlen),
        .s_arsize       (s_arsize),
        .s_arburst      (s_arburst),
        .s_arcache      (s_arcache),
        .s_arattr       (s_arattr),

        // R from slave
        .s_rvalid       (s_rvalid),
        .s_rready       (s_rready),
        .s_rdata        (s_rdata),
        .s_rid          (s_rid),
        .s_rresp        (s_rresp),
        .s_rlast        (s_rlast)
    );

    // =========================================================
    // FIX 6: SLAVE INTERFACE CONNECTION — full data/address/ID
    // wiring of s_* signals to slave_if[]
    // (original only connected valid/ready handshake signals)
    // =========================================================
    generate
      for (genvar s = 0; s < NO_OF_SLAVES; s++) begin : GEN_S_FLAT

        // AW channel (cache -> slave)
        assign slave_if[s].awvalid = s_awvalid[s];
        assign s_awready[s]        = slave_if[s].awready;
        assign slave_if[s].awid    = s_awid[s];
        assign slave_if[s].awaddr  = s_awaddr[s];
        assign slave_if[s].awlen   = s_awlen[s];
        assign slave_if[s].awsize  = s_awsize[s];
        assign slave_if[s].awburst = s_awburst[s];
        assign slave_if[s].awcache = s_awcache[s];
        assign {slave_if[s].awlock, slave_if[s].awprot,
                slave_if[s].awqos,  slave_if[s].awregion} = s_awattr[s];

        // W channel (cache -> slave)
        assign slave_if[s].wvalid  = s_wvalid[s];
        assign s_wready[s]         = slave_if[s].wready;
        assign slave_if[s].wlast   = s_wlast[s];

        // B channel (slave -> cache)
        assign s_bvalid[s]         = slave_if[s].bvalid;
        assign slave_if[s].bready  = s_bready[s];
        assign s_bid[s]            = slave_if[s].bid;
        assign s_bresp[s]          = slave_if[s].bresp;

        // AR channel (cache -> slave)
        assign slave_if[s].arvalid = s_arvalid[s];
        assign s_arready[s]        = slave_if[s].arready;
        assign slave_if[s].arid    = s_arid[s];
        assign slave_if[s].araddr  = s_araddr[s];
        assign slave_if[s].arlen   = s_arlen[s];
        assign slave_if[s].arsize  = s_arsize[s];
        assign slave_if[s].arburst = s_arburst[s];
        assign slave_if[s].arcache = s_arcache[s];
        assign {slave_if[s].arlock, slave_if[s].arprot,
                slave_if[s].arqos,  slave_if[s].arregion} = s_arattr[s];

        // R channel (slave -> cache)
        assign s_rvalid[s]         = slave_if[s].rvalid;
        assign slave_if[s].rready  = s_rready[s];
        assign s_rid[s]            = slave_if[s].rid;
        assign s_rresp[s]          = slave_if[s].rresp;
        assign s_rlast[s]          = slave_if[s].rlast;

        // Data. A request of the cache stays inside one line, so on a wider bus it uses
        // the same part of the lanes from its first to its last beat
        if (BUS_RATIO == 1) begin : G_SAME_WIDTH
          assign slave_if[s].wdata = s_wdata[s];
          assign slave_if[s].wstrb = s_wstrb[s];
          assign s_rdata[s]        = slave_if[s].rdata;
        end else begin : G_WIDER_BUS
          logic [$clog2(DATA_WIDTH/8)-1:0] w_first_lane, r_first_lane;
          always_ff @(posedge aclk or negedge aresetn) begin
            if (!aresetn) begin
              w_first_lane <= '0;
              r_first_lane <= '0;
            end else begin
              if (s_awvalid[s] && s_awready[s])
                w_first_lane <= (s_awaddr[s] % (DATA_WIDTH/8)) / CACHE_LINE_SIZE * CACHE_LINE_SIZE;
              if (s_arvalid[s] && s_arready[s])
                r_first_lane <= (s_araddr[s] % (DATA_WIDTH/8)) / CACHE_LINE_SIZE * CACHE_LINE_SIZE;
            end
          end
          assign slave_if[s].wdata = {BUS_RATIO{s_wdata[s]}};
          assign slave_if[s].wstrb = (DATA_WIDTH/8)'(s_wstrb[s]) << w_first_lane;
          assign s_rdata[s]        = slave_if[s].rdata[8*int'(r_first_lane) +: CACHE_DATA_WIDTH];
        end

      end
    endgenerate

endmodule
