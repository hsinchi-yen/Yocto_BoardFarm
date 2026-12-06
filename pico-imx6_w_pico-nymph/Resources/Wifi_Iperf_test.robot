*** Settings ***
Library        Collections
Resource       ../Resources/Common_Params.robot
Library        ../Libraries/EnvVariablesReturnLib.py


*** Variables ***
#${P_STREAMS}, ${TEST_SECONDS} and ${CRITERION_UNIT} are defined centrally in Common_Params.robot.
# unit - Mbits/sec
${TX_RATE_SPEC}      25
${RX_RATE_SPEC}      25

${BIDIR_TX_RATE_SPEC}     12
${BIDIR_RX RATE_SPEC}     12

*** Keywords ***
Wifi Iperf3 Tx Test
    Eth Ip Address Checker
    ${wifi_ip}=    Get Wifi Ip Address
    SerialLibrary.Write Data    iperf3 -c ${IPERF_SERV} -B ${wifi_ip} -P ${P_STREAMS} -t ${TEST_SECONDS}${\n}
    ${Iperf3_log}=    SerialLibrary.Read Until    ${TERMINATOR}
    Log    ${Iperf3_log}    console=${DEBUG_LOG}
    Wifi Transmission Bitrate Check    ${Iperf3_log}    ${TX_RATE_SPEC}
    Eth Ip Address Resume

Wifi Iperf3 Rx Test
    Eth Ip Address Checker
    ${wifi_ip}=    Get Wifi Ip Address
    SerialLibrary.Write Data    iperf3 -c ${IPERF_SERV} -B ${wifi_ip} -P ${P_STREAMS} -t ${TEST_SECONDS} -R${\n}
    ${Iperf3_log}=    SerialLibrary.Read Until    ${TERMINATOR}
    Log    ${Iperf3_log}    console=${DEBUG_LOG}
    Wifi Transmission Bitrate Check    ${Iperf3_log}    ${RX_RATE_SPEC}
    Eth Ip Address Resume

Wifi Iperf3 Bidirection Test
    Eth Ip Address Checker
    ${wifi_ip}=    Get Wifi Ip Address
    SerialLibrary.Write Data    iperf3 -c ${IPERF_SERV} -B ${wifi_ip} -P ${P_STREAMS} -t ${TEST_SECONDS} --bidir${\n}
    ${Iperf3_log}=    SerialLibrary.Read Until    ${TERMINATOR}
    Log    ${Iperf3_log}    console=${DEBUG_LOG}
    Wifi Bidir Transmission Bitrate Check     ${Iperf3_log}
    Eth Ip Address Resume

Get Wifi Ip Address
    FOR    ${count}    IN RANGE     1    11    
        SerialLibrary.Write Data    ifconfig ${WIFI_INF}${\n}
        Sleep    3
        ${wifi_chk_log}=        SerialLibrary.Read All Data    UTF-8
        ${wifi_match_status}=    Run Keyword And Return Status    Should Match Regexp    ${wifi_chk_log}    inet 10.88.\\d+.\\d+
        IF    ${wifi_match_status} == ${True}
            Log    Connected: ${wifi_chk_log}    console=${DEBUG_LOG}
            Exit For Loop
        END
    END
    ${wifi_ip_match}=       Get Regexp Matches    ${wifi_chk_log}    inet 10\.88\.\\d+\.\\d+
    # Fail with the interface state rather than letting an empty match reach
    # Strip String, which would abort with "missing value for argument 'string'".
    Should Not Be Empty    ${wifi_ip_match}
    ...    ${WIFI_INF} has no 10.88.x.x address after 30s; last ifconfig: ${wifi_chk_log}
    ${wifi_ip_string}=      Strip String    ${wifi_ip_match}[0]    characters=inet${SPACE}
    Set Global Variable    ${wifi_ip_string}
    
    RETURN   ${wifi_ip_string}


Eth Ip Address Checker
    SerialLibrary.Write Data    connmanctl disable ethernet${\n}
    Sleep    0.5
    SerialLibrary.Write Data    connmanctl enable wifi${\n}
    Sleep    5
    ${eth_chk_log}=        SerialLibrary.Read All Data    UTF-8
    Log    ${eth_chk_log}    console=${DEBUG_LOG}

Eth Ip Address Resume
    SerialLibrary.Write Data    connmanctl enable ethernet${\n}
    Sleep    10
    ${eth_up_log}=        SerialLibrary.Read All Data    UTF-8
    Log    ${eth_up_log}    console=${DEBUG_LOG}

Wifi Transmission Bitrate Check
    [Arguments]    ${iperf_output}   ${test_spec}
    @{lines}=    Split To Lines    ${iperf_output}
    ${sender_line}=      Require Output Line    ${lines}    -5    iperf sender summary
    ${receiver_line}=    Require Output Line    ${lines}    -4    iperf receiver summary

    Log    sender_content:$${sender_line}    console=${DEBUG_LOG}
    Log    receiver_content:${receiver_line}    console=${DEBUG_LOG}

    @{sender_digi}=        Get Regexp Matches    ${sender_line}      (\\d+\\.?\\d*)\\s${CRITERION_UNIT}    1
    @{receiver_digi}=      Get Regexp Matches    ${receiver_line}    (\\d+\\.?\\d*)\\s${CRITERION_UNIT}    1

    ${sender_digi}=        Require Parsed Value    ${sender_digi}      Wi-Fi sender bitrate      ${sender_line}
    ${sender_digi}=        Convert To Number    ${sender_digi}
    ${receiver_digi}=      Require Parsed Value    ${receiver_digi}    Wi-Fi receiver bitrate    ${receiver_line}
    ${receiver_digi}=      Convert To Number    ${receiver_digi}

    Log    sender_digi:${sender_digi} ${CRITERION_UNIT}     console=${DEBUG_LOG}
    Log    receiver_digi:${receiver_digi} ${CRITERION_UNIT}     console=${DEBUG_LOG}

    Should Be True        ${sender_digi} >= ${test_spec}
    Should Be True        ${receiver_digi} >= ${test_spec}

Wifi Bidir Transmission Bitrate Check 
    [Arguments]    ${iperf_output}    
    @{lines}=    Split To Lines    ${iperf_output}
    ${tx_sender_line}=      Require Output Line    ${lines}    -15    iperf TX sender summary
    ${tx_receiver_line}=    Require Output Line    ${lines}    -14    iperf TX receiver summary

    ${rx_sender_line}=      Require Output Line    ${lines}    -5    iperf RX sender summary
    ${rx_receiver_line}=    Require Output Line    ${lines}    -4    iperf RX receiver summary

    Log    tx_sender_content:$${rx_sender_line}    console=${DEBUG_LOG}
    Log    tx_receiver_content:${rx_receiver_line}    console=${DEBUG_LOG}
    Log    rx_sender_content:$${rx_sender_line}    console=${DEBUG_LOG}
    Log    rx_receiver_content:${rx_receiver_line}    console=${DEBUG_LOG}

    @{tx_sender_digi}=        Get Regexp Matches    ${tx_sender_line}      (\\d+\\.?\\d*)\\s${CRITERION_UNIT}    1
    @{tx_receiver_digi}=      Get Regexp Matches    ${tx_receiver_line}    (\\d+\\.?\\d*)\\s${CRITERION_UNIT}    1
    @{rx_sender_digi}=        Get Regexp Matches    ${rx_sender_line}      (\\d+\\.?\\d*)\\s${CRITERION_UNIT}    1
    @{rx_receiver_digi}=      Get Regexp Matches    ${rx_receiver_line}    (\\d+\\.?\\d*)\\s${CRITERION_UNIT}    1

    ${tx_sender_digi}=        Require Parsed Value    ${tx_sender_digi}      Wi-Fi TX sender bitrate      ${tx_sender_line}
    ${tx_sender_digi}=        Convert To Number    ${tx_sender_digi}
    ${tx_receiver_digi}=      Require Parsed Value    ${tx_receiver_digi}    Wi-Fi TX receiver bitrate    ${tx_receiver_line}
    ${tx_receiver_digi}=      Convert To Number    ${tx_receiver_digi}
    ${rx_sender_digi}=        Require Parsed Value    ${rx_sender_digi}      Wi-Fi RX sender bitrate      ${rx_sender_line}
    ${rx_sender_digi}=        Convert To Number    ${rx_sender_digi}
    ${rx_receiver_digi}=      Require Parsed Value    ${rx_receiver_digi}    Wi-Fi RX receiver bitrate    ${rx_receiver_line}
    ${rx_receiver_digi}=      Convert To Number    ${rx_receiver_digi}

    Log    tx_sender_digi:${tx_sender_digi} ${CRITERION_UNIT}     console=${DEBUG_LOG}
    Log    tx_receiver_digi:${tx_receiver_digi} ${CRITERION_UNIT}     console=${DEBUG_LOG}
    Log    rx_sender_digi:${rx_sender_digi} ${CRITERION_UNIT}     console=${DEBUG_LOG}
    Log    rx_receiver_digi:${rx_receiver_digi} ${CRITERION_UNIT}     console=${DEBUG_LOG}


    #${result_tx_sender_digi_ge}    Evaluate    ${tx_sender_digi} >= ${BIDIR_TX_RATE_SPEC}
    #${result+tx_receiver_digi_ge}    Evaluate    ${tx_receiver_digi} >= ${BIDIR_TX_RATE_SPEC}
    #${rx_sender_digi_ge}    Evaluate    ${rx_sender_digi} >= ${BIDIR_RX RATE_SPEC} 
    #${rx_receiver_digi_ge}    Evaluate    ${rx_receiver_digi} >= ${BIDIR_RX RATE_SPEC} 

    Should Be True        ${tx_sender_digi} >= ${BIDIR_TX_RATE_SPEC}
    Should Be True        ${tx_receiver_digi} >= ${BIDIR_TX_RATE_SPEC}
    Should Be True        ${rx_sender_digi} >= ${BIDIR_RX RATE_SPEC} 
    Should Be True        ${rx_receiver_digi} >= ${BIDIR_RX RATE_SPEC} 