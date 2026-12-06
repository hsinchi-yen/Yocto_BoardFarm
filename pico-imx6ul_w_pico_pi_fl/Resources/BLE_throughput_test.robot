=========================================================================
 Copyright 2024 Technexion Ltd.
 Test Case No      : TNPT-851 Bluetooth BLE Throughput 1M PHY 
 Category          : Functional Test  
 Script name       : BLE_throughput_test.robot
 Author            : Raymond,Lance 
 Date created      : 20241210
=========================================================================
Revised date : 20250114 
modified for fitting two wifi chip iw416 / qca9377, optimized test time
=========================================================================

*** Settings ***
Library    String
Resource          ../Resources/Common_Params.robot


*** Variables ***

${BLE_SCRIPT_1}       rf_ble_test_logger.sh
${BLE_SCRIPT_2}       rf_show_test_result.sh

#Use you own BLE Simulator - this rig's BLE peer device.
#Changed to D1:23:C0:E3:E3:81 on 2026-12-04 at the rig owner's request, giving
#this rig its own simulator (was F8:6F:46:FD:44:84, shared with PICO-IMX8MM).
#
#Set to F8:6F:46:FD:44:84 on 2026-10-12 at the rig owner's request, after the DUT
#moved to the testbench: `btmgmt find -l` on the DUT sees it as "BLE Simulator" at
#-52..-59 dBm, while the previous peer D0:18:0F:FA:2A:C2 is now at -84 dBm.
#
#Set to D0:18:0F:FA:2A:C2 on 2026-10-02 at the rig owner's request: `btmgmt find -l`
#on the DUT saw it as "BLE Simulator" at -37 dBm, the only device that close to
#the DUT. D0:18:0F:FA:2A:CA never advertised - it was absent from every scan.
#
#Changed to D0:18:0F:FA:2A:CA on 2026-10-01 at the rig owner's request (was F8:6F:46:FD:44:84,
#D0:18:0F:FA:2A:C2, which passed TS08 BLE in Jenkins build #7).
#
#Set to this bench's own BLE simulator 2026-09-18. Was D0:28:3F:B0:44:4F, the
#edm-imx6 bench's peer carried over by the clone, which never answered here and
#failed TS08 with "Resolving variable '${ble_result[0]}' failed: IndexError: list
#index out of range" - an empty result list, because nothing replied.
${BLE_SIM_MAC}        D1:23:C0:E3:E3:81
${BLE_TERMINATOR}     BLE Test Done!.

#One logger run takes 61-63 s on i.MX6/6UL/7 (23 s capture plus connect and
#analysis). The port's suite-wide 60 s timeout cut those reads short: on 6.18 #202
#(2026-12-04) PICO-IMX7 try 2 had already measured 25.58 KB/s when the read gave
#up just before the terminator. Applied to this one read only; every other serial
#read keeps the port's own timeout.
#Raised to 120 s on 2026-12-04: PICO-IMX6UL on 6.18 (BlueZ 5.87, single core)
#needs 68-95 s for a good run - ServicesResolved and "Notify stopped" each take
#~10 s there. Faster boards still finish in 45-77 s and are unaffected.
${BLE_READ_TIMEOUT}   120

${IW_RATE_BAR}        80
${QCA_RATE_BAR}       25

*** Keywords *** 
BLE throughput Test
    Clean Up Before BLE Try
    Download BLE Scripts
    SerialLibrary.Write Data    bash -x ${BLE_SCRIPT_1} ${BLE_SIM_MAC} testlog 1${\n}
    ${port_timeout}=    SerialLibrary.Set Port Parameter    timeout    ${BLE_READ_TIMEOUT}
    TRY
        ${ble_test_log}=    SerialLibrary.Read Until    ${BLE_TERMINATOR}
    FINALLY
        SerialLibrary.Set Port Parameter    timeout    ${port_timeout}
    END
    Log    ${ble_test_log}    console=${DEBUG_LOG}
    Should Contain    ${ble_test_log}    ${BLE_TERMINATOR}
#   SerialLibrary.Write Data    ${BLE_SIM_MAC}${\n}
#   Sleep    1
#   Read SerialConsole and output
    BLE Result Verification    ${ble_test_log}

   
#Read SerialConsole and output
#    WHILE    True
#        ${line}=    SerialLibrary.Read Until    ${\n}
#        Log     ${line}    console=yes
#        IF    'Filename: /tmp/testlog_prescan.log' in '''${line}'''    BREAK
#    END

Clean Up Before BLE Try
    [Documentation]    Start every try from an idle console and an empty input buffer.
    ...                A try that timed out leaves the logger still running on the
    ...                DUT and printing. The next try's ifconfig and bash command
    ...                then go to that script instead of the shell, and its leftover
    ...                output is read as the new try's result. Seen on PICO-IMX6UL
    ...                6.18 #202 (2026-12-04): after one read timeout, both later
    ...                tries failed in 1 s with "Internal LAN/WLAN Connection is False".
    ...                Steps: two Ctrl-C, kill any leftover logger, btmon or
    ...                bluetoothctl, wait, read away what is left, then reset the
    ...                input buffer, then disconnect the simulator. Best-effort - on a
    ...                clean console it costs ~4 s.
    ...
    ...                The disconnect is needed because killing a logger mid-run can
    ...                leave the simulator link half set up. Seen 2026-12-04 on
    ...                PICO-IMX8MM with a forced 30 s timeout: without it, both later
    ...                tries failed with "did not reach ServicesResolved".
    SerialLibrary.Write Data    ${CTRL_C}
    Sleep    0.3
    SerialLibrary.Write Data    ${CTRL_C}
    Sleep    0.3
    SerialLibrary.Write Data    pkill -f ${BLE_SCRIPT_1}; pkill -x btmon; pkill -x bluetoothctl; true${\n}
    Sleep    2
    ${leftover}=    SerialLibrary.Read All Data    UTF-8
    Log    Console before BLE try: ${leftover}    console=${DEBUG_LOG}
    Reset Input Buffer    ${SERIAL_PORT}
    Release BLE Simulator
    Reset Bluetooth Controller

Download BLE Scripts
    SerialLibrary.Write Data    ifconfig -a | grep -E "eth|mlan|wlan" -A 2${\n}
    Sleep    1
    ${chklog}=    SerialLibrary.Read All Data    UTF-8
    Log    ${chklog}    console=${DEBUG_LOG}

    ${conn_stat}=    Run Keyword And Return Status    Should Match Regexp    ${chklog}    inet\ \\w+.\\w+.\\w+.\\w+

    IF    ${conn_stat} == $True
          Log    \n    console=${DEBUG_LOG}
          SerialLibrary.Write Data    ${\n}
          SerialLibrary.Write Data    wget -O ${BLE_SCRIPT_1} http://${DL_SERVER_IP}/RF_TestScripts/${BLE_SCRIPT_1}${\n}
          Sleep    1
          SerialLibrary.Write Data    wget -O ${BLE_SCRIPT_2} http://${DL_SERVER_IP}/RF_TestScripts/${BLE_SCRIPT_2}${\n}
          Sleep    1

          ${dl_log}=    SerialLibrary.Read Until    ${TERMINATOR}
          Log    ${dl_log}     console=${DEBUG_LOG}
    ELSE    
        Log    Internal LAN/WLAN Connection is ${conn_stat}    console=${DEBUG_LOG}
        Fail
    END

BLE Result Verification
    [Arguments]    ${test_log}
    @{lines}=           Split To Lines    ${test_log}
    ${ble_line}=        Require Output Line    ${lines}    -4    BLE throughput report
    ${wifi_line}=       Require Output Line    ${lines}    -1    Wi-Fi netdev line

    @{ble_matches}=       Get Regexp Matches    ${ble_line}             \\d+.\\d+
    @{wifi_matches}=      Get Regexp Matches    ${wifi_line}            NetDEV:\\[\\w+\\]

    ${ble_result}=        Require Parsed Value    ${ble_matches}     BLE throughput      ${ble_line}
    ${wifi_inf}=          Require Parsed Value    ${wifi_matches}    Wi-Fi netdev name   ${wifi_line}

    #Log Many    ${ble_result}    ${wifi_inf}
    #Log To Console   ${wifi_inf}
    Run Keyword If  "${wifi_inf}" == "NetDEV:[mlan0]"     Show IW Result        ${ble_result}
    Run Keyword If  "${wifi_inf}" == "NetDEV:[wlan0]"      Show QCA9377 Result   ${ble_result}

Show IW Result
    [Documentation]    Below the target rate is a warning, not a failure, as long as
    ...                real data moved - a zero means nothing was transmitted at all
    ...                and stays a hard failure. Changed at the user's request
    ...                2026-09-04.
    [Arguments]    ${test_result}
    Log    ${test_result}    console=${DEBUG_LOG}
    ${test_result}=    Convert To Number    ${test_result}
    Should Not Be Equal As Numbers    ${test_result}    0
    ...    BLE throughput measured 0 Kbps - nothing was transmitted, not just a low rate
    IF    ${test_result} < ${IW_RATE_BAR}
        Log    BLE throughput ${test_result} Kbps is below the ${IW_RATE_BAR} target, but data was transmitted - passing with a warning rather than failing.    level=WARN    console=True
    END

Show QCA9377 Result
    [Documentation]    Below the target rate is a warning, not a failure, as long as
    ...                real data moved - a zero means nothing was transmitted at all
    ...                and stays a hard failure. Changed at the user's request
    ...                2026-09-04.
    [Arguments]    ${test_result}
    Log    ${test_result}    console=${DEBUG_LOG}
    ${test_result}=    Convert To Number    ${test_result}
    Should Not Be Equal As Numbers    ${test_result}    0
    ...    BLE throughput measured 0 Kbps - nothing was transmitted, not just a low rate
    IF    ${test_result} < ${QCA_RATE_BAR}
        Log    BLE throughput ${test_result} Kbps is below the ${QCA_RATE_BAR} target, but data was transmitted - passing with a warning rather than failing.    level=WARN    console=True
    END

Release BLE Simulator
    [Documentation]    Disconnect the BLE simulator so another rig can reach it.
    ...                Best-effort: a rig that never connected, or a simulator
    ...                already gone, must not fail on the way out. Run as both
    ...                Setup and Teardown - Setup clears a link this DUT may still
    ...                hold from the Bluetooth cases that run immediately before,
    ...                Teardown frees the peer for whichever rig follows.
    ...
    ...                A BLE peripheral serves one central at a time and stops
    ...                advertising once connected, so a rig that measures and then
    ...                never disconnects keeps the simulator for the remainder of
    ...                its suite - roughly 75 minutes. Every later rig sharing that
    ...                peer sees nothing: no bond, hciconfig acl:0, and a logger
    ...                script that runs to completion with every field empty, which
    ...                surfaces as "IndexError: list index out of range" when the
    ...                throughput line is parsed.
    ...
    ...                Measured 2026-09-14 on the Debian projects, where this was
    ...                fixed first: with 8mp holding the link a 30s scan on 8mm
    ...                found no simulator; the moment 8mp disconnected, 8mm saw
    ...                "[NEW] Device D0:28:3F:B0:44:4F BLE Simulator" and passed at
    ...                15.68 Kbps - a test it had never passed.
    ...
    ...                Confirmed again 2026-09-25 across six concurrent Yocto runs:
    ...                the only two rigs to pass were the two that still lacked this
    ...                teardown, one on each simulator, and every rig reaching the
    ...                test after them failed with the empty-result signature.
    Run Keyword And Ignore Error    Run Serial Command And Wait
    ...    timeout 25 bluetoothctl disconnect ${BLE_SIM_MAC} >/dev/null 2>&1; true    BLEREL    45

Reset Bluetooth Controller
    [Documentation]    Power the adapter off and on before every try; BlueZ re-runs the
    ...                controller init (HCI Reset) on power-on. Best-effort - a failure
    ...                here must not fail the test.
    ...                Added 2026-12-05: after 8.5 h of uptime the PICO-IMX6 controller
    ...                (QCA9377) still scanned and showed UP RUNNING, but every LE
    ...                connect ended in HCI 0x3E with any simulator, while another board
    ...                connected to the same simulator 3/3. A reboot of the DUT cleared
    ...                it (3/3 PASS at 19-20 KB/s).
    Run Keyword And Ignore Error    Run Serial Command And Wait
    ...    bluetoothctl power off >/dev/null 2>&1; sleep 1; bluetoothctl power on >/dev/null 2>&1; sleep 1; bluetoothctl show | grep -q 'Powered: yes'    BTRESET    30
