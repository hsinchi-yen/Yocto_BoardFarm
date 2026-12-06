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
    SerialLibrary.Write Data    echo c > /proc/sysrq-trigger${\n}
    Sleep    1
    ${trigger_log}=    SerialLibrary.Read Until    ${crash_message}
    Log    ${trigger_log}    console=${DEBUG_LOG}
    Should Contain    ${trigger_log}   ${crash_message}
    #The watchdog reset reboots the board. Wait for it to reach a login prompt, then
    #use the suite's Debian-aware login/escalation (autologin as ${Debian_ACC} ->
    #sudo -i -> root) instead of a Yocto-style bare root login - that never produced
    #a shell on this image, so ${login_OK} was left unset and the check below failed
    #with "Variable '${login_OK}' not found" rather than a real result.
    ${reboot_log}=    Read Serial Until Regexp    ${LOGIN_PROMPT}    120
    Log    ${reboot_log}    console=${DEBUG_LOG}
    Should Contain    ${reboot_log}    ${LOGIN_PROMPT}
    ...    DUT did not reboot to a login prompt within 120s after the watchdog reset
    Ensure Serial Root Shell
    ${login_OK}    ${rc}=    Run Serial Command And Wait    uptime    WDUPTIME    20
    Log    ${login_OK}    console=${DEBUG_LOG}
    Should Contain    ${login_OK}    load average:
    ...    Board did not return a working shell (uptime) after the watchdog reset