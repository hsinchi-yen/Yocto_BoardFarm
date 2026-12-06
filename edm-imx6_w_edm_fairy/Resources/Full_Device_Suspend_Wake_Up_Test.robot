=====================================================================================
 Copyright 2024 Technexion Ltd.
 Script name : Full_Device_Suspend_Wake_Up_Test.robot
 Purpose     : TS12 suspend/resume reliability - suspend the board, wake it, and
               check every device returned. Repeat.
-------------------------------------------------------------------------------------
 Rewritten 20260816. The round loop, the device checks and the result table were a
 copy of the cold boot test's, reached into by name with a
 Full_Device_Power_ON_OFF_Test. prefix. They are shared now, and this file keeps
 only the suspend and the wake.
=====================================================================================


*** Settings ***
Library           Collections
Library           Process
Resource          ../Resources/Common_Params.robot
Resource          ../Resources/Device_Reliability_Cycle.robot


*** Keywords ***
Full device Suspend Wake Up Test
    [Documentation]    TS12 suspend/resume reliability run.
    [Arguments]    ${LOOP_COUNT}
    Run Reliability Cycles    ${LOOP_COUNT}    Suspend And Resume DUT

Suspend And Resume DUT
    [Documentation]    Put the board into suspend and wake it again.
    ...                The devices are re-checked afterwards because suspend is
    ...                where they are most likely not to come back: unlike a boot,
    ...                nothing re-probes the bus, so a driver that resumes badly
    ...                leaves the interface gone with the system otherwise healthy.
    ...                The Ethernet address survives a suspend, so the network wait
    ...                that follows normally returns at once here.
    Log    \nSuspending system ......    console=${DEBUG_LOG}
    Set Resume DUT from Console And Set DUT to Sleep
    Wake Up DUT from Sleep
    Log    \nResumed from suspend    console=${DEBUG_LOG}
