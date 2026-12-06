=========================================================================
 Copyright 2025 Technexion Ltd.
 Test Case No      : Case TNPT-174
 Category          : Function 
 Script name       : Can_Bus_Test.robot
 Author            : Lance
 Date created      : 20250212
=========================================================================

*** Settings ***
Library         String
Library         DateTime
Library         Collections
Resource        ../Resources/Common_Params.robot


*** Variables ***
${CAN_DEV_1}=    can0
${CAN_DEV_2}=    can1

#Can Bus Pattern _ send for test
@{CAN_TEST_PATTERN}=      5A1#11.2233.44556677.88
...    123#DEADBEEF
...    5AA#
...    1F334455#1122334455667788_B
...    123#R
...    00000123#R3
...    333#R8_E

#Receive for verification
@{CAN_VERIFY_PATTERN}=    5A1${SPACE*3}\[8\]${SPACE*2}11 22 33 44 55 66 77 88
...    123${SPACE*3}\[4\]${SPACE*2}DE AD BE EF
...    5AA${SPACE*3}\[0\]
...    1F334455${SPACE*3}\[8\]${SPACE*2}11 22 33 44 55 66 77 88
...    123${SPACE*3}\[0\]${SPACE*2}remote request
...    00000123${SPACE*3}\[3\]${SPACE*2}remote request
...    333${SPACE*3}\[8\]${SPACE*2}remote request

*** Keywords ***
Check CAN Nodes
    SerialLibrary.Write Data    ifconfig -a | grep can${\n}
    Sleep    1
    ${can_chk_log}=    SerialLibrary.Read All Data    UTF-8
    Log    ${can_chk_log}    console=${DEBUG_LOG}
    ${candev1_state}=    Run Keyword And Return Status    Should Contain    ${can_chk_log}    ${CAN_DEV_1}
    ${candev2_state}=    Run Keyword And Return Status    Should Contain    ${can_chk_log}    ${CAN_DEV_2}
    RETURN    ${candev1_state}    ${candev2_state}
    
Set Two Canbus Up
    SerialLibrary.Write Data    ip link set ${CAN_DEV_1} up type can bitrate 125000${\n}
    Sleep    0.5
    SerialLibrary.Write Data    ip link set ${CAN_DEV_2} up type can bitrate 125000${\n}
    Sleep    0.5
    SerialLibrary.Write Data    ifconfig -a | grep can -A 7${\n}
    Sleep    2
    ${can_inf_log}=    SerialLibrary.Read All Data    UTF-8
    Log    ${can_inf_log}    console=${DEBUG_LOG}

Set Single Canbus Up
    SerialLibrary.Write Data    ip link set ${CAN_DEV_1} up type can bitrate 125000 loopback on${\n}
    Sleep    0.5
    SerialLibrary.Write Data    ifconfig -a | grep can -A 7${\n}
    Sleep    2
    ${can_inf_log}=    SerialLibrary.Read All Data    UTF-8
    Log    ${can_inf_log}    console=${DEBUG_LOG}

Wait Until CAN Receiver Listens
    [Documentation]    Return once candump's socket on ${dev} is registered, so the first
    ...                cansend cannot go out before anyone is listening. A frame that
    ...                arrives while no socket is bound to the interface is dropped, and a
    ...                backgrounded candump needs a moment to bind. Measured on PICO-IMX6UL
    ...                (6.18, 2026-10-03): sending straight after "candump can0&" missed
    ...                24 of 30 frames; waiting for a real can0 line in
    ...                /proc/net/can/rcvlist_all missed none, and candump was listening
    ...                within 20 ms. That race is what failed TS06 with "5A1 ... not
    ...                received" while every later frame arrived (Jenkins build #2).
    ...
    ...                Lines reading "(can0: no entry)" are dropped before matching, so
    ...                only a registered receiver counts. The command carries no quotes,
    ...                which the serial console can garble.
    [Arguments]    ${dev}=${CAN_DEV_1}
    ${log}    ${rc}=    Run Serial Command And Wait
    ...    for i in $(seq 1 50); do grep -v entry /proc/net/can/rcvlist_all | grep -qw ${dev} && break; sleep 0.1; done; grep -v entry /proc/net/can/rcvlist_all | grep -qw ${dev}
    ...    CANRX    20
    IF    ${rc} != 0
        SerialLibrary.Write Data    killall candump${\n}
        Fail    candump did not register a receiver on ${dev} within 5 s (/proc/net/can/rcvlist_all). Console showed: ${log}
    END

Two Way Canbus Pattern Test
    SerialLibrary.Write Data    candump ${CAN_DEV_1}&${\n}
    Wait Until CAN Receiver Listens    ${CAN_DEV_1}

    FOR    ${tst_pattern}    ${verify_pattern}    IN ZIP    ${CAN_TEST_PATTERN}    ${CAN_VERIFY_PATTERN}
        SerialLibrary.Write Data    cansend ${CAN_DEV_2} ${tst_pattern}${\n}
        Sleep    1
        ${can_test_log}=    SerialLibrary.Read All Data    UTF-8
        Log    ${can_test_log}    console=${DEBUG_LOG}
        Run Keyword And Continue On Failure    Canbus Frame Should Be Received    ${can_test_log}    ${verify_pattern}
        Sleep    1
    END

    #clear candump running in background
    SerialLibrary.Write Data     killall candump${\n}

One Way Canbus Pattern Test
    SerialLibrary.Write Data    candump ${CAN_DEV_1}&${\n}
    Wait Until CAN Receiver Listens    ${CAN_DEV_1}
    FOR    ${tst_pattern}    ${verify_pattern}    IN ZIP    ${CAN_TEST_PATTERN}    ${CAN_VERIFY_PATTERN}
        SerialLibrary.Write Data    cansend ${CAN_DEV_1} ${tst_pattern}${\n}
        Sleep    1
        ${can_test_log}=    SerialLibrary.Read All Data    UTF-8
        Log    ${can_test_log}    console=${DEBUG_LOG}
        Run Keyword And Continue On Failure    Canbus Frame Should Be Received    ${can_test_log}    ${verify_pattern}
        Sleep    1
    END
    #clear candump running in background
    SerialLibrary.Write Data     killall candump${\n}
    

Classic Canbus Test
    [Documentation]    Kernel console printk is silenced for the duration and restored
    ...                afterwards. candump prints received frames to the same serial
    ...                console the kernel logs to, and a message arriving mid-frame
    ...                splits the line, e.g.
    ...                  can0  5A1   [8]  11 22 [   33.128031] VLDO2: disabling
    ...                  33 44 55 66 77 88
    ...                which no contiguous match can satisfy. Observed 2026-09-18 with
    ...                a PMIC regulator message landing between bytes 22 and 33.
    ...
    ...                Retrying was considered and rejected: the injection is a timing
    ...                coincidence, so a retry is a coin flip that also hides genuine
    ...                CAN flakiness behind "it passed the second time". Prevention plus
    ...                a noise-immune matcher (Canbus Frame Should Be Received) fixes the
    ...                cause instead, and a frame that truly never arrives still fails.
    [Teardown]    Restore Kernel Console Log Level
    Quiet Kernel Console Log Level
    ${candev1_state}    ${candev2_state}    Check CAN Nodes

    IF    ${candev1_state} == ${True} and ${candev2_state} == ${True}
        Log    Test Wire-Loopback CAN    console=${DEBUG_LOG}
        Set Two Canbus Up
        Two Way Canbus Pattern Test
    ELSE
        #Temporary test method, idealy use the external test board for validation
        Log    Test with self-loopback CAN    console=${DEBUG_LOG}
        Set Single Canbus Up
        One Way Canbus Pattern Test
    END

Quiet Kernel Console Log Level
    [Documentation]    Drop kernel console printk to emergencies only, so kernel
    ...                messages stop interleaving with candump output on the shared
    ...                serial console. Nothing is lost - the messages still go to the
    ...                kernel ring buffer and are read later by Dump Dmesg Info.
    SerialLibrary.Write Data    dmesg -n 1${\n}
    Sleep    0.5
    SerialLibrary.Read All Data    UTF-8

Restore Kernel Console Log Level
    [Documentation]    Put printk back to the default console level. Runs as a teardown
    ...                so a failure mid-test cannot leave the console silenced for every
    ...                later test in the run.
    SerialLibrary.Write Data    dmesg -n 7${\n}
    Sleep    0.5
    SerialLibrary.Read All Data    UTF-8

Canbus Frame Should Be Received
    [Documentation]    Assert a CAN frame appears in the console capture, immune to
    ...                kernel-log text injected mid-line. Kernel records look like
    ...                "[   33.128031] ..." and arrive with their own newline, so they
    ...                both interrupt the frame and break it across two lines: removing
    ...                the record AND its trailing newline rejoins the frame.
    ...                Whitespace is then collapsed on both sides, so the match no longer
    ...                depends on candump's exact column padding either.
    [Arguments]    ${log}    ${pattern}
    ${clean}=    Sanitize Serial Text    ${log}
    ${clean}=    Evaluate    re.sub(r'\\[\\s*\\d+\\.\\d+\\][^\\n]*\\n?', '', $clean)    modules=re
    ${norm_log}=    Evaluate    re.sub(r'[ \\t]+', ' ', $clean)              modules=re
    ${norm_pat}=    Evaluate    re.sub(r'[ \\t]+', ' ', $pattern)            modules=re
    Should Contain    ${norm_log}    ${norm_pat}
    ...    msg=CAN frame not received. Expected "${norm_pat}" in the candump output after kernel-log noise was stripped. Console showed: ${norm_log}

    

