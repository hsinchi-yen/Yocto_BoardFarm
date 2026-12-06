=====================================================================================
 Copyright 2026 Technexion Ltd.
 Script name : System_State_Capture.robot
 Purpose     : One snapshot of the board's state, filed as an artifact.
-------------------------------------------------------------------------------------
 Why this exists
 ---------------
 A failing test says what it measured. It does not say what the board looked like at
 the time, and that is the first thing anyone asked to fix it will want. "pca9450-irq
 at 1728/s" is a fact; the interrupt table, the failed units, the kernel log and the
 image it was all running on are what turn it into something actionable.

 So this runs in Suite Teardown, pass or fail, and writes ${OUTPUTDIR}/system_state.log
 - a real file, matched by the job's existing Result/*.log artifact pattern, needing no
 change to the Jenkins configuration.

 Written every run rather than only on failure, for the same reason the idle test logs
 its numbers when it passes: a snapshot is only worth having if there is a previous one
 to compare it against. Two builds' worth of this file can be diffed directly, which is
 what evaluating one kernel against the last actually requires.

 It records what was tested as well as what happened. The image source comes from
 JENKINS_WEB_PATH, which the job already passes in, so a result can be traced back to
 the build it came from without going through the Jenkins parameter page.

 Nothing here asserts. It cannot fail a run that would otherwise have passed, and every
 step is allowed to fail on its own - a board too sick to answer one question should
 still be asked the rest.
=====================================================================================


*** Settings ***
Library           OperatingSystem
Library           DateTime
Resource          ../Resources/Common_Params.robot


*** Variables ***
${STATE_LOG_NAME}       system_state.log
#Bounded so a chatty board cannot produce an artifact nobody will open.
${STATE_MAX_LINES}      120


*** Keywords ***
Capture System State Snapshot
    [Documentation]    Write one system_state.log into the run's output directory.
    ...                Every section is wrapped: this runs in teardown, and a teardown
    ...                that fails turns a passing suite red for a reason that has
    ...                nothing to do with the tests.
    ${path}=    Set Variable    ${OUTPUTDIR}${/}${STATE_LOG_NAME}
    Run Keyword And Ignore Error    Create File    ${path}
    Run Keyword And Ignore Error    Write State Header      ${path}
    Run Keyword And Ignore Error    Write State Sections    ${path}
    Log    System state snapshot written to ${STATE_LOG_NAME}    console=${DEBUG_LOG}


Write State Header
    [Documentation]    What was tested, so the rest can be attributed to something.
    [Arguments]    ${path}
    ${when}=    Get Current Date    result_format=%Y-%m-%d %H:%M:%S
    #Not every run comes from Jenkins, so the image source is optional.
    ${image}=    Get Variable Value    ${JENKINS_WEB_PATH}    (not run from Jenkins)
    Append To File    ${path}    ===== run =====\n
    Append To File    ${path}    captured    ${when}\n
    Append To File    ${path}    image source ${image}\n


Write State Sections
    [Documentation]    The questions worth asking a board that has just been tested.
    ...                Each is one serial round trip, bounded, and appended under a
    ...                heading so two builds' files line up when diffed.
    [Arguments]    ${path}
    Capture Section    ${path}    identity
    ...    uname -a; cat /etc/os-release | head -4; cat /proc/cmdline
    Capture Section    ${path}    device tree - pmic irq pad
    ...    od -An -tx4 --endian=big /sys/firmware/devicetree/base/soc@0/bus@30000000/pinctrl@30330000/pmicirqgrp/fsl,pins 2>/dev/null
    Capture Section    ${path}    boot
    ...    systemd-analyze 2>/dev/null; echo; systemctl --failed --no-pager --no-legend
    Capture Section    ${path}    interrupts
    ...    cat /proc/interrupts
    Capture Section    ${path}    cpu and thermal
    ...    cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor /sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq; for z in /sys/class/thermal/thermal_zone*/temp; do echo "$z $(cat $z)"; done; cat /proc/loadavg
    Capture Section    ${path}    memory
    ...    head -8 /proc/meminfo; grep -E "^(Slab|SUnreclaim|KernelStack|PageTables|Committed_AS):" /proc/meminfo
    Capture Section    ${path}    storage
    ...    df -h / 2>/dev/null | tail -2; cat /sys/block/mmcblk2/device/life_time 2>/dev/null; cat /sys/block/mmcblk2/device/pre_eol_info 2>/dev/null
    Capture Section    ${path}    network interfaces
    ...    ip -o -4 addr show scope global; ip -o link show | cut -d: -f2,3
    Capture Section    ${path}    kernel errors and warnings
    ...    dmesg --level=emerg,alert,crit,err,warn | tail -${STATE_MAX_LINES}
    Capture Section    ${path}    journal errors this boot
    ...    journalctl -b -p err --no-pager 2>/dev/null | tail -40


Capture Section
    [Documentation]    One heading, one command, whatever it printed.
    ...                Failures are recorded in the file instead of raised: a board that
    ...                cannot answer is itself worth knowing about, and the remaining
    ...                sections are still worth collecting.
    [Arguments]    ${path}    ${title}    ${command}
    ${status}    ${output}=    Run Keyword And Ignore Error
    ...    Run Serial Command And Wait    echo SECBEGIN; ${command}    STATECAP    45
    Append To File    ${path}    \n===== ${title} =====\n
    IF    '${status}' == 'PASS'
        ${text}=    Set Variable    ${output}[0]
        ${text}=    Strip Kernel Messages    ${text}
        #Take everything after the *last* SECBEGIN, which the DUT printed itself just
        #before running the command. That is what makes this wrap-proof: the console
        #echoes the whole command line back and folds it at the terminal width, so
        #filtering the echo out by matching on it fails whenever the fold lands
        #mid-token - which it did, leaving half an echoed command in the file. A
        #sentinel the DUT emitted does not care where the echo broke.
        ${text}=    Evaluate    $text.split("SECBEGIN")[-1]
        #chr(10) rather than a "\n" literal: Robot turns the escape into a real
        #newline before Python ever sees the expression, which breaks it in a way
        #that shows up as an empty section rather than as an error.
        ${text}=    Evaluate    chr(10).join(l for l in $text.splitlines() if "STATECAP" not in l and not l.strip().endswith("~#")).strip()
        Append To File    ${path}    ${text}\n
    ELSE
        Append To File    ${path}    (not collected - the DUT did not answer)\n
    END
