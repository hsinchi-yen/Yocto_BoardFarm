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
#ramsmp loop count. Kept at 1 (the -l 3 batch-averaging used on the Pico Debian
#rig is intentionally NOT applied here). Bench-confirm: if a single pass reads
#noisy on this 8MP image, revisit whether -l 3 is warranted.
${test_loop}    1
#Ceiling for the ramsmp read - a cap, not a duration. The source-built ramsmp
#returns on its own marker (Run Serial Command And Wait), not the port's short
#default timeout.
${RAMSMP_BUDGET}    420
#mem score spec.
${SCORE_SPEC}    4000

     
*** Keywords ***
Run memory benchmark Command 
    Ensure Ramsmp Installed
    #Use the budgeted helper, not a bare Read Until: the source-built ramsmp waits
    #on its own completion marker instead of the port's default timeout, and the
    #last AVERAGE line is what Mem Score Verification reads.
    ${mem_bench_log}    ${rc}=    Run Serial Command And Wait
    ...    ramsmp -b 3 -l ${test_loop}    RAMSMP_RC    ${RAMSMP_BUDGET}
    Log    ${mem_bench_log}    console=${DEBUG_LOG}
    Should Be Equal    ${rc}    0    ramsmp exited with status ${rc}
    Mem Score Verification    ${mem_bench_log}

Ensure Ramsmp Installed
    [Documentation]    ramsmp (RAMspeed/SMP) is not packaged in Debian, and this
    ...                rig's DUT has no general internet, so the canonical
    ...                ramsmp-3.5.0.tar.gz (the exact same tarball the NXP Yocto BSP
    ...                built, staged on the test host at ${CON_HOSTPC_IP}:8099 under
    ...                /home/<rig-user>/dut_sources) is fetched from there and we compile the
    ...                portable C path (build.sh's GENERIC target) for aarch64: the
    ...                arch dirs only ship x86/alpha assembly, but the .c cores build
    ...                cleanly with gcc. Idempotent + re-flash-safe; build output
    ...                redirected to a log so only the completion marker crosses the
    ...                serial line.
    ${chk}    ${rc}=    Run Serial Command And Wait    which ramsmp    RAMSMPCHK    20
    Return From Keyword If    '${rc}' == '0'
    Ensure Build Toolchain Installed
    Log    ramsmp missing - building from Buildroot source (once per flash)...    console=${DEBUG_LOG}
    ${log}    ${rc}=    Run Serial Command And Wait
    ...    L=$(mktemp); (cd /tmp && rm -rf ramsmp.tgz ramsmp-3.5.0 && curl -s -f -o ramsmp.tgz http://${CON_HOSTPC_IP}:8099/ramsmp-3.5.0.tar.gz && tar -xzf ramsmp.tgz && cd ramsmp-3.5.0 && mkdir -p temp && for f in ramsmp intmark intmem fltmark fltmem; do gcc -w -O2 -c -o temp/$f.o $f.c; done && gcc -O2 -s -o ramsmp temp/ramsmp.o temp/intmark.o temp/intmem.o temp/fltmark.o temp/fltmem.o -lpthread -lm && cp ramsmp /usr/local/bin/ramsmp) >"$L" 2>&1    RAMSMPBUILD    300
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
    # (a positional "-3" grabs the banner -> misparse). Locate the AVERAGE line by
    # content instead, which is robust to trailing banner/prompt lines.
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


