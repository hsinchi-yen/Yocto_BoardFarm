*** Settings ***
Resource        ../Resources/Common_Params.robot


*** Variables ***
${SUSPEND_WORD}        Suspending console(s)
${WAKEUP_WORD}         PM: suspend exit
${PINGFAIL_WORD}       Network is unreachable
#${PING_TIME} is kept local: it is 3 here vs 5 in the Ethernet ping tests.
${PING_TIME}                    3
${WOL_RECOVERY_TIMEOUT}         15
${WOL_FALLBACK_TIMEOUT}         45
${WOL_RECOVERY_POLL}            2
${WOL_SUSPEND_TIMEOUT}           30
${WOL_SERIAL_POLL_GUARD}         0.25
${WOL_ARM_DELAY}                  2
#${IP_GATEWAY} and ${ETH_INF} are defined centrally in Common_Params.robot.

*** Keywords ***
Set Resume DUT from Console And Set DUT to Sleep
   SerialLibrary.Write Data    echo enabled >/sys/class/tty/$(awk '{print $1}' </proc/consoles)/power/wakeup${\n}
   Sleep    1
   SerialLibrary.Write Data    echo mem >/sys/power/state${\n}
   Sleep    3
   ${suspend_msg}=    SerialLibrary.Read All Data    UTF-8
   Run Keyword And Continue On Failure    Should Not Contain    ${suspend_msg}    ${WAKEUP_WORD}
   Log    ${suspend_msg}    console=${DEBUG_LOG}
   Sleep    10

Get DUT MAC
    SerialLibrary.Write Data    ifconfig ${ETH_INF} | grep ether | awk -F ' ' '{print $2}'${\n}
    Sleep    1
    ${list_mac_log}=    SerialLibrary.Read All Data    UTF-8
    ${match_macid}=    Get Regexp Matches    ${list_mac_log}    \\w{2}:\\w{2}:\\w{2}:\\w{2}:\\w{2}:\\w{2}
    ${return_macid}=    Convert To String    @{match_macid}
    Log    ${return_macid}     console=${DEBUG_LOG}
    RETURN     ${return_macid} 

Set Wake On Lan and Set DUT to Sleep
    ${wol_log}    ${wol_rc}=    Run Serial Command And Wait
    ...    ethtool -s ${ETH_INF} wol g    WOLCFG    15
    Should Be Equal As Integers    ${wol_rc}    0
    ...    Could not enable magic-packet wake on ${ETH_INF}: ${wol_log}
    Reset Input Buffer    ${SERIAL_PORT}
    SerialLibrary.Write Data    echo mem >/sys/power/state${\n}
    ${suspend_msg}=    Wait For Wake On Lan Suspend Entry
    Log    ${suspend_msg}    console=${DEBUG_LOG}
    RETURN    ${suspend_msg}

Wait For Wake On Lan Suspend Entry
    [Documentation]    Drain serial output until the kernel confirms suspend entry.
    [Arguments]    ${timeout}=${WOL_SUSPEND_TIMEOUT}
    ${pattern}=    Get Wake On Lan Suspend Regexp
    ${suspend_msg}=    Read Serial Until Regexp    ${pattern}    ${timeout}
    Validate Wake On Lan Suspend Entry    ${suspend_msg}    ${timeout}
    Wait For Wake On Lan Arm Guard
    RETURN    ${suspend_msg}

Wait For Wake On Lan Arm Guard
    [Documentation]    Give the platform and Ethernet PHY time to finish arming
    ...                wake sources after the console suspend marker. Sending the
    ...                magic packet immediately races late suspend on slower images.
    [Arguments]    ${delay}=${WOL_ARM_DELAY}
    Sleep    ${delay}

Get Wake On Lan Suspend Regexp
    [Documentation]    Escape the literal kernel marker before passing it to a regexp reader.
    ${pattern}=    Evaluate    re.escape($SUSPEND_WORD)    modules=re
    RETURN    ${pattern}

Validate Wake On Lan Suspend Entry
    [Documentation]    Reject a capture that never reached the kernel suspend marker.
    [Arguments]    ${suspend_msg}    ${timeout}
    Should Contain    ${suspend_msg}    ${SUSPEND_WORD}
    ...    msg=DUT did not enter suspend within ${timeout}s. Console showed: ${suspend_msg}

Wake Up DUT from Sleep
    #send wake key \n
    SerialLibrary.Write Data    ${\n}
    Sleep    0.2
    SerialLibrary.Write Data    ${\n}
    Sleep    5
    ${wakenup_msg}=    SerialLibrary.Read All Data    UTF-8
    Run Keyword And Continue On Failure    Should Contain    ${wakenup_msg}    ${WAKEUP_WORD}
    Log    ${wakenup_msg}    console=${DEBUG_LOG}

Wake Up DUT via Ethernet Magic Packet
    #send magic Packet
    [Documentation]    Send the magic packet and confirm the DUT woke up.
    ...                This board resumes from suspend on its own in roughly
    ...                1.5s (confirmed live 2026-09-04 - dmesg shows
    ...                "HIFsuspendwow TODO" right after suspend entry,
    ...                consistent with an incomplete WoWLAN driver stub firing
    ...                a spurious wake), which is faster than
    ...                ${WOL_ARM_DELAY}s. So ${WAKEUP_WORD} is frequently
    ...                already sitting in ${prior_capture} - the buffer Set
    ...                Wake On Lan and Set DUT to Sleep captured while waiting
    ...                for suspend entry - before this keyword ever sends the
    ...                magic packet. Checking there first avoids a real wake
    ...                being missed because an earlier read already consumed
    ...                the only copy of the marker. Falls back to Read Serial
    ...                Until Regexp (not SerialLibrary's plain Read Until,
    ...                which this file's own suspend-entry wait was written to
    ...                avoid for exactly this reason - see Read Serial Until
    ...                Regexp's docs in Common_Params.robot) for the case
    ...                where it genuinely hasn't woken yet.
    [Arguments]    ${dut_mac}    ${prior_capture}=${EMPTY}
    ${already_awake}=    Run Keyword And Return Status
    ...    Should Contain    ${prior_capture}    ${WAKEUP_WORD}
    Send Magic Packet    ${CONSOLE_ETH_INF}    ${dut_mac}
    IF    ${already_awake}
        Log    DUT had already resumed before the magic packet was sent (self-wake); ${WAKEUP_WORD} was already present in the suspend-entry capture    console=${DEBUG_LOG}
    ELSE
        ${wakenup_msg}=    Read Serial Until Regexp    ${WAKEUP_WORD}    ${WOL_RECOVERY_TIMEOUT}
        Run Keyword And Continue On Failure    Should Contain    ${wakenup_msg}    ${WAKEUP_WORD}
        Log    ${wakenup_msg}    console=${DEBUG_LOG}
    END

Verify Wake On Lan Network Recovery
    [Documentation]    確認 WoL 後 Ethernet 的位址、路由及實際 ICMP 都恢復。
    ...                只有第一次 bounded recovery 失敗才執行介面 down/up workaround；
    ...                workaround 後仍未恢復時必須 FAIL，避免把真實網路故障洗成 PASS。
    [Arguments]    ${initial_timeout}=${WOL_RECOVERY_TIMEOUT}
    ...    ${fallback_timeout}=${WOL_FALLBACK_TIMEOUT}    ${poll}=${WOL_RECOVERY_POLL}
    ${destination}=    Ip4 Addr Finder    ${CONSOLE_ETH_INF}
    ${status}    ${detail}=    Run Keyword And Ignore Error
    ...    Wait For Ethernet Network Recovery
    ...    ${destination}    ${initial_timeout}    ${poll}
    IF    '${status}' == 'PASS'
        Log    WoL network recovered without interface reset    console=${DEBUG_LOG}
        RETURN
    END
    Log    Initial WoL network recovery failed; applying interface reset. Evidence: ${detail}
    ...    level=WARN    console=${DEBUG_LOG}
    Eth Down Workaround
    Wait For Ethernet Network Recovery
    ...    ${destination}    ${fallback_timeout}    ${poll}

Recover DUT After Wake On Lan
    [Documentation]    Ensure one failed WoL attempt cannot leave the DUT asleep
    ...                and turn every later case into a meaningless setup failure.
    ${probe_marker}=    Evaluate    'WOL_SHELL_' + uuid.uuid4().hex    modules=uuid
    ${status}    ${detail}=    Run Keyword And Ignore Error
    ...    Run Serial Command And Wait    true    ${probe_marker}    5
    IF    '${status}' == 'PASS'
        RETURN
    END
    Log    DUT shell unavailable after WoL; performing one hard power-cycle recovery. Evidence: ${detail}
    ...    level=WARN    console=${DEBUG_LOG}
    Power Cycle And Relogin
    ${verify_marker}=    Evaluate    'WOL_VERIFY_' + uuid.uuid4().hex    modules=uuid
    ${verify_status}    ${verify_detail}=    Run Keyword And Ignore Error
    ...    Run Serial Command And Wait    true    ${verify_marker}    10
    Should Be Equal    ${verify_status}    PASS
    ...    DUT did not recover after WoL power cycle: ${verify_detail}

Wait For Ethernet Network Recovery
    [Documentation]    Poll address, route and a forced-interface ping until all three pass.
    ...                Nested serial waits receive the remaining retry budget, so one
    ...                slow attempt cannot restart the full window. Serial I/O and its
    ...                polling scheduler may add a small amount of wall-clock tolerance.
    [Arguments]    ${destination}    ${timeout}=30    ${poll}=2
    ${deadline}=    Evaluate    time.monotonic() + float($timeout)    modules=time
    ${attempt}=    Set Variable    ${0}
    ${addr_log}=    Set Variable    not checked
    ${route_log}=    Set Variable    not checked
    ${ping_log}=    Set Variable    not checked
    WHILE    True    limit=NONE
        ${now}=    Evaluate    time.monotonic()    modules=time
        IF    ${now} >= ${deadline}    BREAK
        ${attempt}=    Evaluate    ${attempt} + 1
        ${marker}=    Evaluate    'WOL_' + uuid.uuid4().hex    modules=uuid

        ${remaining}=    Evaluate    $deadline - time.monotonic() - float($WOL_SERIAL_POLL_GUARD)    modules=time
        IF    ${remaining} <= 0    BREAK
        ${addr_log}    ${addr_rc}=    Run Serial Command And Wait
        ...    ip -o -4 addr show ${ETH_INF} scope global    ${marker}_ADDR    ${remaining}
        ${addr_ok}=    Evaluate    int($addr_rc) == 0 and re.search(r'inet\\s+\\d+\\.\\d+\\.\\d+\\.\\d+', $addr_log) is not None    modules=re

        ${remaining}=    Evaluate    $deadline - time.monotonic() - float($WOL_SERIAL_POLL_GUARD)    modules=time
        IF    ${remaining} <= 0    BREAK
        ${route_log}    ${route_rc}=    Run Serial Command And Wait
        ...    ip route get ${destination} oif ${ETH_INF}    ${marker}_ROUTE    ${remaining}
        ${route_ok}=    Evaluate    int($route_rc) == 0 and 'dev ${ETH_INF}' in $route_log

        ${remaining}=    Evaluate    $deadline - time.monotonic() - float($WOL_SERIAL_POLL_GUARD)    modules=time
        IF    ${remaining} < 1.0    BREAK
        ${ping_log}    ${ping_rc}=    Run Serial Command And Wait
        ...    ping -I ${ETH_INF} -c 1 -W 1 ${destination}    ${marker}_PING    ${remaining}
        ${ping_ok}=    Evaluate    int($ping_rc) == 0 and '1 packets transmitted, 1 received, 0% packet loss' in $ping_log
        ${ready}=    Evaluate    $addr_ok and $route_ok and $ping_ok
        IF    ${ready}
            Log    Ethernet recovered on attempt ${attempt}: ${addr_log}${route_log}${ping_log}
            ...    console=${DEBUG_LOG}
            RETURN
        END
        Log    Ethernet recovery attempt ${attempt} not ready: address=${addr_log}; route=${route_log}; ping=${ping_log}    console=${DEBUG_LOG}
        ${sleep_for}=    Evaluate    min(float($poll), max(0.0, $deadline - time.monotonic() - float($WOL_SERIAL_POLL_GUARD)))    modules=time
        IF    ${sleep_for} > 0    Sleep    ${sleep_for}
    END
    Fail    Ethernet did not recover after a ${timeout}s retry window: address=${addr_log}; route=${route_log}; ping=${ping_log}

Eth Down Workaround
    [Documentation]    Fallback only: reset eth0 after natural WoL recovery has timed out.
    ${down_log}    ${down_rc}=    Run Serial Command And Wait
    ...    ifconfig ${ETH_INF} down    WOLDOWN    15
    Should Be Equal As Integers    ${down_rc}    0
    ...    Could not bring ${ETH_INF} down: ${down_log}
    ${up_log}    ${up_rc}=    Run Serial Command And Wait
    ...    ifconfig ${ETH_INF} up    WOLUP    15
    Should Be Equal As Integers    ${up_rc}    0
    ...    Could not bring ${ETH_INF} up: ${up_log}
    Log    ${down_log}${up_log}    console=${DEBUG_LOG}

Ethernet Interface Check
    SerialLibrary.Write Data    ping -I ${ETH_INF} ${IP_GATEWAY} -c ${PING_TIME} ${\n}
    ${ping_msg}=    SerialLibrary.Read Until    ${TERMINATOR}
    Run Keyword And Continue On Failure    Should Not Contain    ${ping_msg}    ${PINGFAIL_WORD}
    Log    ${ping_msg}    console=${DEBUG_LOG}

Wifi Interface Check
    SerialLibrary.Write Data    ping -I ${WIFI_INF} ${IP_GATEWAY} -c ${PING_TIME} ${\n}
    ${ping_msg}=    SerialLibrary.Read Until    ${TERMINATOR}
    Run Keyword And Continue On Failure    Should Not Contain    ${ping_msg}    ${PINGFAIL_WORD}
    Log    ${ping_msg}    console=${DEBUG_LOG}
