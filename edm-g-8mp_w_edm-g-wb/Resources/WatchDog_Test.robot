*** Settings ***
Resource        ../Resources/Common_Params.robot

*** Variables ***
${crash_message}    end Kernel panic - not syncing: sysrq triggered crash

*** Keywords ***
Enable The Watchdog Via Devfs
   SerialLibrary.Write Data    echo 1 > /dev/watchdog${\n}
   ${watchdog_en_log}=    SerialLibrary.Read Until     ${TERMINATOR}
   Log    ${watchdog_en_log}    console=${DEBUG_LOG}


Trigger The Watchdog Via Test Commandline
    [Documentation]    Crash the kernel and require the armed watchdog to reset the board
    ...                back to a root shell. kernel.panic is 0 on this image, so the
    ...                watchdog is the only thing that can reset it.
    ...                The old wait - a fixed 30s, then Read Until the login prompt bound to
    ...                the port's 60s timeout - is shorter than watchdog timeout plus a full
    ...                boot on the slower boards - EDM-IMX6 (Jenkins #56) and PICO-IMX7
    ...                (#29) were still booting 91s after the crash - and on this board the
    ...                reboot already used 57.7s of the 60s (Jenkins #160).
    ...                ${login_OK} was only set when the prompt arrived, so a slow boot
    ...                surfaced as "Variable '${login_OK}' not found" and left the board
    ...                mid-boot for the next test. Booting time record and wait for login
    ...                waits up to ${BOOT_TIMEOUT}s, never types into U-Boot's countdown,
    ...                and logs in.
    SerialLibrary.Write Data    echo c > /proc/sysrq-trigger${\n}
    ${trigger_log}=    Read Serial Until Regexp    ${crash_message}    30
    Log    ${trigger_log}    console=${DEBUG_LOG}
    Should Contain    ${trigger_log}   ${crash_message}
    ${booted}=    Booting time record and wait for login
    Should Be True    ${booted}
    ...    The watchdog did not bring the board back to a root shell within ${BOOT_TIMEOUT}s of the kernel crash
    ${uptime_log}    ${rc}=    Run Serial Command And Wait    uptime    WDUPTIME    20
    Log    ${uptime_log}    console=${DEBUG_LOG}
    Should Contain    ${uptime_log}    load average:
