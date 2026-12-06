=========================================================================
 Copyright 2024 Technexion Ltd.
 Test Case No      : TNPT-525 Audio Codec Sample Rate Test
 Category          : Functional Test  
 Script name       : Audio_Codec_Sample_Rate_Test.robot
 Author            : Raymond
 Date created      : 20241104
=========================================================================
#Revised: 2025, Lance Yen
# ...    Revised the Audio Codec Sample Rate Test case for optimizing the test time and add verification after audio codec script is downloade

*** Settings ***
Library    String
Resource          ../Resources/Common_Params.robot

*** Variables ***
# Most of variables are refer to Common_Params.robot

${Audio_Sample_Rate_files}   AudioSamples.tar.xz

@{Audio_Sample_Rate_list}    8000.wav    11025.wav    16000.wav    22050.wav    32000.wav    44100.wav    48000.wav

@{Aplay_errs_list}    Playback open error:    Device or resource busy    Error    ERROR    error

#${Audio_Codec_SCRIPT}       Audio_codec_test.sh

*** Keywords *** 
Audio Codec Sample Rate Test
    #Download Audio Codec Script
    Download Audio Sample Rate files

    #Play Audio Sample Rate files
    # Check and find the sound card id
    #refer to robot file : Audio_Test.robot
    ${audio_card_id}=    Sound Card ID Checker    
    FOR    ${audio_file}    IN    @{Audio_Sample_Rate_list}
        Log    Playing audio file: ${audio_file}    console=${DEBUG_LOG}
        SerialLibrary.Write Data    timeout 10 aplay -Dhw:${audio_card_id} ${audio_file}${\n}
        ${play_log}=    SerialLibrary.Read Until    ${TERMINATOR}
        Log    ${play_log}    console=${DEBUG_LOG}
        # Verify playback log
        Run Keyword And Continue On Failure    Should Contain    ${play_log}    Playing WAVE '${audio_file}'
        Run Keyword And Continue On Failure    Should Not Contain Any   ${play_log}    @{Aplay_errs_list}
    END

Download Audio Sample Rate files
    SerialLibrary.Write Data    ifconfig -a | grep -E "end|eth|mlan|wlan" -A 2${\n}
    ${chklog}=    SerialLibrary.Read Until    ${TERMINATOR}
    Log    ${chklog}    console=${DEBUG_LOG}

    ${conn_stat}=    Run Keyword And Return Status    Should Match Regexp    ${chklog}    inet\ \\w+.\\w+.\\w+.\\w+

    IF    ${conn_stat} == $True
          SerialLibrary.Write Data    wget -O ${Audio_Sample_Rate_files} http://${DL_SERVER_IP}/Audios/${Audio_Sample_Rate_files}${\n}
          ${dl_log}=    SerialLibrary.Read Until    ${TERMINATOR}
          Log    ${dl_log}     console=${DEBUG_LOG}
          SerialLibrary.Write Data    tar -xvf ${Audio_Sample_Rate_files}${\n}
          ${aud_extract_file_logs}=    SerialLibrary.Read Until    ${TERMINATOR}
          Log    ${aud_extract_file_logs}    console=${DEBUG_LOG}
    ELSE    
        Fail    Internal LAN/WLAN Connection is ${conn_stat}
    END
        

