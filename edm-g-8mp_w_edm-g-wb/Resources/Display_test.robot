=========================================================================
 Copyright 2025 Technexion Ltd.
 Test Case No      : TNPT-67, 419, 423, 70
 Category          : Display 
 Script name       : Display_test.robot
 Author            : Lance
 Date created      : 20250312
=========================================================================
Test purpose:
- Perform glmark2-es2-wayland benchmark test
- To verify the HDMI display function
- To verify the HDMI EDID content
- To verify the current resolution for display include hdmi, lvds, mipi and ttl
- To verify the color bar test for display include hdmi, lvds, mipi and ttl
-------------------------------------------------------------------------

*** Settings ***
Library        Collections
Resource       ../Resources/Common_Params.robot

*** Variables ***
#most of the variables are defined in Common_Params.robot
${GPU_TEST_CMD}      glmark2-es2-wayland --fullscreen --annotate

#The shortest glmark2 invocation that still prints a score: one scene, bounded
#duration. Used by GPU Short Test Play, which only needs to prove the GPU
#rendered and reported - not to benchmark it.
${GPU_SHORT_TEST_CMD}    glmark2-es2-wayland --fullscreen --annotate -b build:duration=2
${GPU_SHORT_TIMEOUT}     90

#Safety net only. glmark2 is done the moment it prints its score, so this is the
#worst case we are willing to wait, not the time the test normally takes.
#Measured 338.9s on 2026-08-14, so this leaves ~44% headroom for thermal
#throttling or added scenes. Raising it costs a normal run nothing - the wait ends
#when the score appears - and only changes how long a hung benchmark is given
#before the test fails and says so.
${GLMARK_TIMEOUT}    600

${HDMI_KEY_KEYWODR}    DesignWare HDMI
@{EDID CONTAINER}      Identifier    
...    ModelName    
...    VendorName


# dictionary (dict) for color bar test   
&{COLOR_BAR}    red=fb-test -r
...    green=fb-test -g    
...    blue=fb-test -b  
...    white=fb-test -w  
...    black=cat /dev/zero > /dev/fb0
...    Fullcolor=fb-test 

#Download Server IP for vpu test
#${DL_SERVER_IP} is defined centrally in Common_Params.robot.
${TEST_CLIP_FILE}       big_buck_bunny_1080p_H264_AAC_25fps_7200K.mp4

*** Keywords ***
3D Glmark Benchmark Test
    [Documentation]    Run the glmark2 suite and read back its score.
    ...                Polls for the score rather than sleeping out the worst case: the
    ...                previous fixed `Sleep 6m 30s` was 49% of the entire TS03 group's
    ...                runtime and waited the full 390s even when glmark2 had long since
    ...                finished.
    SerialLibrary.Reset Input Buffer    ${SERIAL_PORT}
    SerialLibrary.Write Data    ${GPU_TEST_CMD}${\n}
    ${3dbenchmark_log}=    Read Serial Until Regexp    glmark2 Score:\\s*\\d+    ${GLMARK_TIMEOUT}
    Log    ${3dbenchmark_log}    console=${DEBUG_LOG}
    ${3D_Score}=    Extract Glmark2 Score    ${3dbenchmark_log}
    Log    GPU Benchmark Score : ${3D_Score}    console=${DEBUG_LOG}

Extract Glmark2 Score
    [Documentation]    Pull the score out of glmark2's summary by matching the label it
    ...                is printed with. The previous version took the third-from-last
    ...                line by position, which only held while the read happened to stop
    ...                at a fixed point in the output.
    [Arguments]    ${glmark_log}
    ${scores}=    Get Regexp Matches    ${glmark_log}    glmark2 Score:\\s*(\\d+)    1
    Should Not Be Empty    ${scores}
    ...    glmark2 did not report a score within ${GLMARK_TIMEOUT}s
    RETURN    ${scores}[-1]

Find HDMI I2C Bus
    SerialLibrary.Write Data    i2cdetect -l${\n}
    Sleep    1
    ${i2clog}=    SerialLibrary.Read All Data    UTF-8
    Log    ${i2clog}    console=${DEBUG_LOG}
    ${matches}=    Get Regexp Matches    ${i2clog}    i2c-(\\d)\\s+i2c\\s+${HDMI_KEY_KEYWODR}
    ${i2c_hdmi}=   Get Regexp Matches    ${matches[0]}    (\\d)
    ${i2c_id}=    Get From List    ${i2c_hdmi}    1   
    Log    HDMIID: ${i2c_id}    console=${DEBUG_LOG}
    RETURN    ${i2c_id}

EDID Content Check
    [Arguments]    ${edid_datalog}
    FOR    ${content}    IN    @{EDID CONTAINER}
        Run Keyword And Continue On Failure    Should Contain    ${edid_datalog}    ${content}
    END

Parse HDMI EDID
    ${i2c_bus}=    Find HDMI I2C Bus
    SerialLibrary.Write Data    get-edid -b ${i2c_bus} | parse-edid${\n}
    ${hdmi_edid_log}=    SerialLibrary.Read Until    ${TERMINATOR}
    Log    ${hdmi_edid_log}    console=${DEBUG_LOG}
    EDID Content Check    ${hdmi_edid_log}

Cur Resolution Check
    SerialLibrary.Write Data    fbset${\n}
    Sleep    1
    ${cur_res_log}=    SerialLibrary.Read All Data    UTF-8
    Log    ${cur_res_log}    console=${DEBUG_LOG}
    ${cur_res}=    Get Regexp Matches    ${cur_res_log}    geometry\\s(\\d+\\s\\d+)\\s
    ${is_cur_res_valid}=    Run Keyword And Return Status    Should Not Be Empty    ${cur_res}
    #check if the resolution is correct or being set
    IF    ${is_cur_res_valid}
        ${cur_res}=    Get Regexp Matches    ${cur_res_log}    mode\\s\"(\\d+x\\d+)\"
        Log    ${cur_res}    console=${DEBUG_LOG}
        Log    Resolution is set    console=${DEBUG_LOG}
    ELSE
        Fail    Fail to get current resolution
    END

Stop the weston service
    SerialLibrary.Write Data    systemctl stop weston${\n}
    Sleep    1
    ${stoplog}=    SerialLibrary.Read All Data    UTF-8
    Log    ${stoplog}    console=${DEBUG_LOG}

Start the weston service
    SerialLibrary.Write Data    systemctl start weston${\n}
    Sleep    1
    ${startlog}=    SerialLibrary.Read All Data    UTF-8
    Log    ${startlog}    console=${DEBUG_LOG}

Color Bar Test
    FOR    ${color}    IN    @{COLOR_BAR}
        SerialLibrary.Write Data    ${COLOR_BAR}[${color}]${\n}
        Sleep    3
        ${colorlog}=    SerialLibrary.Read All Data    UTF-8
        Log    Test Color:${color}, ${colorlog}    console=${DEBUG_LOG}
    END


Download Short Video Clip for Display Test
    Ensure Wired Download Path
    SerialLibrary.Write Data    ifconfig -a | grep -E "eth|mlan|wlan" -A 2${\n}
    Sleep    1
    ${chklog}=    SerialLibrary.Read All Data    UTF-8
    Log    ${chklog}    console=${DEBUG_LOG}

    ${conn_stat}=    Run Keyword And Return Status    Should Match Regexp    ${chklog}    inet\ \\w+.\\w+.\\w+.\\w+

    IF    ${conn_stat} == $True
          SerialLibrary.Write Data    wget -O ${TEST_CLIP_FILE} http://${DL_SERVER_IP}/Videos/${TEST_CLIP_FILE}${\n}
          ${clip_dl_log}=    SerialLibrary.Read Until    ${TERMINATOR}
          Log    ${clip_dl_log}     console=${DEBUG_LOG}
    ELSE    
        Log    Internal LAN/WLAN Connection is ${conn_stat}    console=${DEBUG_LOG}
        Fail
    END

VPU Short Test Clip Play
    Download Short Video Clip for Display Test
    SerialLibrary.Write Data    timeout 15 gst-play-1.0 ${TEST_CLIP_FILE}${\n}
    ${clip_play_log}=    SerialLibrary.Read Until    0:00:09.1
    Log    ${clip_play_log}    console=${DEBUG_LOG}
    Run Keyword And Continue On Failure    Should Contain    ${clip_play_log}    0:00:09.0

GPU Short Test Play
    [Documentation]    Prove the GPU renders and reports a score, using the
    ...                shortest glmark2 run that still produces one.
    ...
    ...                The old shape ran the FULL glmark2 suite under `timeout 10`.
    ...                The suite needs ~339s to reach its summary (see
    ...                GLMARK_TIMEOUT above), so it was always killed long before
    ...                printing anything, and the test then failed looking for a
    ...                "glmark2 Score:" line that could never have appeared.
    ...                Measured on edm-g-8mm 2026-09-15: `timeout 10` with the full
    ...                suite exits 14 with no score at all.
    ...
    ...                Selecting one scene with a bounded duration finishes in
    ...                seconds and still prints the summary - same measurement,
    ...                2s instead of 339s. Measured on the same board:
    ...                    [build] duration=2: FPS: 388 FrameTime: 2.582 ms
    ...                    glmark2 Score: 387
    ...                exit 0 in 2s. The wait ends on the score rather than a fixed
    ...                interval, so a slower board costs only the time it needs.
    ...
    ...                The score's VALUE is deliberately not asserted - this test
    ...                exists to show the GPU rendered and reported, not to judge
    ...                performance. GPU Benchmark Test covers the full suite.
    SerialLibrary.Write Data    ${GPU_SHORT_TEST_CMD}${\n}
    ${gpu_play_log}=    Read Serial Until Regexp    glmark2 Score:\\s*\\d+    ${GPU_SHORT_TIMEOUT}
    Log    ${gpu_play_log}    console=${DEBUG_LOG}
    ${scores}=    Get Regexp Matches    ${gpu_play_log}    glmark2 Score:\\s*(\\d+)    1
    Should Not Be Empty    ${scores}
    ...    glmark2 printed no score within ${GPU_SHORT_TIMEOUT}s. Console showed: ${gpu_play_log}
    Log    glmark2 short-run score: ${scores}[-1] (value not asserted)    console=${DEBUG_LOG}
