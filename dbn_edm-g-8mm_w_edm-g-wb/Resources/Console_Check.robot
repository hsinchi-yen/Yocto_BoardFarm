*** Settings ***
Resource        ../Resources/Common_Params.robot

*** Variables ***
#${console_ttymxcid} is defined centrally in Common_Params.robot.

*** Keywords ***
Check Console State Dmesg
   SerialLibrary.Write Data    dmesg | grep console${\n}
   ${dmesglog}=    Seriallibrary.Read Until    ${TERMINATOR}
   Should Contain    ${dmesglog}    ${console_ttymxcid}
   Log    ${dmesglog}    console=${DEBUG_LOG}


Check Console ID in virtual filesystem directory
    SerialLibrary.Write Data    cat /proc/consoles${\n}
    ${proc_consolelog}=    Seriallibrary.Read Until     ${TERMINATOR}
    Should Contain    ${proc_consolelog}    ${console_ttymxcid}
    Log    ${proc_consolelog}    console=${DEBUG_LOG}
