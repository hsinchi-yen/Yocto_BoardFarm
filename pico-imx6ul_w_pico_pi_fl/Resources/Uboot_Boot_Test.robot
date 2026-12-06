*** Settings ***
Resource        ../Resources/Common_Params.robot

*** Variables ***
${PRIOR_UBOOT_PROMPT}    Hit any key to stop autoboot:
${UBOOT_PROMPT}          =>
#Longest wait for the login prompt after "boot" at the U-Boot prompt. Same 180 s as
#the cold boot test's BOOT_TIMEOUT. Read Until returns as soon as the prompt
#arrives, so only a boot that fails waits this long.
${UBOOT_BOOT_LOG_TIMEOUT}    180

*** Keywords ***
Enter Uboot Mode then Check Uboot prompt and boot
   SerialLibrary.Write Data    reboot${\n}
   ${bootlog}=    SerialLibrary.Read Until     ${PRIOR_UBOOT_PROMPT}
   Log    ${bootlog}    console=${DEBUG_LOG}
   ${is_prior_uboot}=    Run Keyword And Return Status    Should Contain    ${bootlog}   ${PRIOR_UBOOT_PROMPT}

    IF    ${is_prior_uboot} == $True
        SerialLibrary.Write Data    ${\n}${\n}
        SerialLibrary.Write Data    version${\n}
        ${uboot_log}=    SerialLibrary.Read Until    ${UBOOT_PROMPT}
        Run Keyword And Continue On Failure    Should Contain    ${uboot_log}    ${UBOOT_PROMPT}
    ELSE
        Log    Fail to enter uboot Mode    console=${DEBUG_LOG}
    END

    #boot from Uboot
    #From "boot" to the login prompt took 37.6 s (6.6, i.MX6ULL), 51.9 s (6.18,
    #i.MX6ULL) and 51.2 s (6.6, i.MX6UL). On 6.18 with the i.MX6UL SoM (Jenkins #33,
    #2026-10-29) it took longer than the port's 60 s timeout: Read Until returned a
    #boot log cut off before the login prompt and the test failed. Read Until has no
    #per-call timeout, so the port's timeout is raised for this one read and put
    #back after, as in Memory_Benchmark.robot.
    SerialLibrary.Write Data    boot${\n}
    ${boot_start}=    Evaluate    time.monotonic()    modules=time
    ${prev_timeout}=    SerialLibrary.Set Port Parameter    timeout    ${UBOOT_BOOT_LOG_TIMEOUT}
    TRY
        ${bootlog_fromuboot}=        SerialLibrary.Read Until    ${LOGIN_PROMPT}
    FINALLY
        SerialLibrary.Set Port Parameter    timeout    ${prev_timeout}
    END
    ${boot_secs}=    Evaluate    round(time.monotonic() - ${boot_start}, 1)    modules=time
    Log    Boot from U-Boot to the login prompt: ${boot_secs} s (read timeout ${UBOOT_BOOT_LOG_TIMEOUT} s)    console=${DEBUG_LOG}
    Sleep    3
    SerialLibrary.Write Data    ${LOGIN_ACC}${\n}${\n}
    Run Keyword And Continue On Failure    Should Contain    ${bootlog_fromuboot}    ${LOGIN_PROMPT}
    Sleep    10
    Log    ${bootlog_fromuboot}    console=${DEBUG_LOG}
