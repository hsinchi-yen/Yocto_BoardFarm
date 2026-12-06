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

#VP8 is the SoC's other documented hardware encode format (NXP i.MX8M Mini
#fact sheet: 1080p60 H.264 and VP8 encode - H.265/VP9 encode are not
#supported in hardware at all, so there is nothing to add a case for there).
#Reuses ${RAW_FILE4ENC} - the source is raw YUV, not a pre-compressed clip, so
#the same file can be encoded to either codec and no new download-server asset
#is needed. AVI has no well-defined VP8 mapping in GStreamer, unlike H.264, so
#this pairs with webmmux/.webm instead of ${VPU_MUXER}/${DST_FILE}. Confirmed
#present in gst-inspect-1.0 on the DUT 2026-08-27: vpuenc_vp8 (IMX VPU-based
#VP8 video encoder), webmmux (WebM muxer).
${VPU_ENC_VP8}                vpuenc_vp8
${VPU_MUXER_VP8}              webmmux
${DST_FILE_VP8}               touchdown_vp8.webm

#Ceiling on the DUT-side encode itself, enforced by wrapping the command in the
#shell's own `timeout` rather than trusting Robot's read alone - the previous
#SerialLibrary.Read Until had no bound at all, so a hung `gst-launch-1.0` blocked
#this keyword (and therefore the entire suite behind it, run serially) until
#Jenkins' own global build timeout eventually force-killed the whole job hours
#later, at which point every test still queued behind this one got marked FAIL
#without ever actually running. Confirmed live 2026-09-05: this exact hang, on
#kernel 5.15/kirkstone specifically, on two different rigs (pico, edm-g-8mm) on
#the same day. touchdown.yuv is a single short raw clip with no network step in
#the encode itself, so a healthy encode is expected to finish in well under this;
#120s is a conservative first ceiling pending real measurement, not a tuned value.
${VPU_ENCODE_TIMEOUT}         120
#Budget for reading the result back: the encode ceiling plus margin for pipeline
#teardown and the shell prompt returning, same reasoning as Video_Decode_Test's
#PLAY_READ_TIMEOUT relative to PLAY_WINDOW.
${VPU_ENCODE_READ_TIMEOUT}    150
#Ceiling on the raw-YUV download inside Download RAW_FILE4ENC. touchdown.yuv
#is ~1.7 GiB (1920x1080 raw video, not compressed) and never persists across
#a fresh flash, so every run downloads it from scratch. Measured 65-72s at a
#healthy ~26-70 MB/s on this rig 2026-09-07; this leaves large headroom for a
#slower/congested network while still bounding what used to be an unbounded
#wait (see Download RAW_FILE4ENC own docs for why that wait never actually
#ended before this fix).
${RAW_FILE_DOWNLOAD_TIMEOUT}    600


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
    [Documentation]    Fetch the ~1.7 GiB raw clip fresh. Bounded and
    ...                quote-agnostic: this used to wait for the literal
    ...                ASCII string "'touchdown.yuv' saved", but wget on this
    ...                Debian image prints its confirmation with Unicode
    ...                curly quotes (U+2018/U+2019 - confirmed 2026-09-07 by
    ...                hexdumping a live download: bytes e2 80 98 / e2 80 99,
    ...                not the straight 0x27 this was matching against). That
    ...                guaranteed the match - and therefore the WHILE loop -
    ...                could never succeed, and nothing inside the loop ever
    ...                logged anything, so every fresh-flash run hit this and
    ...                hung in total silence until something external (a
    ...                manual abort, or Jenkins' 180-minute ceiling) cut it
    ...                off. Matching on "saved [" instead sidesteps the quote
    ...                style entirely, and the loop now has its own wall-clock
    ...                bound independent of any outer timeout.
    ${file_save}=    Set Variable    saved [
    SerialLibrary.Write Data    wget -O ${RAW_FILE4ENC} http://${DL_SERVER_IP}/Videos/${RAW_FILE4ENC}${\n}
    ${file_ok}=    Set Variable    ${False}
    ${deadline}=    Evaluate    time.time() + ${RAW_FILE_DOWNLOAD_TIMEOUT}    modules=time
    WHILE    ${file_ok} == ${False}
        ${file_load_log}=    SerialLibrary.Read Until    ${file_save}
        ${file_ok}=    Run Keyword And Return Status    Should Contain    ${file_load_log}    ${file_save}
        IF    not ${file_ok}
            ${now}=    Evaluate    time.time()    modules=time
            IF    ${now} > ${deadline}
                Fail    Timed out after ${RAW_FILE_DOWNLOAD_TIMEOUT}s waiting for ${RAW_FILE4ENC} to download. Last console output: ${file_load_log}
            END
            Log    Still waiting for ${RAW_FILE4ENC} to finish downloading...    console=${DEBUG_LOG}
            Sleep    1
        END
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