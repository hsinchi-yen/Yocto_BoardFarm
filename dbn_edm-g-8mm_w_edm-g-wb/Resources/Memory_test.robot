*** Settings ***
Library        Collections
Resource       ../Resources/Common_Params.robot

*** Variables ***
#define memory usage for testing
${TEST_USAGE}=                0.1
#${MEM_TEST_PAUSE}=            35m
${STRESSAPP_TEST_PAUSE}=      600  

#memtester runs 10m test requires 9 seconds. (unut: seconds)
${MEM_TEST_REQ_TIME}=    9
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
    Ensure Memtester Installed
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
    Ensure Stressapptest Installed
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

Ensure Memtester Installed
    [Documentation]    memtester is not in the base Debian 12/NXP-SDK image and a
    ...                re-flash wipes anything installed, so ensure it is present
    ...                before the test - idempotently, so it is a no-op once
    ...                installed. It IS in Debian apt (main), so a plain apt install
    ...                suffices. Runs as root (the suite's default account). The
    ...                install output is redirected to a log so only the exit-status
    ...                marker crosses the serial line, keeping the read fast.
    ${chk}    ${rc}=    Run Serial Command And Wait    which memtester    MEMTESTERCHK    20
    Return From Keyword If    '${rc}' == '0'
    Log    memtester missing - installing from apt (once per flash)...    console=${DEBUG_LOG}
    ${log}    ${rc}=    Run Serial Command And Wait
    ...    L=$(mktemp); { apt-get -o DPkg::Lock::Timeout=120 update -qq && apt-get -o DPkg::Lock::Timeout=120 install -y -qq memtester; } >"$L" 2>&1; RC=$?; tail -12 "$L"; (exit $RC)    MEMTESTERINST    300
    Should Be Equal    ${rc}    0    memtester apt install failed on DUT: ${log}

Ensure Stressapptest Installed
    [Documentation]    stressapptest IS packaged for Debian 13: trixie/main carries
    ...                1.0.11-2+b2 for arm64 and this image's sources.list already
    ...                points at `deb http://deb.debian.org/debian trixie main
    ...                contrib`. Verified on the 8MM DUT 2026-09-10: apt returned
    ...                rc=0 and the binary self-test reported "Status: PASS". So try
    ...                apt first - it is fast and needs no toolchain.
    ...
    ...                The source build is kept only as a fallback for a rig whose
    ...                mirror does not carry the package. It needs a working on-DUT
    ...                toolchain, which this image does not ship intact (libc6-dev
    ...                installs with its multiarch headers missing), so the fallback
    ...                repairs that first via Ensure Build Toolchain - without it the
    ...                build fails on sys/cdefs.h for a reason that has nothing to do
    ...                with stressapptest, which is exactly what happened before
    ...                2026-09-10.
    ...
    ...                Idempotent and re-flash-safe. The apt step deliberately does
    ...                not assert on its own rc: a mirror that lacks the package is
    ...                not a failure yet, it just means the fallback runs. Success is
    ...                decided by `which`, and only the fallback's rc is asserted.
    ${chk}    ${rc}=    Run Serial Command And Wait    which stressapptest    STRESSAPPCHK    20
    Return From Keyword If    '${rc}' == '0'
    Log    stressapptest missing - installing from apt (once per flash)...    console=${DEBUG_LOG}
    ${log}    ${aptrc}=    Run Serial Command And Wait
    ...    L=$(mktemp); { apt-get -o DPkg::Lock::Timeout=120 update -qq && apt-get -o DPkg::Lock::Timeout=120 install -y -qq stressapptest; } >"$L" 2>&1; RC=$?; tail -12 "$L"; (exit $RC)    STRESSAPPINST    300
    ${chk2}    ${rc2}=    Run Serial Command And Wait    which stressapptest    STRESSAPPCHK2    20
    Return From Keyword If    '${rc2}' == '0'
    Log    apt could not provide stressapptest (rc=${aptrc}) - building from source...    console=${DEBUG_LOG}
    Ensure Build Toolchain
    ${log}    ${rc3}=    Run Serial Command And Wait
    ...    L=$(mktemp); (rm -rf /tmp/sat && git clone --depth 1 https://github.com/stressapptest/stressapptest.git /tmp/sat && cd /tmp/sat && ./configure && make -j4 && make install) >"$L" 2>&1; RC=$?; tail -15 "$L"; (exit $RC)    STRESSAPPBUILD    420
    Should Be Equal    ${rc3}    0
    ...    stressapptest unavailable via apt (rc=${aptrc}) and source build failed: ${log}
