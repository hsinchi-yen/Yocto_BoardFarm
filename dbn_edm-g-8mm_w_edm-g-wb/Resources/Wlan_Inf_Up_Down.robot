*** Settings ***
Resource          ../Resources/Common_Params.robot

*** Variables ***
${WLAN_UP EVENT}        link becomes ready

*** Keywords ***
WIFI Init State Check
    SerialLibrary.Write Data    ifconfig ${WIFI_INF}${\n}
    Sleep    1
    ${wifi_if_log}=    SerialLibrary.Read All Data    UTF-8
    Log    ${wifi_if_log}    console=${DEBUG_LOG}

WIFI Interface Down Test
    #nmcli disconnect drops wlan0's IP and stays down (NM won't re-up it the way it
    #reverts a plain `ifconfig wlan0 down`). Needs root -> transient sudo -S.
    SerialLibrary.Write Data    echo ${Debian_PW} | sudo -S nmcli device disconnect ${WIFI_INF}${\n}
    Sleep    3
    SerialLibrary.Write Data    ifconfig ${WIFI_INF}${\n}
    Sleep    1
    ${wifi_if_log}=    SerialLibrary.Read All Data    UTF-8
    Run Keyword And Continue On Failure    Should Not Contain    ${wifi_if_log}    inet
    Log    ${wifi_if_log}    console=${DEBUG_LOG}

WIFI Interface Up Test
    #Reconnect wlan0 to its saved AP via NM (was ifconfig up + connmanctl scan wifi).
    SerialLibrary.Write Data    echo ${Debian_PW} | sudo -S nmcli device connect ${WIFI_INF}${\n}
    Sleep    15
    SerialLibrary.Write Data     ifconfig ${WIFI_INF}${\n}
    Sleep    1
    ${wifi_if_log}=    SerialLibrary.Read All Data    UTF-8
    Run Keyword And Continue On Failure    Should Contain    ${wifi_if_log}    inet
    Log    ${wifi_if_log}    console=${DEBUG_LOG}
