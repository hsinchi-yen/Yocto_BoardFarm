*** Settings ***
Resource        ../Resources/Common_Params.robot

*** Variables ***
${AUDIO_SUCCESS_COUNT}    0
${AUDIO_FAILURE_COUNT}    0
${Err_msg_cnt}    0

*** Keywords ***
Audio Issue with Reboot
    ${LOOP_TIME}=    Set Variable      21
    FOR    ${counter}    IN RANGE    1    ${LOOP_TIME}
        Log    \n================Test Count:${counter}================\n    console=${DEBUG_LOG}
        
        Log    Test Count:${counter}    console=${DEBUG_LOG}
        Log    \n System reboot ......\n    console=${DEBUG_LOG}
        SerialLibrary.Write Data    reboot\n

        Booting time record and wait for login   
        Sleep     5
   

        #Check Audio Device exist or not 
        SerialLibrary.Write Data    aplay -l${\n}
        ${log}=    SerialLibrary.Read Until    ${TERMINATOR}
        Log    ${log}    console=${DEBUG_LOG}
        Log    ${log}    console=${DEBUG_LOG}

        ${found_in_var}=    Run Keyword And Return Status    Should Contain    ${log}    wm8960audio 

        IF    ${found_in_var}   
               Log    \nAudio device is detected    console=${DEBUG_LOG}
               ${AUDIO_SUCCESS_COUNT}=    Evaluate    ${AUDIO_SUCCESS_COUNT} + 1
               Log    --->AUDIO_PASS COUNT : ${AUDIO_SUCCESS_COUNT}    console=${DEBUG_LOG}
               Sleep    1
                 
        ELSE
               Log    \nAUDIO is not detected.    console=${DEBUG_LOG}
               ${AUDIO_FAILURE_COUNT}=    Evaluate    ${AUDIO_FAILURE_COUNT} +1
               Log    --->AUDIO_FAIL COUNT : ${AUDIO_FAILURE_COUNT}    console=${DEBUG_LOG}
               Sleep    1
        END
            #Check error Message
        SerialLibrary.Write Data    dmesg -T\n 
        ${dmesg_log}=    SerialLibrary.Read Until    ${TERMINATOR}
        Log    ${dmesg_log}    console=${DEBUG_LOG}
        ${Sound_Err}=    Run Keyword And Continue On Failure    Should not Contain    ${dmesg_log}    sound-wm8960 failed with error -22
        IF    ${Sound_Err} 
          Log    No Audio err message found    console=${DEBUG_LOG}

        ELSE
          Log    WM8960 error message found !    console=${DEBUG_LOG}
          ${Err_msg_cnt}=    Evaluate    ${Err_msg_cnt} +1 
          Log    --->Error Message count: ${Err_msg_cnt}    console=${DEBUG_LOG}
                     
        END
        
        
         

    END

    Log    PASS COUNT: ${AUDIO_SUCCESS_COUNT}    console=${DEBUG_LOG}
    Log    FAIL COUNT: ${AUDIO_FAILURE_COUNT}    console=${DEBUG_LOG}
    Log    Error Message count: ${Err_msg_cnt}    console=${DEBUG_LOG}



    