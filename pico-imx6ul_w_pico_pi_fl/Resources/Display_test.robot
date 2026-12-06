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

#Safety net only. glmark2 is done the moment it prints its score, so this is the
#worst case we are willing to wait, not the time the test normally takes.
#Measured 338.9s on 2026-08-14, so this leaves ~44% headroom for thermal
#throttling or added scenes. Raising it costs a normal run nothing - the wait ends
#when the score appears - and only changes how long a hung benchmark is given
#before the test fails and says so.
${GLMARK_TIMEOUT}    600

${HDMI_KEY_KEYWODR}    DesignWare HDMI
#edm-imx6 uses the legacy mxc_hdmi + IPU + fbdev display stack, which has no DRM
#connector sysfs and no DDC i2c adapter, so the i.MX8-style get-edid|parse-edid path
#(Parse HDMI EDID / Find HDMI I2C Bus below) does not apply here. The mxc_hdmi driver
#instead exposes hot-plug-detect directly via this sysfs file: it reads "plugin" when
#a sink is attached and "plugout" when not - a direct, SoC-appropriate connected check.
${HDMI_CABLE_STATE_PATH}    /sys/devices/platform/soc/20e0000.hdmi_video/cable_state
${HDMI_CABLE_CONNECTED}     plugin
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

# ---------------------------------------------------------------------------
# LCD panel (PICO-PI baseboard, 800x480 parallel RGB via mxcfb/fbdev)
# Added 2026-09-18. Named LCD, not MIPI: this board drives a parallel RGB panel
# ("video=mxcfb0:dev=lcd,800x480@60,if=RGB24" in /proc/cmdline), not a MIPI DSI
# one, so the MIPI naming from the 8M-series suites would be wrong here.
# ---------------------------------------------------------------------------
${LCD_FB_NODE}            /sys/class/graphics/fb0
${LCD_EXPECTED_RES}       800x480
${LCD_BACKLIGHT_PATH}     /sys/class/backlight/backlight
${LCD_TOUCH_I2C}          0-0038
${LCD_TOUCH_NAME}         edt-ft5x06
#The input device registers under a DIFFERENT name than the i2c device: the i2c
#node is edt-ft5x06 but /proc/bus/input/devices reports N: Name="generic ft5x06
#(82)". Match on the common substring so both spellings satisfy it, rather than
#asserting one name in two places where the kernel uses two. Confirmed on the DUT
#2026-09-18: /dev/input/event0 = "generic ft5x06 (82)".
${LCD_TOUCH_INPUT_NAME}   ft5x06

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

HDMI Cable Connected Check
    [Documentation]    Confirm an HDMI sink is physically connected using the mxc_hdmi
    ...                driver's hot-plug-detect state. edm-imx6 uses the legacy
    ...                mxc_hdmi/IPU/fbdev stack (no DRM connector sysfs, no DDC i2c
    ...                adapter), so the i.MX8-style get-edid | parse-edid path cannot
    ...                run here. cable_state reads "plugin" when a display is attached
    ...                and "plugout" when not - a direct HPD signal for "is the LCD
    ...                connected". Verified 2026-09-15: cable_state=plugin with the
    ...                bench HDMI LCD attached; fbset then reports the sink's mode.
    SerialLibrary.Reset Input Buffer    ${SERIAL_PORT}
    ${cable_log}    ${rc}=    Run Serial Command And Wait
    ...    cat ${HDMI_CABLE_STATE_PATH}    HDMICABLE    15
    Log    ${cable_log}    console=${DEBUG_LOG}
    Should Be Equal As Integers    ${rc}    0
    ...    Could not read ${HDMI_CABLE_STATE_PATH} (rc=${rc}): ${cable_log}
    Should Contain    ${cable_log}    ${HDMI_CABLE_CONNECTED}
    ...    msg=HDMI sink not detected - cable_state is not "${HDMI_CABLE_CONNECTED}": ${cable_log}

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
    SerialLibrary.Write Data    timeout 10 ${GPU_TEST_CMD}${\n}
    ${gpu_play_log}=    SerialLibrary.Read Until    ${TERMINATOR}
    Log    ${gpu_play_log}    console=${DEBUG_LOG}
    Run Keyword And Continue On Failure    Should Contain    ${gpu_play_log}    glmark2 Score:



Check LCD Panel Connected
    [Documentation]    Confirm the LCD framebuffer is present and sized as expected.
    ...                There is no HPD line to read as HDMI has: this is a parallel RGB
    ...                panel on fbdev, so the framebuffer itself is the evidence that
    ...                the panel is configured. fb0's virtual_size reads "800,960" -
    ...                960 is 2x480 for double buffering, so only the width and the
    ...                mode list are checked. Confirmed on the DUT 2026-09-18:
    ...                /sys/class/graphics/fb0/modes = U:800x480p-53.
    SerialLibrary.Reset Input Buffer    ${SERIAL_PORT}
    ${fb_log}    ${rc}=    Run Serial Command And Wait
    ...    cat ${LCD_FB_NODE}/modes    LCDPANEL    15
    Log    ${fb_log}    console=${DEBUG_LOG}
    Should Be Equal As Integers    ${rc}    0
    ...    Could not read ${LCD_FB_NODE}/modes (rc=${rc}) - no LCD framebuffer: ${fb_log}
    Should Contain    ${fb_log}    ${LCD_EXPECTED_RES}
    ...    msg=LCD panel not reporting ${LCD_EXPECTED_RES} in ${LCD_FB_NODE}/modes: ${fb_log}

LCD Panel Backlight Control
    [Documentation]    Sweep the backlight through off, mid and max, reading the value
    ...                back each time. max_brightness is 7 on this panel (confirmed on
    ...                the DUT 2026-09-18), so the steps are derived from it rather than
    ...                hard-coded - a different panel with a different range still works.
    ...                The original level is restored at the end so the test leaves the
    ...                bench as it found it.
    ${max_log}    ${rc}=    Run Serial Command And Wait
    ...    cat ${LCD_BACKLIGHT_PATH}/max_brightness    BLMAX    15
    Should Be Equal As Integers    ${rc}    0
    ...    Could not read ${LCD_BACKLIGHT_PATH}/max_brightness (rc=${rc}): ${max_log}
    ${max_m}=    Get Regexp Matches    ${max_log}    (?m)^\\s*(\\d+)\\s*$    1
    Should Not Be Empty    ${max_m}    Could not parse max_brightness from: ${max_log}
    ${max}=    Convert To Integer    ${max_m}[0]
    ${orig_log}    ${orc}=    Run Serial Command And Wait
    ...    cat ${LCD_BACKLIGHT_PATH}/brightness    BLORIG    15
    ${orig_m}=    Get Regexp Matches    ${orig_log}    (?m)^\\s*(\\d+)\\s*$    1
    ${orig}=    Set Variable If    ${orig_m}    ${orig_m}[0]    ${max}
    ${mid}=    Evaluate    max(1, int(${max}/2))
    FOR    ${level}    IN    0    ${mid}    ${max}
        ${set_log}    ${src}=    Run Serial Command And Wait
        ...    echo ${level} > ${LCD_BACKLIGHT_PATH}/brightness; cat ${LCD_BACKLIGHT_PATH}/brightness
        ...    BLSET    15
        Should Be Equal As Integers    ${src}    0
        ...    Failed to set backlight to ${level} (rc=${src}): ${set_log}
        ${read_m}=    Get Regexp Matches    ${set_log}    (?m)^\\s*(\\d+)\\s*$    1
        Should Not Be Empty    ${read_m}    Could not read back brightness after setting ${level}: ${set_log}
        Should Be Equal As Integers    ${read_m}[-1]    ${level}
        ...    msg=Backlight did not take the requested level: asked ${level}, reads ${read_m}[-1]
        Log    Backlight level ${level} of ${max} verified    console=${DEBUG_LOG}
        Sleep    1
    END
    Run Serial Command And Wait    echo ${orig} > ${LCD_BACKLIGHT_PATH}/brightness    BLREST    15
    Log    Backlight restored to ${orig}    console=${DEBUG_LOG}

LCD Panel Touch Check
    [Documentation]    Confirm the capacitive touch controller probed and is exposed as
    ...                an input device. The IC on this baseboard is ${LCD_TOUCH_NAME} at
    ...                i2c ${LCD_TOUCH_I2C} (confirmed on the DUT 2026-09-18 -
    ...                /sys/bus/i2c/devices/3-0038/name = edt-ft5x06), NOT the goodix/
    ...                ILI part the 8M-series suites assume.
    ...
    ...                No human interaction is available on this rig, so this cannot
    ...                confirm that touches themselves are received - it checks the
    ...                driver bound and evtest can enumerate the device.
    ${drv_log}    ${rc}=    Run Serial Command And Wait
    ...    cat /sys/bus/i2c/devices/${LCD_TOUCH_I2C}/name; ls -l /sys/bus/i2c/devices/${LCD_TOUCH_I2C}/driver
    ...    TOUCHDRV    20
    Log    ${drv_log}    console=${DEBUG_LOG}
    Should Contain    ${drv_log}    ${LCD_TOUCH_NAME}
    ...    msg=Touch controller ${LCD_TOUCH_NAME} not present at i2c ${LCD_TOUCH_I2C}: ${drv_log}
    Should Be Equal As Integers    ${rc}    0
    ...    msg=Touch controller ${LCD_TOUCH_NAME} is on the bus but NO DRIVER is bound to ${LCD_TOUCH_I2C}. Check dmesg for "touchscreen probe failed" - on this board the edt_ft5x06 probe failed with "supply vcc not found", i.e. the panel is absent or the DT lacks its regulators. Console showed: ${drv_log}
    ${ev_log}    ${erc}=    Run Serial Command And Wait
    ...    grep -i -B1 -A4 ${LCD_TOUCH_INPUT_NAME} /proc/bus/input/devices
    ...    TOUCHEV    20
    Log    ${ev_log}    console=${DEBUG_LOG}
    Should Be Equal As Integers    ${erc}    0
    ...    msg=No input device matching "${LCD_TOUCH_INPUT_NAME}" in /proc/bus/input/devices - the touch driver did not register one. NOTE the edt_ft5x06 probe is intermittent on this board: it failed on one boot ("supply vcc not found" / "touchscreen probe failed") and succeeded on the next, so a reboot may clear this. Console showed: ${ev_log}
    Should Contain    ${ev_log}    event
    ...    msg=Touch input device found but no event handler registered - evtest would have nothing to open: ${ev_log}
