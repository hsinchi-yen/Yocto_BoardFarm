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
${WIFI_TETHER_SERVIP}   192.168.0.1
#The host joins the DUT tether with WPA2-PSK only. The DUT's Wi-Fi module has no WPA3,
#yet on 6.18 connman 2.0 still advertises the tether as WPA2/WPA3 transition mode
#(key_mgmt "WPA-PSK WPA-PSK-SHA256 SAE", hard-coded). NetworkManager 1.36 on this host
#then always tries SAE: the DUT logs "nl80211: External Auth status update failed:
#ret=-95 (Operation not supported)" and the association never completes, which NM
#reports as "The Wi-Fi network could not be found" (Jenkins #29, #33, #36). WPA2-PSK
#joined 3/3 against the same AP (2026-10-30). The 6.6 tether offers WPA2 only anyway.
${WIFI_TETHER_HOST_WPA2_ONLY}    ${True}
#${HOST_WIFI_INTERFACE} and ${HOST_WIFI_TIMEOUT} are defined centrally in Common_Params.robot.

#connman reports a failed join through its agent - "Agent ReportError <service>" with
#the reason (e.g. connect-failed) on the next line - and then waits at "Retry (yes/no)?".
#A failed join is connected again this many times before the test gives up; each
#attempt gets ${WIFI_STATE_POLLS} state polls, 3s apart. Each retry is logged as a
#warning, so a pass that needed one is still visible in the log.
${WIFI_CONNECT_RETRIES}    2
${WIFI_STATE_POLLS}        20




*** Keywords ***
Wifi Connection test
    [Arguments]    ${WIFI_SSID}
    ${wifi_conn_phrase}=    Get Wifi Connention hashkey    ${WIFI_SSID}      
    Log    ${wifi_conn_phrase}    console=${DEBUG_LOG}
    SerialLibrary.Write Data    connmanctl${\n}
    Sleep    1
    SerialLibrary.Write Data    agent on${\n}
    Sleep    1
    ${response}=    Start Connmanctl Connect    ${wifi_conn_phrase}    ${WIFI_SSID}
    Sleep    1

    ${wifi_connected}=    Set Variable    ${False}
    ${gave_up}=    Set Variable    ${False}
    ${connect_errors}=    Create List
    #A failure already printed while the connect was starting is read with the first poll.
    ${carry}=    Set Variable    ${response}
    ${polls}=    Set Variable    ${0}
    WHILE    ${polls} < ${WIFI_STATE_POLLS}
        ${polls}=    Evaluate    ${polls} + 1
        SerialLibrary.Write Data    state${\n}
        Sleep    3
        ${fresh}=    SerialLibrary.Read All Data
        ${line}=    Catenate    SEPARATOR=    ${carry}    ${fresh}
        ${carry}=    Set Variable    ${EMPTY}
        Log    ${line}    console=${DEBUG_LOG}
        #connmanctl's agent reports a failed connect ("Agent ReportError <service>" then
        #the error, e.g. connect-failed) and waits for yes/no. Unanswered, every 'state'
        #typed here was taken as an invalid answer and the loop ran out its 60 s on the
        #question - "Timed out waiting for ready/online state" in 4 of 5 full runs, all
        #with connect-failed 4-10 s after the passphrase.
        #The answer is no, followed by a fresh connect made the same way as the first.
        #"yes" lets connman retry on its own. Here it joined in 5 of the 6 connect-failed
        #in Jenkins #6-#15, but in #15 connman reported connect-failed again 5 s after
        #it; and on the PICO-IMX6 rig (standalone, 2026-11-03, stored key made wrong on
        #purpose) that retry sat in "association" for the whole minute with
        #wpa_supplicant idle, whereas fresh connects reported each failure within seconds.
        IF    'Retry (yes/no)?' in $line
            ${reason}=    Connman Agent Error    ${line}
            Append To List    ${connect_errors}    ${reason}
            ${retries}=    Get Length    ${connect_errors}
            SerialLibrary.Write Data    no${\n}
            IF    ${retries} > ${WIFI_CONNECT_RETRIES}
                ${gave_up}=    Set Variable    ${True}
                BREAK
            END
            Log    ${WIFI_SSID}: connman reported '${reason}'; connecting again (retry ${retries} of ${WIFI_CONNECT_RETRIES})    WARN
            Sleep    2
            ${carry}=    Start Connmanctl Connect    ${wifi_conn_phrase}    ${WIFI_SSID}
            ${polls}=    Set Variable    ${0}
            CONTINUE
        END
        #Checked on this poll's read only: a carried connect response can still hold
        #the prompt Start Connmanctl Connect has already answered.
        IF    'Passphrase?' in $fresh
            SerialLibrary.Write Data    ${WIFI_PASSPHRASE}${\n}
            Sleep    2
            CONTINUE
        END
        ${Regexp_output}=    Get Regexp Matches     ${line}     State = (ready|online)
        IF     ${Regexp_output}
            ${wifi_connected}=    Set Variable    ${True}
            BREAK
        ELSE IF    'State = idle' in '''${line}'''
            CONTINUE
        ELSE IF    'State =' in '''${line}''' and 'ready' not in '''${line}''' and 'idle' not in '''${line}'''
            Fail    WiFi Connection Failed: Unexpected State Detected (${line})
        END
    END
    IF    not ${wifi_connected}
        #Leave connmanctl before failing: the next test's setup otherwise types its
        #commands into the agent prompt.
        Clear Serial Console
    END
    IF    not ${wifi_connected} and $connect_errors
        ${diag}=    Get Wifi Join Failure Log
        Log    Kernel and connman log after the failed joins: ${diag}    console=${DEBUG_LOG}
        ${reasons}=    Evaluate    ', '.join($connect_errors)
        IF    ${gave_up}
            Fail    WiFi Connection Failed: connman reported ${reasons} joining ${WIFI_SSID} - the first attempt and all ${WIFI_CONNECT_RETRIES} retries failed. The kernel and connman log is in the test log.
        END
        Fail    WiFi Connection Failed: Timed out waiting for ready/online state on a retry, after connman reported ${reasons} joining ${WIFI_SSID}. The kernel and connman log is in the test log.
    END
    Should Be True    ${wifi_connected}    WiFi Connection Failed: Timed out waiting for ready/online state

    SerialLibrary.Write Data    exit${\n}
    Sleep    1
    Reset Input Buffer
    IF    $connect_errors
        ${diag}=    Get Wifi Join Failure Log
        ${reasons}=    Evaluate    ', '.join($connect_errors)
        Log    Joined ${WIFI_SSID} only after connman reported ${reasons}. Kernel and connman log: ${diag}    WARN
    END
    Log    \n=====================iwconfig result===============================    console=${DEBUG_LOG}
    SerialLibrary.Write Data    iw ${WIFI_INF} info${\n}
    Sleep    1
    ${result}=    SerialLibrary.Read All Data
    Log    ${result}    console=${DEBUG_LOG}
    Get Wifi Ip Address
    Log    \nConnected WIFI IP is : ${wifi_ip_string}\n    console=${DEBUG_LOG}

Start Connmanctl Connect
    [Documentation]    Inside connmanctl, ask to join ${service} and give the passphrase if
    ...                asked. Returns what connmanctl printed, which may already end in a
    ...                failure ("Retry (yes/no)?") for the caller to handle.
    [Arguments]    ${service}    ${ssid}
    Reset Input Buffer
    SerialLibrary.Write Data    connect ${service}${\n}
    ${response}=    Set Variable    ${EMPTY}
    FOR    ${counter}    IN RANGE    1    6
        Sleep    1
        ${chunk}=    SerialLibrary.Read All Data
        ${response}=    Catenate    SEPARATOR=    ${response}    ${chunk}
        ${prompt_seen}=    Run Keyword And Return Status
        ...    Should Match Regexp    ${response}    Already connected|Passphrase\\?|Retry \\(yes/no\\)\\?
        Exit For Loop If    ${prompt_seen}
    END
    Log    connmanctl connect response: ${response}    console=${DEBUG_LOG}
    Run Keyword If    'Retry (yes/no)?' in '''${response}'''    Log    \n${ssid} connect failed at once    console=${DEBUG_LOG}
    ...    ELSE IF    'Already connected' in '''${response}'''    Log    \n${ssid} Already Connected    console=${DEBUG_LOG}   #Same SSID re-connected
    ...    ELSE IF    'Passphrase?' in '''${response}'''    #New SSID connected
    ...    Run Keywords    Log    \n${ssid} Connected    console=${DEBUG_LOG}
    ...    AND    SerialLibrary.Write Data    ${WIFI_PASSPHRASE}${\n}
    ...    ELSE    Log    \n${ssid} Connected    console=${DEBUG_LOG}     #The saved SSID re-connected
    RETURN    ${response}

Connman Agent Error
    [Documentation]    The error word connmanctl's agent printed after "Agent ReportError <service>".
    [Arguments]    ${text}
    ${found}=    Get Regexp Matches    ${text}    ReportError\\s+\\S+\\s+([\\w-]+)    1
    IF    ${found}
        RETURN    ${found}[-1]
    END
    RETURN    unknown error

Get Wifi Join Failure Log
    [Documentation]    The kernel's and connman's account of a failed join. connman's agent
    ...                only says "connect-failed"; why the association failed is here.
    ...                Never fails - it only adds to a report.
    ${status}    ${result}=    Run Keyword And Ignore Error    Run Serial Command And Wait
    ...    dmesg | tail -n 10; journalctl -b -n 40 --no-pager -u connman -u wpa_supplicant    WIFIDIAG    30
    IF    $status == 'PASS'
        RETURN    ${result}[0]
    END
    RETURN    ${result}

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
    SerialLibrary.Write Data     iw dev ${WIFI_INF} link${\n}
    Sleep    1
    ${wifisig_log}=    SerialLibrary.Read All Data     UTF-8
    Should Contain    ${wifisig_log}    signal:
    Log    Wifi Signal info: ${wifisig_log}    console=${DEBUG_LOG}
    Sleep    1

Wifi Tether Mode Activate
    ${dynamic_tether_ssid}=    Build Wifi Tether SSID From DUT Mac
    Set Test Variable    ${WIFI_TETHER_SSID}    ${dynamic_tether_ssid}
    @{tether_state}=    Create List    wifi tethering: Already enabled    
    ...    entered forwarding state    
    ...    Wifi SSID set 
    ...    Wifi passphrase set
    Disconnect DUT Wi-Fi Station
    SerialLibrary.Write Data     connmanctl tether wifi on ${WIFI_TETHER_SSID} ${WIFI_TETHER_PWD}${\n}
    Sleep    3
    ${wifitether_log}=    SerialLibrary.Read All Data     UTF-8
    Should Contain Any     ${wifitether_log}    @{tether_state}
    Log    Wifi tether on info: ${wifitether_log}    console=${DEBUG_LOG}
    Sleep    1
    Tether Identity Should Be Stored Intact    ${WIFI_TETHER_SSID}
    Tether Mode Stat check

Disconnect DUT Wi-Fi Station
    [Documentation]    Take the DUT's own Wi-Fi station link down before tethering, and prove it.
    ...
    ...                Required for TS08 AP mode. The QCA9377 has one radio: with
    ...                ${WIFI_INF} still associated on another channel (TECHNEXION-RDTEST-5G
    ...                on 5180) the tether on 2412 only gets the airtime left over
    ...                (multi-channel concurrency) and the host barely hears it -
    ...                pico-imx7 2026-11-01: own AP in 0/6 host scans with the station
    ...                up, 5/6 after a disconnect; pico-imx6ul 3/3 first-attempt joins
    ...                with it down against 4/6 in 19-60 s with it up.
    ...
    ...                Disconnecting only the first listed service is not enough. In
    ...                Jenkins on 2026-11-01 (PICO-8MM #57, PICO-IMX7 #28, EDM-G-8MM #73)
    ...                the AP test ran with the station still up: right after TS08 WIFI
    ...                Interface UP/DOWN connman lists a stale "*AR TECHNEXION-RDTEST"
    ...                (2.4G; disconnect answers "Not connected") ahead of the 5G service
    ...                the radio is really associated on ("*Ac"). So every wifi service
    ...                in a connected-looking state is disconnected, the station is read
    ...                back with `iw dev link`, and the step repeats - connman may
    ...                autoconnect another favorite - until iw reports "Not connected.".
    ...                The cleanup's Purge Connman Tethering Settings restarts connman,
    ...                which reconnects the station and clears the stale state.
    ${sta_log}=    Set Variable    ${EMPTY}
    ${sta_down}=    Set Variable    ${False}
    FOR    ${attempt}    IN RANGE    1    6
        Reset Input Buffer    ${SERIAL_PORT}
        #Quote-free like the MAC query. Every wifi service in a connected-looking state
        #(O online, R ready, a association, c configuration) gets its own disconnect;
        #a stale one only answers "Not connected", which is harmless.
        SerialLibrary.Write Data    connmanctl services | grep -E ^..[ORac] | grep -o -E wifi_[0-9a-f]+_[0-9a-f]+_managed_[a-z0-9]+ | xargs -n1 connmanctl disconnect${\n}
        Sleep    3
        #"STA_NOTCONN=1" only appears in the output, never in the echoed command, and
        #needs iw to positively report "Not connected." - an iw error prints nothing
        #to stdout and must not count as a disconnected station.
        SerialLibrary.Write Data    echo STA_NOTCONN=$(iw dev ${WIFI_INF} link | grep -c Not.connected)${\n}
        Sleep    2
        ${sta_log}=    SerialLibrary.Read All Data    UTF-8
        Log    DUT Wi-Fi station before tethering, attempt ${attempt}: ${sta_log}    console=${DEBUG_LOG}
        ${sta_down}=    Run Keyword And Return Status    Should Contain    ${sta_log}    STA_NOTCONN=1
        Exit For Loop If    ${sta_down}
    END
    Should Be True    ${sta_down}
    ...    msg=The DUT's Wi-Fi station is still associated after 5 disconnect attempts, so the tether would share the radio with it. Last console: ${sta_log}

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
        #Read the netdev address, not the ieee80211 phy attribute. On this board
        #(ar6k_wlan, 2026-11-01):
        #  /sys/class/net/wlan0/address         -> 00:1f:7b:6a:b3:64
        #  /sys/class/ieee80211/phy0/macaddress -> 00:00:00:00:00:00
        #The phy attribute is never populated by the driver, so the tether was named
        #000000000000_ROBOT_SIT_AP - the same SSID as edm-imx6's and pico-imx7's,
        #which are in radio range. On 2026-11-01 this rig's host joined their APs
        #(bssid 02:1f:7b:bf:d7:4a and 02:1f:7b:c1:22:cc) and edm-imx6's host joined
        #this DUT's AP (02:1f:7b:f1:b3:64), so a result said nothing about the DUT
        #under test. Same fix as the other Yocto suites (edm-g-8mm 03db8c3).
        SerialLibrary.Write Data    sed -n s/^/DUT_WIFI_MAC=/p /sys/class/net/wlan0/address /sys/class/net/mlan0/address 2>/dev/null${\n}
        Sleep    2
        ${mac_log}=    Read Serial Text
        #An all-zero MAC is syntactically valid hex, so a format check alone accepts
        #it and the retry loop stops on a reading that cannot work. Discard it so
        #the retry does its job, and fail saying so if none ever arrives.
        ${mac_matches}=    Get Regexp Matches
        ...    ${mac_log}
        ...    DUT_WIFI_MAC=([0-9A-Fa-f]{2}(?::[0-9A-Fa-f]{2}){5})
        ...    1
        ${mac_matches}=    Evaluate    [m for m in ${mac_matches} if m.replace(':', '').strip('0')]
        Exit For Loop If    ${mac_matches}
    END
    Should Not Be Empty    ${mac_matches}
    ...    Unable to read a usable physical Wi-Fi MAC from the DUT - an all-zero address is rejected. Console showed: ${mac_log}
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
    FOR    ${counter}    IN RANGE    1    11
        SerialLibrary.Write Data    ifconfig tether${\n}
        Sleep    2
        ${tether_stat_log}=    SerialLibrary.Read All Data    UTF-8
        Log    ${tether_stat_log}    console=${DEBUG_LOG}
        ${tether_ok}=    Run Keyword And Return Status    Should Contain    ${tether_stat_log}    192\.168\.0\.1
        Exit For Loop If    ${tether_ok} == ${True}
    END

Wifi Tether Mode Deactivate
    SerialLibrary.Write Data     connmanctl tether wifi off${\n}
    Sleep    5
    ${wifitether_log}=    SerialLibrary.Read All Data     UTF-8
    #Should Contain    ${wifitether_log}    Disabled tethering for wifi
    Log    Wifi tether on info: ${wifitether_log}    console=${DEBUG_LOG}
    Sleep    1
    Purge Connman Tethering Settings

Purge Connman Tethering Settings
    [Documentation]    Remove the persisted tethering identity and restart connman so it
    ...                re-reads clean settings.
    ...
    ...                `connmanctl tether wifi off` stops tethering but LEAVES
    ...                Tethering.Identifier and Tethering.Passphrase in
    ...                /var/lib/connman/settings. That matters because the SSID and
    ...                passphrase reach the DUT as arguments typed across the serial
    ...                console, and this console demonstrably drops bytes. When it does,
    ...                connman persists the mangled value - observed 2026-09-18 as
    ...                  Tethering.Identifier=<binary garbage>
    ...                  Tethering.Passphrase=\s\\225\\263
    ...                after which connmand cannot parse its own settings, exits 1 on
    ...                every start, systemd gives up ("Start request repeated too
    ...                quickly"), and the DUT is left with NO working Wi-Fi - through
    ...                reboots, until the rootfs is reflashed. Every later Wi-Fi test
    ...                then fails for a reason that has nothing to do with what it tests
    ...                (this is what failed TS10 in Jenkins build #3).
    ...
    ...                Purging here keeps the damage inside the test that causes it, and
    ...                leaves the bench usable for whoever picks the board up next.
    #Each step is its own command. The sed script MUST NOT contain a ';': this runs
    #through Run Serial Command And Wait, which appends '; echo <marker>_rc_$?_end'
    #and is deliberately quote-free (a truncated quoted write strands the shell at a
    #continuation prompt). An unquoted 'sed -i /a/d;/b/d file' is therefore split by
    #the shell into 'sed -i /a/d' - which has no file argument and blocks reading
    #stdin - and '/b/d file', which is not a command. Two -e expressions need neither
    #quotes nor semicolons. This was a real bug: the first version of this keyword
    #silently deleted nothing.
    Run Serial Command And Wait    systemctl stop connman    TETHSTOP    30
    ${purge_log}    ${rc}=    Run Serial Command And Wait
    ...    sed -i -e /^Tethering.Identifier=/d -e /^Tethering.Passphrase=/d /var/lib/connman/settings
    ...    TETHPURGE    30
    Log    ${purge_log}    console=${DEBUG_LOG}
    Should Be Equal As Integers    ${rc}    0
    ...    msg=Failed to purge the tethering settings (rc=${rc}): ${purge_log}
    Run Serial Command And Wait    systemctl reset-failed connman    TETHRESET    20
    Run Serial Command And Wait    systemctl start connman    TETHSTART    30
    Sleep    3
    #Prove the file is actually clean rather than trusting the sed exit status.
    ${left_log}    ${lrc}=    Run Serial Command And Wait
    ...    grep -c ^Tethering.Identifier= /var/lib/connman/settings    TETHLEFT    20
    Should Contain    ${left_log}    0
    ...    msg=Tethering.Identifier is STILL present after the purge - the DUT will lose Wi-Fi on its next boot. Console showed: ${left_log}
    ${state_log}    ${src}=    Run Serial Command And Wait
    ...    systemctl is-active connman    TETHSTATE    20
    Should Contain    ${state_log}    active
    ...    msg=connman is not running after purging the tethering settings - the DUT would be left with no Wi-Fi. Console showed: ${state_log}
    Log    Tethering settings purged; connman active    console=${DEBUG_LOG}

Tether Identity Should Be Stored Intact
    [Documentation]    Fail the AP-mode test itself if connman stored a mangled SSID.
    ...                The value is typed across a lossy serial console, so what connman
    ...                persisted is the thing worth asserting - not what we intended to
    ...                send. Without this the corruption is silent here and surfaces
    ...                later as an unrelated Wi-Fi test failing.
    [Arguments]    ${expected_ssid}
    ${stored_log}    ${rc}=    Run Serial Command And Wait
    ...    grep ^Tethering.Identifier= /var/lib/connman/settings    TETHID    20
    Log    ${stored_log}    console=${DEBUG_LOG}
    Should Contain    ${stored_log}    ${expected_ssid}
    ...    msg=connman stored a DIFFERENT tether SSID than was sent - the command lost bytes on the serial console. Expected "${expected_ssid}". Console showed: ${stored_log}

Wifi Client Connect Test
    ${host_wifi_ip}=    Connect Host Wifi Client
    ...    ${WIFI_TETHER_SSID}
    ...    ${WIFI_TETHER_PWD}
    ...    interface=${HOST_WIFI_INTERFACE}
    ...    expected_gateway=${WIFI_TETHER_SERVIP}
    ...    timeout=${HOST_WIFI_TIMEOUT}
    ...    static_ip=${HOST_WIFI_STATIC_IP}
    ...    wpa2_only=${WIFI_TETHER_HOST_WPA2_ONLY}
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
    SerialLibrary.Write Data     ifconfig tether${\n}
    Sleep   2
    ${tethermode_log}=      SerialLibrary.Read All Data     UTF-8
    Should Contain      ${tethermode_log}       tether: flags

    #The entry must resolve to this host's own Wi-Fi MAC. A bare "contains the IP"
    #also matched "192.168.0.51 FAILED" - an entry for a host the DUT never heard
    #from: edm-imx6 on 2026-11-01, whose host had joined another DUT's AP under the
    #same SSID (its tether showed RX 0), passed this check.
    ${host_mac}=    Evaluate    open('/sys/class/net/${HOST_WIFI_INTERFACE}/address').read().strip().lower()
    ${ip_re}=    Regexp Escape    ${host_wifi_ip}
    ${neigh_re}=    Catenate    SEPARATOR=
    ...    ${ip_re}    \\s+lladdr\\s+    ${host_mac}    \\s+(?:REACHABLE|STALE|DELAY|PROBE|PERMANENT)
    ${connectip_log}=    Set Variable    ${EMPTY}
    ${client_found}=    Set Variable    ${False}
    FOR    ${counter}    IN RANGE    1    6
        Reset Input Buffer    ${SERIAL_PORT}
        SerialLibrary.Write Data    ip -4 neigh show dev tether${\n}
        Sleep    1
        ${connectip_log}=    SerialLibrary.Read All Data    UTF-8
        Log    DUT tether neighbor table: ${connectip_log}    console=${DEBUG_LOG}
        ${client_found}=    Run Keyword And Return Status    Should Match Regexp    ${connectip_log}    ${neigh_re}
        Exit For Loop If    ${client_found}
    END
    Should Be True    ${client_found}
    ...    msg=The DUT tether has no usable neighbor entry for this host (${host_wifi_ip} lladdr ${host_mac}) - a FAILED or INCOMPLETE entry means the DUT never heard from it. Neighbor table: ${connectip_log}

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
    ${eth_state_log}=    Set Variable    ${EMPTY}
    FOR    ${counter}    IN RANGE    1    11
        Reset Input Buffer    ${SERIAL_PORT}
        SerialLibrary.Write Data    printf 'ETH_OPERSTATE='; cat /sys/class/net/${ETH_INF}/operstate; if ip -4 -o addr show dev ${ETH_INF} | grep -q .; then echo ETH_IPV4_PRESENT=yes; else echo ETH_IPV4_PRESENT=no; fi${\n}
        Sleep    1
        ${eth_state_log}=    Read Serial Text
        Log    Ethernet state while Wi-Fi-only tethering: ${eth_state_log}    console=${DEBUG_LOG}
        ${eth_down}=    Run Keyword And Return Status
        ...    Run Keywords    Should Contain    ${eth_state_log}    ETH_OPERSTATE=down
        ...    AND    Should Contain    ${eth_state_log}    ETH_IPV4_PRESENT=no
        Exit For Loop If    ${eth_down}
    END
    Should Contain    ${eth_state_log}    ETH_OPERSTATE=down
    Should Contain    ${eth_state_log}    ETH_IPV4_PRESENT=no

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
    @{eth_enable_phrases}=    Create List    Enabled ethernet     ethernet is already enabled    Enabled ethernet    
    SerialLibrary.Write Data    ifconfig ${ETH_INF}${SPACE}up${\n}
    Sleep    0.5
    SerialLibrary.Write Data    connmanctl enable ethernet${\n}
    Sleep    2
    ${eth_off_log}=    SerialLibrary.Read All Data    UTF-8
    Log    ${eth_off_log}    console=${DEBUG_LOG}
    Should Contain Any   ${eth_off_log}   @{eth_enable_phrases}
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
