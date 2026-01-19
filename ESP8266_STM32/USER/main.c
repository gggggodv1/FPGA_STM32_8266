#include "stm32f10x.h"
#include "led.h"
#include "usart.h"
#include "delay.h"
#include "esp8266.h"
#include "key.h"
#include <string.h>
#include <stdlib.h> 

uint8_t flag;

int main(void)
{ 
    SystemInit();       
    delay_init(72);
    LED_Init();
    LED_On();
    USART_Config();     
    ESP8266_Init();     
    
    ESP8266_ApTcpServer();
    
    printf("System Running. Waiting for Data Packets...\n");

    // 清空接收缓存
    strEsp8266_Fram_Record.InfBit.FramLength = 0;
    strEsp8266_Fram_Record.InfBit.FramFinishFlag = 0;

    while (1)
    {
        // 1. PC 键盘转发逻辑 (保持不变)
        if (USART_GetFlagStatus(DEBUG_USARTx, USART_FLAG_RXNE) != RESET)
        {
            uint8_t ch = USART_ReceiveData(DEBUG_USARTx); 
            char str[2] = {ch, 0}; 
            ESP8266_SendString(DISABLE, str, 1, Multiple_ID_0);
            printf("Sent to FPGA: %c\n", ch); 
        }
            
        // 2. 接收 FPGA 数据逻辑 (解包)
        if ( strEsp8266_Fram_Record.InfBit.FramFinishFlag == 1 )
        {
            char *pRxBuffer = strEsp8266_Fram_Record.Data_RX_BUF;
            // 注意：不要直接 printf pRxBuffer，因为二进制数据可能包含 '\0'，会导致打印中断
            // 我们只打印文本部分用于调试
            
            // 查找 "+IPD" 头
            char *pIPD = strstr(pRxBuffer, "+IPD"); 
            
            if ( pIPD != NULL )
            {
                // 查找冒号，冒号后面才是真正的数据
                char *pColon = strchr(pIPD, ':');
                if (pColon != NULL)
                {
                    // 指向数据包的第一个字节
                    // 这里强制转换为 uint8_t* 以便处理二进制
                    uint8_t *pRealData = (uint8_t*)(pColon + 1);
                    
                    // 获取接收到的数据长度（大致估算，或者在解析IPD时获取）
                    // 简单的解包逻辑：
                    // 协议: AA 55 [DataH] [DataL] 55 AA
                    // 我们只需判断前两个字节和后两个字节
                    
                    if ( pRealData[0] == 0xAA && pRealData[1] == 0x55 )
                    {
                        // 校验帧尾 (数据在下标 2 和 3，帧尾在 4 和 5)
                        if ( pRealData[4] == 0x55 && pRealData[5] == 0xAA )
                        {
                            // 提取数据
                            uint8_t dataH = pRealData[2];
                            uint8_t dataL = pRealData[3];
                            
                            // 组合成 16 位整数
                            uint16_t val = (dataH << 8) | dataL;
                            
                            // 打印结果
                            printf("Packet Received! Val = %d (Hex: 0x%02X%02X)\n", val, dataH, dataL);
                            
                            // 让 LED 闪烁一下提示收到包
                            LED_On(); delay_ms(20); LED_Off();
                        }
                        else
                        {
                            printf("Error: Tail Check Failed!\n");
                        }
                    }
                    else
                    {
                        // 如果没对齐，可能是其他数据，或者分包了
                        // 简单处理：打印第一个字节看看
                        // printf("Unknown Data: %02X %02X ...\n", pRealData[0], pRealData[1]);
                    }
                }
            }
            
            // 清除标志位
            strEsp8266_Fram_Record.InfBit.FramLength = 0;
            strEsp8266_Fram_Record.InfBit.FramFinishFlag = 0;
        }
    }
}