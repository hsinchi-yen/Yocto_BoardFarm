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
#socket are unreachable from root's serial session, so glmark2-es2-wayland run
#as root blocks on the compositor connect and times out (that was the 600s
#GLMARK_TIMEOUT failure). Root can `sudo -u debian` with no password. Validated
#live 2026-09-06: glmark2 Score 39 on the Vivante GC7000NanoUltra.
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


#Color-bar workflow adapted from EDM-G-8MP Case TNUT-143. Generate the images
#at the connected panel's native mode, keep them somewhere the Debian desktop
#user can read, then display them through that user's live GNOME/Wayland session.
@{Color_patterns}       red    green    blue    white    black    gradient
${COLOR_BAR_SIZE}       720x1280
${COLOR_BAR_DIR}        /home/debian/Pictures/robot-color-bars
${EOG_RUN_AS}           ${WAYLAND_RUN_AS} DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus

#Download Server IP for vpu test
#${DL_SERVER_IP} is defined centrally in Common_Params.robot.
${TEST_CLIP_FILE}       big_buck_bunny_1080p_H264_AAC_25fps_7200K.mp4
#Download the clip to /tmp (world-readable), not root's home: the video is
#played back by the `debian` user that owns the Wayland session (see VPU
#Short Test Clip Play), and it cannot read files under /root.
${TEST_CLIP_PATH}       /tmp/${TEST_CLIP_FILE}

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

Check If ImageMagick Is Installed
    [Documentation]    Install the Case TNUT-143 image generator when the Debian
    ...                preload does not already provide it, then prove both
    ...                commands used by the color-bar workflow are available.
    ${convert_log}    ${convert_rc}=    Run Serial Command And Wait
    ...    command -v convert
    ...    CONVERTPROBE    10
    IF    ${convert_rc} != 0
        ${install_log}    ${install_rc}=    Run Serial Command And Wait
        ...    DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=120 install -y imagemagick
        ...    IMINSTALL    300
        Log    ImageMagick installation output: ${install_log}    console=${DEBUG_LOG}
        Should Be Equal As Integers    ${install_rc}    0
        ...    Failed to install ImageMagick: ${install_log}
    END
    ${tools_log}    ${tools_rc}=    Run Serial Command And Wait
    ...    command -v convert && command -v identify
    ...    IMTOOLPROBE    10
    Log    ImageMagick tools: ${tools_log}    console=${DEBUG_LOG}
    Should Be Equal As Integers    ${tools_rc}    0
    ...    ImageMagick convert/identify commands are unavailable: ${tools_log}

Generate Color Bar Image
    [Documentation]    Generate the six solid/gradient images used by EDM-G-8MP
    ...                Case TNUT-143 and verify each PNG has the LVDS panel's
    ...                native dimensions.
    Check If ImageMagick Is Installed
    ${dir_log}    ${dir_rc}=    Run Serial Command And Wait
    ...    mkdir -p ${COLOR_BAR_DIR} && chmod 755 ${COLOR_BAR_DIR}
    ...    COLORBARDIR    10
    Should Be Equal As Integers    ${dir_rc}    0
    ...    Could not prepare ${COLOR_BAR_DIR}: ${dir_log}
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

Display Color Bar Image
    [Documentation]    Display each generated image on the panel through the Debian
    ...                user's active Wayland session, and prove the display process
    ...                stayed alive throughout its window.
    ...
    ...                Uses a GStreamer imagefreeze pipeline rather than a GUI image
    ...                viewer, ported from edm-g-8mm where the same change is already
    ...                passing. Debian 13 has no `eog` at all - GNOME 48 dropped it
    ...                and the image ships `loupe` instead - so the old launch died
    ...                immediately with "env: 'eog': No such file or directory",
    ...                leaving an empty log and a PID that was already gone by the
    ...                liveness check. loupe is not a drop-in replacement either: it
    ...                is a single-instance GApplication, so launched in the
    ...                background it hands the file to the primary instance over
    ...                D-Bus and exits at once. gst-launch stays in the foreground
    ...                holding the frame until it is killed, so the same
    ...                launch/liveness/kill pattern works unchanged.
    ...
    ...                waylandsink is correct here even though the video tests had to
    ...                move to glimagesink: imagefreeze/videoconvert hand over
    ...                ordinary system-memory buffers, not the VPU's dmabuf, so the
    ...                linux-dmabuf handshake that compositor rejects is never used.
    FOR    ${color}    IN    @{Color_patterns}
        ${viewer_pid}=    Set Variable    ${EMPTY}
        TRY
            ${launch_log}    ${launch_rc}=    Run Serial Command And Wait
            ...    nohup ${WAYLAND_RUN_AS} gst-launch-1.0 -q filesrc location=${COLOR_BAR_DIR}/color_bar_${color}.png ! pngdec ! imagefreeze ! videoconvert ! waylandsink >/tmp/robot-eog-${color}.log 2>&1 & echo EOGPID:$!
            ...    EOGSTART${color}    10
            Log    Launched ${color} color-bar display: ${launch_log}    console=${DEBUG_LOG}
            Should Be Equal As Integers    ${launch_rc}    0
            ...    The color-bar display could not be launched for ${color}: ${launch_log}
            ${viewer_pids}=    Get Regexp Matches    ${launch_log}    (?m)^EOGPID:(\\d+)\\r?$    1
            Should Not Be Empty    ${viewer_pids}
            ...    Could not capture the color-bar display PID for ${color}: ${launch_log}
            ${viewer_pid}=    Set Variable    ${viewer_pids}[0]
            Sleep    3
            ${viewer_log}    ${viewer_rc}=    Run Serial Command And Wait
            ...    kill -0 ${viewer_pid}
            ...    EOGALIVE${color}    10
            ${eog_log}    ${eog_log_rc}=    Run Serial Command And Wait
            ...    cat /tmp/robot-eog-${color}.log
            ...    EOGLOG${color}    10
            Log    Color-bar display output for ${color}: ${eog_log}    console=${DEBUG_LOG}
            Should Be Equal As Integers    ${viewer_rc}    0
            ...    The color-bar display exited before ${color} completed its interval: ${eog_log}
        FINALLY
            IF    '${viewer_pid}' != ''
                Run Keyword And Ignore Error    Run Serial Command And Wait
                ...    kill ${viewer_pid}
                ...    EOGSTOP${color}    10
            END
        END
    END


Download Short Video Clip for Display Test
    SerialLibrary.Write Data    ifconfig -a | grep -E "eth|mlan|wlan" -A 2${\n}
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
    #Explicit hardware pipeline instead of gst-play-1.0, ported from edm-g-8mp
    #2026-09-11. Three things on this image force it:
    #
    #1. Audio. gst-play autoplugs an audio branch, and this board has no sound
    #   card at all (`aplay -l`: "no soundcards found"). The NXP BEEP/AAC wrapper
    #   loaded and the run never advanced past Prerolling. The demuxer's audio pad
    #   is therefore terminated in a fakesink: the container still demuxes, but
    #   nothing reaches an audio codec or a sink that needs hardware.
    #2. The video sink. waylandsink's linux-dmabuf handshake is rejected by this
    #   compositor - "wl_display#1: error 1: invalid method 4, object
    #   zwp_linux_buffer_params_v1#18" - and playback freezes at 0.0%.
    #   glimagesink renders through the GL/EGL path glmark2 already uses here.
    #3. vpudec needs root for its contiguous VPU/DMA memory, so run as root while
    #   borrowing the debian session's runtime/display/D-Bus environment rather
    #   than running as the debian user.
    #
    #The clip is H264+AAC in MP4, so the parse chain is qtdemux ! h264parse.
    SerialLibrary.Write Data    timeout 20 env XDG_RUNTIME_DIR=/run/user/1000 WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus gst-launch-1.0 -e filesrc location=${TEST_CLIP_PATH} ! qtdemux name=d d.video_0 ! queue ! h264parse ! vpudec ! imxvideoconvert_g2d ! glimagesink sync=true d.audio_0 ! queue ! fakesink sync=false${\n}
    ${clip_play_log}=    SerialLibrary.Read Until    ${TERMINATOR}
    Log    ${clip_play_log}    console=${DEBUG_LOG}
    #glimagesink drops late buffers, so the printed position jumps and the exact
    #"0:00:09.0" waylandsink used to emit is not guaranteed. Assert instead that
    #playback reached ~9s or beyond of the 45s clip, which proves the
    #VPU -> G2D -> GL path ran to depth rather than stalling at 0%.
    Run Keyword And Continue On Failure    Should Match Regexp    ${clip_play_log}    0:00:(09|1[0-9])\\.\\d

GPU Short Test Play
    SerialLibrary.Write Data    timeout 10 ${GPU_TEST_CMD}${\n}
    ${gpu_play_log}=    SerialLibrary.Read Until    ${TERMINATOR}
    Log    ${gpu_play_log}    console=${DEBUG_LOG}
    Run Keyword And Continue On Failure    Should Contain    ${gpu_play_log}    glmark2 Score:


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
    ...                touches are actually received. evtest is run with stdin
    ...                closed so it prints its device list and then exits at the
    ...                event-number prompt, rather than blocking on a choice.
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

    #evtest needs no interrupting here. With stdin at /dev/null it prints the
    #device list, reaches its "Select the device event number" prompt, reads EOF
    #and exits on its own - confirmed on this DUT 2026-09-13, where it listed
    #"/dev/input/event0: generic ft5x06 (79)" and returned to the shell unaided.
    #
    #The previous shape wrote evtest, slept a fixed 1s and sent Ctrl-C. That is a
    #race, and the DUT lost it on 2026-09-12: the Ctrl-C arrived before evtest had
    #printed anything, so the test compared the device name against a bare prompt
    #("evtest [?2004l [?2004hroot@pico-imx8mm:~#") and failed a board whose touch
    #controller had already been proven present twice above - once in
    #/proc/bus/input/devices, once in dmesg. Bounding the wait on the shell's own
    #exit status removes the guess: the listing is complete before the marker
    #arrives, however long enumeration takes.
    ${touch_log}    ${rc}=    Run Serial Command And Wait
    ...    timeout 15 evtest </dev/null 2>&1 | head -30
    ...    TOUCHEVQ    45
    Log    evtest device listing: ${touch_log}    console=${DEBUG_LOG}
    #No rc assertion: evtest exits non-zero after the EOF on stdin (it falls
    #through to its usage text), which says nothing about whether the device was
    #listed. The listing itself is the evidence.
    Should Contain    ${touch_log}    ${touch_dev_name}
    ...    evtest did not list "${touch_dev_name}" as an input device. Console showed: ${touch_log}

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
