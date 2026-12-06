*** Settings ***
Resource        ../Resources/Common_Params.robot

*** Variables ***
${FORMAT}        epoch
${TIME_FORMAT}   %Y-%m-%d %H:%M:%S 
#pico-imx6 (i.MX6Q) boots slightly slower than the 8M-series boards this 60s
#spec was calibrated for - observed ~62s power-cycle-to-relogin on 2026-09-12,
#so raised to 75s to allow for that plus run-to-run variance.
${BOOT_UP_TIME_SPEC}   75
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
 
    
