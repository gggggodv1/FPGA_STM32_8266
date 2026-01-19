module uart_tx #(
    parameter CLK_FREQ = 50000000,
    parameter BAUD_RATE = 115200 // ESP8266 默认通常是 115200
)(
    input wire clk,
    input wire rst_n,
    input wire tx_req,      // 发送请求
    input wire [7:0] tx_data, // 发送数据
    output reg tx_pin,      // 物理引脚
    output reg busy         // 忙信号
);

    localparam BP_CNT_MAX = CLK_FREQ / BAUD_RATE;
    
    reg [13:0] cnt;
    reg [3:0] bit_cnt;
    reg [3:0] state; 
    reg [7:0] data_reg;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= 0;
            tx_pin <= 1;
            busy <= 0;
            cnt <= 0;
        end else begin
            case (state)
                0: begin // Idle
                    if (tx_req) begin
                        state <= 1;
                        data_reg <= tx_data;
                        busy <= 1;
                        cnt <= 0;
                    end else begin
                        busy <= 0;
                        tx_pin <= 1;
                    end
                end
                1: begin // Start Bit
                    tx_pin <= 0;
                    if (cnt == BP_CNT_MAX - 1) begin
                        state <= 2;
                        cnt <= 0;
                        bit_cnt <= 0;
                    end else cnt <= cnt + 1;
                end
                2: begin // Data Bits
                    tx_pin <= data_reg[bit_cnt];
                    if (cnt == BP_CNT_MAX - 1) begin
                        cnt <= 0;
                        if (bit_cnt == 7) state <= 3;
                        else bit_cnt <= bit_cnt + 1;
                    end else cnt <= cnt + 1;
                end
                3: begin // Stop Bit
                    tx_pin <= 1;
                    if (cnt == BP_CNT_MAX - 1) begin
                        state <= 0;
                        busy <= 0; // Done
                    end else cnt <= cnt + 1;
                end
            endcase
        end
    end
endmodule