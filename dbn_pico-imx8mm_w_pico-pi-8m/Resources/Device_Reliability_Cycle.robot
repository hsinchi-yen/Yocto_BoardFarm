=====================================================================================
 Copyright 2026 Technexion Ltd.
 Script name : Device_Reliability_Cycle.robot
 Purpose     : The loop the TS12 reliability tests share - check every device,
               restart the board, wait for it to come back, repeat.
 Created     : 20260816
-------------------------------------------------------------------------------------
 The cold boot, reboot and suspend/resume tests differ only in how they restart
 the board. Everything else - which devices to look for, how to count the rounds,
 how to report - was copied into all three, so a fix to one never reached the
 others. That shared part lives here now, and each test supplies its own restart.
=====================================================================================


*** Settings ***
Library           Collections
Library           String
Resource          ../Resources/Common_Params.robot


*** Variables ***
#Devices checked after every restart, and what proves each one came back.
#One row per device keeps the check list readable and makes adding a device a
#one-line change rather than a new copy of a 30-line keyword.
#Audio removed 2026-09-03: this board has no sound card (confirmed - `aplay -l`
#always reports "no soundcards found"), so it can never satisfy ${SND_CARD_DEV}
#and was failing every round of every TS12 reliability test for a device that
#was never going to appear. DEVICE_COMMAND/DEVICE_EVIDENCE below keep their
#Audio entries since nothing reads them once Audio is out of this list.
@{RELIABILITY_DEVICES}      LAN1    WIFI    BT    USB

#The Wi-Fi command looks for any interface the 802.11 stack registered, rather
#than for a name. The SOMs in this family ship with either an NXP IW416, which
#comes up as mlan0, or a QCA9377, which comes up as wlan0, and the same test has
#to serve both. A phy80211 directory is what both have in common, and asking the
#board rather than a variable also means the answer is current for the round being
#checked instead of whatever Suite Setup saw twenty reboots ago.
#LAN1 selects the interface on the board, not from ${ETH_INF}. This table is a
#*** Variables *** dict, so ${ETH_INF} here is interpolated when the file is
#PARSED - capturing its default, before Ensure Eth Interface Detected has run.
#That is why every restart check ran `addr show end0` and failed with
#Device "end0" does not exist even though detection had correctly found eth0:
#a Set Suite Variable cannot reach back into an already-parsed table. The FEC is
#always at device-tree address 30be0000.ethernet whatever the netdev is called
#(end0 on Debian 12, eth0 on Debian 13/Yocto), so ask the board - the same
#reasoning the WIFI entry below already documents.
&{DEVICE_COMMAND}
...    LAN1=for n in /sys/class/net/*; do case "$(readlink -f $n/device 2>/dev/null)" in *30be0000.ethernet*) ip -o -4 addr show "$(basename $n)" scope global;; esac; done
...    WIFI=for n in /sys/class/net/*; do [ -d "$n/phy80211" ] && [ -s "$n/address" ] && echo "WIFI_OK $(basename $n) $(cat $n/address)"; done
...    BT=hciconfig ${BT_INF}
...    Audio=aplay -l

#What each reply must contain. Chosen so that a missing device cannot produce it.
#That is easy to get wrong: `ip link show mlan0` prints the interface name in its
#error text as well - Device "mlan0" does not exist. - so matching on the name
#would have passed for an interface that had gone. WIFI_OK is printed only by the
#loop above, and only for an interface that both registered with the 802.11 stack
#and has an address.
&{DEVICE_EVIDENCE}
...    LAN1=inet
...    WIFI=WIFI_OK
...    BT=BD Address
...    Audio=${SND_CARD_DEV}

#How long the board is given to hold an address again after a restart. Measured
#on 2026-08-16 over twelve restarts - four cold boots, four reboots, four
#suspend/resumes - and in every one the address was already there by the time the
#console reached a shell. This is a ceiling for a board that is struggling, not a
#wait: the check returns the moment the address appears.
${NETWORK_READY_TIMEOUT}    60

#Settling time after the console comes back, before the devices are inspected.
${POST_RESTART_SETTLE}      5


*** Keywords ***
Run Reliability Cycles
    [Documentation]    Check every device, restart the board, and repeat ${rounds}
    ...                times. ${restart_keyword} names the keyword that performs the
    ...                restart, which is the only thing the three TS12 tests do
    ...                differently.
    [Arguments]    ${rounds}    ${restart_keyword}
    Reset Reliability Counters

    ${restart_failures}=    Create List
    Set Test Variable    ${RESTART_FAILURES}    ${restart_failures}

    FOR    ${round}    IN RANGE    1    ${rounds} + 1
        Log    \n===== round ${round} of ${rounds} =====    console=${DEBUG_LOG}
        #Every round starts from a known console. These tests restart the board
        #tens of times, and a single round that leaves the shell mid-command would
        #otherwise be indistinguishable from a board that stopped answering: each
        #later round would read nothing back and record every device as missing.
        Clear Serial Console
        Wait For Network Ready
        Check All Devices
        Log    \n----- restarting: ${restart_keyword} -----    console=${DEBUG_LOG}
        #Continue-on-failure (2026-09-04, at the user's request): this call used to
        #be unwrapped, so one restart that never came back (e.g. Cold Boot DUT's own
        #"did not reach a login prompt" assertion) killed the whole loop on the
        #spot - round 1 failing meant rounds 2-20 were never attempted, and there
        #was no way to tell a one-off flake from a restart that fails every time.
        #Wrapping it lets every round get its own independent attempt; Clear Serial
        #Console and Check All Devices at the top of the next round already handle
        #a DUT left dead by a failed restart without raising, and the per-device
        #tally below still records the fallout.
        ${restart_status}    ${restart_msg}=    Run Keyword And Ignore Error    Run Keyword    ${restart_keyword}
        IF    '${restart_status}' == 'FAIL'
            Append To List    ${RESTART_FAILURES}    ${round}
            Run Keyword And Continue On Failure    Fail
            ...    Round ${round}'s restart (${restart_keyword}) did not complete: ${restart_msg}
        END
        Sleep    ${POST_RESTART_SETTLE}
    END

    IF    ${RESTART_FAILURES}
        Log    Restart failures: ${RESTART_FAILURES} of ${rounds} rounds (${restart_keyword} itself did not complete) - see the per-device table below for what each round left behind    level=WARN    console=${DEBUG_LOG}
    END

    #One last look, so the state the board is left in is also recorded rather than
    #only the state it was in before the final restart.
    Wait For Network Ready
    Check All Devices
    Report Reliability Results    ${rounds}

Recover DUT After Reliability Test
    [Documentation]    Contain failures from reboot/power/suspend loops. Preserve
    ...                the original test verdict, but recover the shared DUT once so
    ...                later cases do not become duplicates of the same outage.
    #Clear the console before judging the board. A wedged shell and a dead board
    #look identical from here - both return nothing - but only one of them needs
    #the power cutting, and cutting it costs the better part of a minute.
    Clear Serial Console
    ${online}=    Probe DUT Root Shell    8
    IF    ${online}
        Set Suite Variable    ${DUT_OFFLINE}    ${False}
        RETURN
    END

    Log    DUT shell unavailable after reliability test; performing one bounded cold-boot recovery
    ...    level=WARN    console=${DEBUG_LOG}
    ${recover_status}    ${recover_detail}=    Run Keyword And Ignore Error    Cold Boot DUT
    ${online}=    Probe DUT Root Shell    15
    IF    ${online}
        Set Suite Variable    ${DUT_OFFLINE}    ${False}
        Log    DUT recovered; later cases remain valid    console=${DEBUG_LOG}
        RETURN
    END

    Set Suite Variable    ${DUT_OFFLINE}    ${True}
    Fail    DUT remained offline after one recovery power cycle. Recovery result: ${recover_status}: ${recover_detail}

Reset Reliability Counters
    [Documentation]    Start every run from zero, so counts cannot carry over
    ...                between the three TS12 tests in one suite run.
    ${passes}=    Create Dictionary
    ${failures}=    Create Dictionary
    FOR    ${device}    IN    @{RELIABILITY_DEVICES}
        Set To Dictionary    ${passes}      ${device}    ${0}
        Set To Dictionary    ${failures}    ${device}    ${0}
    END
    Set Test Variable    ${RELIABILITY_PASSES}      ${passes}
    Set Test Variable    ${RELIABILITY_FAILURES}    ${failures}
    Set Test Variable    ${USB_BASELINE_COUNT}      ${-1}

Check All Devices
    [Documentation]    Look for every device once, recording each result. A device
    ...                that is missing does not stop the others being checked - the
    ...                point of a reliability run is the tally, not the first fault.
    FOR    ${device}    IN    @{RELIABILITY_DEVICES}
        Run Keyword And Continue On Failure    Detect Device    ${device}
    END

Detect Device
    [Documentation]    Confirm one device is present after a restart.
    ...                This is a presence check, deliberately: the question a
    ...                reliability round asks is whether the device enumerated
    ...                again, not whether it can carry traffic. Association,
    ...                throughput and the rest belong to their own test cases,
    ...                and folding them in here would report a quiet AP as a
    ...                board that failed to boot.
    ...                For Wi-Fi in particular that is the whole point: whether the
    ...                interface comes back after every power cycle, reboot and
    ...                resume is a question about the driver and the kernel, and it
    ...                should not depend on an access point being reachable.
    [Arguments]    ${device}
    IF    '${device}' == 'USB'
        Detect USB Storage
        RETURN
    END

    ${log}    ${rc}=    Run Serial Command And Wait
    ...    ${DEVICE_COMMAND}[${device}]    DETECT_RC    30
    #Both signals have to agree: the command has to succeed, and its reply has to
    #carry the evidence. Either alone can be fooled - `ip link show` exits 1 for a
    #missing interface but still prints its name, and a command can exit 0 having
    #found nothing.
    ${found}=    Run Keyword And Return Status
    ...    Should Contain    ${log}    ${DEVICE_EVIDENCE}[${device}]
    ${present}=    Evaluate    ${found} and '${rc}' == '0'
    Record Detection    ${device}    ${present}
    ...    ${device} did not come back after the restart (exit ${rc}). Console showed:\n${log}

Detect USB Storage
    [Documentation]    Count the USB disks and require the count to hold.
    ...                The first round records what is attached; later rounds
    ...                compare against it, so the test reports a stick that
    ...                stopped enumerating rather than needing to be told in
    ...                advance how many there are.
    #The count is echoed inside a marker rather than read as a bare number: the
    #reply also carries the console's echo of the command and the prompt, and a
    #loose digit match picks those up too.
    ${log}    ${rc}=    Run Serial Command And Wait
    ...    echo "USBDISKS=$(lsblk -dn -o NAME,TRAN | grep -c usb)"    USBCOUNT_RC    30
    @{numbers}=    Get Regexp Matches    ${log}    USBDISKS=(\\d+)    1
    ${count}=    Set Variable    ${0}
    IF    ${numbers}
        ${count}=    Convert To Integer    ${numbers}[-1]
    END

    IF    ${USB_BASELINE_COUNT} < 0
        Set Test Variable    ${USB_BASELINE_COUNT}    ${count}
        Log    USB baseline recorded: ${count} disk(s)    console=${DEBUG_LOG}
        IF    ${count} == 0
            Log    No USB storage attached - the USB rounds will only confirm that stays true
            ...    console=${DEBUG_LOG}
        END
    END

    ${held}=    Evaluate    ${count} == ${USB_BASELINE_COUNT}
    Record Detection    USB    ${held}
    ...    USB storage count changed: ${count} now, ${USB_BASELINE_COUNT} at the start

Record Detection
    [Documentation]    Tally one result and fail the round when the device is absent.
    [Arguments]    ${device}    ${present}    ${message}
    IF    ${present}
        ${n}=    Evaluate    ${RELIABILITY_PASSES}[${device}] + 1
        Set To Dictionary    ${RELIABILITY_PASSES}    ${device}    ${n}
        Log    ${device} present (${n} so far)    console=${DEBUG_LOG}
    ELSE
        ${n}=    Evaluate    ${RELIABILITY_FAILURES}[${device}] + 1
        Set To Dictionary    ${RELIABILITY_FAILURES}    ${device}    ${n}
        Log    ${device} MISSING (${n} so far)    console=${DEBUG_LOG}
        Fail    ${message}
    END

Wait For Network Ready
    [Documentation]    Wait until ${ETH_INF} holds an address again.
    ...                The device checks used to run straight after the restart with
    ...                no wait at all, which turns "DHCP has not answered yet" into
    ...                "Ethernet is not detected". Measurement says the address is
    ...                already there by the time the console reaches a shell, so
    ...                this normally returns at once; the timeout only matters on a
    ...                board that is genuinely struggling, and then it says so.
    ${deadline}=    Evaluate    int(${NETWORK_READY_TIMEOUT} / 2)
    FOR    ${attempt}    IN RANGE    1    ${deadline} + 1
        ${log}    ${rc}=    Run Serial Command And Wait
        ...    ip -o -4 addr show ${ETH_INF} scope global    NETRDY_RC    20
        ${ready}=    Run Keyword And Return Status
        ...    Should Match Regexp    ${log}    inet\\s+\\d+\\.\\d+\\.\\d+\\.\\d+
        IF    ${ready}
            @{addr}=    Get Regexp Matches    ${log}    inet\\s+(\\d+\\.\\d+\\.\\d+\\.\\d+)    1
            Log    ${ETH_INF} ready after ${attempt} check(s): ${addr}[0]    console=${DEBUG_LOG}
            RETURN
        END
        Sleep    1
    END
    Log    ${ETH_INF} still has no address after ${NETWORK_READY_TIMEOUT}s
    ...    console=${DEBUG_LOG}

Report Reliability Results
    [Documentation]    Print the tally and fail the test unless every device was
    ...                present in every round.
    ...                The previous version called a device PASS whenever its
    ...                failure count was zero. A device whose check never ran - the
    ...                Wi-Fi one raised "no keyword found" before it could count
    ...                anything - therefore reported PASS with zero successes. The
    ...                verdict now needs the successes to be there.
    [Arguments]    ${rounds}
    ${expected}=    Evaluate    ${rounds} + 1
    ${summary}=    Create List    ${EMPTY}
    ...    ==================================================
    ...    device${SPACE*3}pass${SPACE*3}fail${SPACE*3}expected${SPACE*3}result
    ...    --------------------------------------------------
    ${all_good}=    Set Variable    ${True}
    FOR    ${device}    IN    @{RELIABILITY_DEVICES}
        ${p}=    Set Variable    ${RELIABILITY_PASSES}[${device}]
        ${f}=    Set Variable    ${RELIABILITY_FAILURES}[${device}]
        ${ok}=    Evaluate    ${f} == 0 and ${p} == ${expected}
        ${verdict}=    Set Variable If    ${ok}    PASS    FAIL
        ${all_good}=    Evaluate    ${all_good} and ${ok}
        #Single spaces only in the format string: Robot splits an argument on two
        #or more consecutive spaces, so the column padding has to come from the
        #field widths rather than from literal gaps.
        ${row}=    Evaluate
        ...    "%-8s %6s %6s %10s %s" % ($device, $p, $f, $expected, $verdict)
        Append To List    ${summary}    ${row}
    END
    Append To List    ${summary}    ==================================================
    ${text}=    Catenate    SEPARATOR=\n    @{summary}
    Log    ${text}    console=${DEBUG_LOG}

    Should Be True    ${all_good}
    ...    Not every device was present in every round - see the table above
