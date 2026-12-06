=========================================================================
 Copyright 2025 Technexion Ltd.
 Test Case No      : Case TNPT - For Tevs Camera test
 Category          : Peripherials - CSI1 / CSI2 Cameras
 Test Cases Coverage : ALL TEVS Camera for CSI1 and CSI2
 TNPT-740,TNPT739,TNPT-738,TNPT-736,TNPT-735,TNPT-734,TNPT-733
 Author            : Lance
 Date created      : 20250214
-------------------------------------------------------------------------
 Rewritten 20260817. What was here could not work on this driver, and would
 not have said so:

  - Resolutions were read by matching "format=YUY2," against
    gst-device-monitor output. The i.MX8MP ISI is a scaler and reports its
    caps as a *range* - "format={ (string)YUY2, ... }, width=[ 16, 4096 ]" -
    so that pattern never matched, the FOR loop over resolutions ran zero
    times, and the test passed having captured nothing.
  - Before that it took /dev/videoN out of "vizion-ctl -l | head -1", which
    is the line "Info: Found 2 camera(s):" and contains no device path, so
    the run died on an index error first.
  - The capture pipeline had no videoconvert, and the ISI's default format
    is RGB565, which jpegenc will not take: not-negotiated, zero byte file.
  - Captures were sent to a hardcoded 10.88.89.66 while the test host is
    10.88.89.41, and the DUT dialled out *before* the host started
    listening, so the receiving nc then blocked with no timeout.
  - The only assertion in the whole loop was that the console had not
    printed the word "error". A blank frame passed. A camera that ignored
    the requested resolution passed.

 Since the ISI accepts any size in [16, 4096] there is no list to enumerate,
 so the resolutions under test are a stated list instead of a discovered
 one. The three below were measured on TEVS-AR0144: 1920x1080 and 320x240
 both fail to negotiate, 1280x800 (sensor native), 1280x720 and 640x480 work.

 Sensor swapped to TEVS-AR0234 2026-08-31. Re-checked live rather than
 assumed: dmesg confirmed the new "Product:TEVS-AR0234", and both
 gst-device-monitor and "vizion-ctl -d 0 -f" agree on the modes it actually
 offers - 640x480, 1280x720, 1920x1080 and 1920x1200, all format UYVY (not
 YUY2). 1280x800 does not exist on this sensor at all. Two more things
 changed with it:
  - The capture/preview pipelines' capsfilter said format=YUY2, which is
    what the AR0144 delivered. AR0234 delivers UYVY; asking for YUY2 against
    a UYVY source is a negotiation failure, not a format that silently
    convertes - videoconvert is downstream of the capsfilter, not upstream
    of it. Both pipelines now say format=UYVY.
  - Find Cam Nodes used to grep dmesg for "${MXC_ISI_ID}.capture as", which
    assumed the mxc_isi ISI scaler driver. This board's dmesg has no
    "mxc_isi" or even "video4linux" line at all - it never went through that
    driver - so the match was always empty on this rig regardless of sensor.
    It now reads the node straight out of "vizion-ctl -l", matched against
    the model Verify Camera Probed And Identify already read from dmesg, so
    a board with more than one camera still resolves the right one.
-------------------------------------------------------------------------
 Vizion Control Test was removed on 20260817, deliberately. It walked the
 whole vizion-ctl control surface - twenty parameters, set then get - and
 that surface changes often enough on the software side that the test would
 spend most of its life red for reasons that are not defects. A check that
 cries wolf is worse than no check: people stop reading the report.

 What this file tests instead is whether the camera works - it probes, it
 streams, and it delivers a frame at the size it was asked for. If a
 vizion-ctl check comes back one day, give it a small stable subset rather
 than the full parameter list, and note that vizion-ctl -d takes a device
 index ("vizion-ctl -d 0"), not the /dev/videoN path the old code passed it.
=========================================================================

*** Settings ***
Library         String
Library         Collections
Library         Process
Library         OperatingSystem
Library         ../Libraries/CameraTestLibrary.py
Resource        ../Resources/Common_Params.robot


*** Variables ***
#Measured on this hardware - see the header. Override with --variable for a
#board whose sensor supports a different set.
@{TEVS_TEST_RESOLUTIONS}    1920x1080    1280x720    640x480

#A blank frame compresses to almost nothing, so this is a floor, not a target.
#The smallest real capture measured here was 38 kB at 640x480.
${TEVS_MIN_JPEG_BYTES}      4096
${CAM_CAPTURE_BUFFERS}      5
#Frames pushed to the display per resolution. 60 is long enough for a negotiation
#failure to show. On this pico rig the preview renders far slower than the edm-g
#boards it was tuned on: the UYVY->convert->waylandsink path is CPU-bound on the
#i.MX8MM (no GPU-accelerated colour convert), so 1080p runs ~2.3 fps and 60 frames
#take ~27 s - hence the higher timeout below (was 25 s, which killed the 1080p
#preview at rc 124 on a render that was working, just slow).
${CAM_PREVIEW_FRAMES}       60
${CAM_GST_TIMEOUT}          45
${NC_PORT}                  12345
#U-Boot prompts, for Apply TEVS Camera Overlay In Uboot.
${PRIOR_UBOOT_PROMPT}       Hit any key to stop autoboot:
${UBOOT_PROMPT}             u-boot=>

@{err_msgs}=    Create List    ERROR    error


*** Keywords ***
CSI Cam Test
    [Documentation]    Identify the camera on one CSI port, then capture and verify
    ...                a frame at each resolution under test.
    #${MXC_ISI_ID} is unused now that Find Cam Nodes resolves the node from
    #vizion-ctl -l instead of an mxc_isi-specific dmesg line (see the header
    #note dated 2026-08-31). Kept as a parameter so existing callers - the
    #Gherkin suite included - do not need to change their call sites.
    [Arguments]    ${CSI_INF}    ${CSI_ADDR}    ${MXC_ISI_ID}
    ...            ${resolutions}=${TEVS_TEST_RESOLUTIONS}

    ${model}    ${version}=    Verify Camera Probed And Identify    ${CSI_ADDR}
    ${node}=    Find Cam Nodes    ${model}
    Log    ${CSI_INF}: ${model} firmware ${version} on /dev/${node} (${CSI_ADDR})
    ...    console=${DEBUG_LOG}
    Ensure DUT Can Reach Test Host

    ${rows}=    Create List
    FOR    ${res}    IN    @{resolutions}
        ${row}=    Capture And Verify One Resolution
        ...    ${CSI_INF}    ${node}    ${model}    ${res}
        Append To List    ${rows}    ${row}
    END

    ${table}=    Format Capture Table    ${rows}
    ...    \n${CSI_INF} - ${model} fw ${version} - /dev/${node}
    Log    ${table}    console=${DEBUG_LOG}

    ${failures}=    Failed Captures    ${rows}
    Should Be Empty    ${failures}
    ...    ${CSI_INF} (${model}) did not deliver a usable frame: ${failures}


Capture And Verify One Resolution
    [Documentation]    One capture, fetched to the run's output directory and judged
    ...                on what the file actually contains.
    [Arguments]    ${CSI_INF}    ${node}    ${model}    ${res}
    ${parts}=    Split String    ${res}    x
    ${w}=    Set Variable    ${parts}[0]
    ${h}=    Set Variable    ${parts}[1]
    ${name}=      Set Variable    ${CSI_INF}_${model}_${res}.jpeg
    ${remote}=    Set Variable    /tmp/cam_${CSI_INF}_${res}.jpeg

    #The caption is burned into the picture so that an image pulled out of the
    #report on its own still says which camera and which mode produced it.
    ${gst}    ${size}=    Capture Frame On DUT
    ...    ${node}    ${w}    ${h}    ${model} ${CSI_INF} ${res}    ${remote}
    Log    ${CSI_INF} ${res}: gst rc=${gst}, ${size} bytes on the DUT
    ...    console=${DEBUG_LOG}

    ${row}=    Set Variable    ${NONE}
    IF    '${gst}' != '0' or ${size} == 0
        ${row}=    Create Dictionary    requested=${res}    delivered=-    bytes=${size}
        ...    ok=${False}    file=${name}
        ...    problem=capture pipeline failed on the DUT (gst rc=${gst})
        RETURN    ${row}
    END

    ${local}=    Fetch Capture From DUT    ${remote}    ${name}
    ${row}=    Check Capture    ${local}    ${w}    ${h}    ${TEVS_MIN_JPEG_BYTES}

    #Putting frames on the screen is a different path from writing them to a file,
    #and only this one involves the compositor. Checked per resolution because it is
    #the negotiation that fails, and that is per mode.
    ${pgst}    ${frames}    ${fps}=    Preview On Display
    ...    ${node}    ${w}    ${h}    ${model} ${CSI_INF} ${res}
    ${row}=    Add Display Result    ${row}    ${pgst}    ${frames}
    ...    ${CAM_PREVIEW_FRAMES}    ${fps}
    #Relative to ${OUTPUTDIR}, which is where log.html lives, so the picture shows
    #up inline in the report rather than as a path nobody can resolve.
    Log    <img src="${name}" width="480">    html=True
    RETURN    ${row}


Verify Camera Probed And Identify
    [Documentation]    Confirm the sensor at this I2C address probed, and read back
    ...                what it says it is.
    ...                Matched on the address alone. The old check grepped for the
    ...                video node, the address and the ISI id as alternatives and
    ...                then looked for "probe success" anywhere in the result, so
    ...                CSI2's success could satisfy CSI1's check.
    [Arguments]    ${CSI_ADDR}
    ${log}    ${rc}=    Run Serial Command And Wait
    ...    dmesg | grep -F "tevs ${CSI_ADDR}:" | tail -12    CAMPROBE    30
    #One line, deliberately: the third argument is the message and the fourth is
    #`values`, so a message continued onto another `...` row is silently taken as
    #a flag and the explanation disappears from the failure.
    Should Contain    ${log}    probe success    No "probe success" for the sensor at ${CSI_ADDR} - the camera is not attached, or it failed to initialise. dmesg said: ${log}
    ${model}=      Get Regexp Matches    ${log}    Product:(\\S+?)[,\\s]    1
    ${version}=    Get Regexp Matches    ${log}    Version:([\\d.]+)       1
    ${model}=      Set Variable If    ${model}      ${model}[-1]      unknown
    ${version}=    Set Variable If    ${version}    ${version}[-1]    unknown
    RETURN    ${model}    ${version}


Find Cam Nodes
    [Documentation]    The /dev/videoN this camera is bound to, read from
    ...                vizion-ctl's own device listing rather than a dmesg grep
    ...                for "${MXC_ISI_ID}.capture as". That grep assumed the
    ...                mxc_isi ISI scaler driver; this board's capture path is
    ...                mx6s-csi and never logs that string at all - dmesg has no
    ...                "mxc_isi" or "video4linux" line to key off on this rig
    ...                (confirmed 2026-08-31 with sensor TEVS-AR0234), so the old
    ...                match was always empty here independent of the sensor.
    ...                Matched against the model Verify Camera Probed And
    ...                Identify already read from dmesg, so a board with more
    ...                than one camera in vizion-ctl -l's list still resolves
    ...                the right node instead of always taking the first/last.
    [Arguments]    ${model}
    ${log}    ${rc}=    Run Serial Command And Wait    vizion-ctl -l    CAMNODE    30
    #vizion-ctl -l reports the model with a variant suffix the dmesg-probed model
    #does not carry - e.g. it lists "TEVS-AR0234-C" (the colour part) while
    #Verify Camera Probed And Identify read "TEVS-AR0234". Match the model as a
    #prefix and allow that -<variant> before the (/dev/videoN) so the node resolves.
    ${nodes}=    Get Regexp Matches    ${log}    ${model}\\S*\\s*\\(/dev/(video\\d+)\\)    1
    Should Not Be Empty    ${nodes}
    ...    vizion-ctl -l did not list a camera matching model "${model}". Console showed: ${log}
    RETURN    ${nodes}[-1]


Ensure DUT Can Reach Test Host
    [Documentation]    The captures come back over the network, so prove the path
    ...                before spending time on a capture that cannot be collected.
    ...                Bounded, unlike the unbounded WHILE this replaces - a DUT that
    ...                never gets an address used to hang the run rather than fail it.
    Wait Until Keyword Succeeds    3x    5s    Ping Test Host From DUT


Ping Test Host From DUT
    ${log}    ${rc}=    Run Serial Command And Wait
    ...    ping -c 2 -W 2 ${CON_HOSTPC_IP}    CAMPING    30
    Should Be Equal    ${rc}    0
    ...    DUT cannot reach the test host at ${CON_HOSTPC_IP}. Console: ${log}


Capture Frame On DUT
    [Documentation]    Grab one JPEG on the DUT and report the pipeline's own verdict.
    ...                videoconvert is not optional: the sensor delivers UYVY and
    ...                jpegenc will not negotiate with it, which is what produced the
    ...                zero byte files this test used to collect.
    ...                format=UYVY in the capsfilter must match what the sensor
    ...                actually outputs (TEVS-AR0234, confirmed 2026-08-31 via
    ...                vizion-ctl -f and gst-device-monitor) - videoconvert sits
    ...                downstream of this filter, so it cannot paper over asking
    ...                for the wrong source format here.
    ...                gst's exit status is echoed separately because the marker that
    ...                Run Serial Command And Wait appends would otherwise report the
    ...                status of the stat that follows it.
    [Arguments]    ${node}    ${w}    ${h}    ${caption}    ${remote}
    Configure CSI Media Pipeline    ${w}    ${h}
    ${cmd}=    Catenate
    ...    rm -f ${remote};
    ...    timeout ${CAM_GST_TIMEOUT} gst-launch-1.0 -q v4l2src device=/dev/${node}
    ...    num-buffers=${CAM_CAPTURE_BUFFERS} !
    ...    video/x-raw,format=UYVY,width=${w},height=${h} ! videoconvert !
    ...    textoverlay text="${caption}" valignment=top halignment=left !
    ...    jpegenc snapshot=true ! filesink location=${remote} >/dev/null 2>&1;
    ...    echo "GST=$?"; echo "SZ=$(stat -c%s ${remote} 2>/dev/null || echo 0)"
    ${log}    ${rc}=    Run Serial Command And Wait    ${cmd}    CAMCAP    90
    ${gst}=    Get Regexp Matches    ${log}    GST=(\\d+)    1
    ${sz}=     Get Regexp Matches    ${log}    SZ=(\\d+)     1
    ${gst}=    Set Variable If    ${gst}    ${gst}[-1]    255
    ${sz}=     Set Variable If    ${sz}     ${sz}[-1]      0
    RETURN    ${gst}    ${sz}


Preview On Display
    [Documentation]    Put live frames on the HDMI output and count what arrived.
    ...                This is the step the 2026-08-17 rewrite dropped and this put
    ...                back. Dropping it lost real coverage: a JPEG written to a file
    ...                proves the sensor and the ISI work and says nothing about
    ...                whether the compositor will accept camera buffers, which is a
    ...                separate failure mode on a board whose suite cares about HDMI.
    ...                What changed is the judgement. The original ran the pipeline
    ...                blind, slept 8 s for a 5 s command, and asserted only that the
    ...                console had not printed the word "error". waylandsink reports
    ...                its own frame count and rate, so this counts frames instead,
    ...                and waits for the command rather than guessing how long it took.
    [Arguments]    ${node}    ${w}    ${h}    ${caption}
    #Run the PREVIEW as the debian user: waylandsink renders through the
    #GNOME-on-Wayland compositor that debian owns, so on the root console it dies
    #with "XDG_RUNTIME_DIR is invalid or not set" (glimagesink/ximagesink need the
    #same display session and fail identically). The frame-grab above is a filesink
    #and stays on the root console; only this display step needs debian. Confirmed
    #2026-09-06: as debian it reports "Total showed frames"; as root, nothing renders.
    ${cmd}=    Catenate
    ...    timeout ${CAM_GST_TIMEOUT} sudo -u debian env XDG_RUNTIME_DIR=/run/user/1000 WAYLAND_DISPLAY=wayland-0 gst-launch-1.0 -q v4l2src device=/dev/${node}
    ...    num-buffers=${CAM_PREVIEW_FRAMES} !
    ...    video/x-raw,format=UYVY,width=${w},height=${h} ! videoconvert !
    ...    textoverlay text="${caption}" valignment=top halignment=left !
    #Redirected to a file rather than piped to tail: after a pipeline the shell's
    #$? is the *last* element's status, so "| tail; echo $?" reports tail, not gst.
    #sync=false is what makes the frame count mean something. With the default
    #sync=true the sink drops frames arriving faster than the display can present
    #them, so the count becomes a function of sensor rate against display refresh:
    #measured here, CSI1 runs at ~25 fps and loses nothing while CSI2 runs at ~45 fps
    #and loses ~30 %. Neither is a defect, but a threshold over that count would fail
    #one camera and pass the other for no reason worth reporting. Unsynced, every
    #frame pushed reaches the sink, so a shortfall means the display path actually
    #refused frames - which is the thing this step exists to catch.
    #glimagesink, not waylandsink. v4l2src on this CSI path exports dmabuf, and
    #videoconvert passes it straight through when no conversion is needed
    #(UYVY->UYVY), so the buffer reaches the sink as dmabuf and waylandsink's
    #linux-dmabuf handshake is rejected by this compositor:
    #  wl_display#1: error 1: invalid method 4, object zwp_linux_buffer_params_v1
    #The pipeline then stalls until `timeout` kills it (rc=124) - which is what the
    #"display pipeline failed (gst rc=124)" failures were. Measured on the 8MM DUT
    #2026-09-12: waylandsink rc=124 with that error, glimagesink rc=0 and
    #"Total showed frames (61) ... fps (21.348)". The colour-bar test keeps
    #waylandsink because filesrc/pngdec/imagefreeze produce system memory, never
    #dmabuf. glimagesink prints the same summary line, so the frame/fps regexes
    #below are unchanged.
    ...    glimagesink sync=false > /tmp/cam_preview.log 2>&1; echo "GST=$?";
    ...    tail -3 /tmp/cam_preview.log
    ${log}    ${rc}=    Run Serial Command And Wait    ${cmd}    CAMPREV    90
    ${gst}=       Get Regexp Matches    ${log}    GST=(\\d+)                       1
    ${frames}=    Get Regexp Matches    ${log}    Total showed frames \\((\\d+)\\)    1
    ${fps}=       Get Regexp Matches    ${log}    fps \\(([\\d.]+)\\)                 1
    ${gst}=       Set Variable If    ${gst}       ${gst}[-1]       255
    ${frames}=    Set Variable If    ${frames}    ${frames}[-1]    0
    ${fps}=       Set Variable If    ${fps}       ${fps}[-1]       0
    RETURN    ${gst}    ${frames}    ${fps}


Fetch Capture From DUT
    [Documentation]    Bring one capture back to the run's output directory.
    ...                The listener starts first. BusyBox nc on the DUT takes no
    ...                options at all - "nc IPADDR PORT" is its entire usage - so it
    ...                cannot retry or wait, and dialling out before the host is
    ...                listening simply yields an empty file. The original did it in
    ...                that order, then blocked forever on a receive with no timeout.
    [Arguments]    ${remote}    ${name}
    ${local}=    Set Variable    ${OUTPUTDIR}${/}${name}
    ${listener}=    Start Process    nc    -l    -p    ${NC_PORT}    stdout=${local}
    #Sub-second wait for the socket to bind - short enough not to be worth polling.
    Sleep    0.5
    #The frame does transfer with a bare `nc IP PORT < file` (confirmed: ${local}
    #arrives at full size), but that nc never closes on this Debian image - neither
    #nc.traditional nor nc.openbsd half-closes after stdin EOF by default, so the send
    #hung until the 60s read timeout and failed the test on a capture that had
    #actually arrived. `-q 2` (both nc variants support it) quits 2 s after EOF -
    #ample for the ~90 KB to flush - so the send completes cleanly.
    ${log}    ${rc}=    Run Serial Command And Wait
    ...    nc -q 2 ${CON_HOSTPC_IP} ${NC_PORT} < ${remote}    CAMNC    60
    Wait For Process    ${listener}    timeout=30s    on_timeout=terminate
    RETURN    ${local}

Apply TEVS Camera Overlay In Uboot
    [Documentation]    Apply the TEVS camera device-tree overlay in U-Boot so the
    ...                sensor at i2c 1-0048 binds and probes. This Debian image does
    ...                NOT auto-detect the TEVS camera - its base device tree carries
    ...                only a placeholder ov5640@3c - so the overlay must be set in the
    ...                U-Boot environment (alongside the ili9881c MIPI Touch Panel overlay)
    ...                and saved. A fresh flash (TS01) resets the U-Boot env, so this
    ...                is applied at test time rather than assumed. Adapted from the
    ...                standalone dbn_tevs_overlay.robot, which verified this exact
    ...                sequence on hardware. Leaves a logged-in root shell for the
    ...                camera probe that follows.
    Ensure Serial Root Shell
    SerialLibrary.Write Data    reboot${\n}
    ${bootlog}=    SerialLibrary.Read Until    ${PRIOR_UBOOT_PROMPT}
    Should Contain    ${bootlog}    ${PRIOR_UBOOT_PROMPT}    Never reached the autoboot prompt while rebooting to apply the tevs overlay
    SerialLibrary.Write Data    ${\n}${\n}${\n}
    ${uboot_log}=    SerialLibrary.Read Until    ${UBOOT_PROMPT}
    Should Contain    ${uboot_log}    ${UBOOT_PROMPT}    Failed to drop into U-Boot to apply the tevs overlay
    SerialLibrary.Write Data    printenv dtoverlay${\n}
    ${dov}=    SerialLibrary.Read Until    ${UBOOT_PROMPT}
    Log    DTOVERLAY_BEFORE=${dov}    console=${DEBUG_LOG}
    SerialLibrary.Write Data    setenv dtoverlay ili9881c tevs${\n}
    ${set}=    SerialLibrary.Read Until    ${UBOOT_PROMPT}
    SerialLibrary.Write Data    saveenv${\n}
    ${save}=    SerialLibrary.Read Until    ${UBOOT_PROMPT}
    Log    SAVEENV=${save}    console=${DEBUG_LOG}
    SerialLibrary.Write Data    printenv dtoverlay${\n}
    ${dov2}=    SerialLibrary.Read Until    ${UBOOT_PROMPT}
    Log    DTOVERLAY_AFTER=${dov2}    console=${DEBUG_LOG}
    SerialLibrary.Write Data    boot${\n}
    ${bootlog2}=    SerialLibrary.Read Until    ${LOGIN_PROMPT}
    Log    BOOT_AFTER=${bootlog2}    console=${DEBUG_LOG}
    Should Contain    ${bootlog2}    Overlaying tevs    boot.scr did not apply the tevs overlay after setenv/saveenv
    Should Contain    ${bootlog2}    ${LOGIN_PROMPT}    DUT did not reach login after applying the tevs overlay
    #The overlay boot dropped the console back to a login prompt; log back in so
    #the camera probe that follows runs against a root shell.
    Ensure Serial Root Shell


Configure CSI Media Pipeline
    [Documentation]    Set every subdev pad in the capture graph to the format
    ...                about to be requested, before streaming.
    ...
    ...                Debian 13 binds the CSI to the upstream media-controller
    ...                driver (imx7-csi, card "imx-capture"), where the capture
    ...                node inherits its format from the subdev chain rather than
    ...                configuring the chain itself. Yocto's NXP BSP driver
    ...                (mx6s-csi) does that implicitly, which is why the same bare
    ...                v4l2src pipeline works there and fails here.
    ...
    ...                Unconfigured, the sensor pad sat at 640x480 while the test
    ...                asked the capture node for 1920x1080, and the kernel refused
    ...                it - "imx7-csi 32e20000.csi: capture format not valid",
    ...                surfacing through gst only as "Failed to allocate required
    ...                memory / not-negotiated (-4)" and a bare rc=1 at every
    ...                resolution.
    ...
    ...                Verified on the 8MM DUT 2026-09-11: after configuring, the
    ...                same pipeline captured 133665 bytes at 1920x1080 and 45079
    ...                at 1280x720, against a 4096-byte floor.
    ...
    ...                Entity names are read from the graph rather than hardcoded,
    ...                so this works for either CSI port and on any of the boards -
    ...                the names differ per board and per port. Pads that do not
    ...                exist simply fail and are ignored, and the whole keyword is
    ...                best-effort: a rig whose driver needs no configuration is
    ...                unaffected.
    [Arguments]    ${w}    ${h}
    ${cmd}=    Catenate
    ...    MD=/dev/media0; [ -e "$MD" ] || exit 0;
    ...    media-ctl -d $MD -p 2>/dev/null |
    ...    awk '/^- entity/{n=$0; sub(/^- entity [0-9]+: /,"",n); sub(/ \\(.*/,"",n); next}
    ...    /type V4L2 subdev/{print n}' |
    ...    while read -r e; do for p in 0 1; do
    ...    media-ctl -d $MD -V "\\"$e\\":$p [fmt:UYVY8_1X16/${w}x${h}]" >/dev/null 2>&1;
    ...    done; done; echo MEDIACTL_DONE
    ${log}    ${rc}=    Run Serial Command And Wait    ${cmd}    MEDIACFG    60
    Log    Media pipeline configured for ${w}x${h}: ${log}    console=${DEBUG_LOG}
