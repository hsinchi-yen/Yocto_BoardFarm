*** Settings ***
Resource        ../Resources/Common_Params.robot


*** Variables ***
${SUSPEND_WORD}        Suspending console(s)
${WAKEUP_WORD}         PM: suspend exit
${PINGFAIL_WORD}       Network is unreachable
#${PING_TIME} is kept local: it is 3 here vs 5 in the Ethernet ping tests.
${PING_TIME}                    3
#wlan0 recovery window after a PM suspend/resume. The radio must re-associate and
#re-DHCP before it can route; the old fixed 3s wait pinged too early and failed with
#"Network is unreachable". Basis: WIFI Interface Up Test recovers wlan0 with a scan +
#~15s, and suspend/resume can be slower, so poll up to 60s - the check returns as soon
#as wlan0 actually has an IP and pings the gateway, so a fast recovery costs nothing.
#
#Raised 60 -> 180 for PICO-IMX7D on 2026-09-18 at the rig owner's request, to give
#the radio a longer window to re-associate and re-DHCP. The value carried over from
#edm-imx6 unchanged (both rigs used 60/3).
#
#Verified, not assumed: with 60s the test failed reporting an EMPTY address -
#"ip -o -4 addr show wlan0 scope global" returned nothing at all - which looked at
#first like a radio that never re-associates rather than a slow one. It is not:
#with 180s the test passes. The QCA radio on this board simply needs longer than
#60s to re-associate and re-DHCP after a PM resume, so the old edm-imx6 value was
#too tight for this platform rather than wrong in kind.
#
#The poll returns the moment wlan0 has an IP and pings the gateway, so the larger
#window costs nothing on a fast recovery. If this ever needs tightening, measure a
#few passing runs and set it to the observed worst case plus headroom.
${WIFI_RECOVERY_TIMEOUT}        180
${WIFI_RECOVERY_POLL}           3
${WOL_RECOVERY_TIMEOUT}         30
${WOL_FALLBACK_TIMEOUT}         45
#Max time to wait for the DUT to come back after the magic packet. On edm-imx6 the
#FEC magic-packet wake returns the board via a full reset/reboot (~50s: U-Boot ->
#kernel -> systemd -> login prompt), NOT an S3 resume, so this must cover a cold boot,
#not just a resume. Verified 2026-09-15.
${WOL_WAKE_TIMEOUT}             100
${WOL_RECOVERY_POLL}            2
${WOL_SUSPEND_TIMEOUT}           30
${WOL_SERIAL_POLL_GUARD}         0.25
${WOL_ARM_DELAY}                  2

#--- Suspend entry ------------------------------------------------------------
#Measured on the PICO-IMX7D rig 2026-09-21, not guessed. A bare
#"echo mem >/sys/power/state" is rejected outright on 20-40% of attempts:
#
#  [178686.6..] Freezing of tasks aborted after 0.000 seconds
#               (30 tasks refusing to freeze, wq_busy=0)
#  [178686.7..] PM: suspend exit
#  -sh: echo: write error: Device or resource busy
#
#That is not a failure to resume and not a memory/DDR problem: the kernel accepted
#the request, then aborted it in the freezer because pm_wakeup_pending() was true -
#a wakeup event was in flight at that instant. Linux is meant to refuse to suspend
#in that state, so the EBUSY is correct behaviour, not a bug in PM itself.
#
#The event source was identified from /sys/kernel/debug/wakeup_sources across ten
#cycles: every aborted attempt showed a burst on **qcom_rx_wakelock** (131 events
#inside one failing window; 541,265 lifetime), the QCA9377 Wi-Fi driver's per-RX
#wakelock. wlan0 is associated throughout TS12, so ordinary broadcast/multicast LAN
#traffic keeps re-arming it, and an attempt that lands on one is refused. That is
#also why the failure rate drifts with how busy the network is.
#
#Causation was then proven rather than inferred: with "ifconfig wlan0 down" the same
#loop suspended 10 out of 10 times with no abort at all; bringing wlan0 back up
#restored the aborts. The radio is not disabled in the test - TS12 checks it - so the
#fix has to live with the wakelock rather than remove it.
#
#The /sys/power/wakeup_count race-free protocol was tried first and does NOT help
#(3/5 with it, 3/5 without) - it closes the window between reading the count and
#writing "mem", but the wakelock fires inside the freeze itself, after that point.
#So it was dropped rather than carried as dead complexity.
#
#What works is retrying: a refused attempt costs a few seconds and the next one
#lands between RX bursts. Per-attempt success measured 9/10 and 6/6; with
#${SUSPEND_ENTRY_ATTEMPTS} independent tries the case only fails if the radio is
#busy for every one of them, which is then a real finding rather than noise.
${SUSPEND_ENTRY_ATTEMPTS}         4
#Seconds of console silence (slept on the DUT) between the last keystroke and the
#write to /sys/power/state. The console is an armed wake source, so the command's
#own characters register wakeup events too; this keeps them out of the window.
#Kept short deliberately - 2s measured better than 5s, because a longer wait only
#gives the Wi-Fi wakelock more chances to fire before the write lands.
${SUSPEND_PRE_QUIET}              2
#How long to wait for the shell to come back. It only comes back if the suspend was
#refused, so on a successful suspend this is simply how long the board dwells asleep
#before Wake Up DUT from Sleep. Replaces the old fixed "Sleep 10".
${SUSPEND_ENTRY_TIMEOUT}         12
${SUSPEND_RETRY_DELAY}            5
#${IP_GATEWAY} and ${ETH_INF} are defined centrally in Common_Params.robot.

*** Keywords ***
Set Resume DUT from Console And Set DUT to Sleep
    [Documentation]    Arm the console as a wake source and leave the DUT genuinely
    ...                suspended, retrying an attempt the kernel refuses.
    ...
    ...                Until 2026-09-21 this wrote "echo mem" once and assumed it took.
    ...                It often did not (see ${SUSPEND_ENTRY_ATTEMPTS}): the freezer
    ...                aborts on a pending Wi-Fi RX wakelock and the shell comes
    ...                straight back. Nothing here noticed, so the board was still awake
    ...                when Wake Up DUT from Sleep looked for "${WAKEUP_WORD}", and the
    ...                cycle was recorded as a resume failure - which is what made TS12
    ...                suspend/resume fail on 3-4 of every 10 rounds while pointing the
    ...                reader at the wrong half of the operation.
    Arm Console Wake Source
    ${detail}=    Set Variable    no attempt was made
    FOR    ${attempt}    IN RANGE    1    ${SUSPEND_ENTRY_ATTEMPTS} + 1
        ${asleep}    ${detail}=    Enter Suspend Once
        IF    ${asleep}
            Log    DUT suspended on attempt ${attempt} of ${SUSPEND_ENTRY_ATTEMPTS}: ${detail}
            ...    console=${DEBUG_LOG}
            RETURN
        END
        ${blockers}=    Get Wakeup Source Diagnostic
        Log    Suspend attempt ${attempt} of ${SUSPEND_ENTRY_ATTEMPTS} was refused by a pending wakeup event; retrying. Busiest wakeup sources: ${blockers} Console showed: ${detail}
        ...    level=WARN    console=${DEBUG_LOG}
        Clear Serial Console
        Sleep    ${SUSPEND_RETRY_DELAY}
    END
    Fail    DUT refused to enter suspend on all ${SUSPEND_ENTRY_ATTEMPTS} attempts. Every attempt was aborted before the board went down, so this is a suspend-entry problem, not a resume problem - check /sys/kernel/debug/wakeup_sources for a wakeup source that never goes idle. Last console: ${detail}

Arm Console Wake Source
    [Documentation]    Make the serial console able to wake the board, and prove it took.
    ...                The old form piped /proc/consoles through a quoted awk; the quotes
    ...                are a liability on a serial line (a dropped byte parks the shell at
    ...                ${PS2_PROMPT}) and the result was never checked, so a board that
    ...                failed to arm looked exactly like one that failed to resume.
    ...                ${console_ttymxcid} is the same tty /proc/consoles reports - verified
    ...                on the DUT 2026-09-21: "ttymxc4  -W- (EC p )  207:20".
    ${log}    ${rc}=    Run Serial Command And Wait
    ...    echo enabled >/sys/class/tty/${console_ttymxcid}/power/wakeup    CONWAKE    20
    Should Be Equal As Integers    ${rc}    0
    ...    Could not arm ${console_ttymxcid} as a wake source, so the DUT could not be
    ...    woken from the console afterwards: ${log}

Enter Suspend Once
    [Documentation]    One suspend attempt. Returns whether the board actually went
    ...                down, plus the console text either way.
    ...
    ...                The discriminator is the shell itself: the trailing marker runs
    ...                only after the write to /sys/power/state returns, so on a real
    ...                suspend it cannot appear until the board is woken again, while a
    ...                refused suspend brings it back within a second or two. Waiting for
    ...                it therefore detects the refusal AND doubles as the dwell time
    ...                asleep - no separate fixed sleep, and no guessing from log text.
    ...                Only when the marker arrives garbled does the console text
    ...                decide, and then only on lines that prove the board came back.
    ${marker}=    Evaluate    'SUSPEND_' + uuid.uuid4().hex    modules=uuid
    Reset Input Buffer    ${SERIAL_PORT}
    SerialLibrary.Write Data
    ...    sleep ${SUSPEND_PRE_QUIET}; echo mem >/sys/power/state; echo ${marker}_rc_$?_end${\n}
    ${log}=    Read Serial Until Regexp    ${marker}_rc_\\d+_end    ${SUSPEND_ENTRY_TIMEOUT}
    ${returned}=    Get Regexp Matches    ${log}    ${marker}_rc_(\\d+)_end    1
    IF    ${returned}
        #Shell back with the board still awake: refused, or entered and bounced out again.
        RETURN    ${False}    ${log}
    END
    #No marker - which does not by itself mean the shell stayed down. A kernel line
    #printed while the shell echoes the marker can land inside it, and the console
    #drops the odd byte. edm-imx6 Jenkins #59 (wrynose #158), TS12 round 8: an attempt
    #refused with EBUSY came back as "SUSPEND_4693c7ad3e444530ac59272fc7[  443.919049]
    #ERROR: v4l2 capture: slave not found!" then "b99a20_rc_1_end", one byte short, so
    #it was taken for a suspend and the wake-up step failed on a "PM: suspend exit"
    #that had already gone by. Either line below means the board is awake again, so
    #the attempt is retried like any other refusal.
    ${bounced}=    Evaluate    $WAKEUP_WORD in $log or 'Device or resource busy' in $log
    IF    ${bounced}
        RETURN    ${False}    ${log}
    END
    #Confirm it is asleep rather than merely quiet - a wedged console is silent too,
    #and must not be mistaken for a successful suspend.
    ${entered}=    Run Keyword And Return Status    Should Contain    ${log}    ${SUSPEND_WORD}
    RETURN    ${entered}    ${log}

Get Wakeup Source Diagnostic
    [Documentation]    Wrap the wakeup-source lookup so it can never fail the test.
    ...                This runs on the retry path, i.e. exactly when the board is
    ...                already being awkward, and it exists only to explain a retry
    ...                that the test is about to recover from on its own. A fault in
    ...                the diagnostic must not convert a recoverable retry into a hard
    ...                failure - which is precisely what happened on 2026-09-21, when a
    ...                bad Evaluate expression in the keyword below failed round 4 of a
    ...                run whose suspend logic was working correctly.
    ${status}    ${value}=    Run Keyword And Ignore Error
    ...    Name The Wakeup Sources Blocking Suspend
    IF    '${status}' == 'PASS'    RETURN    ${value}
    RETURN    (wakeup source diagnostic unavailable: ${value})

Name The Wakeup Sources Blocking Suspend
    [Documentation]    Report the busiest entries of /sys/kernel/debug/wakeup_sources so a
    ...                refused suspend names its cause instead of being blamed on PM. On
    ...                this board the top entry is qcom_rx_wakelock, the QCA9377 Wi-Fi
    ...                per-RX wakelock. Diagnostic only: it never fails the test, and the
    ...                command is deliberately quote-free so it cannot wedge the console.
    ${status}    ${result}=    Run Keyword And Ignore Error    Run Serial Command And Wait
    ...    sort -k3 -nr /sys/kernel/debug/wakeup_sources | head -3    WAKESRC    20
    IF    '${status}' != 'PASS'
        RETURN    (wakeup source list unavailable: ${result})
    END
    #Keep the table, drop the shell's echo of the command and its exit marker -
    #otherwise the warning quotes the command back at the reader before the answer.
    #The shell prompt is matched by its trailing "#" rather than by ${TERMINATOR}:
    #Evaluate cannot see a resource-file variable through $NAME in this scope, and
    #reaching for it here is what broke the keyword on 2026-09-21.
    ${table}=    Evaluate
    ...    ' / '.join(l.strip() for l in $result[0].splitlines() if l.strip() and 'WAKESRC' not in l and 'wakeup_sources' not in l and not l.strip().endswith('#'))
    RETURN    ${table}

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
    [Documentation]    Send the magic packet, wait for the DUT to come back, then
    ...                guarantee a root shell. On edm-imx6 the FEC magic-packet wake
    ...                returns the board via a full reset/reboot (~50s: U-Boot -> kernel
    ...                -> systemd), NOT an S3 resume - verified 2026-09-15: the console
    ...                shows the boot sequence (getty/weston/UTMP), not "PM: suspend exit".
    ...                Console-triggered resume does work (TS12 suspend loop passes), so
    ...                this is specific to FEC WoL. So accept either outcome: a clean
    ...                resume marker, or a reboot that lands back at the login prompt.
    ...                Waiting for one of those BEFORE touching the console is also what
    ...                keeps Ensure Serial Root Shell's Ctrl-C from landing during U-Boot
    ...                autoboot (the login prompt only appears once boot is well past it).
    [Arguments]    ${dut_mac}
    Send Magic Packet    ${CONSOLE_ETH_INF}    ${dut_mac}
    ${wake_pattern}=    Set Variable    ${WAKEUP_WORD}|${LOGIN_PROMPT}
    ${wakenup_msg}=    Read Serial Until Regexp    ${wake_pattern}    ${WOL_WAKE_TIMEOUT}
    Log    ${wakenup_msg}    console=${DEBUG_LOG}
    ${resumed}=    Run Keyword And Return Status    Should Contain    ${wakenup_msg}    ${WAKEUP_WORD}
    IF    ${resumed}
        Log    WoL: DUT resumed from suspend (S3 resume marker seen)    console=${DEBUG_LOG}
    ELSE
        Should Contain    ${wakenup_msg}    ${LOGIN_PROMPT}
        ...    msg=DUT did not wake within ${WOL_WAKE_TIMEOUT}s of the magic packet (no resume marker and no login prompt). Console showed: ${wakenup_msg}
        Log    WoL: magic packet woke the DUT via reboot (FEC reset-wake, not S3 resume)    level=WARN    console=${DEBUG_LOG}
    END
    #Board is now at a resumed shell or a post-reboot login prompt (boot done, U-Boot
    #long past), so it is safe to clear the console and log in for the recovery checks.
    Ensure Serial Root Shell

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

Wait For Wifi Network Recovery
    [Documentation]    After a PM suspend/resume, wlan0 must re-associate and re-acquire a
    ...                DHCP lease before it can route - which takes far longer than the old
    ...                fixed 3s wait, which pinged before wlan0 had an IP and failed with
    ...                "Network is unreachable". This nudges a reconnect scan (as WIFI
    ...                Interface Up Test does) then polls wlan0 for an inet address AND a
    ...                gateway ping until both pass, returning the instant they do and
    ...                failing only if wlan0 never recovers within ${timeout}s. That makes
    ...                the wait adaptive and optimal rather than a fixed guess.
    [Arguments]    ${timeout}=${WIFI_RECOVERY_TIMEOUT}    ${poll}=${WIFI_RECOVERY_POLL}
    #Check the network manager is alive BEFORE judging wlan0. If connman is not
    #running there is nothing to re-associate the radio and no amount of waiting
    #helps, but the failure still reads as "wlan0 did not recover" - which points
    #the reader at the Wi-Fi driver instead of the real cause. Observed in Jenkins
    #build #3: the AP-mode test had persisted a mangled tether SSID, connmand could
    #not parse its settings and exited 1 on every start, so TS10 failed 180s later
    #describing a radio fault that did not exist.
    Connman Should Be Running Before Wifi Recovery
    ${scan_marker}=    Evaluate    'WIFISCAN_' + uuid.uuid4().hex    modules=uuid
    Run Keyword And Ignore Error    Run Serial Command And Wait    connmanctl scan wifi    ${scan_marker}    25
    ${deadline}=    Evaluate    time.monotonic() + float($timeout)    modules=time
    ${addr_log}=    Set Variable    not checked
    ${ping_log}=    Set Variable    not checked
    ${attempt}=    Set Variable    ${0}
    WHILE    True    limit=NONE
        ${now}=    Evaluate    time.monotonic()    modules=time
        IF    ${now} >= ${deadline}    BREAK
        ${attempt}=    Evaluate    ${attempt} + 1
        ${marker}=    Evaluate    'WIFI_' + uuid.uuid4().hex    modules=uuid
        ${remaining}=    Evaluate    $deadline - time.monotonic() - float($WOL_SERIAL_POLL_GUARD)    modules=time
        IF    ${remaining} <= 0    BREAK
        ${addr_log}    ${addr_rc}=    Run Serial Command And Wait
        ...    ip -o -4 addr show ${WIFI_INF} scope global    ${marker}_ADDR    ${remaining}
        ${addr_ok}=    Evaluate    int($addr_rc) == 0 and re.search(r'inet\\s+\\d+\\.\\d+\\.\\d+\\.\\d+', $addr_log) is not None    modules=re
        IF    ${addr_ok}
            ${remaining}=    Evaluate    $deadline - time.monotonic() - float($WOL_SERIAL_POLL_GUARD)    modules=time
            IF    ${remaining} < 1.0    BREAK
            ${ping_log}    ${ping_rc}=    Run Serial Command And Wait
            ...    ping -I ${WIFI_INF} -c 1 -W 2 ${IP_GATEWAY}    ${marker}_PING    ${remaining}
            ${ping_ok}=    Evaluate    int($ping_rc) == 0 and '1 received' in $ping_log
            IF    ${ping_ok}
                Log    wlan0 recovered on attempt ${attempt}: ${addr_log}    console=${DEBUG_LOG}
                RETURN
            END
        END
        Log    wlan0 not ready (attempt ${attempt}): address=${addr_log}    console=${DEBUG_LOG}
        ${sleep_for}=    Evaluate    min(float($poll), max(0.0, $deadline - time.monotonic() - float($WOL_SERIAL_POLL_GUARD)))    modules=time
        IF    ${sleep_for} > 0    Sleep    ${sleep_for}
    END
    Fail    wlan0 did not recover (inet + gateway ping) within ${timeout}s after resume: address=${addr_log}; ping=${ping_log}


Connman Should Be Running Before Wifi Recovery
    [Documentation]    Fail fast and accurately when the network manager is down, rather
    ...                than waiting out the full wlan0 recovery window and reporting a
    ...                radio problem. Names the actual cause and where to look.
    ${state_log}    ${rc}=    Run Serial Command And Wait
    ...    systemctl is-active connman    CONNSTATE    20
    ${alive}=    Run Keyword And Return Status    Should Contain    ${state_log}    active
    IF    not ${alive}
        ${why_log}    ${wrc}=    Run Serial Command And Wait
        ...    systemctl --no-pager status connman | head -6; grep -c ^Tethering.Identifier= /var/lib/connman/settings
        ...    CONNWHY    30
        Fail    connman is NOT running, so wlan0 cannot re-associate and no timeout will help. This is not a Wi-Fi driver fault. A mangled tether SSID persisted by the AP-mode test makes connmand fail to parse /var/lib/connman/settings and exit 1 on every start. Console showed: ${why_log}
    END
    Log    connman is active; proceeding to wait for wlan0 recovery    console=${DEBUG_LOG}
