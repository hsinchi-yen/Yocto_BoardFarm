=========================================================================
 Copyright 2024 Technexion Ltd.
 Test Case No      : Case TNPT-42  / Case TNPT 56
 Category          : Function 
 Script name       : WIFI_connection_test.robot

Test requirements :
The remote power relay board is required

remote relay boards :
PICO-IMX8MM - PICO-PI 8M + PowerRelay Board
FLEX-IMX8MM - FLEX-PI + PowerRelay Board
The Wi-Fi client keywords operate the Ubuntu Robot host through NetworkManager.
The Ubuntu host Wi-Fi antenna is required for the DUT tethering test.

 Author            : Lance
 Date created      : 20240624
 Date updated      : 20250211
=========================================================================
Revised date : 20250117      Raymond  
...    Use while loop to wait state and get regexp , show IP and iwconfig info after connection
Revised date : 20250211      Lance
...    Add more information to describe how the WIFI AP mode be proceesed.


*** Settings ***
Library        Collections
Resource       ../Resources/Common_Params.robot
Library        ../Libraries/EnvVariablesReturnLib.py
Library        String
Library        ../Libraries/Host_Wifi_Manager.py


*** Variables ***
#wpa3
#${WIFI_SSID}            TECHNEXION-RDTEST-5G-WIFI6-WPA3
#2.4g band
#${WIFI_SSID}           TECHNEXION-RDTEST
#5g band
#${WIFI_SSID}            TECHNEXION-RDTEST-5G
${WIFI_PASSPHRASE}      CHANGE_ME_WIFI_PASSPHRASE

${WIFI_TETHER_SSID}     ROBOT_SIT_AP
${WIFI_TETHER_SSID_SUFFIX}    ROBOT_SIT_AP
${WIFI_TETHER_PWD}      CHANGE_ME_TETHER_PASSWORD
#nmcli hotspot serves NM's shared-mode subnet 10.42.0.0/24 with the gateway at
#10.42.0.1 (was connman tether's 192.168.0.1). The host client takes a static IP
#in this subnet - see ${HOST_WIFI_STATIC_IP} in Common_Params.robot.
${WIFI_TETHER_SERVIP}   10.42.0.1
#${HOST_WIFI_INTERFACE} and ${HOST_WIFI_TIMEOUT} are defined centrally in Common_Params.robot.




*** Keywords ***
Wifi Connection test
    [Arguments]    ${WIFI_SSID}
    #Migrated connmanctl -> nmcli 2026-09-06 (no connman on this Debian image). The
    #whole connman interactive agent + service-id lookup + state-poll collapses to a
    #single `nmcli device wifi connect <SSID> password <pass>`: nmcli scans,
    #associates, runs DHCP, and saves the profile in one blocking call. Interface
    #changes need root, so it goes through the transient sudo -S (password on stdin);
    #the console stays on ${Debian_ACC}. Validated live: activates wlan0 with a lease.
    ${radio}    ${rc}=    Run Serial Command And Wait    echo ${Debian_PW} | sudo -S nmcli radio wifi on    WIFIRADIO    20
    ${scan}    ${rc}=    Run Serial Command And Wait    echo ${Debian_PW} | sudo -S nmcli device wifi rescan    WIFIRESCAN    40
    Sleep    5
    ${conn_log}    ${rc}=    Run Serial Command And Wait
    ...    echo ${Debian_PW} | sudo -S nmcli device wifi connect '${WIFI_SSID}' password '${WIFI_PASSPHRASE}' ifname ${WIFI_INF}    WIFICONN    75
    Log    nmcli connect ${WIFI_SSID}: ${conn_log}    console=${DEBUG_LOG}
    Should Contain    ${conn_log}    successfully activated
    ...    WiFi connection to ${WIFI_SSID} failed: ${conn_log}
    #Confirm wlan0 really is in the connected state on this exact SSID.
    ${state}    ${rc}=    Run Serial Command And Wait
    ...    nmcli -t -f DEVICE,STATE,CONNECTION device status | grep ${WIFI_INF}    WIFISTATE    20
    Should Contain    ${state}    ${WIFI_INF}:connected:${WIFI_SSID}
    ...    ${WIFI_INF} not connected to ${WIFI_SSID}: ${state}
    Log    \n=====================wifi device info===============================    console=${DEBUG_LOG}
    #Pipe to cat: nmcli pages multi-line output when stdout is a TTY (the serial
    #console is), and the pager (less) traps the console at "lines 1-16 (END)",
    #swallowing the next keyword's commands. Piping makes stdout a pipe, no pager.
    SerialLibrary.Write Data    nmcli device show ${WIFI_INF} | cat${\n}
    Sleep    1
    ${result}=    SerialLibrary.Read All Data
    Log    ${result}    console=${DEBUG_LOG}
    Get Wifi Ip Address
    Log    \nConnected WIFI IP is : ${wifi_ip_string}\n    console=${DEBUG_LOG}

Get Wifi Connention hashkey
    [Arguments]    ${WIFI_SSID}
    ${trim_wifi_mac}=    Get Wifi Device Mac Id
    Log    Looking up SSID '${WIFI_SSID}' on device ${trim_wifi_mac}    console=${DEBUG_LOG}
    SerialLibrary.Write Data    connmanctl enable wifi${\n}
    Sleep    0.5
    ${wifi_hashkey}=    Set Variable    ${EMPTY}
    # An AP can be missing from any single scan (2.4GHz especially), so rescan
    # rather than failing the whole test on one unlucky sweep.
    FOR    ${attempt}    IN RANGE    1    4
        Reset Input Buffer    ${SERIAL_PORT}
        SerialLibrary.Write Data    connmanctl scan wifi${\n}
        ${connman_log}=    Set Variable    ${EMPTY}
        FOR    ${counter}    IN RANGE    1    4
            Sleep    5
            ${chunk}=    Read Serial Text
            ${connman_log}=    Catenate    SEPARATOR=    ${connman_log}    ${chunk}
            ${scan_done}=    Run Keyword And Return Status    Should Contain    ${connman_log}    Scan completed for wifi
            Exit For Loop If    ${scan_done}
        END
        Should Contain    ${connman_log}    Scan completed for wifi
        Reset Input Buffer    ${SERIAL_PORT}
        SerialLibrary.Write Data    connmanctl services${\n}
        Sleep    10
        ${service_log}=    Read Serial Text
        Log    ${service_log}    console=${DEBUG_LOG}
        ${wifi_hashkey}=    Get Connman Service Id    ${service_log}    ${WIFI_SSID}    ${trim_wifi_mac}
        Exit For Loop If    '${wifi_hashkey}' != '${EMPTY}'
        Log    SSID '${WIFI_SSID}' absent from scan ${attempt}; rescanning    console=${DEBUG_LOG}
    END
    Should Not Be Empty    ${wifi_hashkey}
    ...    SSID '${WIFI_SSID}' has no connman service on device ${trim_wifi_mac} after 3 scans
    Log    Resolved connman service: ${wifi_hashkey}    console=${DEBUG_LOG}
    RETURN    ${wifi_hashkey}

Get Connman Service Id
    [Documentation]    Return the connman service id for an exact SSID from
    ...                'connmanctl services' output, or an empty string when the SSID
    ...                is not listed. The match is line-anchored so it cannot run
    ...                across lines, the SSID is regexp-escaped so metacharacters in
    ...                names like 'tn_2.4' or 'WT-WAP(FE)' stay literal, and the gap
    ...                before the service id is unbounded because connman pads the SSID
    ...                column to ~21 chars (short SSIDs sit >9 spaces from their id).
    ...                Requiring the SSID to fill the whole column stops a name from
    ...                matching a longer one that starts with it, e.g. TECHNEXION-RDTEST
    ...                against TECHNEXION-RDTEST-5G.
    [Arguments]    ${service_log}    ${ssid}    ${mac}
    ${ssid_pattern}=    Regexp Escape    ${ssid}
    ${matches}=    Get Regexp Matches
    ...    ${service_log}
    ...    (?m)^[ \\t]*(?:\\*\\S*[ \\t]+)?${ssid_pattern}\[ \\t]+(wifi_${mac}_\\w+)[ \\t\\r]*$
    ...    1
    ${unique}=    Remove Duplicates    ${matches}
    ${count}=    Get Length    ${unique}
    IF    ${count} == 0
        RETURN    ${EMPTY}
    END
    Should Be Equal As Integers    ${count}    1
    ...    SSID '${ssid}' maps to multiple connman services on ${mac}: ${unique}
    RETURN    ${unique}[0]


Get Wifi Device Mac Id
   [Documentation]    Return the Wi-Fi interface MAC as connman spells it in service
   ...                ids: colons removed and lower-cased, since ifconfig may print
   ...                the address in upper case while connman ids are always lower.
   Reset Input Buffer    ${SERIAL_PORT}
   SerialLibrary.Write Data    ifconfig ${WIFI_INF}${\n}
   Sleep    1
   ${wifiinf_log}=    Read Serial Text
   ${wifi_mac}=    Get Regexp Matches    ${wifiinf_log}    [0-9A-Fa-f]{2}(?::[0-9A-Fa-f]{2}){5}
   Log    ${wifi_mac}    console=${DEBUG_LOG}
   Should Not Be Empty    ${wifi_mac}    Unable to read a MAC address for ${WIFI_INF}
   ${wifi_mac_stripped}=    Remove String    ${wifi_mac}[0]    :
   ${wifi_mac_stripped}=    Convert To Lower Case    ${wifi_mac_stripped}
   Log    ${wifi_mac_stripped}    console=${DEBUG_LOG}
   RETURN    ${wifi_mac_stripped}
    
Wifi Link Signal Check
    #nmcli replaces `iw dev ... link` (iw is not installed on Debian). The signal of
    #the currently-associated AP is the SIGNAL column of the in-use (*) row of
    #`nmcli device wifi list`; an in-use row present means wlan0 is associated with a
    #readable signal - which is what this check asserts. --rescan no keeps it from
    #kicking off a fresh scan that would disturb the active connection. Read-only.
    SerialLibrary.Write Data     nmcli -f IN-USE,SIGNAL,SSID device wifi list ifname ${WIFI_INF} --rescan no${\n}
    Sleep    2
    ${wifisig_log}=    SerialLibrary.Read All Data     UTF-8
    Should Match Regexp    ${wifisig_log}    (?m)^\\s*\\*\\s+\\d+
    Log    Wifi Signal info: ${wifisig_log}    console=${DEBUG_LOG}
    Sleep    1

Wifi Tether Mode Activate
    ${dynamic_tether_ssid}=    Build Wifi Tether SSID From DUT Mac
    Set Test Variable    ${WIFI_TETHER_SSID}    ${dynamic_tether_ssid}
    #Migrated connmanctl tether -> nmcli hotspot 2026-09-06 (no connman on this
    #Debian image). NetworkManager brings wlan0 up as a WPA2/PSK AP and serves the
    #10.42.0.0/24 subnet (gateway ${WIFI_TETHER_SERVIP}) itself. Interface change
    #needs root -> transient sudo -S; validated live: activates + hands out leases.
    Ensure Dnsmasq Installed
    ${wifitether_log}    ${rc}=    Run Serial Command And Wait
    ...    echo ${Debian_PW} | sudo -S nmcli device wifi hotspot ifname ${WIFI_INF} ssid ${WIFI_TETHER_SSID} password ${WIFI_TETHER_PWD}    HOTSPOTON    45
    Log    Wifi hotspot on info: ${wifitether_log}    console=${DEBUG_LOG}
    Should Contain    ${wifitether_log}    successfully activated
    ...    nmcli hotspot did not activate on ${WIFI_INF}: ${wifitether_log}
    Sleep    2
    Tether Mode Stat check

Build Wifi Tether SSID From DUT Mac
    # The console can still be echoing the previous test's cleanup, so re-issue
    # the query instead of failing on one short read.
    ${mac_log}=    Set Variable    ${EMPTY}
    FOR    ${attempt}    IN RANGE    1    6
        Abort Previous Operations
        Reset Input Buffer    ${SERIAL_PORT}
        # Deliberately quote-free and loop-free: a truncated write of a quoted
        # command strands the shell at a continuation prompt, which then swallows
        # every command sent afterwards -- including the whole next test run.
        #
        # Was /sys/class/ieee80211/*/macaddress (the cfg80211 phy-level
        # attribute). Confirmed 2026-09-03 on this board: that attribute reads
        # 00:00:00:00:00:00 unconditionally - checked with wlan0 both up and
        # down - even though wlan0 has a real, working MAC the whole time
        # (proven by every WiFi client test around it passing). The net-device
        # address is the reliable source; wlan0/mlan0 covers both radios this
        # family ships, matching the family comment on Wifi Link Signal Check.
        SerialLibrary.Write Data    sed -n s/^/DUT_WIFI_MAC=/p /sys/class/net/wlan0/address /sys/class/net/mlan0/address 2>/dev/null${\n}
        Sleep    2
        ${mac_log}=    Read Serial Text
        #An all-zero MAC is syntactically valid hex, so the format check above
        #accepts it and the retry loop stops on a reading that is unusable. The
        #radio reports 00:00:00:00:00:00 until its firmware has programmed the
        #address, and a hotspot named after that address is one no client can
        #ever find. Seen for real on edm-g-8mp 2026-09-14: the host spent 26s
        #hunting for 000000000000_ROBOT_SIT_AP, NetworkManager then decided the
        #PSK must be wrong ("asking for new secrets" -> "no secrets: No agents
        #were available") and nmcli reported "Secrets were required, but not
        #provided" - an error two steps downstream of the real fault, which sent
        #the investigation after a credential that was stored correctly all
        #along. Discarding the zero address here lets the retry do its job.
        ${mac_matches}=    Get Regexp Matches
        ...    ${mac_log}
        ...    DUT_WIFI_MAC=([0-9A-Fa-f]{2}(?::[0-9A-Fa-f]{2}){5})
        ...    1
        ${mac_matches}=    Evaluate    [m for m in ${mac_matches} if m.replace(':', '').strip('0')]
        Exit For Loop If    ${mac_matches}
    END
    Should Not Be Empty    ${mac_matches}
    ...    Unable to read a usable physical Wi-Fi MAC from the DUT - an all-zero address is rejected, see above. Console showed: ${mac_log}
    Length Should Be    ${mac_matches}    1    Expected exactly one physical Wi-Fi radio on DUT
    ${dut_wifi_mac}=    Get From List    ${mac_matches}    0
    ${mac_compact}=    Remove String    ${dut_wifi_mac}    :
    ${mac_compact}=    Convert To Upper Case    ${mac_compact}
    ${dynamic_tether_ssid}=    Catenate    SEPARATOR=_    ${mac_compact}    ${WIFI_TETHER_SSID_SUFFIX}
    ${ssid_length}=    Get Length    ${dynamic_tether_ssid}
    Should Be True    ${ssid_length} <= 32    Generated SSID exceeds the 32-byte limit
    Log    DUT physical Wi-Fi MAC ${dut_wifi_mac}; tether SSID ${dynamic_tether_ssid}    console=${DEBUG_LOG}
    RETURN    ${dynamic_tether_ssid}

Tether Mode Stat check
    #nmcli hotspot puts the AP address on ${WIFI_INF} itself - there is no separate
    #"tether" interface like connman created. Wait for the gateway IP to appear.
    FOR    ${counter}    IN RANGE    1    11
        SerialLibrary.Write Data    ifconfig ${WIFI_INF}${\n}
        Sleep    2
        ${tether_stat_log}=    SerialLibrary.Read All Data    UTF-8
        Log    ${tether_stat_log}    console=${DEBUG_LOG}
        ${tether_ok}=    Run Keyword And Return Status    Should Contain    ${tether_stat_log}    ${WIFI_TETHER_SERVIP}
        Exit For Loop If    ${tether_ok} == ${True}
    END
    Should Contain    ${tether_stat_log}    ${WIFI_TETHER_SERVIP}
    ...    ${WIFI_INF} did not come up as an AP holding ${WIFI_TETHER_SERVIP}

Wifi Tether Mode Deactivate
    #Bring the hotspot down and delete the profile nmcli created, so it neither
    #lingers nor auto-activates on the next run's wlan0 client connect.
    SerialLibrary.Write Data     echo ${Debian_PW} | sudo -S nmcli connection down Hotspot${\n}
    Sleep    3
    SerialLibrary.Write Data     echo ${Debian_PW} | sudo -S nmcli connection delete Hotspot${\n}
    Sleep    2
    ${wifitether_log}=    SerialLibrary.Read All Data     UTF-8
    Log    Wifi hotspot off info: ${wifitether_log}    console=${DEBUG_LOG}
    Sleep    1

Wifi Client Connect Test
    ${host_wifi_ip}=    Connect Host Wifi Client
    ...    ${WIFI_TETHER_SSID}
    ...    ${WIFI_TETHER_PWD}
    ...    interface=${HOST_WIFI_INTERFACE}
    ...    expected_gateway=${WIFI_TETHER_SERVIP}
    ...    timeout=${HOST_WIFI_TIMEOUT}
    ...    static_ip=${HOST_WIFI_STATIC_IP}
    Set Test Variable    ${HOST_WIFI_CLIENT_IP}    ${host_wifi_ip}
    Log    Host Wi-Fi client ${host_wifi_ip} connected to ${WIFI_TETHER_SSID}    console=${DEBUG_LOG}
    Verify Remote Connected IP    ${host_wifi_ip}

Tester Wifi Connection Setting Purge
    Purge Host Wifi Connection

Cleanup Wifi Tether Test
    Run Keyword And Ignore Error    Tester Wifi Connection Setting Purge
    Run Keyword And Ignore Error    Wifi Tether Mode Deactivate
    Run Keyword And Ignore Error    Enable the Ethernet Connection

Verify Remote Connected IP
    [Arguments]    ${host_wifi_ip}
    #nmcli hotspot serves clients on ${WIFI_INF} itself (was connman's "tether"
    #iface). Confirm the AP address is present, then look for the host client in
    #${WIFI_INF}'s neighbor table.
    SerialLibrary.Write Data     ifconfig ${WIFI_INF}${\n}
    Sleep   2
    ${tethermode_log}=      SerialLibrary.Read All Data     UTF-8
    Should Contain      ${tethermode_log}       ${WIFI_TETHER_SERVIP}

    ${connectip_log}=    Set Variable    ${EMPTY}
    FOR    ${counter}    IN RANGE    1    6
        Reset Input Buffer    ${SERIAL_PORT}
        SerialLibrary.Write Data    ip -4 neigh show dev ${WIFI_INF}${\n}
        Sleep    1
        ${connectip_log}=    SerialLibrary.Read All Data    UTF-8
        Log    DUT hotspot neighbor table: ${connectip_log}    console=${DEBUG_LOG}
        ${client_found}=    Run Keyword And Return Status    Should Contain    ${connectip_log}    ${host_wifi_ip}
        Exit For Loop If    ${client_found}
    END
    Should Contain    ${connectip_log}    ${host_wifi_ip}

Ethernet Connection Should Be Enabled
    [Documentation]    Wait for eth0 to be up *and* hold a lease.
    ...
    ...                The budget is the point. This is called right after
    ...                Initial Network Settings has re-enabled Ethernet for a test
    ...                whose predecessor turned it off, so it is waiting on a fresh
    ...                DHCP round, not on an interface that was up all along. Ten
    ...                one-second rounds - what this did until 2026-08-26 - expire
    ...                while the link is up and the lease is still in flight, which
    ...                is exactly what the 2026-08-25 run reported: ETH_OPERSTATE=up
    ...                and no inet. ${ETH_DHCP_TIMEOUT} matches the budget
    ...                Device_Reliability_Cycle already allows the same event.
    ${eth_state_log}=    Set Variable    ${EMPTY}
    ${deadline}=    Evaluate    time.monotonic() + float(${ETH_DHCP_TIMEOUT})    modules=time
    WHILE    True
        Reset Input Buffer    ${SERIAL_PORT}
        SerialLibrary.Write Data    printf 'ETH_OPERSTATE='; cat /sys/class/net/${ETH_INF}/operstate; ip -4 -o addr show dev ${ETH_INF}${\n}
        Sleep    1
        ${eth_state_log}=    Read Serial Text
        Log    Ethernet state while Wi-Fi tethering: ${eth_state_log}    console=${DEBUG_LOG}
        ${eth_ready}=    Run Keyword And Return Status
        ...    Run Keywords    Should Contain    ${eth_state_log}    ETH_OPERSTATE=up
        ...    AND    Should Match Regexp    ${eth_state_log}    inet\\s+[0-9]+(?:\\.[0-9]+){3}/[0-9]+
        Exit For Loop If    ${eth_ready}
        ${now}=    Evaluate    time.monotonic()    modules=time
        Exit For Loop If    ${now} >= ${deadline}
        Sleep    2
    END
    Should Contain    ${eth_state_log}    ETH_OPERSTATE=up
    ...    Ethernet did not come up within ${ETH_DHCP_TIMEOUT}s
    Should Match Regexp    ${eth_state_log}    inet\\s+[0-9]+(?:\\.[0-9]+){3}/[0-9]+
    ...    Ethernet link came up but held no IPv4 lease within ${ETH_DHCP_TIMEOUT}s

Ethernet Connection Should Be Disabled
    #On this Debian image NetworkManager owns ${ETH_INF}: `nmcli device disconnect`
    #(Initial Network Settings' Wi-Fi branches) removes the IP but the L2 link stays
    #UP while the cable is connected, so operstate stays "up". The old
    #ETH_OPERSTATE=down requirement could therefore never be met and failed every
    #Wi-Fi test's setup. What actually matters for a Wi-Fi-only test is that ethernet
    #carries no IPv4 (so traffic routes over wlan0); assert only that.
    ${eth_state_log}=    Set Variable    ${EMPTY}
    FOR    ${counter}    IN RANGE    1    11
        Reset Input Buffer    ${SERIAL_PORT}
        SerialLibrary.Write Data    printf 'ETH_OPERSTATE='; cat /sys/class/net/${ETH_INF}/operstate; if ip -4 -o addr show dev ${ETH_INF} | grep -q .; then echo ETH_IPV4_PRESENT=yes; else echo ETH_IPV4_PRESENT=no; fi${\n}
        Sleep    1
        ${eth_state_log}=    Read Serial Text
        Log    Ethernet state while Wi-Fi-only tethering: ${eth_state_log}    console=${DEBUG_LOG}
        ${eth_down}=    Run Keyword And Return Status
        ...    Should Contain    ${eth_state_log}    ETH_IPV4_PRESENT=no
        Exit For Loop If    ${eth_down}
    END
    Should Contain    ${eth_state_log}    ETH_IPV4_PRESENT=no
    ...    ${ETH_INF} still holds an IPv4 lease after nmcli disconnect - a Wi-Fi-only test would still route over ethernet

#Use for WIFI Concurrent Mode Test
Disable the Ethernet Connection
    @{eth_disable_phrases}=    Create List    Disable ethernet     ethernet is already disabled
    SerialLibrary.Write Data    connmanctl disable ethernet${\n}
    Sleep    2
    ${eth_off_log}=    SerialLibrary.Read All Data    UTF-8
    Log    ${eth_off_log}    console=${DEBUG_LOG}
    Should Contain Any    ${eth_off_log}   @{eth_disable_phrases}
    SerialLibrary.Write Data    ifconfig ${ETH_INF}${\n}
    Sleep    1
    ${eth_off_log}=    SerialLibrary.Read All Data    UTF-8
    Log    ${eth_off_log}    console=${DEBUG_LOG}

#Use for WIFI Concurrent Mode Test
Enable the Ethernet Connection
    #nmcli (was connmanctl enable ethernet): reconnect ${ETH_INF} under NM so the
    #DUT is reachable again after the hotspot test. Needs root -> transient sudo -S.
    SerialLibrary.Write Data    echo ${Debian_PW} | sudo -S nmcli device connect ${ETH_INF}${\n}
    Sleep    3
    ${eth_off_log}=    SerialLibrary.Read All Data    UTF-8
    Log    ${eth_off_log}    console=${DEBUG_LOG}
    SerialLibrary.Write Data    ifconfig ${ETH_INF}${\n}
    Sleep    1
    ${eth_off_log}=    SerialLibrary.Read All Data    UTF-8
    Log    ${eth_off_log}    console=${DEBUG_LOG}
    Get Online Status

Disable the Wifi Connection
    SerialLibrary.Write Data    connmanctl disable wifi${\n}
    Sleep    2
    ${eth_off_log}=    SerialLibrary.Read All Data    UTF-8
    Log    ${eth_off_log}    console=${DEBUG_LOG}
    Should Contain    ${eth_off_log}   Disable wifi
    SerialLibrary.Write Data    ifconfig ${ETH_INF}${\n}
    Sleep    1
    ${eth_off_log}=    SerialLibrary.Read All Data    UTF-8
    Log    ${eth_off_log}    console=${DEBUG_LOG}

#Use for WIFI Concurrent Mode Test
Enable the wifi Connection
    @{wifi_enable_phrases}=    Create List    Enabled wifi     wifi is already enabled  
    SerialLibrary.Write Data    ifconfig ${WIFI_INF}${SPACE}up${\n}
    Sleep    0.5
    SerialLibrary.Write Data    connmanctl enable wifi${\n}
    Sleep    2
    ${wlan_up_log}=    SerialLibrary.Read All Data    UTF-8
    Log    ${wlan_up_log}    console=${DEBUG_LOG}
    Should Contain Any    ${wlan_up_log}   @{wifi_enable_phrases}
    SerialLibrary.Write Data    ifconfig ${WIFI_INF}${\n}
    Sleep    1
    ${eth_off_log}=    SerialLibrary.Read All Data    UTF-8
    Log    ${eth_off_log}    console=${DEBUG_LOG}
    Get Online Status

Ensure Dnsmasq Installed
    [Documentation]    NetworkManager's shared-IPv4 mode - which `nmcli device
    ...                wifi hotspot` uses - hands out DHCP leases through dnsmasq,
    ...                and this Debian image does not ship it. Without the binary
    ...                the AP is brought up and then torn straight back down:
    ...                  ip:shared4: could not start dnsmasq: Could not find "dnsmasq" binary
    ...                  state change: ip-config -> failed (reason 'ip-config-unavailable')
    ...                which nmcli reports only as "Connection activation failed:
    ...                IP configuration could not be reserved". The radio is fine -
    ...                `iw list` shows AP among the supported interface modes.
    ...
    ...                Verified on the 8MM DUT 2026-09-11: with dnsmasq-base
    ...                installed the same hotspot command returns 0 and wlan0
    ...                reports type AP, state 100 (connected).
    ...
    ...                dnsmasq-base provides the binary without the standalone
    ...                service, which is all NetworkManager needs. Idempotent and
    ...                re-flash-safe. Better still would be shipping it in the
    ...                image, so the AP test does not depend on apt at runtime.
    ${chk}    ${rc}=    Run Serial Command And Wait    which dnsmasq    DNSMASQCHK    20
    Return From Keyword If    '${rc}' == '0'
    Log    dnsmasq missing - installing from apt (once per flash)...    console=${DEBUG_LOG}
    ${log}    ${rc}=    Run Serial Command And Wait
    ...    L=$(mktemp); { apt-get -o DPkg::Lock::Timeout=120 update -qq && apt-get -o DPkg::Lock::Timeout=120 install -y -qq dnsmasq-base; } >"$L" 2>&1; RC=$?; tail -12 "$L"; (exit $RC)    DNSMASQINST    300
    Should Be Equal    ${rc}    0    dnsmasq-base install failed on DUT: ${log}
