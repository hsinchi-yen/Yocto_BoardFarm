=====================================================================================
 Copyright 2024 Technexion Ltd.
 Script name : Full_Device_Power_ON_OFF_Test.robot
 Purpose     : TS12 cold boot reliability - cut the power, bring it back, and
               check every device returned. Repeat.
-------------------------------------------------------------------------------------
 Rewritten 20260816. This file used to carry the whole reliability engine - five
 near-identical Detect keywords, the round counters, and the result table - which
 the reboot and suspend tests then reached into by name. That engine now lives in
 Device_Reliability_Cycle.robot and all three tests share it; this file keeps only
 what is specific to a cold boot.
=====================================================================================


*** Settings ***
Library           Collections
Resource          ../Resources/Common_Params.robot
Resource          ../Resources/Device_Reliability_Cycle.robot


*** Variables ***
#How long a cold boot is given to reach a login prompt.
${BOOT_TIMEOUT}          180
${BOOT_POLL_INTERVAL}    3
${BOOT_ACTIVE_PROBE_DELAY}    15

#Seconds the power stays off. Long enough for the rails to discharge: a cycle too
#short leaves the board running, and the test then measures a reboot that never
#happened.
${POWER_OFF_SECONDS}     3


*** Keywords ***
Full device ON OFF
    [Documentation]    TS12 cold boot reliability run.
    [Arguments]    ${LOOP_COUNT}
    Run Reliability Cycles    ${LOOP_COUNT}    Cold Boot DUT

Cold Boot DUT
    [Documentation]    Drop the DUT's power through the relay, restore it, and wait
    ...                for the board to come back to a shell.
    Log    \nSystem POWER OFF ......    console=${DEBUG_LOG}
    SerialLibrary.Reset Input Buffer    ${SERIAL_PORT}
    DUT Device OFF
    Sleep    ${POWER_OFF_SECONDS}
    DUT Device ON
    Log    \nSystem POWER ON ......    console=${DEBUG_LOG}

    #This rig's console adapter shares power with the DUT relay circuit, so
    #the SerialLibrary connection opened in Suite Setup is stale the instant
    #the DUT is power-cycled - same fix as Power Cycle And Relogin and
    #Perform Flash Image Process with Bmaptool, applied here since this is a
    #third, independent place that power-cycles and then reads immediately.
    Run Keyword And Ignore Error    Delete Port    ${SERIAL_PORT}
    Wait Until Created    ${SERIAL_PORT}    timeout=15 seconds
    Open Serial Port
    Sleep    1

    ${booted}=    Booting time record and wait for login
    Should Be True    ${booted}
    ...    The DUT did not reach a login prompt within ${BOOT_TIMEOUT}s after a cold boot

Booting time record and wait for login
    [Documentation]    Drain and sanitize boot output until either a login prompt
    ...                or an already logged-in root shell appears. Active newlines
    ...                make agetty redraw prompts hidden by OSC/DCS metadata.
    ...                Returns False only when no executable root shell is obtained.
    ...                Also used by SW_Reboot_audio_issue.robot, so the name stays.
    ${start_time}=    Evaluate    time.monotonic()    modules=time
    ${deadline}=      Evaluate    ${start_time} + float(${BOOT_TIMEOUT})
    ${bootlog}=       Set Variable    ${EMPTY}
    ${uboot_boot_sent}=    Set Variable    ${False}

    WHILE    True
        ${now}=    Evaluate    time.monotonic()    modules=time
        IF    ${now} >= ${deadline}
            Log    Timeout: no login prompt within ${BOOT_TIMEOUT} seconds
            ...    console=${DEBUG_LOG}
            RETURN    ${False}
        END

        ${chunk}=    Read Serial Text
        IF    $chunk
            ${bootlog}=    Set Variable    ${bootlog}${chunk}
            Log    ${chunk}    console=${DEBUG_LOG}
        END
        ${state}=    Classify Boot Console State    ${bootlog}
        ${elapsed}=    Evaluate    ${now} - ${start_time}
        IF    '${state}' == 'SHELL'
            #The shell has only just appeared, which is when the tty drops bytes.
            #Settling first stops the probe itself from being the corrupted command.
            Settle Serial Console
            ${ready}=    Probe DUT Root Shell    10
            IF    ${ready}
                ${now}=    Evaluate    time.monotonic()    modules=time
                ${boot_seconds}=    Evaluate    ${now} - ${start_time}
                Log    System boot time: ${boot_seconds} seconds    console=${DEBUG_LOG}
                RETURN    ${True}
            END
            #The probe did not answer. Clear whatever it left behind before the
            #next round reads the console, and drop the accumulated buffer: its
            #stale ${TERMINATOR} would keep this branch reporting SHELL forever.
            Clear Serial Console
            ${bootlog}=    Set Variable    ${EMPTY}
        ELSE IF    '${state}' == 'LOGIN'
            SerialLibrary.Write Data    ${LOGIN_ACC}${\n}
        ELSE IF    '${state}' == 'PASSWORD'
            #A previous hidden-login probe may have been consumed as a username.
            #Blank the password prompt, then provide the real passwordless account.
            SerialLibrary.Write Data    ${\n}
            Sleep    0.5
            SerialLibrary.Write Data    ${LOGIN_ACC}${\n}
        ELSE IF    '${state}' == 'UBOOT'
            ${at_prompt}=    Uboot Prompt May Be Resumed    ${bootlog}
            IF    ${at_prompt} and not ${uboot_boot_sent}
                Log    Warm reboot stopped at U-Boot prompt; issuing one explicit boot command
                ...    level=WARN    console=${DEBUG_LOG}
                SerialLibrary.Write Data    boot${\n}
                ${uboot_boot_sent}=    Set Variable    ${True}
            END
        ELSE
            #Only touch the console after Linux is confirmed. Sending a newline
            #during U-Boot's countdown stops autoboot and creates the very outage
            #this recovery code is meant to contain. Once Linux/agetty owns the
            #console, a newline safely redraws a prompt hidden by OSC/DCS metadata.
            ${may_probe}=    Boot Console May Be Probed
            ...    ${state}    ${elapsed}    ${BOOT_ACTIVE_PROBE_DELAY}
            IF    ${may_probe}
                ${ready}=    Probe DUT Root Shell    3
                IF    ${ready}
                    ${now}=    Evaluate    time.monotonic()    modules=time
                    ${boot_seconds}=    Evaluate    ${now} - ${start_time}
                    Log    System boot time: ${boot_seconds} seconds    console=${DEBUG_LOG}
                    RETURN    ${True}
                END
                SerialLibrary.Write Data    ${\n}
            END
        END

        Sleep    ${BOOT_POLL_INTERVAL}
    END
