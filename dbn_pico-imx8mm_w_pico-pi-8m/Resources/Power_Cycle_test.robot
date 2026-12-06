*** Settings ***
Resource        ../Resources/Common_Params.robot

*** Variables ***
${FORMAT}        epoch
${TIME_FORMAT}   %Y-%m-%d %H:%M:%S 
${BOOT_UP_TIME_SPEC}   60
${PWR_DOWN_KEYWORD}    reboot: Power down

*** Keywords ***
Power Cycle And Relogin
   #Device OFF
   DUT Device OFF
   Sleep    3
   ${initial_time}=    Get Time    ${FORMAT}
   Log    ${initial_time}    console=${DEBUG_LOG}
   
   #Device ON
   DUT Device ON

   #This rig's console adapter shares power with the DUT relay circuit
   #(confirmed 2026-09-03 while fixing the same issue in Flash_Image.robot's
   #flash step), so the SerialLibrary connection opened once in Suite Setup
   #is stale the instant the DUT is power-cycled - reading from it here would
   #hit "device reports readiness to read but returned no data" instead of
   #the boot log. Reconnect after waiting for the device node to reappear,
   #then give the UART a moment to settle before reading - mirrors the 1s
   #settle already built into FlashImageLibrary.connect_serial for the same
   #reason.
   Run Keyword And Ignore Error    Delete Port    ${SERIAL_PORT}
   Wait Until Created    ${SERIAL_PORT}    timeout=15 seconds
   Open Serial Port
   Sleep    1

   ${bootlog}=    SerialLibrary.Read Until     ${LOGIN_PROMPT}
   Log    ${bootlog}    console=${DEBUG_LOG}
   ${is_login}=    Run Keyword And Return Status    Should Contain    ${bootlog}   ${LOGIN_PROMPT}

    IF    ${is_login} == $True
        SerialLibrary.Write Data    ${LOGIN_ACC}${\n}
        ${loginlog}=    SerialLibrary.Read Until    ${TERMINATOR}
        Run Keyword And Continue On Failure    Should Contain    ${loginlog}    ${TERMINATOR}
        ${final_time}=    Get Time    ${FORMAT}
        Log    ${final_time}    console=${DEBUG_LOG}
    ELSE
        Log    Fail to enter Login prompt    console=${DEBUG_LOG}
        ${final_time}=    Get Time    ${FORMAT}
        Log    ${final_time}    console=${DEBUG_LOG}
    END

    ${time_diff}=    Evaluate    ${final_time} - ${initial_time}
    Log    Time difference: ${time_diff} seconds.    console=${DEBUG_LOG}

    ${time_diff}=    Convert To Integer    ${time_diff}
    Should Be True    ${time_diff} <= ${BOOT_UP_TIME_SPEC}
 
    
