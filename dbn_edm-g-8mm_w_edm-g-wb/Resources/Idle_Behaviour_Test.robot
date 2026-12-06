=====================================================================================
 Copyright 2026 Technexion Ltd.
 Test Case   : TS12 Idle Behaviour Test
 Category    : Stability
 Script name : Idle_Behaviour_Test.robot
 Date created: 20260816
-------------------------------------------------------------------------------------
 What this test is for
 ---------------------
 Every other test in the suite asks the board to do something and checks the answer.
 This one asks it to do nothing, and checks that it complies. That is a different
 class of defect, and one the rest of the suite cannot see:

   - a systemd unit stuck in a restart loop
   - an interrupt storm from a misconfigured device
   - a kernel object leak
   - a governor that never scales down
   - a daemon writing to the eMMC forever, shortening its life
   - errors arriving in dmesg with nothing to provoke them

 All of these leave a board that boots, passes every functional test, and is quietly
 wrong. They show up only at rest, and only as a trend over time.

 Why the console goes silent
 ---------------------------
 The suite's standing rule is to poll rather than sleep, because a wait that produces
 no data is waste. This test inverts that, and the reason is the measurement itself:
 every serial command is CPU time on the DUT, a wakeup, and console I/O. Polling the
 board over the console during the window would perturb the very thing being measured.

 So the sampling is pushed onto the DUT, where it runs detached and writes to tmpfs,
 and the harness sleeps with the console untouched. The wait still produces data -
 just not on this side of the wire. The polling rule returns at the end of the window,
 where the sampler's completion marker is waited for rather than assumed.

 Starting state
 --------------
 The board is rebooted first. Idle behaviour depends on what ran before, so without a
 defined starting point the numbers drift with test order and cannot be compared
 between kernel versions - which is the entire point of collecting them.
=====================================================================================


*** Settings ***
Library           Collections
Library           String
Library           ../Libraries/IdleAnalysisLibrary.py
Resource          ../Resources/Common_Params.robot


*** Variables ***
# Timing. Both are overridable with --variable so the same test can serve a short
# smoke check and a long soak without editing anything.
#
# 60 s of settle is measured, not guessed: on this board MemAvailable plateaus by
# about 40 s after login and CPU idle is steady from roughly 45 s, so 60 s clears
# boot with margin. Sampling any earlier measures systemd finishing its work.
${IDLE_SETTLE}              60
# 180 s catches everything except a slow leak. Raise it for a soak run - leak
# detection is the one check here that genuinely improves with a longer window.
${IDLE_WINDOW}              180
${IDLE_PERIOD}              5

# Where the sampler is read from here, and where it lands on the DUT. It is kept
# as an ordinary shell script in the repository rather than embedded in this file:
# a base64 blob cannot be reviewed, its diffs say nothing, and it has to carry a
# hand-written checksum beside it that nothing verifies is still correct. Both the
# encoding and the checksum are computed at run time from the file, so there is no
# constant left to fall out of step with the script.
# ${CURDIR} is this file's own directory, so the path holds wherever Robot is
# started from.
${IDLE_SAMPLER_SRC}         ${CURDIR}${/}scripts${/}idle_sampler.sh
#/tmp, not /home/root. Root's home on this image is /root - /etc/passwd says so -
#and /home/root does not reliably exist, which failed a whole run with three
#checksum retries that could never have succeeded because the directory the file
#was being written into was not there. /tmp is tmpfs, always present, and keeps
#the transfer off the eMMC, whose write count this test is measuring.
${IDLE_SAMPLER_PATH}        /tmp/idle_sampler.sh
${IDLE_SAMPLER_CHUNK}       300

# Thresholds. Every one of these is set from a measured 12.5 minute window on a
# known-good board, then given headroom - not chosen from intuition. The measured
# value is quoted so a future change to a threshold can be argued about with the
# original evidence in view.
#
# measured 96.1 - 97.5 % idle after settle
${IDLE_CPU_MIN}             94
# A crash barrier, and labelled as one: there is no vendor specification for an
# interrupt rate, and there could not be - the right number depends entirely on what
# is wired to the board. This is set well above the busiest interrupt this board
# shows (6915/s, the PMIC) on purpose, so the test reports the board's state without
# failing on a condition that predates it. Lance's call, 2026-08-17, after the storm
# was checked against the one thing that would make it matter here - see
# Verify Console Uart Undamaged below.
${IDLE_IRQ_CEILING}         25000
#
# The interrupt policy that actually says something. A single global number
# cannot express it: on this board arch_timer runs at ~2200/s and is entirely
# correct, while the PMIC runs at ~1700/s and is entirely wrong. Nothing about
# the rate separates them - what separates them is what the device is for.
#
# So the limits below come from what each device should be doing when nothing is
# happening, not from what this board happens to measure today. A PMIC with
# nothing to report should not interrupt at all; 5/s is a trickle allowance, not
# an observation. 30a20000.i2c is the bus the PMIC sits alone on, and costs four
# interrupts per PMIC interrupt, so its limit follows from the same reasoning.
#
# Deliberately absent: arch_timer and the IPIs. Both are supposed to be busy, and
# the IPI rate legitimately varies 855-5227/s between runs here.
#
# Comma separated so a board with different silicon can be re-specified with
# --variable rather than an edit.
${IDLE_QUIET_DEVICES}       pca9450-irq=5,30a20000.i2c=50
#
# Known defects to report without failing on. Empty means everything above is
# enforced, which is the state Lance chose on 2026-08-17: a defect that is real
# and has a known fix should show as a failure rather than as a note nobody acts
# on. Add a name here to downgrade one to a report - with a reason and a date,
# because a waiver with neither is indistinguishable from a threshold quietly
# weakened.
#
# Currently failing, and expected to until the DTS fix lands: pca9450-irq at
# ~1679/s and 30a20000.i2c at ~6718/s. The PCA9450's INT_B pad has no working
# pull-up - pinctrl_pmic is 0x41 where the NXP fix from Peng Fan sets 0x1c0
# ("Need to set PAD PUE and PU together") - so the open-drain line floats low,
# the level-triggered interrupt never deasserts, and the handler wakes forever to
# read an INT1 that is empty on every sample. load average sits at 1.00 on an
# idle board. Nothing here needs changing when that patch arrives; the test simply
# starts passing, and then guards against it coming back.
${IDLE_QUIET_WAIVED}        ${EMPTY}
# measured flat at 73 C across the window
${IDLE_TEMP_RISE_MAX}       5
# measured 396 kB over 12.5 min, nearly all of it in the first 80 s
${IDLE_WRITE_MAX_KB}        2048
# measured Slab +106 kB/min, SUnreclaim flat; 512 leaves 5x headroom
${IDLE_SLAB_SLOPE_MAX}      512
${IDLE_SUNRECLAIM_SLOPE_MAX}    256
# MemAvailable swings a few MB with page cache, so only a real decline should fail
${IDLE_MEM_SLOPE_MIN}       -2048
# a fit this loose is noise, not a trend, and must not be read as a leak
${IDLE_LEAK_R2_MIN}         0.5
${IDLE_PROC_GROWTH_MAX}     5
${IDLE_FD_GROWTH_MAX}       128
# The console UART has no CTS - the port reports RTS|DTR|DSR|CD - so there is no
# hardware flow control on receive, and a 32 byte FIFO at 115200 baud gives the
# driver 2.8 ms to drain it. Whether anything on the board steals enough time to
# miss that window is the one way an interrupt storm would actually hurt this suite,
# so it is measured rather than argued about. Measured zero across 13 rounds and
# roughly 50,000 characters at chunk sizes from 300 to 780, so a handful of events
# is a real change; a single one is not worth a red run.
${IDLE_UART_ERR_MAX}        5

# Warn-only downgrades (2026-09-08, per Lance). On this Debian image both the
# eMMC idle-write volume and the MemAvailable decline exceed the Yocto-calibrated
# thresholds above, but this is expected Debian idle behaviour - NXP's official
# Debian release build shows the same, and it does not stop the board booting
# (journald + apt-daily/man-db timers write during idle; page-cache churn moves
# MemAvailable). So these two are reported as WARNINGS and do not fail the run.
# The thresholds above are left intact - still the known-good Yocto reference,
# still logged every run - so the numbers stay tracked and a real regression is
# still visible; only enforcement of these two specific checks is downgraded.
# Everything else (SUnreclaim/Slab leak, descriptors, interrupts, thermal,
# kernel dmesg, UART) stays a hard failure. Flip either back to ${False} to
# re-enforce it, e.g. once the Debian idle writers are quieted.
${IDLE_WRITE_WARN_ONLY}         ${True}
${IDLE_MEM_SLOPE_WARN_ONLY}     ${True}



*** Keywords ***
Idle Behaviour Test
    [Documentation]    Reboot, let the board settle, then watch it do nothing.
    [Arguments]    ${settle}=${IDLE_SETTLE}    ${window}=${IDLE_WINDOW}
    ...            ${period}=${IDLE_PERIOD}

    Warm Reboot DUT
    #The login prompt is not the end of boot. Drivers keep printing for a while
    #afterwards, and with connman scanning - which it is, once TS08 has run - the
    #console stays busy well past it. Writing into that produces mangled commands:
    #two printf lines arriving as one because the newline between them was lost in
    #the interleaved printk output. Waiting for the line to fall quiet costs a few
    #seconds and removes the whole class of failure.
    Wait For Serial Quiet    quiet=3    timeout=90
    Change Console Log Level
    Wait For Serial Quiet    quiet=2    timeout=30
    #Read before the sampler is pushed, so the transfer's own traffic - the heaviest
    #writing this test does to the console - falls inside the measured span.
    ${oe0}    ${fe0}=    Read Console Uart Counters
    Deploy Idle Sampler

    Log    \nSettling for ${settle}s before sampling ......    console=${DEBUG_LOG}
    Sleep    ${settle}

    ${samples}=    Evaluate    max(3, int(${window}) // int(${period}))
    Start Idle Sampler    ${samples}    ${period}

    Log    Sampling for ${window}s with the console silent ......    console=${DEBUG_LOG}
    Sleep    ${window}
    Wait For Idle Sampler

    ${summary}    ${irq}    ${slab}    ${dmesg}=    Collect Idle Evidence
    ${oe1}    ${fe1}=    Read Console Uart Counters
    Report Idle Evidence    ${summary}    ${irq}    ${slab}    ${dmesg}

    Run Keyword And Continue On Failure    Verify Console Uart Undamaged
    ...    ${oe0}    ${fe0}    ${oe1}    ${fe1}
    Run Keyword And Continue On Failure    Verify CPU Reached Idle       ${summary}
    Run Keyword And Continue On Failure    Verify No Interrupt Storm     ${irq}
    Run Keyword And Continue On Failure    Verify Quiet Devices Are Quiet    ${irq}
    Run Keyword And Continue On Failure    Verify No Memory Leak         ${summary}
    Run Keyword And Continue On Failure    Verify No Descriptor Leak     ${summary}
    Run Keyword And Continue On Failure    Verify Storage Stayed Quiet   ${summary}
    Run Keyword And Continue On Failure    Verify Thermally Stable       ${summary}
    Run Keyword And Continue On Failure    Verify Kernel Stayed Quiet    ${dmesg}


Deploy Idle Sampler
    [Documentation]    Get an intact copy of the sampler onto the DUT.
    ...                Pushed as base64 in chunks: a single console command longer than
    ...                roughly 800 characters never comes back on this tty, and base64
    ...                survives the console without any quoting to get wrong.
    ...
    ...                Writing towards the DUT is the unreliable direction. The console
    ...                echoes every character it receives, so a long burst has the UART
    ...                doing twice the work, and characters do occasionally go missing
    ...                mid-write - 59 of them vanished from the middle of one chunk while
    ...                this was being brought up. That is why the transfer is checksummed
    ...                and retried rather than merely sent: a silently truncated sampler
    ...                would still run, and would report numbers that mean nothing.
    ...
    ...                The checksum is tested before pushing anything, so a second call
    ...                within a run costs one command instead of fourteen.
    ${md5}=    Sampler Md5    ${IDLE_SAMPLER_SRC}
    ${ok}=    Run Keyword And Return Status    Verify Idle Sampler Checksum    ${md5}
    IF    ${ok}
        Log    Idle sampler already present and intact    console=${DEBUG_LOG}
        RETURN
    END
    FOR    ${attempt}    IN RANGE    1    4
        Push Idle Sampler Chunks
        ${ok}=    Run Keyword And Return Status    Verify Idle Sampler Checksum    ${md5}
        IF    ${ok}
            Log    Idle sampler deployed on attempt ${attempt} (md5 ${md5})
            ...    console=${DEBUG_LOG}
            RETURN
        END
        Log    Idle sampler push ${attempt} did not checksum - retrying    console=${DEBUG_LOG}
    END
    Fail    Could not get an intact copy of the idle sampler onto the DUT in 3 attempts.


Push Idle Sampler Chunks
    [Documentation]    One pass of the base64 transfer, no verification.
    ...                The intermediate .b64 is removed afterwards rather than left on
    ...                the DUT: it is twice the size of the script, serves no purpose
    ...                once decoded, and a stale one would be silently appended to if a
    ...                later push ever skipped the rm.
    ${chunks}=    Sampler Chunks    ${IDLE_SAMPLER_SRC}    ${IDLE_SAMPLER_CHUNK}
    Run Serial Command And Wait    rm -f ${IDLE_SAMPLER_PATH}.b64 ${IDLE_SAMPLER_PATH}    IDLERM    30
    FOR    ${chunk}    IN    @{chunks}
        Run Serial Command And Wait
        ...    printf %s ${chunk} >> ${IDLE_SAMPLER_PATH}.b64    IDLEPUT    30
    END
    Run Serial Command And Wait
    ...    base64 -d ${IDLE_SAMPLER_PATH}.b64 > ${IDLE_SAMPLER_PATH} 2>/dev/null; chmod +x ${IDLE_SAMPLER_PATH} 2>/dev/null; rm -f ${IDLE_SAMPLER_PATH}.b64
    ...    IDLEDEC    30


Verify Idle Sampler Checksum
    [Documentation]    Fails unless the DUT holds a byte-for-byte copy of the sampler.
    [Arguments]    ${md5}
    ${log}    ${rc}=    Run Serial Command And Wait    md5sum ${IDLE_SAMPLER_PATH}    IDLEMD5    30
    Should Be Equal    ${rc}    0    No idle sampler on the DUT
    Should Contain    ${log}    ${md5}    Idle sampler checksum does not match


Start Idle Sampler
    [Documentation]    Launch the sampler detached, then let go of the console.
    ...                setsid and a redirected stdin matter here: a job still holding
    ...                the console would be killed the moment anything else wrote to
    ...                it, and would keep the line busy in the meantime.
    ...                The subshell is not decoration. Run Serial Command And Wait
    ...                appends '; echo marker' to read back the exit status, and a
    ...                command ending in '&' followed by ';' is a shell syntax error -
    ...                the parentheses give the '&' something to attach to.
    [Arguments]    ${samples}    ${period}
    ${log}    ${rc}=    Run Serial Command And Wait
    ...    ( setsid nohup bash ${IDLE_SAMPLER_PATH} ${samples} ${period} > /dev/null 2>&1 < /dev/null & )
    ...    IDLESTART    30
    Should Be Equal    ${rc}    0    Could not start the idle sampler
    ${log}    ${rc}=    Run Serial Command And Wait    pgrep -f idle_sample[r].sh | head -1    IDLEPID    30
    Should Match Regexp    ${log}    \\d+
    ...    The idle sampler is not running after being started. Console: ${log}


Wait For Idle Sampler
    [Documentation]    Wait for the sampler's own completion marker.
    ...                The window itself is slept because the wait is the measurement,
    ...                but its end is not assumed: a board that stalled would otherwise
    ...                be reported on with a half-filled sample file.
    ${deadline}=    Evaluate    int(${IDLE_PERIOD}) * 8 + 30
    WHILE    True    limit=${deadline}s
    ...    on_limit_message=Idle sampler never reported completion. It either died or the board stalled during the window.
        ${log}    ${rc}=    Run Serial Command And Wait    tail -1 /tmp/idle.csv    IDLEDONE    30
        IF    'IDLE_SAMPLER_DONE' in '''${log}'''    BREAK
        Sleep    ${IDLE_PERIOD}
    END


Collect Idle Evidence
    [Documentation]    Read back everything the sampler left in tmpfs.
    ${csv}     ${rc}=    Run Serial Command And Wait    cat /tmp/idle.csv        IDLECAT    120
    ${irq0}    ${rc}=    Run Serial Command And Wait    cat /tmp/idle_irq_t0     IDLEI0     60
    ${irq1}    ${rc}=    Run Serial Command And Wait    cat /tmp/idle_irq_t1     IDLEI1     60
    ${slab0}   ${rc}=    Run Serial Command And Wait    cat /tmp/idle_slab_t0    IDLES0     90
    ${slab1}   ${rc}=    Run Serial Command And Wait    cat /tmp/idle_slab_t1    IDLES1     90
    ${dmesg}   ${rc}=    Run Serial Command And Wait    cat /tmp/idle_dmesg_new  IDLEDM     60

    ${summary}=    Summarise Idle    ${csv}
    ${irq}=        Irq Rates      ${irq0}    ${irq1}    ${summary}[span_s]
    ${slab}=       Slab Growth    ${slab0}    ${slab1}
    RETURN    ${summary}    ${irq}    ${slab}    ${dmesg}


Report Idle Evidence
    [Documentation]    Put the whole window in the log, whether it passes or not.
    ...                A passing idle test still carries the numbers a future kernel
    ...                version will be compared against, so they are logged every run
    ...                rather than only on failure.
    [Arguments]    ${summary}    ${irq}    ${slab}    ${dmesg}
    ${block}=    Format Idle Summary    ${summary}
    Log    \n${block}    console=${DEBUG_LOG}

    ${lines}=    Create List    \nbusiest interrupts
    FOR    ${entry}    IN    @{irq}
        ${rate}=    Set Variable    ${entry}[1]
        IF    ${rate} < 1    CONTINUE
        #No two consecutive spaces anywhere in this expression: Robot splits
        #arguments on them, and the tail would be read as Evaluate's modules.
        ${line}=    Evaluate    " {:<26}{:>10.1f}/s".format($entry[0], $rate)
        Append To List    ${lines}    ${line}
    END
    ${text}=    Catenate    SEPARATOR=\n    @{lines}
    Log    ${text}    console=${DEBUG_LOG}

    ${quiet}=    Quiet Device Report    ${irq}    ${IDLE_QUIET_DEVICES}    ${IDLE_QUIET_WAIVED}
    ${text}=    Format Quiet Device Table    ${quiet}
    Log    ${text}    console=${DEBUG_LOG}

    ${lines}=    Create List    \nslab caches that grew (kB)
    FOR    ${entry}    IN    @{slab}
        ${line}=    Evaluate    " {:<26}{:>+10.1f}".format($entry[0], $entry[1])
        Append To List    ${lines}    ${line}
    END
    ${text}=    Catenate    SEPARATOR=\n    @{lines}
    Log    ${text}    console=${DEBUG_LOG}

    Log    \nnew kernel messages during the window:\n${dmesg}    console=${DEBUG_LOG}


Read Console Uart Counters
    [Documentation]    Ask the DUT how many characters its console UART has lost.
    ...                The driver counts this itself: oe is an overrun, meaning the
    ...                receive FIFO filled before the driver drained it and the
    ...                hardware discarded what would not fit; fe is a framing error.
    ...                Taking it from the DUT is better evidence than inferring loss
    ...                from a checksum that failed, because it says the loss happened
    ...                rather than that something is wrong somewhere.
    ${log}    ${rc}=    Run Serial Command And Wait
    ...    grep 30890000 /proc/tty/driver/IMX-uart    IDLEUART    30
    ${oe}=    Get Regexp Matches    ${log}    \\boe:(\\d+)    1
    ${fe}=    Get Regexp Matches    ${log}    \\bfe:(\\d+)    1
    #Both fields are omitted entirely when their count is zero, so a missing match
    #means none have happened - not that the read failed.
    ${oe}=    Set Variable If    ${oe}    ${oe}[-1]    0
    ${fe}=    Set Variable If    ${fe}    ${fe}[-1]    0
    RETURN    ${oe}    ${fe}


Verify Console Uart Undamaged
    [Documentation]    Whether an interrupt storm is costing this suite its console.
    ...                Worth measuring separately from the interrupt rate itself,
    ...                because it is the consequence rather than the cause: the console
    ...                has no CTS, so nothing throttles the sender, and a 32 byte FIFO
    ...                at 115200 baud gives the driver 2.8 ms to drain it before bytes
    ...                are dropped by the hardware.
    ...                The PMIC storm does not cost the console anything today -
    ...                measured zero overruns across 13 rounds and roughly 50,000
    ...                characters written at chunk sizes from 300 to 780. This check is
    ...                what keeps that statement true as kernels change: if something
    ...                on this board ever runs late enough to miss that 2.8 ms, the
    ...                damage shows up here rather than as unexplained flakiness
    ...                somewhere else in the suite.
    [Arguments]    ${oe0}    ${fe0}    ${oe1}    ${fe1}
    ${doe}=    Evaluate    ${oe1} - ${oe0}
    ${dfe}=    Evaluate    ${fe1} - ${fe0}
    Log    console uart during this test: overruns +${doe}, framing errors +${dfe}
    ...    console=${DEBUG_LOG}
    ${total}=    Evaluate    ${doe} + ${dfe}
    Should Be True    ${total} <= ${IDLE_UART_ERR_MAX}    Console UART lost data during this test: ${doe} overruns and ${dfe} framing errors (limit ${IDLE_UART_ERR_MAX}). The suite talks to the DUT over this line, so this undermines every test, not just this one.


Verify CPU Reached Idle
    [Documentation]    An idle board should be idle. Anything spinning shows up here
    ...                before it shows up anywhere else.
    [Arguments]    ${s}
    Should Be True    ${s}[idle_pct] >= ${IDLE_CPU_MIN}
    ...    CPU was only ${s}[idle_pct]% idle at rest (want >= ${IDLE_CPU_MIN}%). Something is running.


Verify No Interrupt Storm
    [Documentation]    Catch a device asserting its line continuously. The ceiling is
    ...                deliberately far above the busiest interrupt this board shows
    ...                today, so the test reports the current state without failing on
    ...                it - see the note on the PMIC in the test case documentation.
    [Arguments]    ${irq}
    Should Not Be Empty    ${irq}    No interrupt counts were captured during the window
    # irq_rates returns busiest first, so the head of the list is the only one to test.
    ${name}=     Set Variable    ${irq}[0][0]
    ${worst}=    Set Variable    ${irq}[0][1]
    Should Be True    ${worst} <= ${IDLE_IRQ_CEILING}
    ...    Interrupt storm: ${name} fired ${worst}/s at idle (ceiling ${IDLE_IRQ_CEILING}/s).


Verify Quiet Devices Are Quiet
    [Documentation]    Hold the named devices to what they should be doing at rest.
    ...                This is the check ${IDLE_IRQ_CEILING} cannot make. A ceiling
    ...                high enough not to flag arch_timer is far too high to notice a
    ...                PMIC storming at 1700/s, so the ceiling stays as a crash
    ...                barrier and the real judgement is made per device.
    ...                A waived entry is still measured, still printed and still
    ...                labelled OVER LIMIT in the report - it just does not fail the
    ...                run. A known defect stays visible that way, rather than being
    ...                tuned out of existence by relaxing a threshold.
    [Arguments]    ${irq}
    ${report}=    Quiet Device Report    ${irq}    ${IDLE_QUIET_DEVICES}    ${IDLE_QUIET_WAIVED}
    ${failures}=    Quiet Device Failures    ${report}
    Should Be Empty    ${failures}    Interrupt storm on an idle board: ${failures} - these devices should be silent at rest. Policy is IDLE_QUIET_DEVICES; known defects are listed in IDLE_QUIET_WAIVED.


Verify No Memory Leak
    [Documentation]    Judge the trend, not the endpoints.
    ...                Three signals, because they fail differently. SUnreclaim is
    ...                kernel memory that cannot be handed back, so it is the sharpest
    ...                evidence of a driver leak. Slab includes reclaimable cache and
    ...                so grows a little on any healthy board. MemAvailable is the
    ...                blunt backstop - noisy, but the one that matters if the board
    ...                is heading for an out-of-memory kill.
    ...                A slope is only believed when its fit is convincing: on a short
    ...                window a few megabytes of page cache churn can produce any
    ...                gradient at all, and reading that as a leak would make this test
    ...                a nuisance rather than a signal.
    [Arguments]    ${s}
    IF    ${s}[sunreclaim_r2] >= ${IDLE_LEAK_R2_MIN}
        Should Be True    ${s}[sunreclaim_slope_kb_min] <= ${IDLE_SUNRECLAIM_SLOPE_MAX}    Unreclaimable kernel memory grew ${s}[sunreclaim_slope_kb_min] kB/min on an idle board (r2 ${s}[sunreclaim_r2], limit ${IDLE_SUNRECLAIM_SLOPE_MAX} kB/min)
    END
    IF    ${s}[slab_r2] >= ${IDLE_LEAK_R2_MIN}
        Should Be True    ${s}[slab_slope_kb_min] <= ${IDLE_SLAB_SLOPE_MAX}    Slab grew ${s}[slab_slope_kb_min] kB/min on an idle board (r2 ${s}[slab_r2], limit ${IDLE_SLAB_SLOPE_MAX} kB/min)
    END
    IF    ${s}[memavailable_r2] >= ${IDLE_LEAK_R2_MIN}
        ${low}=    Evaluate    ${s}[memavailable_slope_kb_min] < ${IDLE_MEM_SLOPE_MIN}
        IF    ${low} and ${IDLE_MEM_SLOPE_WARN_ONLY}
            Log    WARN-ONLY (Debian, 2026-09-08): available memory fell ${s}[memavailable_slope_kb_min] kB/min (r2 ${s}[memavailable_r2]) below the ${IDLE_MEM_SLOPE_MIN} kB/min Yocto baseline. Expected Debian idle behaviour (matches NXP official Debian build), does not stop the board booting - reported, not failed.    level=WARN    console=${DEBUG_LOG}
        ELSE
            Should Be True    ${s}[memavailable_slope_kb_min] >= ${IDLE_MEM_SLOPE_MIN}    Available memory fell ${s}[memavailable_slope_kb_min] kB/min on an idle board (r2 ${s}[memavailable_r2], limit ${IDLE_MEM_SLOPE_MIN} kB/min)
        END
    END


Verify No Descriptor Leak
    [Documentation]    Not every leak is memory. A fork loop or a daemon that never
    ...                closes what it opens exhausts the board just as effectively,
    ...                and neither moves the memory counters much before it does.
    [Arguments]    ${s}
    Should Be True    ${s}[proc_growth] <= ${IDLE_PROC_GROWTH_MAX}
    ...    Process count grew by ${s}[proc_growth] at idle (limit ${IDLE_PROC_GROWTH_MAX}).
    Should Be True    ${s}[fd_growth] <= ${IDLE_FD_GROWTH_MAX}
    ...    Open file descriptors grew by ${s}[fd_growth] at idle (limit ${IDLE_FD_GROWTH_MAX}).


Verify Storage Stayed Quiet
    [Documentation]    An idle board should barely touch the eMMC. A logging loop here
    ...                is invisible to every functional test and spends flash endurance
    ...                for the life of the product.
    [Arguments]    ${s}
    ${over}=    Evaluate    ${s}[written_kb] > ${IDLE_WRITE_MAX_KB}
    IF    ${over} and ${IDLE_WRITE_WARN_ONLY}
        Log    WARN-ONLY (Debian, 2026-09-08): ${s}[written_kb] kB written to eMMC while idle exceeds the ${IDLE_WRITE_MAX_KB} kB Yocto baseline. Expected Debian idle behaviour (matches NXP official Debian build), does not stop the board booting - reported, not failed.    level=WARN    console=${DEBUG_LOG}
    ELSE
        Should Be True    ${s}[written_kb] <= ${IDLE_WRITE_MAX_KB}
        ...    ${s}[written_kb] kB written to eMMC while idle (limit ${IDLE_WRITE_MAX_KB} kB).
    END


Verify Thermally Stable
    [Documentation]    Temperature at rest should be flat or falling. A rise means
    ...                something is working, and the CPU check may have missed it if
    ...                the work is being done by a peripheral.
    [Arguments]    ${s}
    Should Be True    ${s}[temp_rise_c] <= ${IDLE_TEMP_RISE_MAX}    Temperature rose ${s}[temp_rise_c] C while idle (${s}[temp_start_c] -> ${s}[temp_end_c], limit ${IDLE_TEMP_RISE_MAX} C)


Verify Kernel Stayed Quiet
    [Documentation]    Nothing was asked of the board, so any error or warning that
    ...                arrived during the window was unprovoked. This is the check the
    ...                suite has been missing: dmesg was collected but never judged.
    [Arguments]    ${dmesg}
    ${new}=    Get Lines Matching Regexp    ${dmesg}    ^\\s*\\[.*    partial_match=True
    ${new}=    Strip String    ${new}
    Should Be Empty    ${new}
    ...    Kernel logged errors or warnings on an idle board:\n${new}
