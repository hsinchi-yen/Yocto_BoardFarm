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

 Wake path reworked 20260912. The wake was a console keypress on every board; it is
 now an RTC alarm wherever the board has one. See Suspend DUT And Wait For Resume.
=====================================================================================


*** Settings ***
Library           Collections
Library           Process
Resource          ../Resources/Common_Params.robot
Resource          ../Resources/Device_Reliability_Cycle.robot


*** Variables ***
#How long the board stays suspended on the RTC path. Long enough to be a real
#suspend - the kernel freezes tasks and powers domains down well inside this - and
#short enough that a multi-round loop is not dominated by the waiting.
${TS12_SUSPEND_SECONDS}=    20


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
    Suspend DUT And Wait For Resume
    Confirm DUT Resumed
    Log    \nResumed from suspend    console=${DEBUG_LOG}

Suspend DUT And Wait For Resume
    [Documentation]    Suspend the board and get it back, by whichever wake source
    ...                this board actually has.
    ...
    ...                An RTC alarm is used where one exists, because the console
    ...                keypress this test used to rely on is not a timely wake source
    ...                on every board. Measured on edm-g-8mm 2026-09-11: the board
    ...                suspended and resumed correctly, but the shell only came back
    ...                roughly 250s after the keypress - the wireless resume path logs
    ...                "HIFsuspendwow TODO", i.e. it is a stub - while Confirm DUT
    ...                Resumed waited 20s. TS12 was therefore failing a board that had
    ...                passed the thing it was testing, just slowly.
    ...
    ...                rtcwake arms the alarm, enters mem, and returns only once the
    ...                board has resumed, so the wait ends on the shell's own exit
    ...                status instead of a guess. Measured with a 20s alarm 2026-09-12:
    ...                edm-g-8mm 22.0s and 22.3s round trip, edm-g-8mp 25.1s, rc=0 on
    ...                every attempt.
    ...
    ...                Not every board has an RTC. Confirmed on the pico-imx8mm Debian
    ...                image 2026-09-12: /sys/class/rtc is empty, there is no /dev/rtc*
    ...                and dmesg mentions no rtc driver, so rtcwake exits 1 immediately
    ...                with "unable to find device". That board keeps the console-key
    ...                path, which is not a hardship there - the same day, its console
    ...                wake answered in under 0.1s. Hence the probe rather than a
    ...                per-board constant: the suite picks the wake source the board
    ...                in front of it can offer.
    ${rtc}=    Get RTC Wake Device
    IF    '${rtc}' == '${EMPTY}'
        Suspend DUT Via Console Wake
    ELSE
        Suspend DUT Via RTC Alarm    ${rtc}
    END

Get RTC Wake Device
    [Documentation]    Name the RTC this board can wake from, or return empty if it
    ...                has none. Wants both halves - rtcwake installed, and an RTC
    ...                exposing a wakealarm - because either one alone is useless.
    ...                Deliberately does not assert on the exit status: "this board
    ...                has no RTC" is an answer, not a failure.
    ${log}    ${rc}=    Run Serial Command And Wait
    ...    command -v rtcwake >/dev/null 2>&1 && for r in /sys/class/rtc/rtc*; do [ -e "$r/wakealarm" ] && echo TS12_RTCDEV=$(basename $r) && break; done    TS12_RTCPROBE    30
    ${dev}=    Get Regexp Matches    ${log}    TS12_RTCDEV=(rtc\\d+)    1
    IF    not ${dev}
        Log    No usable RTC wakealarm on this DUT - using the console-key wake path    console=${DEBUG_LOG}
        RETURN    ${EMPTY}
    END
    Log    Wake source for TS12: ${dev}[-1] via rtcwake    console=${DEBUG_LOG}
    RETURN    ${dev}[-1]

Suspend DUT Via RTC Alarm
    [Documentation]    Suspend with an RTC alarm armed, and block until the board is
    ...                back. The console is still enabled as a wakeup source first:
    ...                it is not the wake this path depends on any more, but it leaves
    ...                the keypress Confirm DUT Resumed sends able to rescue a board
    ...                whose alarm did not fire, instead of that board staying down
    ...                for the rest of the run.
    ...                The budget is a ceiling for a suspend that never comes back,
    ...                not a duration - a healthy cycle returns ~5s after the alarm.
    ...
    ...                The round trip is timed as well as status-checked, because an
    ...                exit status of 0 on its own does not prove the board stayed
    ...                down: a spurious wake seconds into the alarm also returns 0,
    ...                and TS12 would then report a pass for a suspend that barely
    ...                happened. Half the alarm is the floor - far enough below the
    ...                measured 22-25s round trips to leave normal variation alone,
    ...                and far enough above zero to catch a board that never slept.
    [Arguments]    ${rtc}
    SerialLibrary.Write Data    echo enabled >/sys/class/tty/$(awk '{print $1}' </proc/consoles)/power/wakeup${\n}
    Sleep    1
    SerialLibrary.Read All Data    UTF-8
    ${budget}=    Evaluate    int(${TS12_SUSPEND_SECONDS}) + 180
    ${t0}=    Evaluate    time.monotonic()    modules=time
    ${log}    ${rc}=    Run Serial Command And Wait
    ...    rtcwake -d ${rtc} -m mem -s ${TS12_SUSPEND_SECONDS}    TS12_RTCWAKE    ${budget}
    ${elapsed}=    Evaluate    round(time.monotonic() - ${t0}, 1)    modules=time
    Log    suspend round trip: ${elapsed}s (alarm ${TS12_SUSPEND_SECONDS}s)    console=${DEBUG_LOG}
    Should Be Equal    ${rc}    0
    ...    rtcwake could not suspend and resume the DUT on ${rtc}. Console showed: ${log}
    ${floor}=    Evaluate    int(${TS12_SUSPEND_SECONDS}) / 2
    Should Be True    ${elapsed} >= ${floor}
    ...    The DUT was back after ${elapsed}s of a ${TS12_SUSPEND_SECONDS}s alarm - it did not stay suspended.

Suspend DUT Via Console Wake
    [Documentation]    Trigger suspend from the console, for boards with no RTC. Does
    ...                not wait for or assert on any kernel log marker ("Suspending
    ...                console(s)" etc) - this board does not reliably emit one on this
    ...                trigger path, unlike the WoL-armed path in
    ...                Suspend_Resume_Eth_Check.robot. Confirmed live 2026-09-04: a
    ...                direct 65s raw serial watch (25s after triggering suspend, 40s
    ...                more after a wake key) showed neither "Suspending console(s)"
    ...                nor "PM: suspend exit" at any point, even though the board
    ...                demonstrably did both - the shell blocked with zero output for
    ...                the first 25s (real suspend, not a fast self-wake) and then
    ...                responded again after the wake key (real resume).
    ...                Pattern-matching that text is therefore the wrong way to verify
    ...                this path; Confirm DUT Resumed checks functionally instead -
    ...                whether the shell actually runs a command afterwards - which
    ...                does not depend on what, if anything, the kernel printed along
    ...                the way.
    SerialLibrary.Write Data    echo enabled >/sys/class/tty/$(awk '{print $1}' </proc/consoles)/power/wakeup${\n}
    Sleep    1
    SerialLibrary.Read All Data    UTF-8
    SerialLibrary.Write Data    echo mem >/sys/power/state${\n}
    #No read here: the console is silent while genuinely suspended (see above), so
    #there is nothing useful to wait for before Confirm DUT Resumed sends a wake key.
    Sleep    ${TS12_SUSPEND_SECONDS}

Confirm DUT Resumed
    [Documentation]    Confirm functionally that the shell is responsive again, rather
    ...                than matching a kernel log marker this path does not reliably
    ...                produce (see Suspend DUT Via Console Wake). Sends a wake key
    ...                first: on the console path that is the wake, and on the RTC path
    ...                it is the rescue for an alarm that did not fire.
    ...                The resume floods the console with driver dmesg - eth0's
    ...                "IEEE 1588-2008 Advanced Timestamp supported", PM resume lines -
    ...                which swamps a single marker probe: the board is genuinely back
    ...                at a shell ("console recovered: SHELL") but the marker echo is
    ...                buried in the burst. So wake, wait for that burst to pass and
    ...                drain it, then retry a uniquely-marked no-op until the shell
    ...                answers on a clean prompt.
    SerialLibrary.Write Data    ${\n}
    Sleep    0.2
    SerialLibrary.Write Data    ${\n}
    #Let the resume complete and its dmesg burst finish (returns once the console has
    #been quiet for a couple of seconds), then flush it so the probe below reads a
    #clean prompt instead of the middle of the driver flood.
    Wait For Serial Quiet    quiet=3    timeout=45
    Reset Input Buffer    ${SERIAL_PORT}
    ${ok}=    Set Variable    ${False}
    FOR    ${attempt}    IN RANGE    1    4
        ${marker}=    Evaluate    'TS12_WAKE_' + uuid.uuid4().hex    modules=uuid
        ${status}    ${out}=    Run Keyword And Ignore Error
        ...    Run Serial Command And Wait    true    ${marker}    25
        IF    '${status}' == 'PASS'
            ${ok}=    Set Variable    ${True}
            Exit For Loop
        END
        Reset Input Buffer    ${SERIAL_PORT}
        Sleep    2
    END
    Should Be True    ${ok}    DUT did not answer a shell probe after resume (3 attempts)
