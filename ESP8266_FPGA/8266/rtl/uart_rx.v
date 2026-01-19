module uart_rx #(
    parameter CLK_FREQ = 50000000,
    parameter BAUD_RATE = 115200 // 必须与 ESP8266 一致
)(
    input wire clk,
    input wire rst_n,
    input wire rx,              // 物理接收引脚
    output reg [7:0] rx_data,   // 收到的数据
    output reg rx_done          // 接收完成脉冲(1个周期高电平)
);

    localparam BP_CNT_MAX = CLK_FREQ / BAUD_RATE;
    
    reg [1:0] rx_sync;
    reg rx_reg;
    reg [13:0] cnt;
    reg [3:0] bit_cnt;
    reg [3:0] state; // 0:Idle, 1:Start, 2:Data, 3:Stop

    // 消除亚稳态 (双触发器同步)
    always @(posedge clk) begin
        rx_sync <= {rx_sync[0], rx};
        rx_reg <= rx_sync[1];
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= 0;
            cnt <= 0;
            bit_cnt <= 0;
            rx_done <= 0;
            rx_data <= 0;
        end else begin
            rx_done <= 0; 
            case (state)
                0: begin // Idle
                    if (rx_reg == 0) begin // 检测到起始位(下降沿)
                        state <= 1;
                        cnt <= 0;
                    end
                end
                1: begin // Check Start Bit (Middle)
                    if (cnt == BP_CNT_MAX / 2) begin
                        if (rx_reg == 0) begin
                            state <= 2;
                            cnt <= 0;
                            bit_cnt <= 0;
                        end else state <= 0; // 毛刺干扰，误判
                    end else cnt <= cnt + 1;
                end
                2: begin // Receive Data
                    if (cnt == BP_CNT_MAX - 1) begin
                        cnt <= 0;
                        rx_data[bit_cnt] <= rx_reg;
                        if (bit_cnt == 7) state <= 3;
                        else bit_cnt <= bit_cnt + 1;
                    end else cnt <= cnt + 1;
                end
                3: begin // Stop Bit
                    if (cnt == BP_CNT_MAX - 1) begin
                        state <= 0;
                        rx_done <= 1; // 接收成功！产生一个脉冲
                    end else cnt <= cnt + 1;
                end
            endcase
        end
    end
endmodule