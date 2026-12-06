=====================================================================================
 Copyright 2024 Technexion Ltd.
 Script name : Full_Device_Reboot_Test.robot
 Purpose     : TS12 warm reboot reliability - reboot from the running system and
               check every device returned. Repeat.
-------------------------------------------------------------------------------------
 Rewritten 20260816. The round loop, the device checks and the result table were a
 copy of the cold boot test's, reached into by name with a
 Full_Device_Power_ON_OFF_Test. prefix. They are shared now, and this file keeps
 only the reboot itself.
=====================================================================================


*** Settings ***
Resource          ../Resources/Common_Params.robot
Resource          ../Resources/Device_Reliability_Cycle.robot
Resource          ../Resources/Full_Device_Power_ON_OFF_Test.robot


*** Keywords ***
Full device reboot
    [Documentation]    TS12 warm reboot reliability run.
    [Arguments]    ${LOOP_COUNT}
    Run Reliability Cycles    ${LOOP_COUNT}    Warm Reboot DUT

Warm Reboot DUT
    [Documentation]    Reboot from the running system and wait for it to come back.
    ...                Unlike the cold boot this keeps the power on, so it exercises
    ...                the shutdown path as well as the boot path - a board that
    ...                comes up from cold but hangs on reboot fails here and nowhere
    ...                else.
    Log    \nSystem reboot ......    console=${DEBUG_LOG}
    #`reboot` only reboots if a shell is there to run it. Typed at a continuation
    #prompt it is swallowed as more of an unfinished command, the board stays up,
    #and the wait that follows times out reporting a board that never restarted -
    #which is what this test was doing before 2026-08-26.
    Clear Serial Console
    SerialLibrary.Write Data    reboot${\n}
    #Discard the echoed reboot command and the old shell prompt. Accepting that
    #prompt as the new boot would return before shutdown even started.
    Sleep    2
    SerialLibrary.Reset Input Buffer    ${SERIAL_PORT}
    ${booted}=    Booting time record and wait for login
    Should Be True    ${booted}
    ...    The DUT did not reach a login prompt after a warm reboot
