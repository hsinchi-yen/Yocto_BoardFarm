=========================================================================
 Copyright 2025 Technexion Ltd.
 Test Case No      : TNPT-126 VPU Video Encode Test
 Category          : Functional Test  
 Script name       : Video_Encode_Test.robot
 Author            : Raymond
 Date created      : 20250217
=========================================================================
Revised date : 20250321
Tweak and optimize the script
-------------------------------------------------------------------------

*** Settings ***
Library    String
Resource          ../Resources/Common_Params.robot

#http://10.88.88.229/Videos/touchdown.yuv
#encode test
#  echo "Test file converting with vpu encoder - ${VPU_ENC}"
#  gst-launch-1.0 -e filesrc location="${SRC_FILE}" ! videoparse format=2 width=1920 height=1080 framerate=30/1 ! "${VPU_ENC}" ! "${VPU_MUXER}" ! filesink location="${dst_file}"
#  converted_stat=$?
#  sync
#  sleep 0.5

*** Variables ***
${Video_Encode_SCRIPT}       VPU_Encode_test.sh
${RAW_FILE4ENC}              touchdown.yuv
#${DL_SERVER_IP} is defined centrally in Common_Params.robot.

${VPU_ENC}                   vpuenc_h264
${VPU_MUXER}                 avimux
${DST_FILE}                  touchdown.avi

#HEVC is the SoC's other documented hardware encode format (NXP i.MX8M Plus
#fact sheet: 1080p60 AVC/H.264 and HEVC/H.265 encode - VP8/VP9 encode are not
#supported in hardware at all, so there is nothing to add a case for there).
#Reuses ${RAW_FILE4ENC} - the source is raw YUV, not a pre-compressed clip, so
#the same file can be encoded to either codec and no new download-server asset
#is needed. AVI has no well-defined HEVC mapping in GStreamer, unlike H.264,
#so this pairs with matroskamux/.mkv instead of ${VPU_MUXER}/${DST_FILE}.
#Confirmed present in gst-inspect-1.0 on the DUT 2026-08-27: vpuenc_hevc (IMX
#VPU-based HEVC video encoder - named hevc, not h265), matroskamux.
${VPU_ENC_HEVC}               vpuenc_hevc
${VPU_MUXER_HEVC}             matroskamux
${DST_FILE_HEVC}              touchdown_hevc.mkv

#Ceiling on the DUT-side encode itself, enforced by wrapping the command in the
#shell's own `timeout` rather than trusting Robot's read alone - the previous
#SerialLibrary.Read Until had no bound at all, so a hung `gst-launch-1.0` blocked
#this keyword (and therefore the entire suite behind it, run serially) until
#Jenkins' own global build timeout eventually force-killed the whole job hours
#later, at which point every test still queued behind this one got marked FAIL
#without ever actually running. Confirmed live 2026-09-05: this exact hang, on
#kernel 6.6/scarthgap, on this rig, and separately on kernel 5.15/kirkstone on
#pico and edm-g-8mm the same day. touchdown.yuv is a single short raw clip with
#no network step in the encode itself, so a healthy encode is expected to finish
#in well under this; 120s is a conservative first ceiling pending real
#measurement, not a tuned value.
${VPU_ENCODE_TIMEOUT}         120
#Budget for reading the result back: the encode ceiling plus margin for pipeline
#teardown and the shell prompt returning, same reasoning as Video_Decode_Test's
#PLAY_READ_TIMEOUT relative to PLAY_WINDOW.
${VPU_ENCODE_READ_TIMEOUT}    150


*** Keywords ***
Video Encode Test
    [Documentation]    Encode ${RAW_FILE4ENC} via the VPU, bounded so a hung encoder
    ...                fails this test instead of blocking the whole suite behind it.
    [Arguments]    ${encoder}=${VPU_ENC}    ${muxer}=${VPU_MUXER}    ${dst_file}=${DST_FILE}
    Check RAW File
    Log    \nStart performing Video Encoding (${encoder})...    console=${DEBUG_LOG}
    ${enc_log}    ${rc}=    Run Serial Command And Wait
    ...    timeout ${VPU_ENCODE_TIMEOUT} gst-launch-1.0 -e filesrc location="${RAW_FILE4ENC}" ! videoparse format=2 width=1920 height=1080 framerate=30/1 ! ${encoder} ! ${muxer} ! filesink location="${dst_file}"
    ...    ENCPROBE    ${VPU_ENCODE_READ_TIMEOUT}
    Log    ${enc_log}    console=${DEBUG_LOG}
    Should Not Be Equal As Integers    ${rc}    124
    ...    VPU encode (${encoder}) hung and was killed after ${VPU_ENCODE_TIMEOUT}s. Console showed: ${enc_log}
    Should Contain    ${enc_log}    Execution ended

    SerialLibrary.Write Data    gst-play ${dst_file}${\n}
    ${play_log}=     SerialLibrary.Read Until    ${TERMINATOR}
    Log    ${play_log}    console=${DEBUG_LOG}
 
Check RAW File
    SerialLibrary.Write Data    ls -l${\n}
    Sleep    3
    ${file_log}=    SerialLibrary.Read All Data    UTF-8
    Log    ${file_log}    console=${DEBUG_LOG}
    ${file_ok}=    Run Keyword And Return Status    Should Contain    ${file_log}    ${RAW_FILE4ENC}
    IF    ${file_ok} == ${False}
          Download RAW_FILE4ENC           
    END

Download RAW_FILE4ENC
    ${file_save}=    Set Variable    'touchdown.yuv' saved
    SerialLibrary.Write Data    wget -O ${RAW_FILE4ENC} http://${DL_SERVER_IP}/Videos/${RAW_FILE4ENC}${\n}
    ${file_ok}=    Set Variable    ${False}
    WHILE    ${file_ok} == ${False}
        ${file_load_log}=    SerialLibrary.Read Until       ${file_save}
        ${file_ok}=    Run Keyword And Return Status    Should Contain    ${file_load_log}    ${file_save}
        Sleep    1
    END
    Sleep    5
    SerialLibrary.Write Data    ls -l${\n}
    Sleep    3
    ${file_log}=    SerialLibrary.Read All Data    UTF-8
    Log    ${file_log}    console=${DEBUG_LOG}

#Read SerialConsole and output
#    FOR    ${files}    IN    @{Video_Encode_Sample_files}
#        ${line}=    SerialLibrary.Read Until    PASS
#        Log     ${line}    console=yes
#        IF    'FAIL' in '''${line}'''    Fail
##        #IF    '${TERMINATOR}' in '''${line}'''    BREAK
#   END   

#Download Progress checker
#    ${isDone}=    Set Variable    ${False}
#    WHILE    not ${isDone}
#        ${dl_log}=    SerialLibrary.Read Until    100
#        ${isDone}=    Run Keyword And Return Status    Should Contain    ${dl_log}    100%
#        Log To Console    ${dl_log}
#        Sleep    1
#    END
#    Log    ${dl_log}    console=yes

#Download Video Decode Script
#    SerialLibrary.Write Data    ifconfig -a | grep -E "eth|mlan|wlan" -A 2${\n}
#    Sleep    1
#    ${chklog}=    SerialLibrary.Read All Data    UTF-8
#    Log    ${chklog}

#    ${conn_stat}=    Run Keyword And Return Status    Should Match Regexp    ${chklog}    inet\ \\w+.\\w+.\\w+.\\w+
#
#    IF    ${conn_stat} == $True
#          SerialLibrary.Write Data    wget -O ${Video_Encode_SCRIPT} http://${DL_SERVER_IP}/RF_TestScripts/${Video_Encode_SCRIPT}${\n}
#          Sleep    1

#         ${dl_log}=    SerialLibrary.Read Until    ${TERMINATOR}
#          Log    ${dl_log} 
#          #Download Progress checker
#    ELSE    
#        Log    Internal LAN/WLAN Connection is ${conn_stat}
#        Fail
#    END