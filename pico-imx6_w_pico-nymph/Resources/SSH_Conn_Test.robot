*** Comments ***
=========================================================================
 Copyright 2024 Technexion Ltd.
 DUT               : Applicable for all platform
 Purpose           : SSH connection test 
 Script name       : SSH_Conn_Test.robot
 Author            : lancey 
 Date created      : 2025007
=========================================================================
*** Settings ***
Library        Collections
Resource          ../Resources/Common_Params.robot
Library        ../Libraries/EnvVariablesReturnLib.py

*** Variables ***
#DUT SSH login user is ${LOGIN_ACC} from Common_Params.robot.


*** Keywords ***
SSH connection test
    #obtain IP address in console machine via self-build library EnvVariablesReturnLib.py
    ${TESTPC_IPv4}=    Ip4_Addr_Finder    ${CONSOLE_ETH_INF}
    ${DUT_IP}=    Get DUT IP Address
    #Run Process    ssh-keygen -f "/home/lance/.ssh/known_hosts" -R ${DUT_IP}

    SSHLibrary.Open Connection     ${DUT_IP}    alias=DUT
    SSHLibrary.Login               ${LOGIN_ACC}
    
    SSHLibrary.Start Command    who
    ${read_shhoutput}=     SSHLibrary.Read Command Output
    Log    ${read_shhoutput}    console=${DEBUG_LOG}
    Run Keyword And Continue On Failure    Should Contain    ${read_shhoutput}    ${TESTPC_IPv4}
    Sleep    3
    
    #SSHLibrary.Close Connection    ${PWR_SW_IP}    alias=DUT

Get DUT IP Address
    SerialLibrary.Write Data    ifconfig ${ETH_INF} | grep "inet "${\n}
    Sleep    1
    ${ifchk_log}=    SerialLibrary.Read All Data    UTF-8
    #Log    ${ifchk_log}    
    ${eth_ip_match}=       Get Regexp Matches    ${ifchk_log}     inet 10\.\\d+\.\\d+\.\\d+
    #6.18 exposed this: when ${ETH_INF} has no 'inet 10.x' lease (e.g. eth0 down on
    #6.18) Get Regexp Matches returns an empty list, @{eth_ip_match} then expands to
    #zero args, and Strip String failed with the cryptic "missing value for argument
    #'string'". Guard the empty case with a clear message and index the first match.
    IF    not ${eth_ip_match}
        Fail    Get DUT IP Address: no 'inet 10.x' address on ${ETH_INF} (interface down / no DHCP lease - e.g. eth0 on 6.18). ifconfig output: ${ifchk_log}
    END
    ${eth_ip_string}=    Strip String    ${eth_ip_match}[0]    characters=inet${SPACE}
    Log    ${eth_ip_string}    console=${DEBUG_LOG}
    RETURN    ${eth_ip_string}
