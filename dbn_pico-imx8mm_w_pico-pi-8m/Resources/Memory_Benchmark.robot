*** Comments ***
=========================================================================
 Copyright 2024 Technexion Ltd.
 Test Case No      : Case TNPT-128
 Category          : Benchmark Test  
 Script name       : Memory Benchmark.robot
 Author            : Raymond 
 Date created      : 20241112
=========================================================================
*** Settings ***
Library        Collections
Library        DateTime
Library        Process
Resource       ../Resources/Common_Params.robot

*** Variables ***
#ramsmp loop count. -l 1 reports a single pass, so one transient dip in a sub-test
#(a Scale pass hit by scheduler/cache contention) tanks the plain-mean AVERAGE and
#fails the spec on noise. -l 3 runs the batch 3x and prints a BatchRun AVERAGE
#averaged across passes, which dilutes a one-off dip - observed live 2026-09-06:
#a single -l 1 pass scored 3163 (Scale collapsed to 566) while, moments later, two
#-l 1 passes read 4799/4701 and an -l 3 BatchRun held 4680. So the low score was
#measurement noise, not a regression, and -l 3 is the robust read.
${test_loop}    3
#Ceiling for the -l 3 read - roughly 3x the single-pass runtime plus headroom. The
#batch is told nothing about time and returns on its own marker, so this is a cap,
#not a duration; the bare Read Until it replaces would end on the port's short
#default timeout, which the longer -l 3 run overruns.
${RAMSMP_BUDGET}    420
#mem score spec.
${SCORE_SPEC}    4000

     
*** Keywords ***
Run memory benchmark Command
    Ensure Ramsmp Installed
    #Use the budgeted helper, not a bare Read Until: -l 3 runs long enough to
    #overrun the port's default read timeout, and the helper waits on ramsmp's
    #own completion marker instead. With -l 3 the last AVERAGE line is the
    #"BatchRun AVERAGE" aggregate, which is exactly what Mem Score Verification
    #(last-AVERAGE-line) reads.
    ${mem_bench_log}    ${rc}=    Run Serial Command And Wait
    ...    ramsmp -b 3 -l ${test_loop}    RAMSMP_RC    ${RAMSMP_BUDGET}
    Log    ${mem_bench_log}    console=${DEBUG_LOG}
    Should Be Equal    ${rc}    0    ramsmp exited with status ${rc}
    Mem Score Verification    ${mem_bench_log}

Ensure Ramsmp Installed
    [Documentation]    ramsmp (RAMspeed/SMP) is not packaged in Debian and the
    ...                upstream site (alasir.com) is dead, so fetch the canonical
    ...                source tarball from the Buildroot mirror - the exact same
    ...                ramsmp-3.5.0.tar.gz the NXP Yocto BSP built - and compile the
    ...                portable C path (build.sh's GENERIC target) for aarch64: the
    ...                arch dirs only ship x86/alpha assembly, but the .c cores build
    ...                cleanly with gcc. Validated live 2026-09-06: AVERAGE 4895 MB/s,
    ...                well over the ${SCORE_SPEC} spec (so the earlier "2004" was a
    ...                misparse of the missing binary, not a real regression).
    ...                Idempotent + re-flash-safe.
    ...
    ...                Ensure Build Toolchain runs first: on 2026-09-11 this build
    ...                failed here with a bare rc=1 not because the download failed
    ...                but because the image's libc6-dev is missing its multiarch
    ...                headers, so gcc could not compile. `curl -fsS` rather than
    ...                `-s` so a download error is reported instead of leaving a
    ...                truncated tarball, and the build log is tailed on failure -
    ...                it previously went to a mktemp file nothing ever read, which
    ...                is why the real cause stayed hidden. RC=$? is captured before
    ...                the tail so $? still reports the build's status, not tail's.
    Ensure Build Toolchain
    ${chk}    ${rc}=    Run Serial Command And Wait    which ramsmp    RAMSMPCHK    20
    Return From Keyword If    '${rc}' == '0'
    Log    ramsmp missing - building from Buildroot source (once per flash)...    console=${DEBUG_LOG}
    ${log}    ${rc}=    Run Serial Command And Wait
    ...    L=$(mktemp); (cd /tmp && rm -rf ramsmp.tgz ramsmp-3.5.0 && curl -fsS -o ramsmp.tgz http://sources.buildroot.net/ramsmp-3.5.0.tar.gz && tar -xzf ramsmp.tgz && cd ramsmp-3.5.0 && mkdir -p temp && for f in ramsmp intmark intmem fltmark fltmem; do gcc -w -O2 -c -o temp/$f.o $f.c; done && gcc -O2 -s -o ramsmp temp/ramsmp.o temp/intmark.o temp/intmem.o temp/fltmark.o temp/fltmem.o -lpthread -lm && cp ramsmp /usr/local/bin/ramsmp) >"$L" 2>&1; RC=$?; tail -15 "$L"; (exit $RC)    RAMSMPBUILD    300
    Should Be Equal    ${rc}    0    ramsmp source build failed on DUT: ${log}
  
#Read SerialConsole and output
#    WHILE    True
#        ${line}=    SerialLibrary.Read Until    ${\n}
#        Log     ${line}    console=yes
#        IF    '${TERMINATOR}' in '''${line}'''    BREAK
#    END

Mem Score Verification
    [Arguments]    ${test_score_log}
    # ramsmp's GENERIC-C build prints its banner AFTER the results and the serial
    # read appends the shell prompt, so the AVERAGE line is not at a fixed offset
    # (the old positional "-3" grabbed the banner -> misparse). Locate the AVERAGE
    # line by content instead, which is robust to trailing banner/prompt lines.
    @{lines}=    Split To Lines    ${test_score_log}
    ${avg_line}=    Set Variable    ${EMPTY}
    FOR    ${line}    IN    @{lines}
        ${is_avg}=    Run Keyword And Return Status    Should Match Regexp    ${line}    (?i)AVERAGE
        IF    ${is_avg}
            ${avg_line}=    Set Variable    ${line}
        END
    END
    Should Not Be Empty    ${avg_line}
    ...    Could not find an AVERAGE score line in ramsmp output: ${test_score_log}
    Log    ${avg_line}    console=${DEBUG_LOG}
    ${scores}=       Get Regexp Matches    ${avg_line}        \\d+\\.\\d+
    Should Not Be Empty    ${scores}    No numeric score on the AVERAGE line: ${avg_line}
    ${last_avg_score}=       Convert To Number    ${scores}[0]
    Log    ${last_avg_score}    console=${DEBUG_LOG}
    Should Be True        ${last_avg_score} > ${SCORE_SPEC}


