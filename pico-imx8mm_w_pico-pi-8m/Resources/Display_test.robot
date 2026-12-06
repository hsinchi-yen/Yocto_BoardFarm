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

#Nothing below names a specific chip or vendor string on purpose. The chip3
#line6/7/9 GPIO mapping this project inherited from another board's test
#(fixed 2026-08-28 - see Gpio_Control_Test.robot) is exactly what copying a
#hardcoded, unverified identifier across platforms costs: the values looked
#plausible and were simply wrong for this board's wiring. Every one of these
#is discovered from a stable sysfs *class* convention instead, so porting to
#another i.MX8M-family board only requires the class to still exist with
#exactly one device in it - no per-platform chip name to remember to update.

#/sys/class/drm is the generic DRM class path (present on any Linux DRM
#driver, not an i.MX-specific "display-subsystem" platform device name).
#This board's panel is DSI-to-LVDS (sn65dsi84 bridge), so the connector
#shows up as card0-DSI-1, not a "LVDS-N" name - confirmed on hardware
#2026-08-28. The pattern matches either naming, so the same keyword works
#unchanged on a board with a native LVDS connector instead of DSI-bridged.
${LVDS_STATUS_NODE_ROOT}       /sys/class/drm
${LVDS_STATUS_NODE_PATTERN}    .*/card[0-9]+-(DSI|LVDS)-[0-9]+$

#/sys/class/backlight/*/ is the generic backlight class. Confirmed on
#hardware 2026-08-28: exactly one entry (lvds_backlight), with
#brightness/actual_brightness/max_brightness as separate files
#(max_brightness was 7) - the discovery keyword below fails clearly instead
#of guessing if a future board ever exposes more than one.

#/proc/bus/input/devices is the standard kernel input-device listing on any
#Linux target; matching "Touch" in a device's Name= line is a broadly-used
#convention for touchscreens regardless of the controller chip, so this does
#not need to know this board uses an EETI EXC80H60 (confirmed on hardware
#2026-08-28) versus whatever touch IC a different board uses.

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


Check MIPI Panel Connected
    [Documentation]    Find the panel's DRM connector status node under the
    ...                generic /sys/class/drm class and fail clearly if it is
    ...                not there or not connected, instead of letting every
    ...                downstream keyword fail on a missing path. Matches
    ...                DSI-N or LVDS-N since this board's panel is
    ...                DSI-to-LVDS (sn65dsi84 bridge) and DRM exposes it as
    ...                card0-DSI-1, not a "LVDS-N" name - confirmed on
    ...                hardware 2026-08-28.
    # /sys/class/drm/card0-DSI-1 is a symlink to the real device path.
    # -maxdepth 1 matches the symlink entry itself by name without ever
    # descending into it, which is exactly what we want: this sysfs subtree
    # is a device dependency graph (consumer/supplier links), not a tree, so
    # a naive "follow symlinks and recurse" (-L with no depth cap) walks
    # into genuine cycles and times out - confirmed on hardware 2026-08-29,
    # first attempt used -L alone and every one of the 4 LVDS cases timed
    # out at 10s with "File system loop detected" on the console instead of
    # the original zero-matches failure. Capping depth at 1 avoids needing
    # -L at all: find still has to stat the entry to compare its name, but
    # never opens it as a directory.
    # sed prefixes each real output line with "NODE:" so real results can be
    # told apart from the echoed command line - but a plain "NODE:(\\S+)"
    # match is not enough by itself: the sed program's own source text
    # ("sed 's/^/NODE:/'") also contains the literal substring "NODE:" (mid
    # line, followed by "/'"), and an unanchored match grabbed THAT instead
    # of the real result. Confirmed on hardware 2026-08-29 (twice - this is
    # the second attempt). The fix is anchoring to true line-start with
    # (?m)^: the echoed command has "NODE:" in the middle of a line, but
    # sed's own prefix always lands at the start of its own output line, so
    # only a real result can match there. \\r? guards against CRLF serial
    # line endings. Same reasoning applies to BLDEV: below in Find LVDS
    # Backlight Node, which has never yet been exercised on real hardware
    # (every prior run failed here first) - fixed proactively rather than
    # waiting to rediscover the identical bug in a later run.
    ${log}    ${rc}=    Run Serial Command And Wait
    ...    find ${LVDS_STATUS_NODE_ROOT} -maxdepth 1 -regextype posix-extended -regex '${LVDS_STATUS_NODE_PATTERN}' | sed 's/^/NODE:/'
    ...    LVDSNODEQ    10
    Log    find rc=${rc}, raw output: ${log}    console=${DEBUG_LOG}
    ${connector_nodes}=    Get Regexp Matches    ${log}    (?m)^NODE:(\\S+)\\r?$    1
    Log    Matched connector node(s): ${connector_nodes}    console=${DEBUG_LOG}
    Should Not Be Empty    ${connector_nodes}
    ...    No DRM connector node under ${LVDS_STATUS_NODE_ROOT} matched ${LVDS_STATUS_NODE_PATTERN}
    ${status_log}    ${status_rc}=    Run Serial Command And Wait
    ...    cat ${connector_nodes}[0]/status
    ...    LVDSSTATQ    10
    Log    cat rc=${status_rc}, LVDS/DSI connector status at ${connector_nodes}[0]/status: ${status_log}    console=${DEBUG_LOG}
    Should Contain    ${status_log}    connected
    ...    Panel connector at ${connector_nodes}[0] is not connected: ${status_log}

Find MIPI Panel Touch Device Name
    [Documentation]    Discover the touchscreen's registered input device
    ...                name instead of hardcoding a chip/vendor string, so
    ...                the same keyword works on a board with a different
    ...                touch controller. "Touch" in the Name= field is a
    ...                broadly-used kernel/driver convention for
    ...                touchscreens, not specific to this board's EETI part
    ...                (confirmed on hardware 2026-08-28).
    ...
    ...                Extended 2026-09-04: this board's touch controller is
    ...                an EDT FT5x06 (edt-ft5x06 driver, bound at I2C 2-0038 -
    ...                confirmed live on hardware), which registers its input
    ...                device as Name="generic ft5x06 (79)" - no "Touch"
    ...                substring at all, unlike the EETI part above. Matching
    ...                "ft5x06" too keeps this working on both without going
    ...                back to a single hardcoded name.
    ${log}    ${rc}=    Run Serial Command And Wait
    ...    cat /proc/bus/input/devices
    ...    TOUCHDEVQ    10
    Log    /proc/bus/input/devices rc=${rc}, raw output: ${log}    console=${DEBUG_LOG}
    ${dev_names}=    Get Regexp Matches    ${log}    Name="([^"]*(?:[Tt]ouch|ft5x06)[^"]*)"    1
    Log    Input device name(s) matching "Touch"/"ft5x06": ${dev_names}    console=${DEBUG_LOG}
    Should Not Be Empty    ${dev_names}
    ...    No input device matching "Touch" or "ft5x06" in /proc/bus/input/devices
    RETURN    ${dev_names}[0]

MIPI Panel Touch Check
    [Documentation]    No human interaction is available on this rig, so this
    ...                only confirms the touch driver probed successfully and
    ...                the resulting input device is enumerable - not that
    ...                touches are actually received. evtest is interrupted
    ...                right after it prints the device list, before it would
    ...                block waiting for an interactive event-number choice.
    ${touch_dev_name}=    Find MIPI Panel Touch Device Name
    Log    Discovered touch input device: ${touch_dev_name}    console=${DEBUG_LOG}

    # Checked via grep's own exit code, not by searching ${dmesg_log} for
    # ${touch_dev_name}: the echoed command line itself contains that exact
    # string (it's inside the grep pattern being typed), so a text search
    # would find it there and pass even with zero real dmesg matches - a
    # silent false-pass, not just a false-fail like the connector-node bug
    # above. rc=0 means grep matched a real line; rc=1 means it found none.
    ${dmesg_log}    ${dmesg_rc}=    Run Serial Command And Wait
    ...    dmesg | grep -iF "${touch_dev_name}"
    ...    TOUCHDMESGQ    10
    Log    dmesg grep rc=${dmesg_rc}, matching lines: ${dmesg_log}    console=${DEBUG_LOG}
    Should Be Equal As Integers    ${dmesg_rc}    0
    ...    dmesg has no probe trace for touch controller "${touch_dev_name}"

    SerialLibrary.Reset Input Buffer    ${SERIAL_PORT}
    SerialLibrary.Write Data    evtest${\n}
    Sleep    1
    SerialLibrary.Write Data    ${CTRL_C}
    ${touch_log}=    SerialLibrary.Read Until    ${TERMINATOR}
    Log    evtest device listing (Ctrl-C sent before any event-number prompt could block): ${touch_log}    console=${DEBUG_LOG}
    Should Contain    ${touch_log}    ${touch_dev_name}
    ...    evtest did not list "${touch_dev_name}" as an input device

Find MIPI Panel Backlight Node
    [Documentation]    Discover the backlight sysfs directory instead of
    ...                hardcoding its name, since it has historically
    ...                differed per SoC (the reference this was adapted from
    ...                carries separate IMX93/IMX8MM constants for exactly
    ...                that reason). Confirmed on hardware 2026-08-28:
    ...                exactly one entry (lvds_backlight).
    # (?m)^...\\r? anchoring is required, not optional: see Check MIPI Panel
    # Connected's comment above for why an unanchored "BLDEV:(\\S+)" would
    # match inside the echoed "sed 's/^/BLDEV:/'" command text itself
    # instead of a real ls result.
    ${log}    ${rc}=    Run Serial Command And Wait
    ...    ls /sys/class/backlight/ | sed 's/^/BLDEV:/'
    ...    BLLISTQ    10
    Log    ls /sys/class/backlight/ rc=${rc}, raw output: ${log}    console=${DEBUG_LOG}
    ${dev_names}=    Get Regexp Matches    ${log}    (?m)^BLDEV:(\\S+)\\r?$    1
    Log    Backlight class entries found: ${dev_names}    console=${DEBUG_LOG}
    Length Should Be    ${dev_names}    1
    ...    Expected exactly one /sys/class/backlight/ entry, found: ${dev_names}
    RETURN    /sys/class/backlight/${dev_names}[0]

MIPI Panel Backlight Control
    [Documentation]    Sweep every brightness level from 0 to the panel's own
    ...                reported max, verifying each one reads back correctly,
    ...                then restore whatever brightness was active before the
    ...                test started.
    ${backlight_node}=    Find MIPI Panel Backlight Node
    Log    Discovered backlight node: ${backlight_node}    console=${DEBUG_LOG}

    #Every read below pipes through `sed 's/^/BL:/'` so the value can be
    #pulled out with one unambiguous regex, and every extraction anchors to
    #line-start with (?m)^...\r? - not just a bare "BL:(\d+)" search. Without
    #the anchor, this happened to still work only because "BL:" in the
    #echoed "sed 's/^/BL:/'" command text is followed by "/'", not a digit,
    #so \d+ could not match there; that is a coincidence of this exact sed
    #script, not something to rely on (see Check MIPI Panel Connected's
    #comment above, where the equivalent unanchored \S+ match against a
    #"NODE:" prefix DID grab the echoed command text on real hardware).
    ${cur_log}    ${cur_rc}=    Run Serial Command And Wait
    ...    cat ${backlight_node}/actual_brightness | sed 's/^/BL:/'
    ...    BLCURQ    10
    Log    read default brightness rc=${cur_rc}, raw output: ${cur_log}    console=${DEBUG_LOG}
    ${cur_matches}=    Get Regexp Matches    ${cur_log}    (?m)^BL:(\\d+)\\r?$    1
    Should Not Be Empty    ${cur_matches}    Could not read actual_brightness from ${backlight_node}
    ${cur_brightness}=    Convert To Integer    ${cur_matches}[0]
    Log    default brightness: ${cur_brightness}    console=${DEBUG_LOG}

    ${max_log}    ${max_rc}=    Run Serial Command And Wait
    ...    cat ${backlight_node}/max_brightness | sed 's/^/BL:/'
    ...    BLMAXQ    10
    Log    read max brightness rc=${max_rc}, raw output: ${max_log}    console=${DEBUG_LOG}
    ${max_matches}=    Get Regexp Matches    ${max_log}    (?m)^BL:(\\d+)\\r?$    1
    Should Not Be Empty    ${max_matches}    Could not read max_brightness from ${backlight_node}
    ${max_brightness}=    Convert To Integer    ${max_matches}[0]
    Log    max brightness: ${max_brightness}    console=${DEBUG_LOG}

    FOR    ${lvl}    IN RANGE    0    ${max_brightness + 1}
        ${set_log}    ${set_rc}=    Run Serial Command And Wait
        ...    echo ${lvl} > ${backlight_node}/brightness ; cat ${backlight_node}/actual_brightness | sed 's/^/BL:/'
        ...    BLSETQ${lvl}    10
        Log    set level ${lvl} rc=${set_rc}, raw output: ${set_log}    console=${DEBUG_LOG}
        ${set_matches}=    Get Regexp Matches    ${set_log}    (?m)^BL:(\\d+)\\r?$    1
        Should Not Be Empty    ${set_matches}    Could not read back actual_brightness after setting ${lvl}
        ${brightness}=    Convert To Integer    ${set_matches}[0]
        Log    Set brightness to ${lvl}, actual brightness: ${brightness}    console=${DEBUG_LOG}
        Run Keyword And Continue On Failure    Should Be Equal As Integers    ${brightness}    ${lvl}
        ...    Requested brightness ${lvl} but actual_brightness reports ${brightness}
    END

    ${restore_log}    ${restore_rc}=    Run Serial Command And Wait
    ...    echo ${cur_brightness} > ${backlight_node}/brightness ; cat ${backlight_node}/actual_brightness | sed 's/^/BL:/'
    ...    BLRESTOREQ    10
    Log    restore rc=${restore_rc}, raw output: ${restore_log}    console=${DEBUG_LOG}
    Log    Restored brightness to ${cur_brightness}    console=${DEBUG_LOG}
