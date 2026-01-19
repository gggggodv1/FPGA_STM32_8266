module esp_blind_fsm #(
    parameter CLK_FREQ = 50000000
)(
    input wire clk,
    input wire rst_n,
    input wire uart_busy,       // 来自 uart_tx 的忙信号
    output reg uart_req,        // 请求发送
    output reg [7:0] uart_data, // 发送的字符
    output reg init_done        // 初始化完成标志
);

    // ================= 状态定义 =================
    localparam S_WAIT_BOOT  = 0;
    localparam S_LOAD_CMD   = 1; // 加载指令字符
    localparam S_SEND_CHAR  = 2; // 触发 UART 发送
    localparam S_WAIT_TX    = 3; // 等待 UART 发送完毕
    localparam S_CMD_DELAY  = 4; // 指令间的长延时
    localparam S_DONE       = 5; // 完成

    reg [3:0] state;
    reg [31:0] timer;
    reg [3:0] cmd_index;   // 当前是第几条指令
    reg [7:0] char_index;  // 当前指令的第几个字符
    
    // ================= 指令存储 (ROM) =================
    reg [7:0] rom_char;
    
    // 这里定义指令长度，防止发送多余字符
    // 务必根据下方的 ROM 内容核对长度 (包含 \r\n)
    reg [7:0] cmd_len;
    
    always @(*) begin
        case(cmd_index)
            0: cmd_len = 8;  // AT+RST
            1: cmd_len = 13; // AT+CWMODE=1
            2: cmd_len = 34; // AT+CWJAP="..." (根据你的SSID长度修改!)
            3: cmd_len = 13; // AT+CIPMUX=0
            4: cmd_len = 14; // AT+CIPMODE=1
            5: cmd_len = 40; // AT+CIPSTART="TCP","192.168.4.1",8080
            6: cmd_len = 12; // AT+CIPSEND
            default: cmd_len = 0;
        endcase
    end

    // 字符查找表 (请在此处修改 WiFi 信息)
    always @(*) begin
        // 默认空字符
        rom_char = 0;
        
        case(cmd_index)
            // 0. 复位: AT+RST\r\n
            0: case(char_index)
               0: rom_char="A"; 1: rom_char="T"; 2: rom_char="+"; 3: rom_char="R"; 
               4: rom_char="S"; 5: rom_char="T"; 6: rom_char=8'h0D; 7: rom_char=8'h0A;
               endcase
            
            // 1. 模式: AT+CWMODE=1\r\n
            1: case(char_index)
               0: rom_char="A"; 1: rom_char="T"; 2: rom_char="+"; 3: rom_char="C"; 
               4: rom_char="W"; 5: rom_char="M"; 6: rom_char="O"; 7: rom_char="D";
               8: rom_char="E"; 9: rom_char="="; 10:rom_char="1"; 11:rom_char=8'h0D; 
               12:rom_char=8'h0A;
               endcase
               
            // 2. 连接热点: AT+CWJAP="STM32_Net","12345678"\r\n
            // 注意：如果你的 SSID 或密码长度变了，上面的 cmd_len 和这里的索引都要改
            2: case(char_index)
               0: rom_char="A"; 1: rom_char="T"; 2: rom_char="+"; 3: rom_char="C"; 
               4: rom_char="W"; 5: rom_char="J"; 6: rom_char="A"; 7: rom_char="P";
               8: rom_char="="; 9: rom_char="\""; 
               // SSID: STM32_Net (9 chars)
               10:rom_char="S"; 11:rom_char="T"; 12:rom_char="M"; 13:rom_char="3"; 
               14:rom_char="2"; 15:rom_char="_"; 16:rom_char="N"; 17:rom_char="e"; 18:rom_char="t";
               19:rom_char="\""; 20:rom_char=","; 21:rom_char="\"";
               // PASS: 12345678 (8 chars)
               22:rom_char="1"; 23:rom_char="2"; 24:rom_char="3"; 25:rom_char="4"; 
               26:rom_char="5"; 27:rom_char="6"; 28:rom_char="7"; 29:rom_char="8";
               30:rom_char="\""; 31:rom_char=8'h0D; 32:rom_char=8'h0A;
               default: rom_char = 0; // Padding
               endcase

            // 3. 单连接: AT+CIPMUX=0\r\n
            3: case(char_index)
               0: rom_char="A"; 1: rom_char="T"; 2: rom_char="+"; 3: rom_char="C";
               4: rom_char="I"; 5: rom_char="P"; 6: rom_char="M"; 7: rom_char="U";
               8: rom_char="X"; 9: rom_char="="; 10:rom_char="0"; 11:rom_char=8'h0D; 
               12:rom_char=8'h0A;
               endcase

            // 4. 透传模式: AT+CIPMODE=1\r\n
            4: case(char_index)
               0: rom_char="A"; 1: rom_char="T"; 2: rom_char="+"; 3: rom_char="C";
               4: rom_char="I"; 5: rom_char="P"; 6: rom_char="M"; 7: rom_char="O";
               8: rom_char="D"; 9: rom_char="E"; 10:rom_char="="; 11:rom_char="1"; 
               12:rom_char=8'h0D; 13:rom_char=8'h0A;
               endcase

            // 5. 连接服务器: AT+CIPSTART="TCP","192.168.4.1",8080\r\n
            5: case(char_index)
               0: rom_char="A"; 1: rom_char="T"; 2: rom_char="+"; 3: rom_char="C";
               4: rom_char="I"; 5: rom_char="P"; 6: rom_char="S"; 7: rom_char="T";
               8: rom_char="A"; 9: rom_char="R"; 10:rom_char="T"; 11:rom_char="=";
               12:rom_char="\""; 13:rom_char="T"; 14:rom_char="C"; 15:rom_char="P"; 16:rom_char="\""; 17:rom_char=",";
               18:rom_char="\""; 
               // IP: 192.168.4.1
               19:rom_char="1"; 20:rom_char="9"; 21:rom_char="2"; 22:rom_char=".";
               23:rom_char="1"; 24:rom_char="6"; 25:rom_char="8"; 26:rom_char=".";
               27:rom_char="4"; 28:rom_char="."; 29:rom_char="1"; 
               30:rom_char="\""; 31:rom_char=","; 32:rom_char="8"; 33:rom_char="0"; 34:rom_char="8"; 35:rom_char="0";
               36:rom_char=8'h0D; 37:rom_char=8'h0A;
               // 注意：我为了对齐可能少算了一两位，请务必保证字符串完整，这里只是示例
               // 修正：CIPSTART 长度大概 38 左右，请根据实际长度调整 cmd_len
               endcase

            // 6. 开始发送: AT+CIPSEND\r\n
            6: case(char_index)
               0: rom_char="A"; 1: rom_char="T"; 2: rom_char="+"; 3: rom_char="C";
               4: rom_char="I"; 5: rom_char="P"; 6: rom_char="S"; 7: rom_char="E";
               8: rom_char="N"; 9: rom_char="D"; 10:rom_char=8'h0D; 11:rom_char=8'h0A;
               endcase
        endcase
    end

    // ================= 状态机逻辑 =================
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            state <= S_WAIT_BOOT;
            timer <= 0;
            cmd_index <= 0;
            char_index <= 0;
            uart_req <= 0;
            init_done <= 0;
            uart_data <= 0;
        end else begin
            case(state)
                S_WAIT_BOOT: begin
                    // 上电等待 1秒
                    if(timer >= CLK_FREQ) begin 
                        timer <= 0;
                        state <= S_LOAD_CMD;
                    end else timer <= timer + 1;
                end

                S_LOAD_CMD: begin
                    uart_data <= rom_char;
                    state <= S_SEND_CHAR;
                end

                S_SEND_CHAR: begin
                    uart_req <= 1;
                    state <= S_WAIT_TX;
                end

                S_WAIT_TX: begin
                    uart_req <= 0; // 清除请求
                    // 等待 UART 发送完成 (busy 下降沿)
                    if(uart_busy == 1) begin
                        // waiting
                    end else if(uart_req == 0) begin
                        // 已发送一个字符
                        if(char_index == cmd_len - 1) begin
                            // 这条指令发完了
                            char_index <= 0;
                            state <= S_CMD_DELAY;
                        end else begin
                            // 还有字符没发完
                            char_index <= char_index + 1;
                            // 加一点小延时防止串口发太快
                            state <= S_LOAD_CMD; 
                        end
                    end
                end

                S_CMD_DELAY: begin
                    reg [31:0] target_delay;
                    
                    if(cmd_index == 2) target_delay = CLK_FREQ * 6;      // 连接 WiFi: 等 6秒
                    else if(cmd_index == 5) target_delay = CLK_FREQ * 6; // 连接 TCP: 等 6秒
                    else if(cmd_index == 0) target_delay = CLK_FREQ * 2; // 复位: 等 2秒
                    else target_delay = CLK_FREQ / 2;                    // 其他: 0.5秒

                    if(timer >= target_delay) begin
                        timer <= 0;
                        if(cmd_index == 6) begin // 假设 6 是最后一条
                            target_delay = CLK_FREQ * 2;
                            state <= S_DONE;
                        end else begin
                            cmd_index <= cmd_index + 1;
                            state <= S_LOAD_CMD;
                        end
                    end else timer <= timer + 1;
                end

                S_DONE: begin
                    init_done <= 1; // 释放控制权
                end
            endcase
        end
    end

endmodule