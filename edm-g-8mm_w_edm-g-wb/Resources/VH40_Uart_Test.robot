=========================================================================
 Copyright 2025 Technexion Ltd.
 Test Case No      : Case TNPT-426
 Category          : Function - Reserved UART Function Check
 Script name       : VH40_Uart_Test.robot
 Author            : Lance
 Date created      : 20250327
=========================================================================

*** Settings ***
Resource        ../Resources/Common_Params.robot
#Library         ../Libraries/Adfruit_FT232_UART.py

*** Variables ***
#This Uart node should be your host pc that connects to the TX / RX PINs of VH40 Pin header of the DUT
#The Test deticated device is the Adafruit FH232H, in PIN D0 (TX) and D1 (RX)
#Wiring notice : VH TX -> D1    VH RX -> D0
${EXT_UART}=    ${NONE}
${DUT_UART}=    /dev/ttymxc2
${UART_TEST_PATTERN}=    1234567890abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ
${RCV_TEST_PATTERN}=    ZYXWVUTSRQPONMLKJIHGFEDCBAzyxwvutsrqponmlkjihgfedcba0987654321

*** Keywords ***
#Reset FT232H To UART Mode
#    [Documentation]    Reset FT232H device and prepare it for UART mode
#    Reinitialize Ftdi Device
#    Sleep    2    # Wait for device to settle

#Setup UART Test Environment
#    [Documentation]    Initialize test environment with FT232H in UART mode
#    Reset FT232H To UART Mode
#    Open Test Uart Port

#Cleanup UART Test Environment
#    Close Test Uart Port

Open Test Uart Port
    ${ext_uart}=    Prepare FT232H UART Mode
    Set Suite Variable    ${EXT_UART}    ${ext_uart}
    Add Port   ${EXT_UART}
    ...        baudrate=115200
    ...        bytesize=8
    ...        parity=N
    ...        stopbits=1
    ...        timeout=60
    Reset Input Buffer     ${EXT_UART}
    Reset Output Buffer    ${EXT_UART}
    # The first USB TX after leaving MPSSE mode can be discarded by FT232H.
    # Prime it with a harmless newline before running the bidirectional check.
    SerialLibrary.Write Data    ${\n}    port_locator=${EXT_UART}
    Sleep    0.2
    Reset Input Buffer     ${EXT_UART}

Close Test Uart Port
    Delete Port    ${EXT_UART}

Send Test Pattern to Ext Uart Test
    #set port in dut
    SerialLibrary.Write Data    stty -F ${DUT_UART} 115200${\n}
    Sleep    0.2
    SerialLibrary.Write Data    echo ${UART_TEST_PATTERN} > ${DUT_UART}${\n}
    Sleep    1
    ${sent_uart_log}=    SerialLibrary.Read All Data    UTF-8
    Log    ${sent_uart_log}    console=${DEBUG_LOG}
    
    ${rcv_log}=    SerialLibrary.Read All Data    UTF-8    ${EXT_UART}
    Log    ${rcv_log}    console=${DEBUG_LOG}
    Should Contain    ${rcv_log}    ${UART_TEST_PATTERN}

Receive Test Pattern from Ext Uart Test
    #set port in dut
    SerialLibrary.Write Data    stty -F ${DUT_UART} 115200${\n}
    Sleep    0.2
    SerialLibrary.Write Data    cat ${DUT_UART}${\n}
    Sleep   0.2
    SerialLibrary.Write Data    ${RCV_TEST_PATTERN}${\n}    port_locator=${EXT_UART}
    Sleep    1
    ${uart_send_log}=    SerialLibrary.Read All Data    port_locator=${EXT_UART}
    Sleep    1
    ${rcv_uart_log}=    SerialLibrary.Read All Data    UTF-8
    Log    ${rcv_uart_log}    console=${DEBUG_LOG}
    #Terminate cat
    SerialLibrary.Write Data    ${CTRL_C}
    Sleep    1
    ${cat_log}=    SerialLibrary.Read All Data    UTF-8
    Log    ${cat_log}    console=${DEBUG_LOG}
    Should Contain     ${rcv_uart_log}    ${RCV_TEST_PATTERN}
