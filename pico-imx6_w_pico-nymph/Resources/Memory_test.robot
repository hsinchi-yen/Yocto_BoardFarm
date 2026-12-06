*** Settings ***
Library        Collections
Resource       ../Resources/Common_Params.robot

*** Variables ***
#define memory usage for testing
${TEST_USAGE}=                0.1
#${MEM_TEST_PAUSE}=            35m
${STRESSAPP_TEST_PAUSE}=      600  

#Seconds per 10MB for memtester's full pass. 9 was for the faster 8M-series
#boards; pico-imx6 (i.MX6Q, 32-bit) is ~4x slower - a 148MB pass overran the
#498s budget that 9 produced on 2026-09-12 - so raised to 40. The wait ends on
#memtester's own exit marker, so a high value only raises the ceiling for a
#genuine hang; a normal pass still returns as soon as it finishes.
${MEM_TEST_REQ_TIME}=    40
${STRESSAPP_TEST_REQ_TIME}=    120

*** Keywords ***
Memtester Test
    [Documentation]    Run memtester over 10% of free memory, to completion.
    ...                The wait is for memtester's own exit status, so the test
    ...                always runs its full pass and is never cut short. The
    ...                previous shape slept for a calculated estimate and then
    ...                did Read Until, which is bound to the port's 60s timeout:
    ...                when the estimate came in low - it did, by 47s on
    ...                2026-08-15 - the rest of memtester's output was still
    ...                arriving after the read gave up, and landed in the buffer
    ...                for whatever ran next.
    ${allocated_mem}=       Get 70P Memory Size
    ${mem_test_pause}=      Memtester Time Calculator    ${allocated_mem}
    ${budget}=              Evaluate    int(${mem_test_pause}) * 3 + 180
    Log    estimated seconds: ${mem_test_pause}, allowing ${budget}    console=${DEBUG_LOG}
    ${mem_test_log}    ${rc}=    Run Serial Command And Wait
    ...    memtester ${allocated_mem}m 1    MEMTEST_RC    ${budget}
    Log    ${mem_test_log}    console=${DEBUG_LOG}
    Should Be Equal    ${rc}    0    memtester exited with status ${rc}
    Should Not Contain    ${mem_test_log}    FAILURE

Stressapptest Test
    [Documentation]    Run stressapptest for its full ${STRESSAPP_TEST_PAUSE}s.
    ...                The budget below is a ceiling for a run that never
    ...                returns, not a duration: stressapptest is told how long to
    ...                run with -s and decides for itself when it is finished, so
    ...                the wait ends on its exit status and the test is never
    ...                interrupted part way through.
    ${allocated_mem}=       Get 70P Memory Size
    Log    Test Memory size: ${allocated_mem}    console=${DEBUG_LOG}
    ${budget}=    Evaluate    int(${STRESSAPP_TEST_PAUSE}) + 300
    ${mem_test_log}    ${rc}=    Run Serial Command And Wait
    ...    stressapptest -M ${allocated_mem} -C 4 -s ${STRESSAPP_TEST_PAUSE} -W    STRESSAPP_RC    ${budget}
    Log    ${mem_test_log}    console=${DEBUG_LOG}
    Should Be Equal    ${rc}    0    stressapptest exited with status ${rc}
    Should Contain    ${mem_test_log}    PASS

Get 70P Memory Size
    ${query_mem_log}    ${rc}=    Run Serial Command And Wait
    ...    free -lm | grep Mem: | awk -F ' ' '{print $4}'    FREEMEM_RC    30
    ${mem_size}=         Get Regexp Matches    ${query_mem_log}       \\d{3,}
    Should Not Be Empty    ${mem_size}
    ...    Could not read free memory from the DUT. Console showed: ${query_mem_log}
    ${mem_digits}=       Convert To Number    @{mem_size}
    ${test_size}=        Evaluate    int(${mem_digits} * ${TEST_USAGE})
    ${Return_size}=      Convert To String    ${test_size}
    RETURN    ${Return_size}

Memtester Time Calculator
    [Arguments]    ${given_size}
    ${given_size}=    Convert To Number    ${given_size}
    #9 seconds for 10m memory size, excluded the read until default 30 seconds.
    ${need_time}=    Evaluate    int(((${given_size} - 30) / 10)*${MEM_TEST_REQ_TIME})
     ${need_time}=    Convert To String     ${need_time}
    Log    ${need_time}    console=${DEBUG_LOG}
    RETURN     ${need_time}
