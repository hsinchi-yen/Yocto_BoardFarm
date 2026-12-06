*** Settings ***
Library        Collections
Resource          ../Resources/Common_Params.robot
Library        ../Libraries/EnvVariablesReturnLib.py

*** Variables ***
${LINK_UP_EVENT}    Link is Up
${PING_TIME}        5
${ERR_MESSAGE}      Network is unreachable

*** Keywords ***
ETH Interface DOWN Test
    #NetworkManager owns ${ETH_INF} on this Debian image, so `ifconfig ${ETH_INF}
    #down` is undone the instant it runs - NM re-ups the device and restores the
    #DHCP lease, leaving inet present and failing the check. Tell NM itself to take
    #the device down with `nmcli device disconnect`; it stays down (no auto-reconnect).
    #sudo via the same echo|-S pattern Initial Network Settings uses.
    SerialLibrary.Write Data    echo ${Debian_PW} | sudo -S nmcli device disconnect ${ETH_INF}${\n}
    ${nmlog}=    SerialLibrary.Read Until    ${TERMINATOR}
    Log    ${nmlog}    console=${DEBUG_LOG}
    Sleep    2
    SerialLibrary.Write Data    ifconfig ${ETH_INF}${\n}
    Sleep    1
    ${ethlog}=    SerialLibrary.Read All Data    UTF-8   
    Log    ${ethlog}    console=${DEBUG_LOG}
    Should Not Contain    ${ethlog}    inet
    Ping Test After ETH down


ETH Interface UP Test
    #Bring the device back under NetworkManager. `nmcli device connect` reactivates
    #the connection and waits for DHCP, so ${ETH_INF} has its lease back shortly
    #after. The old `Read Until "Link is Up"` is dropped: disconnect leaves the PHY
    #link up (the cable stays connected), so reconnecting emits no new "Link is Up"
    #kernel message and that read would just hang. Settle, flush, then verify inet.
    SerialLibrary.Write Data    echo ${Debian_PW} | sudo -S nmcli device connect ${ETH_INF}${\n}
    Sleep    20
    SerialLibrary.Reset Input Buffer    ${SERIAL_PORT}
    SerialLibrary.Write Data    ifconfig ${ETH_INF} | grep -E "inet "${\n}
    ${ethlog}=    SerialLibrary.Read Until     ${TERMINATOR}   
    #${ethlog}=    SerialLibrary.Read Until     inet    timeout=30s
    Log    ${ethlog}    console=${DEBUG_LOG}
    Should Contain    ${ethlog}    inet
    Ping Test After ETH up

Ping Test After ETH down
    ${DEST_IPv4}=    Ip4_Addr_Finder    ${CONSOLE_ETH_INF}
    SerialLibrary.Write Data    ping -I ${ETH_INF} -c ${PING_TIME} ${DEST_IPv4}${\n}
    ${Ipv4_pinglog}=    SerialLibrary.Read Until     ${TERMINATOR}   
    Log    ${Ipv4_pinglog}    console=${DEBUG_LOG}
    #With NM disconnect the link stays UP but loses its IP, so ping sends from
    #0.0.0.0 and reports 100% loss instead of the "Network is unreachable" a fully
    #downed iface gave on Yocto. 100% packet loss is the reliable down proof here.
    Should Contain     ${Ipv4_pinglog}    100% packet loss

Ping Test After ETH up
    #obtain IP address in console machine via self-build library EnvVariablesReturnLib.py
    ${DEST_IPv4}=    Ip4_Addr_Finder    ${CONSOLE_ETH_INF}
    SerialLibrary.Write Data    ping -I ${ETH_INF} -c ${PING_TIME} ${DEST_IPv4}${\n}
    ${Ipv4_pinglog}=    SerialLibrary.Read Until     ${TERMINATOR}   
    Log    ${Ipv4_pinglog}    console=${DEBUG_LOG}
    Should Not Contain     ${Ipv4_pinglog}    ${ERR_MESSAGE}
    Check Ping Count    ${PING_TIME}    ${Ipv4_pinglog}