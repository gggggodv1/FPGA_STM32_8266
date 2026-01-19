module fpga_top(
    input           sys_clk,    // 50MHz
    input           sys_rst_n,
    input           uart_rx,    // 连接 ESP8266 TX
    output          uart_tx,    // 连接 ESP8266 RX
    output reg [3:0] led        // 连接板载 LED 灯
);

    // ============ 信号定义 ============
    wire tx_busy;
    
    // 初始化模块信号
    wire init_done;
    wire init_req;
    wire [7:0] init_data;
    
    // 接收模块信号
    wire [7:0] rx_byte;
    wire rx_done_sig;

    // 业务逻辑信号
    reg app_req;
    reg [7:0] app_data;
    reg [31:0] app_timer;
    reg final_tx_req;
    reg [7:0] final_tx_data;

    // [新增] 数据包发送相关变量
    reg [3:0] pkt_state;      // 发送状态机
    reg [15:0] sensor_data;   // 模拟采集的数据 (16位)
    
    // ============ 1. 发送 MUX (多路复用) ============
    always @(*) begin
        if(init_done == 0) begin
            // 初始化期间：FSM 控制 TX
            final_tx_req  = init_req;
            final_tx_data = init_data;
        end else begin
            // 初始化完成：业务逻辑 控制 TX
            final_tx_req  = app_req;
            final_tx_data = app_data;
        end
    end

    // ============ 2. 模块实例化 ============
    uart_tx #(
        .CLK_FREQ(50000000),
        .BAUD_RATE(115200)
    ) u_tx (
        .clk(sys_clk),
        .rst_n(sys_rst_n),
        .tx_req(final_tx_req),
        .tx_data(final_tx_data),
        .tx_pin(uart_tx),
        .busy(tx_busy)
    );

    uart_rx #(
        .CLK_FREQ(50000000),
        .BAUD_RATE(115200)
    ) u_rx (
        .clk(sys_clk),
        .rst_n(sys_rst_n),
        .rx(uart_rx),
        .rx_data(rx_byte),
        .rx_done(rx_done_sig)
    );

    esp_blind_fsm #(
        .CLK_FREQ(50000000)
    ) u_fsm (
        .clk(sys_clk),
        .rst_n(sys_rst_n),
        .uart_busy(tx_busy),
        .uart_req(init_req),
        .uart_data(init_data),
        .init_done(init_done)
    );

    // ============ 3. [核心修改] 发送业务: 数据包发送状态机 ============
    // 协议: AA 55 [DataH] [DataL] 55 AA
    
    localparam PKT_IDLE   = 0;
    localparam PKT_HEAD1  = 1; // 发送 AA
    localparam PKT_HEAD2  = 2; // 发送 55
    localparam PKT_DATA1  = 3; // 发送 数据高8位
    localparam PKT_DATA2  = 4; // 发送 数据低8位
    localparam PKT_TAIL1  = 5; // 发送 55
    localparam PKT_TAIL2  = 6; // 发送 AA
    localparam PKT_WAIT   = 7; // 等待发送完成

    always @(posedge sys_clk or negedge sys_rst_n) begin
        if(!sys_rst_n) begin
            app_timer <= 0;
            app_req <= 0;
            app_data <= 0;
            pkt_state <= PKT_IDLE;
            sensor_data <= 0;
        end else if(init_done) begin
            case(pkt_state)
                PKT_IDLE: begin
                    app_req <= 0;
                    // 每 1秒 发送一次 (50M * 1)
                    if(app_timer >= 50000000) begin 
                        app_timer <= 0;
                        sensor_data <= sensor_data + 1; // 模拟数据变化
                        pkt_state <= PKT_HEAD1;
                    end else begin
                        app_timer <= app_timer + 1;
                    end
                end

                PKT_HEAD1: begin
                    if(!tx_busy) begin
                        app_data <= 8'hAA; // 帧头1
                        app_req <= 1;
                        pkt_state <= PKT_HEAD2;
                    end
                end

                PKT_HEAD2: begin
                    if(tx_busy) app_req <= 0; // 握手
                    if(!tx_busy && !app_req) begin
                        app_data <= 8'h55; // 帧头2
                        app_req <= 1;
                        pkt_state <= PKT_DATA1;
                    end
                end

                PKT_DATA1: begin
                    if(tx_busy) app_req <= 0;
                    if(!tx_busy && !app_req) begin
                        app_data <= sensor_data[15:8]; // 数据高8位
                        app_req <= 1;
                        pkt_state <= PKT_DATA2;
                    end
                end

                PKT_DATA2: begin
                    if(tx_busy) app_req <= 0;
                    if(!tx_busy && !app_req) begin
                        app_data <= sensor_data[7:0];  // 数据低8位
                        app_req <= 1;
                        pkt_state <= PKT_TAIL1;
                    end
                end

                PKT_TAIL1: begin
                    if(tx_busy) app_req <= 0;
                    if(!tx_busy && !app_req) begin
                        app_data <= 8'h55; // 帧尾1
                        app_req <= 1;
                        pkt_state <= PKT_TAIL2;
                    end
                end

                PKT_TAIL2: begin
                    if(tx_busy) app_req <= 0;
                    if(!tx_busy && !app_req) begin
                        app_data <= 8'hAA; // 帧尾2
                        app_req <= 1;
                        pkt_state <= PKT_WAIT;
                    end
                end

                PKT_WAIT: begin
                    if(tx_busy) app_req <= 0;
                    if(!tx_busy && !app_req) begin
                        pkt_state <= PKT_IDLE; // 发送完成，回到空闲
                    end
                end
            endcase
        end
    end

    // ============ 4. 接收处理逻辑 (保持不变) ============
    always @(posedge sys_clk or negedge sys_rst_n) begin
        if(!sys_rst_n) begin
            led <= 4'b1111;
        end else begin
            if(rx_done_sig) begin
                if(rx_byte != 8'h0D && rx_byte != 8'h0A) begin
                    led <= ~rx_byte[3:0];
                end
            end
        end
    end

endmodule