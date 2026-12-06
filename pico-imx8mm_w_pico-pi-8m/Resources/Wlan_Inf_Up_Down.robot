*** Settings ***
Resource          ../Resources/Common_Params.robot

*** Variables ***
${WLAN_UP EVENT}        link becomes ready
#How long to wait for a DHCP lease after the interface comes up:
#${WIFI_IP_POLLS} reads about ${WIFI_IP_POLL_GAP}s apart, so roughly 90s.
${WIFI_IP_POLLS}          15
${WIFI_IP_POLL_GAP}       4

*** Keywords ***
WIFI Init State Check
    SerialLibrary.Write Data    ifconfig ${WIFI_INF}${\n}
    Sleep    1
    ${wifi_if_log}=    SerialLibrary.Read All Data    UTF-8
    Log    ${wifi_if_log}    console=${DEBUG_LOG}

WIFI Interface Down Test
    SerialLibrary.Write Data    ifconfig ${WIFI_INF} down${\n}
    Sleep    60
    SerialLibrary.Write Data    ifconfig ${WIFI_INF}${\n}
    Sleep    1
    ${wifi_if_log}=    SerialLibrary.Read All Data    UTF-8
    Run Keyword And Continue On Failure    Should Not Contain    ${wifi_if_log}    inet
    Log    ${wifi_if_log}    console=${DEBUG_LOG}

WIFI Interface Up Test
    [Documentation]    Bring the interface up and wait for it to acquire an IPv4
    ...                address, polling for the address instead of sleeping a fixed
    ...                interval and looking once.
    ...
    ...                The old shape slept 3s after `ifconfig up`, 15s after the
    ...                scan and 1s more, then checked `ifconfig` for "inet" exactly
    ...                once - about 19s in total. Association plus a DHCP lease is
    ...                not reliably done in 19s, and when it was not, the interface
    ...                was reported as having failed to come up even though it was
    ...                UP and simply still waiting for its address. Seen on
    ...                edm-g-8mm 2026-09-15, where the captured ifconfig showed
    ...                flags UP,BROADCAST,MULTICAST,DYNAMIC and no inet line yet.
    ...
    ...                Now it re-reads `ifconfig` up to ${WIFI_IP_POLLS} times
    ...                ${WIFI_IP_POLL_GAP}s apart, so a slow lease costs only the
    ...                time it actually needs and an interface that never gets an
    ...                address still fails - with the last ifconfig output attached,
    ...                which says whether the interface was up at all.
    SerialLibrary.Write Data    ifconfig ${WIFI_INF} up${\n}
    Sleep    3
    SerialLibrary.Write Data    connmanctl scan wifi${\n}
    Sleep    5
    ${wifi_if_log}=    Set Variable    ${EMPTY}
    ${got_ip}=    Set Variable    ${False}
    FOR    ${attempt}    IN RANGE    1    ${WIFI_IP_POLLS} + 1
        Reset Input Buffer    ${SERIAL_PORT}
        SerialLibrary.Write Data     ifconfig ${WIFI_INF}${\n}
        Sleep    2
        ${wifi_if_log}=    SerialLibrary.Read All Data    UTF-8
        ${got_ip}=    Run Keyword And Return Status    Should Contain    ${wifi_if_log}    inet
        Exit For Loop If    ${got_ip}
        Log    ${WIFI_INF} up but no IPv4 yet (poll ${attempt}/${WIFI_IP_POLLS})    console=${DEBUG_LOG}
        Sleep    ${WIFI_IP_POLL_GAP}
    END
    Log    ${wifi_if_log}    console=${DEBUG_LOG}
    Should Be True    ${got_ip}
    ...    ${WIFI_INF} never acquired an IPv4 address while up. Last ifconfig showed: ${wifi_if_log}
