module axi4_decoder #(
    parameter  int ID_WIDTH       = 4,
    parameter  int ADDR_WIDTH     = 32,
    parameter  int DATA_WIDTH     = 64,
    parameter  int NO_OF_MASTERS  = 4,
    parameter  int NO_OF_SLAVES   = 2,
    parameter  int SLAVE_MEM_SIZE = 12,
    localparam int MASTER_BITS    = $clog2(NO_OF_MASTERS),
    localparam int EXT_ID_WIDTH   = ID_WIDTH + MASTER_BITS,
    // Attributes that are only passed on : {lock[1:0], prot[2:0], qos[3:0], region[3:0]}
    localparam int ATTR_WIDTH     = 13
)(
    input  logic aclk,
    input  logic aresetn,
 
    input  logic [NO_OF_MASTERS-1:0]      m_awvalid,
    input  logic [ID_WIDTH-1:0]           m_awid    [NO_OF_MASTERS],
    input  logic [ADDR_WIDTH-1:0]         m_awaddr  [NO_OF_MASTERS],
    input  logic [7:0]                    m_awlen   [NO_OF_MASTERS],
    input  logic [2:0]                    m_awsize  [NO_OF_MASTERS],
    input  logic [1:0]                    m_awburst [NO_OF_MASTERS],
    input  logic [3:0]                    m_awcache [NO_OF_MASTERS],
    input  logic [3:0]                    m_awqos   [NO_OF_MASTERS],
    input  logic [ATTR_WIDTH-1:0]         m_awattr  [NO_OF_MASTERS],
 
    input  logic [NO_OF_MASTERS-1:0]      m_wvalid,
    input  logic [DATA_WIDTH-1:0]         m_wdata   [NO_OF_MASTERS],
    input  logic [(DATA_WIDTH/8)-1:0]     m_wstrb   [NO_OF_MASTERS],
    input  logic [NO_OF_MASTERS-1:0]      m_wlast,
 
    input  logic [NO_OF_MASTERS-1:0]      m_bready,
 
    input  logic [NO_OF_MASTERS-1:0]      m_arvalid,
    input  logic [ID_WIDTH-1:0]           m_arid    [NO_OF_MASTERS],
    input  logic [ADDR_WIDTH-1:0]         m_araddr  [NO_OF_MASTERS],
    input  logic [7:0]                    m_arlen   [NO_OF_MASTERS],
    input  logic [2:0]                    m_arsize  [NO_OF_MASTERS],
    input  logic [1:0]                    m_arburst [NO_OF_MASTERS],
    input  logic [3:0]                    m_arcache [NO_OF_MASTERS],
    input  logic [3:0]                    m_arqos   [NO_OF_MASTERS],
    input  logic [ATTR_WIDTH-1:0]         m_arattr  [NO_OF_MASTERS],
 
    input  logic [NO_OF_MASTERS-1:0]      m_rready,
 
    output logic [NO_OF_MASTERS-1:0]      m_bvalid,
    output logic [ID_WIDTH-1:0]           m_bid     [NO_OF_MASTERS],
    output logic [1:0]                    m_bresp   [NO_OF_MASTERS],
 
    output logic [NO_OF_MASTERS-1:0]      m_rvalid,
    output logic [ID_WIDTH-1:0]           m_rid     [NO_OF_MASTERS],
    output logic [DATA_WIDTH-1:0]         m_rdata   [NO_OF_MASTERS],
    output logic [1:0]                    m_rresp   [NO_OF_MASTERS],
    output logic [NO_OF_MASTERS-1:0]      m_rlast,
 
    output logic [NO_OF_MASTERS-1:0]      m_arready,
    output logic [NO_OF_MASTERS-1:0]      m_awready,
    output logic [NO_OF_MASTERS-1:0]      m_wready,
 
    output logic [NO_OF_SLAVES-1:0]       cache_awvalid,
    output logic [EXT_ID_WIDTH-1:0]       cache_awid    [NO_OF_SLAVES],
    output logic [ADDR_WIDTH-1:0]         cache_awaddr  [NO_OF_SLAVES],
    output logic [7:0]                    cache_awlen   [NO_OF_SLAVES],
    output logic [2:0]                    cache_awsize  [NO_OF_SLAVES],
    output logic [1:0]                    cache_awburst [NO_OF_SLAVES],
    output logic [3:0]                    cache_awcache [NO_OF_SLAVES],
    output logic [ATTR_WIDTH-1:0]         cache_awattr  [NO_OF_SLAVES],
 
    output logic [NO_OF_SLAVES-1:0]       cache_wvalid,
    output logic [DATA_WIDTH-1:0]         cache_wdata   [NO_OF_SLAVES],
    output logic [(DATA_WIDTH/8)-1:0]     cache_wstrb   [NO_OF_SLAVES],
    output logic [NO_OF_SLAVES-1:0]       cache_wlast,
 
    output logic [NO_OF_SLAVES-1:0]       cache_arvalid,
    output logic [EXT_ID_WIDTH-1:0]       cache_arid    [NO_OF_SLAVES],
    output logic [ADDR_WIDTH-1:0]         cache_araddr  [NO_OF_SLAVES],
    output logic [7:0]                    cache_arlen   [NO_OF_SLAVES],
    output logic [2:0]                    cache_arsize  [NO_OF_SLAVES],
    output logic [1:0]                    cache_arburst [NO_OF_SLAVES],
    output logic [3:0]                    cache_arcache [NO_OF_SLAVES],
    output logic [ATTR_WIDTH-1:0]         cache_arattr  [NO_OF_SLAVES],
 
    output logic [NO_OF_SLAVES-1:0]       cache_rready,
    output logic [NO_OF_SLAVES-1:0]       cache_bready,
 
    input  logic [NO_OF_SLAVES-1:0]       cache_arready,
    input  logic [NO_OF_SLAVES-1:0]       cache_awready,
    input  logic [NO_OF_SLAVES-1:0]       cache_wready,
 
    input  logic [NO_OF_SLAVES-1:0]       cache_bvalid,
    input  logic [EXT_ID_WIDTH-1:0]       cache_bid     [NO_OF_SLAVES],
    input  logic [1:0]                    cache_bresp   [NO_OF_SLAVES],
 
    input  logic [NO_OF_SLAVES-1:0]       cache_rvalid,
    input  logic [DATA_WIDTH-1:0]         cache_rdata   [NO_OF_SLAVES],
    input  logic [(DATA_WIDTH/8)-1:0]     cache_rlanes  [NO_OF_SLAVES],
    input  logic [EXT_ID_WIDTH-1:0]       cache_rid     [NO_OF_SLAVES],
    input  logic [1:0]                    cache_rresp   [NO_OF_SLAVES],
    input  logic [NO_OF_SLAVES-1:0]       cache_rlast
);
 
    // Index widths, at least one bit so that one master or one slave also works
    localparam int OWNER_BITS     = (NO_OF_MASTERS > 1) ? $clog2(NO_OF_MASTERS) : 1;
    localparam int SLAVE_IDX_BITS = (NO_OF_SLAVES  > 1) ? $clog2(NO_OF_SLAVES)  : 1;

    // Granted master of each slave port, -1 when there is no grant
    int wr_active_master [NO_OF_SLAVES];
    int wr_prev_grant    [NO_OF_SLAVES];
    int rd_active_master [NO_OF_SLAVES];
    int rd_prev_grant    [NO_OF_SLAVES];

    // Each slave port has at most one write and one read outstanding, from the
    // address handshake to the last response handshake. Its owner is kept here.
    logic [NO_OF_SLAVES-1:0] wr_slave_busy;
    logic [NO_OF_SLAVES-1:0] rd_slave_busy;
    logic [OWNER_BITS-1:0]   wr_owner    [NO_OF_SLAVES];
    logic [ID_WIDTH-1:0]     wr_owner_id [NO_OF_SLAVES];
    logic [OWNER_BITS-1:0]   rd_owner    [NO_OF_SLAVES];
    logic [ID_WIDTH-1:0]     rd_owner_id [NO_OF_SLAVES];

    // Order. Bit t of entry s is set while slave port t holds an older transaction
    // that has to finish before the one on slave port s :
    //   wr_before, rd_before : same master and same ID, for the responses
    //   w_before             : same master, for the write data
    logic [NO_OF_SLAVES-1:0] wr_before [NO_OF_SLAVES];
    logic [NO_OF_SLAVES-1:0] rd_before [NO_OF_SLAVES];
    logic [NO_OF_SLAVES-1:0] w_before  [NO_OF_SLAVES];
    logic [NO_OF_SLAVES-1:0] w_pending;      // write data not finished

    // Response selected for each master. It is held until it is accepted, a read
    // burst until its last beat, so that a second slave cannot replace it.
    logic [SLAVE_IDX_BITS-1:0]       b_sel        [NO_OF_MASTERS];
    logic [SLAVE_IDX_BITS-1:0]       r_sel        [NO_OF_MASTERS];
    logic [SLAVE_IDX_BITS-1:0]       b_hold_slave [NO_OF_MASTERS];
    logic [SLAVE_IDX_BITS-1:0]       r_hold_slave [NO_OF_MASTERS];
    logic [NO_OF_MASTERS-1:0]        b_hold;
    logic [NO_OF_MASTERS-1:0]        r_hold;

    // Last read data each master accepted. RDATA keeps it between reads, and a beat
    // changes only its own byte lanes
    logic [DATA_WIDTH-1:0]           r_data_hold  [NO_OF_MASTERS];

    // Handshakes per slave port
    logic [NO_OF_SLAVES-1:0] aw_done, w_done, b_done, ar_done, r_done;

    always_comb begin
        for (int s = 0; s < NO_OF_SLAVES; s++) begin
            aw_done[s] = cache_awvalid[s] && cache_awready[s];
            w_done[s]  = cache_wvalid[s]  && cache_wready[s] && cache_wlast[s];
            b_done[s]  = cache_bvalid[s]  && cache_bready[s];
            ar_done[s] = cache_arvalid[s] && cache_arready[s];
            r_done[s]  = cache_rvalid[s]  && cache_rready[s] && cache_rlast[s];
        end
    end

    generate
        for (genvar s = 0; s < NO_OF_SLAVES; s++) begin : M2S
            always_comb begin
                cache_awvalid[s] = '0;
                cache_awid[s]    = '0;
                cache_awaddr[s]  = '0;
                cache_awlen[s]   = '0;
                cache_awsize[s]  = '0;
                cache_awburst[s] = '0;
                cache_awcache[s] = '0;
                cache_awattr[s]  = '0;
 
                cache_wvalid[s]  = '0;
                cache_wdata[s]   = '0;
                cache_wstrb[s]   = '0;
                cache_wlast[s]   = '0;
 
                cache_arvalid[s] = '0;
                cache_arid[s]    = '0;
                cache_araddr[s]  = '0;
                cache_arlen[s]   = '0;
                cache_arsize[s]  = '0;
                cache_arburst[s] = '0;
                cache_arcache[s] = '0;
                cache_arattr[s]  = '0;
 
                if (wr_active_master[s] != -1) begin
                    int m;
                    m = wr_active_master[s];
                    if (map_slave_addr(m_awaddr[m]) == s) begin
                        cache_awvalid[s] = m_awvalid[m];
                        cache_awid[s]    = EXT_ID_WIDTH'({m, m_awid[m]});
                        cache_awaddr[s]  = m_awaddr[m];
                        cache_awlen[s]   = m_awlen[m];
                        cache_awsize[s]  = m_awsize[m];
                        cache_awburst[s] = m_awburst[m];
                        cache_awcache[s] = m_awcache[m];
                        cache_awattr[s]  = m_awattr[m];
                    end
                end
 
                // Write data follows the order of the write addresses of its master
                if (w_pending[s] && w_before[s] == '0) begin
                    cache_wvalid[s] = m_wvalid[wr_owner[s]];
                    cache_wdata[s]  = m_wdata[wr_owner[s]];
                    cache_wstrb[s]  = m_wstrb[wr_owner[s]];
                    cache_wlast[s]  = m_wlast[wr_owner[s]];
                end
 
                if (rd_active_master[s] != -1) begin
                    int m;
                    m = rd_active_master[s];
                    cache_arvalid[s] = m_arvalid[m];
                    cache_arid[s]    = EXT_ID_WIDTH'({m, m_arid[m]});
                    cache_araddr[s]  = m_araddr[m];
                    cache_arlen[s]   = m_arlen[m];
                    cache_arsize[s]  = m_arsize[m];
                    cache_arburst[s] = m_arburst[m];
                    cache_arcache[s] = m_arcache[m];
                    cache_arattr[s]  = m_arattr[m];
                end
                $display("[DECODER_AR_TRACE] time=%0t slave=%0d cache_arvalid=%0b cache_arid=0x%0h cache_arready=%0b rd_active_master=%0d",
          $time, s, cache_arvalid[s], cache_arid[s], cache_arready[s], rd_active_master[s]);
            end
        end
    endgenerate
 
    always_comb begin
        bit b_found;
        bit r_found;

        for (int m = 0; m < NO_OF_MASTERS; m++) begin
            m_awready[m] = '0;
            m_wready[m]  = '0;
            m_bvalid[m]  = '0;
            m_bresp[m]   = '0;
            m_bid[m]     = '0;
            m_arready[m] = '0;
            m_rvalid[m]  = '0;
            m_rdata[m]   = r_data_hold[m];
            m_rresp[m]   = '0;
            m_rid[m]     = '0;
            m_rlast[m]   = '0;
            b_sel[m]     = '0;
            r_sel[m]     = '0;
        end

        for (int s = 0; s < NO_OF_SLAVES; s++) begin
            cache_bready[s] = '0;
            cache_rready[s] = '0;
        end

        for (int s = 0; s < NO_OF_SLAVES; s++) begin
            if (wr_active_master[s] != -1)
                m_awready[wr_active_master[s]] = cache_awready[s];
            if (rd_active_master[s] != -1)
                m_arready[rd_active_master[s]] = cache_arready[s];
            if (w_pending[s] && w_before[s] == '0)
                m_wready[wr_owner[s]] = cache_wready[s];
        end

        // Only the selected slave port sees the ready of the master
        for (int m = 0; m < NO_OF_MASTERS; m++) begin
            b_found = 1'b0;
            if (b_hold[m]) begin
                b_found  = 1'b1;
                b_sel[m] = b_hold_slave[m];
            end else begin
                for (int s = 0; s < NO_OF_SLAVES; s++) begin
                    if (!b_found && cache_bvalid[s] && wr_slave_busy[s] &&
                        int'(wr_owner[s]) == m && wr_before[s] == '0) begin
                        b_found  = 1'b1;
                        b_sel[m] = SLAVE_IDX_BITS'(s);
                    end
                end
            end
            if (b_found) begin
                m_bvalid[m]            = cache_bvalid[b_sel[m]];
                m_bresp[m]             = cache_bresp[b_sel[m]];
                m_bid[m]               = cache_bid[b_sel[m]][ID_WIDTH-1:0];
                cache_bready[b_sel[m]] = m_bready[m];
            end

            r_found = 1'b0;
            if (r_hold[m]) begin
                r_found  = 1'b1;
                r_sel[m] = r_hold_slave[m];
            end else begin
                for (int s = 0; s < NO_OF_SLAVES; s++) begin
                    if (!r_found && cache_rvalid[s] && rd_slave_busy[s] &&
                        int'(rd_owner[s]) == m && rd_before[s] == '0) begin
                        r_found  = 1'b1;
                        r_sel[m] = SLAVE_IDX_BITS'(s);
                    end
                end
            end
            if (r_found) begin
                m_rvalid[m]            = cache_rvalid[r_sel[m]];
                for (int b = 0; b < DATA_WIDTH/8; b++)
                    if (cache_rvalid[r_sel[m]] && cache_rlanes[r_sel[m]][b])
                        m_rdata[m][8*b +: 8] = cache_rdata[r_sel[m]][8*b +: 8];
                m_rresp[m]             = cache_rresp[r_sel[m]];
                m_rlast[m]             = cache_rlast[r_sel[m]];
                m_rid[m]               = cache_rid[r_sel[m]][ID_WIDTH-1:0];
                cache_rready[r_sel[m]] = m_rready[m];
            end
        end
    end

    // =====================================================================
    // WRITE CONTROL : sole driver of every wr_*, w_* and b_hold* register
    // =====================================================================
    always_ff @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            for (int s = 0; s < NO_OF_SLAVES; s++) begin
                wr_active_master[s] <= -1;
                wr_prev_grant[s]    <= -1;
                wr_owner[s]         <= '0;
                wr_owner_id[s]      <= '0;
                wr_before[s]        <= '0;
                w_before[s]         <= '0;
            end
            for (int m = 0; m < NO_OF_MASTERS; m++)
                b_hold_slave[m] <= '0;
            wr_slave_busy <= '0;
            w_pending     <= '0;
            b_hold        <= '0;
        end else begin
            for (int s = 0; s < NO_OF_SLAVES; s++) begin
                if (aw_done[s]) begin
                    $display("DECODER_AW_HANDSHAKE T=%0t Slave=%0d Master=%0d ID=%h",$time, s, wr_active_master[s], cache_awid[s]);
                    wr_active_master[s] <= -1;
                    wr_slave_busy[s]    <= 1'b1;
                    w_pending[s]        <= 1'b1;
                    wr_owner[s]         <= OWNER_BITS'(cache_awid[s] >> ID_WIDTH);
                    wr_owner_id[s]      <= cache_awid[s][ID_WIDTH-1:0];
                    for (int t = 0; t < NO_OF_SLAVES; t++) begin
                        wr_before[s][t] <= (t != s) && wr_slave_busy[t] && !b_done[t] &&
                                           {wr_owner[t], wr_owner_id[t]} == cache_awid[s];
                        w_before[s][t]  <= (t != s) && w_pending[t] && !w_done[t] &&
                                           wr_owner[t] == OWNER_BITS'(cache_awid[s] >> ID_WIDTH);
                    end
                end else begin
                    wr_before[s] <= wr_before[s] & ~b_done;
                    w_before[s]  <= w_before[s]  & ~w_done;
                    if (w_done[s]) w_pending[s]     <= 1'b0;
                    if (b_done[s]) wr_slave_busy[s] <= 1'b0;
                    if (wr_active_master[s] == -1 && !wr_slave_busy[s]) begin
                        int next;
                        next = select_master(s, 1);
                        if (next != -1) begin
                            wr_active_master[s] <= next;
                            wr_prev_grant[s]    <= next;
                        end
                    end
                end
            end
            for (int m = 0; m < NO_OF_MASTERS; m++) begin
                b_hold[m]       <= m_bvalid[m] && !m_bready[m];
                b_hold_slave[m] <= b_sel[m];
            end
        end
    end

    // =====================================================================
    // READ CONTROL : sole driver of every rd_* and r_hold* register
    // =====================================================================
    always_ff @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            for (int s = 0; s < NO_OF_SLAVES; s++) begin
                rd_active_master[s] <= -1;
                rd_prev_grant[s]    <= -1;
                rd_owner[s]         <= '0;
                rd_owner_id[s]      <= '0;
                rd_before[s]        <= '0;
            end
            for (int m = 0; m < NO_OF_MASTERS; m++) begin
                r_hold_slave[m] <= '0;
                r_data_hold[m]  <= '0;
            end
            rd_slave_busy <= '0;
            r_hold        <= '0;
        end else begin
            for (int s = 0; s < NO_OF_SLAVES; s++) begin
                if (ar_done[s]) begin
                    $display("DECODER_AR_HANDSHAKE T=%0t Slave=%0d Master=%0d ID=%h",$time, s, rd_active_master[s], cache_arid[s]);
                    rd_active_master[s] <= -1;
                    rd_slave_busy[s]    <= 1'b1;
                    rd_owner[s]         <= OWNER_BITS'(cache_arid[s] >> ID_WIDTH);
                    rd_owner_id[s]      <= cache_arid[s][ID_WIDTH-1:0];
                    for (int t = 0; t < NO_OF_SLAVES; t++)
                        rd_before[s][t] <= (t != s) && rd_slave_busy[t] && !r_done[t] &&
                                           {rd_owner[t], rd_owner_id[t]} == cache_arid[s];
                end else begin
                    rd_before[s] <= rd_before[s] & ~r_done;
                    if (r_done[s]) rd_slave_busy[s] <= 1'b0;
                    if (rd_active_master[s] == -1 && !rd_slave_busy[s]) begin
                        int next;
                        next = select_master(s, 0);
                        if (next != -1) begin
                            rd_active_master[s] <= next;
                            rd_prev_grant[s]    <= next;
                        end
                    end
                end
            end
            for (int m = 0; m < NO_OF_MASTERS; m++) begin
                r_hold[m]       <= m_rvalid[m] && !(m_rready[m] && m_rlast[m]);
                r_hold_slave[m] <= r_sel[m];
                if (m_rvalid[m] && m_rready[m])
                    r_data_hold[m] <= m_rdata[m];
            end
        end
    end

    // =====================================================================
    // READ DATA — per-beat display (fires every accepted beat, not just last)
   // =====================================================================
   always_ff @(posedge aclk) begin
     for (int m = 0; m < NO_OF_MASTERS; m++) begin
        if (m_rvalid[m] && m_rready[m]) begin
            $display("[%0t] DECODER_BEAT: master=%0d rid=0x%0h rdata=0x%0h rresp=%0b rlast=%0b",$time, m, m_rid[m], m_rdata[m], m_rresp[m], m_rlast[m]);
        if (m_rlast[m])
            $display("[%0t] DECODER_R_COMPLETE: master=%0d rid=0x%0h — all beats done",$time, m, m_rid[m]);
         end
      end
    end
 
    function automatic logic [$clog2(NO_OF_SLAVES):0] map_slave_addr(
        logic [ADDR_WIDTH-1:0] addr_in
    );
        for (int i = 0; i < NO_OF_SLAVES; i++) begin
            if (addr_in >= (i * (1 << SLAVE_MEM_SIZE)) &&
                addr_in <  ((i+1) * (1 << SLAVE_MEM_SIZE)))
                return i;
        end
        return '0;
    endfunction
 
    function automatic int select_master(int targetSlave, int isWrite);
        logic localWriteReq [NO_OF_MASTERS];
        logic localReadReq  [NO_OF_MASTERS];
        int selectedMaster = -1;
        int highestQos     = -1;
        int equal_qos_cnt  =  0;
        bit firstReqSeen   =  0;
 
        if (isWrite == 1) begin
            for (int m = 0; m < NO_OF_MASTERS; m++) begin
                localWriteReq[m] = m_awvalid[m] ?
                    (map_slave_addr(m_awaddr[m]) == targetSlave) : 0;
                
                $display("localWriteReq[%0d] = %0d | m_awvalid[%b] = %b ",m,localWriteReq[m] , m, m_awvalid[m] );
                $display(" m_awaddr[%0d] = %0d ",m,m_awaddr[m]);
                $display("map_slave_addr(m_awaddr[%0d]) = %0d | targetSlave =%0d $clog2(NO_OF_SLAVES)+1)'(targetSlave) = %0d ",m,map_slave_addr(m_awaddr[m]),targetSlave,($clog2(NO_OF_SLAVES)+1)'(targetSlave)); 
                if(m_awvalid[m])
                    $display(" m_awvalid[%b] = %b ",m,m_awvalid[m]);
            end
 
            for (int m = 0; m < NO_OF_MASTERS; m++) begin
                if (localWriteReq[m]) begin
                    if (!firstReqSeen) begin
                        highestQos = int'(m_awqos[m]); selectedMaster = m; firstReqSeen = 1;
                    end else if (int'(m_awqos[m]) > highestQos) begin
                        highestQos = int'(m_awqos[m]); selectedMaster = m;
                    end
                end
            end
 
            if (!firstReqSeen) return -1;
 
            equal_qos_cnt = 0;
            for (int m = 0; m < NO_OF_MASTERS; m++)
                if (localWriteReq[m] && int'(m_awqos[m]) == highestQos) equal_qos_cnt++;
 
            if (equal_qos_cnt == 1) return selectedMaster;
 
            for (int i = 1; i <= NO_OF_MASTERS; i++) begin
                automatic int nextIdx = (wr_prev_grant[targetSlave] + i) % NO_OF_MASTERS;
                if (localWriteReq[nextIdx] && int'(m_awqos[nextIdx]) == highestQos)
                    return nextIdx;
            end
            return selectedMaster;
 
        end else begin
            for (int m = 0; m < NO_OF_MASTERS; m++) begin
                localReadReq[m] = m_arvalid[m] ?
                    (map_slave_addr(m_araddr[m]) == targetSlave) : 0;
            end
 
            firstReqSeen = 0;
            for (int m = 0; m < NO_OF_MASTERS; m++) begin
                if (localReadReq[m]) begin
                    if (!firstReqSeen) begin
                        highestQos = int'(m_arqos[m]); selectedMaster = m; firstReqSeen = 1;
                    end else if (int'(m_arqos[m]) > highestQos) begin
                        highestQos = int'(m_arqos[m]); selectedMaster = m;
                    end
                end
            end
 
            if (!firstReqSeen) return -1;
 
            equal_qos_cnt = 0;
            for (int m = 0; m < NO_OF_MASTERS; m++)
                if (localReadReq[m] && int'(m_arqos[m]) == highestQos) equal_qos_cnt++;
 
            if (equal_qos_cnt == 1) return selectedMaster;
 
            for (int i = 1; i <= NO_OF_MASTERS; i++) begin
                automatic int nextIdx = (rd_prev_grant[targetSlave] + i) % NO_OF_MASTERS;
                if (localReadReq[nextIdx] && int'(m_arqos[nextIdx]) == highestQos)
                    return nextIdx;
            end
            return selectedMaster;
        end
    endfunction
 
endmodule
