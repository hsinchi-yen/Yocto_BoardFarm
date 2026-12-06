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
#Host-side endpoint for the reserved-UART loopback: a dedicated FTDI USB-UART
#adapter, pinned by udev to the stable path /dev/ttyEXTUART (serial-keyed, like the
#DUT console's /dev/ttyDUT1). This replaces the earlier Adafruit FT232H/MPSSE
#approach - a plain USB-UART is simpler, needs no GPIO<->UART mode switch, and
#frees the FT232H to be used solely by the GPIO test.
#Wiring: adapter RX <- DUT TX, adapter TX -> DUT RX, common GND.
#
#On the PICO-IMX7D rig this is the "FTDI USB HS SERIAL CONVERTER" with serial
#FT0EEN34 (0403:6001), fitted 2026-09-18 and pinned by the rule added that day to
#/etc/udev/rules.d/99-test-devices.rules. NOT the FT0EC00P adapter named in the
#edm-imx6 comment this file was cloned from - that one is on the other bench.
#Keying by serial matters here: this rig renumbered ttyUSBn twice in one session.
${EXT_UART_PORT}=    /dev/ttyEXTUART
${EXT_UART}=    ${NONE}
#DUT reserved-UART node. Confirmed empirically on this board 2026-09-18 by writing
#a distinct marker to each candidate and watching the host adapter: only ttymxc5
#arrived ("HELLO_FROM_TTYMXC5" received on /dev/ttyUSB1), while ttymxc6 and the
#console ttymxc4 produced nothing. Was /dev/ttymxc1, inherited from edm-imx6 where
#the console is ttymxc0 - wrong for this SoC, whose console is ttymxc4 and which
#exposes ttymxc4/5/6 only.
${DUT_UART}=    /dev/ttymxc5
#stty for the DUT reserved UART. clocal + -crtscts are REQUIRED: without them the
#port waits on modem/RTS-CTS lines that a 3-wire TX/RX/GND loopback does not drive,
#so `echo > ttymxc1` never reaches the wire. Proven 2026-09-15 by the discovery
#probe - the adapter only received data once these flags were set.
${DUT_UART_STTY}=    115200 clocal -crtscts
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
    [Documentation]    Open the dedicated FT232R USB-UART adapter (FT0EC00P ->
    ...                ${EXT_UART_PORT}) as the host-side endpoint of the reserved-UART
    ...                loopback. Replaces the FT232H/MPSSE mode-switch: a plain serial
    ...                port needs no re-init, just open it at the DUT's line settings.
    Set Suite Variable    ${EXT_UART}    ${EXT_UART_PORT}
    Add Port   ${EXT_UART}
    ...        baudrate=115200
    ...        bytesize=8
    ...        parity=N
    ...        stopbits=1
    ...        timeout=60
    Reset Input Buffer     ${EXT_UART}
    Reset Output Buffer    ${EXT_UART}

Close Test Uart Port
    #EXT_UART stays ${NONE} if Open Test Uart Port failed before setting it
    #(e.g. no FT0EC00P adapter present). SerialLibrary.Delete Port treats a None locator
    #as "delete the current port" rather than failing, which was silently
    #deleting the main DUT console connection here and taking down every test
    #for the rest of the run with "No such port" - confirmed 2026-09-11.
    IF    "${EXT_UART}" != "${NONE}"
        Delete Port    ${EXT_UART}
        Set Suite Variable    ${EXT_UART}    ${NONE}
    END

Send Test Pattern to Ext Uart Test
    #set port in dut
    SerialLibrary.Write Data    stty -F ${DUT_UART} ${DUT_UART_STTY}${\n}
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
    SerialLibrary.Write Data    stty -F ${DUT_UART} ${DUT_UART_STTY}${\n}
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
