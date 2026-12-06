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

#glmark2 (any GL/Wayland client) must run as the user that owns the running
#compositor, not root. This Debian image auto-logs-in the `debian` user into
#GNOME-on-Wayland; its XDG_RUNTIME_DIR (/run/user/1000, mode 700) and wayland-0
#socket are unreachable from root's serial session, so glmark2-es2-wayland run as
#root blocks on the compositor connect and times out (the GLMARK_TIMEOUT failure).
#Root can `sudo -u debian` with no password. Bench-confirm the debian uid is 1000.
${WAYLAND_RUN_AS}    sudo -u debian env XDG_RUNTIME_DIR=/run/user/1000 WAYLAND_DISPLAY=wayland-0
${GPU_TEST_CMD}      ${WAYLAND_RUN_AS} glmark2-es2-wayland --fullscreen --annotate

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

#Debian GNOME/Wayland color-bar workflow (replaces the fb-test dict above, which
#writes to /dev/fb0 - invisible while the Wayland compositor owns the screen).
#Generate solid/gradient PNGs with ImageMagick, then display them fullscreen
#through Eye of GNOME in the debian user's live Wayland session. eog -nf fullscreens
#regardless of image size, so COLOR_BAR_SIZE is cosmetic; BENCH-CONFIRM the
#EDM-G-WB LVDS panel's native geometry (via Cur Resolution Check / fbset) if exact
#pixel match matters. The default below is a common LVDS size, not this panel's.
@{Color_patterns}       red    green    blue    white    black    gradient
${COLOR_BAR_SIZE}       1280x800
${COLOR_BAR_DIR}        /home/debian/Pictures/robot-color-bars
${EOG_RUN_AS}           ${WAYLAND_RUN_AS} DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus

#Download Server IP for vpu test
#${DL_SERVER_IP} is defined centrally in Common_Params.robot.
${TEST_CLIP_FILE}       big_buck_bunny_1080p_H264_AAC_25fps_7200K.mp4
#Download the clip to /tmp (world-readable), not root's home: the player runs as the
#debian user (see VPU Short Test Clip Play), which cannot read files under /root.
${TEST_CLIP_PATH}       /tmp/${TEST_CLIP_FILE}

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
    Ensure Read Edid Installed
    ${i2c_bus}=    Find HDMI I2C Bus
    SerialLibrary.Write Data    get-edid -b ${i2c_bus} | parse-edid${\n}
    ${hdmi_edid_log}=    SerialLibrary.Read Until    ${TERMINATOR}
    Log    ${hdmi_edid_log}    console=${DEBUG_LOG}
    EDID Content Check    ${hdmi_edid_log}

Ensure Read Edid Installed
    [Documentation]    get-edid + parse-edid come from the read-edid package, which
    ...                the Yocto image ships but the Debian image does not (confirmed
    ...                live 2026-09-08: "-bash: get-edid: command not found"). It IS
    ...                in Debian apt, so ensure it per flash - idempotently. Same
    ...                apt-install-once pattern as the memtester/fio helpers.
    ${chk}    ${rc}=    Run Serial Command And Wait    command -v get-edid && command -v parse-edid    READEDIDCHK    20
    Return From Keyword If    '${rc}' == '0'
    Log    read-edid missing - installing from apt (once per flash)...    console=${DEBUG_LOG}
    ${log}    ${rc}=    Run Serial Command And Wait
    ...    L=$(mktemp); { apt-get -o DPkg::Lock::Timeout=120 update -qq && apt-get -o DPkg::Lock::Timeout=120 install -y -qq read-edid; } >"$L" 2>&1; RC=$?; tail -12 "$L"; (exit $RC)    READEDIDINST    300
    Should Be Equal    ${rc}    0    read-edid apt install failed on DUT: ${log}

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

Check If ImageMagick Is Installed
    [Documentation]    Install the image generator (ImageMagick) when the Debian
    ...                preload does not already provide it, then prove both commands
    ...                used by the color-bar workflow are available.
    ${convert_log}    ${convert_rc}=    Run Serial Command And Wait    command -v convert    CONVERTPROBE    10
    IF    ${convert_rc} != 0
        ${install_log}    ${install_rc}=    Run Serial Command And Wait
        ...    DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=120 install -y imagemagick    IMINSTALL    300
        Log    ImageMagick installation output: ${install_log}    console=${DEBUG_LOG}
        Should Be Equal As Integers    ${install_rc}    0    Failed to install ImageMagick: ${install_log}
    END
    ${tools_log}    ${tools_rc}=    Run Serial Command And Wait    command -v convert && command -v identify    IMTOOLPROBE    10
    Log    ImageMagick tools: ${tools_log}    console=${DEBUG_LOG}
    Should Be Equal As Integers    ${tools_rc}    0
    ...    ImageMagick convert/identify commands are unavailable: ${tools_log}

Generate Color Bar Image
    [Documentation]    Generate the six solid/gradient images and verify each PNG has
    ...                the requested dimensions.
    Check If ImageMagick Is Installed
    ${dir_log}    ${dir_rc}=    Run Serial Command And Wait
    ...    mkdir -p ${COLOR_BAR_DIR} && chmod 755 ${COLOR_BAR_DIR}    COLORBARDIR    10
    Should Be Equal As Integers    ${dir_rc}    0    Could not prepare ${COLOR_BAR_DIR}: ${dir_log}
    FOR    ${color}    IN    @{Color_patterns}
        IF    '${color}' == 'gradient'
            ${generate_command}=    Set Variable
            ...    convert -size ${COLOR_BAR_SIZE} gradient:red-blue ${COLOR_BAR_DIR}/color_bar_${color}.png
        ELSE
            ${generate_command}=    Set Variable
            ...    convert -size ${COLOR_BAR_SIZE} xc:${color} ${COLOR_BAR_DIR}/color_bar_${color}.png
        END
        ${generate_log}    ${generate_rc}=    Run Serial Command And Wait
        ...    ${generate_command} && test "$(identify -format %wx%h ${COLOR_BAR_DIR}/color_bar_${color}.png)" = "${COLOR_BAR_SIZE}"
        ...    COLORBARGEN${color}    30
        Log    Generated color-bar image ${color}: ${generate_log}    console=${DEBUG_LOG}
        Should Be Equal As Integers    ${generate_rc}    0
        ...    Failed to generate a ${COLOR_BAR_SIZE} ${color} image: ${generate_log}
    END

Ensure Eog Installed
    [Documentation]    Eye of GNOME (eog) is the fullscreen viewer the color-bar step
    ...                uses, but it is NOT in the base Debian 13/NXP image (confirmed
    ...                live 2026-09-09: "env: 'eog': No such file or directory") and a
    ...                re-flash wipes it, so ensure it per flash - idempotently, via
    ...                apt (works through the lab mirror, like memtester/read-edid).
    ${chk}    ${rc}=    Run Serial Command And Wait    command -v eog    EOGCHK    20
    Return From Keyword If    '${rc}' == '0'
    Log    eog missing - installing from apt (once per flash)...    console=${DEBUG_LOG}
    ${log}    ${rc}=    Run Serial Command And Wait
    ...    L=$(mktemp); { apt-get -o DPkg::Lock::Timeout=120 update -qq && apt-get -o DPkg::Lock::Timeout=120 install -y -qq eog; } >"$L" 2>&1; RC=$?; tail -12 "$L"; (exit $RC)    EOGINST    300
    Should Be Equal    ${rc}    0    eog apt install failed on DUT: ${log}

Display Color Bar Image
    [Documentation]    Display each generated image fullscreen through Eye of GNOME in
    ...                the Debian user's active Wayland session. The viewer must remain
    ...                alive throughout each display window.
    Ensure Eog Installed
    FOR    ${color}    IN    @{Color_patterns}
        ${viewer_pid}=    Set Variable    ${EMPTY}
        TRY
            ${launch_log}    ${launch_rc}=    Run Serial Command And Wait
            ...    nohup ${EOG_RUN_AS} eog -nf ${COLOR_BAR_DIR}/color_bar_${color}.png >/tmp/robot-eog-${color}.log 2>&1 & echo EOGPID:$!
            ...    EOGSTART${color}    10
            Log    Launched ${color} color-bar viewer: ${launch_log}    console=${DEBUG_LOG}
            Should Be Equal As Integers    ${launch_rc}    0
            ...    Eye of GNOME could not be launched for ${color}: ${launch_log}
            ${viewer_pids}=    Get Regexp Matches    ${launch_log}    (?m)^EOGPID:(\\d+)\\r?$    1
            Should Not Be Empty    ${viewer_pids}
            ...    Could not capture the Eye of GNOME PID for ${color}: ${launch_log}
            ${viewer_pid}=    Set Variable    ${viewer_pids}[0]
            Sleep    3
            ${viewer_log}    ${viewer_rc}=    Run Serial Command And Wait    kill -0 ${viewer_pid}    EOGALIVE${color}    10
            ${eog_log}    ${eog_log_rc}=    Run Serial Command And Wait    cat /tmp/robot-eog-${color}.log    EOGLOG${color}    10
            Log    Eye of GNOME output for ${color}: ${eog_log}    console=${DEBUG_LOG}
            Should Be Equal As Integers    ${viewer_rc}    0
            ...    Eye of GNOME exited before ${color} completed its display interval: ${eog_log}
        FINALLY
            IF    '${viewer_pid}' != ''
                Run Keyword And Ignore Error    Run Serial Command And Wait    kill ${viewer_pid}    EOGSTOP${color}    10
            END
        END
    END


Download Short Video Clip for Display Test
    SerialLibrary.Write Data    ifconfig -a | grep -iE "end[0-9]|eth[0-9]|wlan[0-9]|mlan[0-9]" -A 3${\n}
    Sleep    1
    ${chklog}=    SerialLibrary.Read All Data    UTF-8
    Log    ${chklog}    console=${DEBUG_LOG}

    ${conn_stat}=    Run Keyword And Return Status    Should Match Regexp    ${chklog}    inet\ \\w+.\\w+.\\w+.\\w+

    IF    ${conn_stat} == $True
          SerialLibrary.Write Data    wget -O ${TEST_CLIP_PATH} http://${DL_SERVER_IP}/Videos/${TEST_CLIP_FILE}${\n}
          ${clip_dl_log}=    SerialLibrary.Read Until    ${TERMINATOR}
          Log    ${clip_dl_log}     console=${DEBUG_LOG}
    ELSE    
        Log    Internal LAN/WLAN Connection is ${conn_stat}    console=${DEBUG_LOG}
        Fail
    END

VPU Short Test Clip Play
    Download Short Video Clip for Display Test
    #Same explicit hardware pipeline VPU Decode uses (see Video_Decode_Test.robot), run as
    #root while borrowing the debian GL/Wayland session, ending in glimagesink. Two 8MP
    #realities force this over the simpler `gst-play-1.0`: gst-play's autoplug crashes in
    #this image's broken python3-gi gst-plugin-scanner, and waylandsink's dmabuf path is
    #rejected by this board's GNOME/Mutter ("wl_display invalid method 4" on
    #zwp_linux_buffer_params_v1) so the frame freezes at 0%. glimagesink renders through
    #the GL/EGL path glmark2 uses. vpudec needs root for its contiguous VPU/DMA memory; the
    #clip is H264 in an MP4 container, so the parse chain is qtdemux ! h264parse.
    SerialLibrary.Write Data    timeout 15 env XDG_RUNTIME_DIR=/run/user/1000 WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus gst-launch-1.0 -e filesrc location=${TEST_CLIP_PATH} ! qtdemux ! h264parse ! vpudec ! imxvideoconvert_g2d ! glimagesink sync=true${\n}
    ${clip_play_log}=    SerialLibrary.Read Until    ${TERMINATOR}
    Log    ${clip_play_log}    console=${DEBUG_LOG}
    #glimagesink samples the printed position irregularly - it drops late buffers, so the
    #stream jumps (e.g. 0:00:08.8 -> 0:00:09.8) and the exact "0:00:09.0" the Pico's
    #waylandsink emitted is not guaranteed. The pipeline clock still advances at ~realtime,
    #so assert instead that playback reached at least ~9s of the 45s clip, which proves the
    #VPU -> G2D -> GL path ran to depth rather than stalling at 0%.
    Run Keyword And Continue On Failure    Should Match Regexp    ${clip_play_log}    0:00:(09|1[0-4])\\.\\d

GPU Short Test Play
    SerialLibrary.Write Data    timeout 10 ${GPU_TEST_CMD}${\n}
    ${gpu_play_log}=    SerialLibrary.Read Until    ${TERMINATOR}
    Log    ${gpu_play_log}    console=${DEBUG_LOG}
    Run Keyword And Continue On Failure    Should Contain    ${gpu_play_log}    glmark2 Score:
