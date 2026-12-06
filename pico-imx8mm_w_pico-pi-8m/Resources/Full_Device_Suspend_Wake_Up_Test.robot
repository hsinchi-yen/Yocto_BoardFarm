=====================================================================================
 Copyright 2024 Technexion Ltd.
 Script name : Full_Device_Suspend_Wake_Up_Test.robot
 Purpose     : TS12 suspend/resume reliability - suspend the board, wake it, and
               check every device returned. Repeat.
-------------------------------------------------------------------------------------
 Rewritten 20260816. The round loop, the device checks and the result table were a
 copy of the cold boot test's, reached into by name with a
 Full_Device_Power_ON_OFF_Test. prefix. They are shared now, and this file keeps
 only the suspend and the wake.
=====================================================================================


*** Settings ***
Library           Collections
Library           Process
Resource          ../Resources/Common_Params.robot
Resource          ../Resources/Device_Reliability_Cycle.robot


*** Keywords ***
Full device Suspend Wake Up Test
    [Documentation]    TS12 suspend/resume reliability run.
    [Arguments]    ${LOOP_COUNT}
    Run Reliability Cycles    ${LOOP_COUNT}    Suspend And Resume DUT

Suspend And Resume DUT
    [Documentation]    Put the board into suspend and wake it again.
    ...                The devices are re-checked afterwards because suspend is
    ...                where they are most likely not to come back: unlike a boot,
    ...                nothing re-probes the bus, so a driver that resumes badly
    ...                leaves the interface gone with the system otherwise healthy.
    ...                The Ethernet address survives a suspend, so the network wait
    ...                that follows normally returns at once here.
    ...                Uses its own suspend/wake pair below rather than Set Resume
    ...                DUT from Console And Set DUT to Sleep / Wake Up DUT from
    ...                Sleep (Suspend_Resume_Eth_Check.robot), because those assert
    ...                the board has NOT yet woken at the suspend-entry check - the
    ...                right behaviour for TS10 and Pwr_Consumption_Meas, which need
    ...                a sustained low-power state. This test only cares whether
    ...                devices survive the cycle, not whether the board stayed
    ...                asleep for any particular duration.
    Log    \nSuspending system ......    console=${DEBUG_LOG}
    Suspend DUT Console Only
    Confirm DUT Resumed
    Log    \nResumed from suspend    console=${DEBUG_LOG}

Suspend DUT Console Only
    [Documentation]    Trigger suspend from the console. Does not wait for or assert
    ...                on any kernel log marker ("Suspending console(s)" etc) - this
    ...                board does not reliably emit one on this trigger path, unlike
    ...                the WoL-armed path in Suspend_Resume_Eth_Check.robot. Confirmed
    ...                live 2026-09-04: a direct 65s raw serial watch (25s after
    ...                triggering suspend, 40s more after a wake key) showed neither
    ...                "Suspending console(s)" nor "PM: suspend exit" at any point,
    ...                even though the board demonstrably did both - the shell
    ...                blocked with zero output for the first 25s (real suspend, not
    ...                a fast self-wake) and then responded again after the wake key
    ...                (real resume). Pattern-matching that text is therefore the
    ...                wrong way to verify this path; Confirm DUT Resumed checks
    ...                functionally instead - whether the shell actually runs a
    ...                command afterwards - which does not depend on what, if
    ...                anything, the kernel printed along the way.
    SerialLibrary.Write Data    echo enabled >/sys/class/tty/$(awk '{print $1}' </proc/consoles)/power/wakeup${\n}
    Sleep    1
    SerialLibrary.Read All Data    UTF-8
    SerialLibrary.Write Data    echo mem >/sys/power/state${\n}
    #No read here: the console is silent while genuinely suspended (see above), so
    #there is nothing useful to wait for before Confirm DUT Resumed sends a wake key.
    Sleep    2

Confirm DUT Resumed
    [Documentation]    Wake the DUT and confirm functionally that the shell is
    ...                responsive again, rather than matching a kernel log marker
    ...                this path does not reliably produce (see Suspend DUT Console
    ...                Only). Sends a wake key, then runs a uniquely-marked no-op
    ...                and waits (bounded) for that marker - the same Run Serial
    ...                Command And Wait pattern already used throughout this suite
    ...                for exactly this "is the shell actually back" check.
    SerialLibrary.Write Data    ${\n}
    Sleep    0.2
    SerialLibrary.Write Data    ${\n}
    ${marker}=    Evaluate    'TS12_WAKE_' + uuid.uuid4().hex    modules=uuid
    Run Serial Command And Wait    true    ${marker}    20
