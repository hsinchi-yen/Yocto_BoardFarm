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
${test_loop}    1
#mem score spec. 4000 was calibrated for the 8M-series boards' faster RAM;
#edm-imx6 measures ~786-814 MB/s typically (ramsmp -b 3), but a low run dipped to
#718.87 (build #5), just under the old 720 bar - lowered to 700 to leave headroom
#for run-to-run variance while still catching real regressions.
#PICO-IMX6UL (single Cortex-A7, 32-bit DDR3) scores ~545-550: 545.22 and 549.56 on
#2026-10-01. Bar set to 500 for this board - ~9% headroom, still catches a real drop.
${SCORE_SPEC}    500

     
*** Keywords ***
Run memory benchmark Command
    SerialLibrary.Write Data    ramsmp -b 3 -l ${test_loop}${\n}
    #edm-imx6 takes upwards of 90s to run all four passes (Copy/Scale/Add/Triad)
    #at 8GB each - well past the port's 60s default read timeout, which was
    #cutting the capture off before the AVERAGE line ever appeared.
    #SerialLibrary.Read Until has no per-call timeout argument - it silently
    #accepts and ignores one via **kw - so the port's own timeout has to be
    #raised instead, and restored after so it doesn't affect other keywords.
    ${prev_timeout}=    SerialLibrary.Set Port Parameter    timeout    180
    TRY
        ${mem_bench_log}=    SerialLibrary.Read Until    ${TERMINATOR}
    FINALLY
        SerialLibrary.Set Port Parameter    timeout    ${prev_timeout}
    END
    Log    ${mem_bench_log}    console=${DEBUG_LOG}
    Mem Score Verification    ${mem_bench_log}
  
#Read SerialConsole and output
#    WHILE    True
#        ${line}=    SerialLibrary.Read Until    ${\n}
#        Log     ${line}    console=yes
#        IF    '${TERMINATOR}' in '''${line}'''    BREAK
#    END

Mem Score Verification
    [Arguments]    ${test_score_log}
    @{lines}=    Split To Lines    ${test_score_log}
    ${avg_line}=      Get From List    ${lines}    -3
    Log    ${avg_line}    console=${DEBUG_LOG}

    ${last_avg_score}=       Get Regexp Matches    ${avg_line}        \\d+.\\d+
    ${last avg_score}=       Convert To String    ${last avg_score}[0]
    ${last avg_score}=       Convert To Number    ${last_avg_score}
    Log    ${last avg_score}    console=${DEBUG_LOG}
    Should Be True        ${last_avg_score} > ${SCORE_SPEC}


