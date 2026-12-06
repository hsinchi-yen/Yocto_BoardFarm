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

#Use you own BLE Simulator
${BLE_SIM_MAC}        F8:6F:46:FD:44:84
${BLE_TERMINATOR}     BLE Test Done!.

${IW_RATE_BAR}        80
${QCA_RATE_BAR}       25

*** Keywords *** 
BLE throughput Test
    Download BLE Scripts
    #Confirmed 2026-09-04: this board's Bluetooth controller is powered off by
    #default (bluetoothctl show reported Powered: no, hci0 DOWN) - unlike the
    #other two platforms where this shared script runs unmodified, so every
    #scan/connect/notify command it sends was silently going nowhere. Powering
    #on here rather than in the shared rf_ble_test_logger.sh, since that
    #script is confirmed working elsewhere and this is this board's own quirk.
    SerialLibrary.Write Data    bluetoothctl power on${\n}
    Sleep    2
    SerialLibrary.Read All Data    UTF-8
    SerialLibrary.Write Data    bash -x ${BLE_SCRIPT_1} ${BLE_SIM_MAC} testlog 1${\n}
    ${ble_test_log}=    SerialLibrary.Read Until    ${BLE_TERMINATOR}   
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

Release BLE Simulator
    [Documentation]    Disconnect the BLE simulator so another rig can reach it.
    ...                Best-effort: a rig that never connected, or a simulator
    ...                already gone, is not a failure - this only has to leave the
    ...                radio no worse than it found it.
    ...
    ...                edm-g-8mm and edm-g-8mp share one simulator. A BLE peripheral
    ...                serves one central at a time and stops advertising once
    ...                connected, so whichever rig connected first used to keep it
    ...                indefinitely - nothing anywhere disconnected it. The other rig
    ...                then saw no simulator at all: no bond, hciconfig acl:0, and a
    ...                script that ran to completion with every field empty, which
    ...                surfaced as the IndexError this suite used to raise.
    ...
    ...                Measured 2026-09-14. With 8mp holding the link, a 30s active
    ...                scan on 8mm found no simulator advertising. The moment 8mp
    ...                disconnected, 8mm saw "[NEW] Device D0:28:3F:B0:44:4F BLE
    ...                Simulator" and its throughput test passed at 3.6 Kbps - on a
    ...                rig that had failed this test every run before.
    Run Keyword And Ignore Error    Run Serial Command And Wait
    ...    timeout 25 bluetoothctl disconnect ${BLE_SIM_MAC} >/dev/null 2>&1; true    BLEREL    45

Download BLE Scripts
    #Was grep -E "eth|mlan|wlan" -A 2: on Debian that matched the "ether <mac>" line
    #(not an interface) and -A 2 showed the RX/TX stats below it, never the inet line
    #above - so conn_stat was always False and the bare Fail below became the test's
    #AssertionError. Match the interface names (end0 included) with -A 3, same as
    #Get Online Status, so the inet line is captured.
    SerialLibrary.Write Data    ifconfig -a | grep -iE "end[0-9]|eth[0-9]|wlan[0-9]|mlan[0-9]" -A 3${\n}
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
    [Documentation]    Read the throughput and the radio by label, not by line
    ...                position.
    ...
    ...                The previous shape took line -4 of the log and the first
    ...                decimal number on it. That is two bets at once: that the tail
    ...                is exactly the shape it had when this was written, and that
    ...                the first number on that line is the throughput. Both lose.
    ...                When a run is cut short - simulator out of range, radio
    ...                wedged, board mid-recovery - line -4 carries no number at all
    ...                and the test dies with "Resolving variable 'ble_result[0]'
    ...                failed: IndexError: list index out of range". That message
    ...                says nothing about Bluetooth, and it replaces a real verdict
    ...                with a crash. It is how TS08 BLE failed on edm-g-8mm and
    ...                edm-g-8mp in the 2026-09-14 run.
    ...
    ...                Line -4 was also the wrong number. Captured from the script
    ...                on edm-g-8mp 2026-09-14, running as root:
    ...                    Delta Packets : 471
    ...                    Throughput(Kbyte) : 1.16   <- line -4, what was read
    ...                    Throughput(Kbps) : 9.34    <- what the bars below mean
    ...                    Filename: /tmp/tl_root_prescan.log
    ...                    NetDEV:[wlan0]---------BLE Test Done!.
    ...                so a kilobyte figure was being measured against kilobit
    ...                thresholds - understating the result eightfold on top of the
    ...                fragility.
    [Arguments]    ${test_log}
    ${kbps}=    Get Regexp Matches    ${test_log}    Throughput\\(Kbps\\)\\s*:\\s*(\\d+(?:\\.\\d+)?)    1
    Should Not Be Empty    ${kbps}
    ...    The BLE script printed no "Throughput(Kbps)" line, so the measurement never completed. Console showed: ${test_log}
    ${ble_result}=    Set Variable    ${kbps}[-1]

    ${radio}=    Get Regexp Matches    ${test_log}    NetDEV:\\[(\\w+)\\]    1
    Should Not Be Empty    ${radio}
    ...    The BLE script printed no "NetDEV:[...]" line, so the radio under test could not be identified. Console showed: ${test_log}
    ${wifi_inf}=    Set Variable    ${radio}[-1]

    #An unrecognised radio used to fall through both Run Keyword If calls and
    #leave the test passing with nothing asserted at all.
    IF    '${wifi_inf}' == 'mlan0'
        Show IW Result    ${ble_result}
    ELSE IF    '${wifi_inf}' == 'wlan0'
        Show QCA9377 Result    ${ble_result}
    ELSE
        Fail    BLE test reported radio NetDEV:[${wifi_inf}], which has no throughput target defined
    END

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
