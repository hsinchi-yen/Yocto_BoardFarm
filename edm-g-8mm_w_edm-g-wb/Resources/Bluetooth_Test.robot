=========================================================================
 Copyright 2024 Technexion Ltd.
 Test Case No      : Case TNPT-63
 Category          : Stress Test  
 Script name       : Bluetooth_Test.robot
 Author            : Lance 
 Date created      : 20240830
=========================================================================
History 
Date    20250109    Combined Pipewire and PulseAudio services 

*** Settings ***
Library        Collections
Resource       ../Resources/Common_Params.robot
Library        ../Libraries/EnvVariablesReturnLib.py
Library        String

  
*** Variables ***
#A2DP Speaker info.
#${A2DP_DEV_MAC}            1D:21:DD:0D:E8:08
#${A2DP_DEV_NAME}           SHAIBANG

#legacy BT speaker with manually test
${A2DP_DEV_MAC}            E8:07:BF:6F:B4:99
${A2DP_DEV_NAME}           Mi Bluetooth Speaker


*** Keywords ***

BT device power Init
    Device OFF
    Sleep    1
    Device ON
    Log    BT device power init ....    console=${DEBUG_LOG}
    Sleep    30

Bluetooth Software Pipewire
    #Quit the bluetoothctl file purge the BT connection
    SerialLibrary.Write Data    bluetoothctl remove ${A2DP_DEV_MAC}${\n}
    Sleep    0.5
    SerialLibrary.Write Data    dpkg -l | grep 'pipewire.*1\.0\.5-r[0-9]*'${\n}
    Sleep    5
    ${bt_sw_log}=    SerialLibrary.Read All Data    UTF-8
    Log    ${bt_sw_log}    console=${DEBUG_LOG}
    Should Contain    ${bt_sw_log}    pipewire
    Sleep    1
    SerialLibrary.Write Data     systemctl --user restart wireplumber pipewire pipewire-pulse${\n}
    Sleep    3
Bluetooth Software PulseAudio
    #Quit the bluetoothctl file purge the BT connection
    SerialLibrary.Write Data    bluetoothctl remove ${A2DP_DEV_MAC}${\n}
    SerialLibrary.Write Data    export DISPLAY=:0; killall pulseaudio; pulseaudio -D${\n}
    Sleep    5
    ${a2dp_rst_log}=    SerialLibrary.Read All Data    UTF-8
    Log    ${a2dp_rst_log}    console=${DEBUG_LOG}
    
Kernel Check SW Select   # To judge software use Pipewire or Pulseaudio based on kernel ver.
     SerialLibrary.Write Data    uname -r | cut -d'.' -f1-2${\n}
     Sleep    1
     ${data}=    SerialLibrary.Read All Data    UTF-8
     @{lines}=    Split To Lines    ${data}
     ${Kernelver}=      Get From List    ${lines}    1
     Log    \nKernel Version is ${Kernelver}    console=${DEBUG_LOG}
     
     IF    ${Kernelver} < 6.6        
          Run Keywords
          ...    Log    \nUse PulseAudio for connection    console=yes
          ...  AND    Bluetooth Software PulseAudio

     ELSE    
         Run Keywords
          ...    Log    \nUse Pipewire for connection    console=yes
          ...  AND    Bluetooth Software Pipewire
     END
    
Bluetooth Speaker Device Scan
    
    FOR    ${i}    IN RANGE    1    3
        SerialLibrary.Write Data    scan on${\n}
        Log    attempt: ${i} ...    console=${DEBUG_LOG}
        ${bt_devs_log}=    SerialLibrary.Read Until    ${A2DP_DEV_NAME}
        Log    ${bt_devs_log}    console=${DEBUG_LOG}
        #Run Keyword If    '${A2DP_DEV_NAME}' in '''${bt_devs_log}'''    EXIT FOR LOOP
        ${BTisFound}=    Run Keyword And Return Status    Should Contain       ${bt_devs_log}    ${A2DP_DEV_NAME}

        IF     ${BTisFound} == ${False}
            Continue For Loop
        ELSE
            Exit For Loop
        END
    END
    #SerialLibrary.Write Data    scan off${\n}

    #${bt_devs_log}=    SerialLibrary.Read Until        ${A2DP_DEV_NAME}
    Log    ${bt_devs_log}    console=${DEBUG_LOG}
    #Should Contain    ${bt_devs_log}    ${A2DP_DEV_NAME}

    ${dev_state}=    Run Keyword And Return Status    Should Contain    ${bt_devs_log}    ${A2DP_DEV_NAME}

    IF    ${dev_state} == $True
        Log    BT Speaker - ${A2DP_DEV_NAME} is found    console=${DEBUG_LOG}
    ELSE
        Log    BT Speaker - ${A2DP_DEV_NAME} not found    console=${DEBUG_LOG}
        SerialLibrary.Write Data    scan off${\n}
        SerialLibrary.Write Data    exit${\n}
        Fail    Device is not found
    END
    #Log To Console    ${A2DP_DEV_NAME} is found

BT Device Connect Retry
    ${isbtconn}=    Set Variable    ${False}
    FOR    ${retry}    IN RANGE    1    11
        #Log    retry:${retry} 
        SerialLibrary.Write Data    bluetoothctl connect ${A2DP_DEV_MAC}${\n}
        Sleep    2
        ${bt_connect_log}=    SerialLibrary.Read All Data    UTF-8
        ${isbtconn}=    Run Keyword And Return Status    Should Contain     ${bt_connect_log}   Connection successful
        IF    ${isbtconn} == ${True}
            Exit For Loop
        ELSE
            Continue For Loop
        END
        Log    ${bt_connect_log}    console=${DEBUG_LOG}
    END
    #Fail    Fail to connect BT device - ${A2DP_DEV_NAME}

Bluetooth Speaker Connect
    #Comment this line when you use legacy BT speaker Mi Bluetooth Speaker
    BT device power Init

    #Kernel Check SW Select 

    SerialLibrary.Write Data    bluetoothctl${\n}
    Sleep    0.5
    SerialLibrary.Write Data    default-agent${\n}
    Sleep    1
    SerialLibrary.Write Data    agent on${\n}
   
    #search BT Speaker
    Bluetooth Speaker Device Scan
    Sleep    1

    #SerialLibrary.Write Data    pair ${A2DP_DEV_MAC}${\n}
    #Sleep    3
    #${pair_log}=    SerialLibrary.Read All Data    UTF-8

    SerialLibrary.Write Data    connect ${A2DP_DEV_MAC}${\n}
    Sleep    3
    ${bt_connect_log}=    SerialLibrary.Read All Data    UTF-8
    Sleep    3
    Log    ${bt_connect_log}    console=${DEBUG_LOG}
    Run Keyword And Continue On Failure    Should Contain    ${bt_connect_log}    [${A2DP_DEV_NAME}]
    Sleep    5
    #SerialLibrary.Write Data    scan off${\n}
    #Sleep    3
    SerialLibrary.Write Data    exit${\n}
    Sleep    3
    ${bluez_card_log}=        SerialLibrary.Read All Data    UTF-8
    Log    ${bluez_card_log}    console=${DEBUG_LOG}
    Sleep    1  
    
    BT Device Connect Retry
    
Kernel Check Play   # To judge software use Pipewire or Pulseaudio based on kernel ver.
     SerialLibrary.Write Data    uname -r | cut -d'.' -f1-2${\n}
     Sleep    1
     ${data}=    SerialLibrary.Read All Data    UTF-8
     @{lines}=    Split To Lines    ${data}
     ${Kernelver}=      Get From List    ${lines}    1
     Log    \nKernel Version is ${Kernelver}     console=${DEBUG_LOG}
          
     IF    ${Kernelver} < 6.6        
          Run Keywords
          ...    Log    \nPlay sound file with PulseAudio service    console=yes
          ...  AND    Bluetooth A2DP Speaker Play for PulseAudio

     ELSE    
         Run Keywords
          ...    Log    \nPlay sound file with Pipewire service     console=yes
          ...  AND    Bluetooth A2DP Speaker Play for Pipewire
     END
Bluetooth A2DP Speaker Play for PulseAudio
    Sleep    5
    SerialLibrary.Write Data    paplay -p --device=$(pacmd list-sinks | grep -e 'name: <bluez' | cut -c9-46) /usr/share/sounds/alsa/Front_Center.wav${\n}
    Sleep    5
    SerialLibrary.Write Data    echo $?${\n}
    Sleep    1
    ${bt_speaker_play_log}=    SerialLibrary.Read All Data    UTF-8
    Should Contain    ${bt_speaker_play_log}    0
    Log    ${bt_speaker_play_log}    console=${DEBUG_LOG}

    #check the result
    @{lines}=    Split To Lines    ${bt_speaker_play_log}
    ${return_result}=      Get From List    ${lines}    -2
    Should Be Equal     ${return_result}    0
    

Bluetooth A2DP Speaker Play for Pipewire
    SerialLibrary.Write Data    pw-play /usr/share/sounds/alsa/Front_Center.wav${\n}
    Sleep    5
    SerialLibrary.Write Data    echo $?${\n}
    Sleep    1
    ${bt_speaker_play_log}=    SerialLibrary.Read All Data    UTF-8
    Should Contain    ${bt_speaker_play_log}    0
    Log    ${bt_speaker_play_log}    console=${DEBUG_LOG}

    #check the result
    @{lines}=    Split To Lines    ${bt_speaker_play_log}
    ${return_result}=      Get From List    ${lines}    -2
    Should Be Equal     ${return_result}    0
Purge BT A2DP connection
    SerialLibrary.Write Data    bluetoothctl remove ${A2DP_DEV_MAC}${\n}
    Sleep    1
    ${a2dp_clear_log}=    SerialLibrary.Read All Data    UTF-8
    Log    ${a2dp_clear_log}    console=${DEBUG_LOG}
    Should Contain    ${a2dp_clear_log}    DEL


#BT L2Ping Test
    #SerialLibrary.Write Data    l2ping -c 5 ${HOST_BT_MAC}${\n}
    #Sleep    5
    #${l2ping_log}=    SerialLibrary.Read All Data    UTF-8
    #${l2ping_log}=    SerialLibrary.Read Until    ${TERMINATOR}
    #Log    ${l2ping_log}
    #Should Contain    ${l2ping_log}    5 sent, 5 received, 0% loss

Execute L2Ping And Verify
    SerialLibrary.Write Data    l2ping -c 5 ${HOST_BT_MAC}${\n}
    ${l2ping_log}=    SerialLibrary.Read Until    ${TERMINATOR}
    Log    ${l2ping_log}    console=${DEBUG_LOG}
    Should Contain    ${l2ping_log}    5 sent, 5 received, 0% loss