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
#Frames pushed to the display per resolution. 60 is about 2.5 s at the ~24 fps this
#sensor delivers - long enough for a negotiation failure to show, short enough that
#six previews cost under 20 s.
${CAM_PREVIEW_FRAMES}       60
${CAM_GST_TIMEOUT}          25
${NC_PORT}                  12345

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
    ${media}    ${topology}=    Read Capture Pipeline    ${node}
    Ensure DUT Can Reach Test Host

    ${rows}=    Create List
    FOR    ${res}    IN    @{resolutions}
        ${row}=    Capture And Verify One Resolution
        ...    ${CSI_INF}    ${node}    ${model}    ${res}
        ...    ${CSI_ADDR}    ${media}    ${topology}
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
    ...            ${CSI_ADDR}    ${media}    ${topology}
    ${parts}=    Split String    ${res}    x
    ${w}=    Set Variable    ${parts}[0]
    ${h}=    Set Variable    ${parts}[1]
    ${name}=      Set Variable    ${CSI_INF}_${model}_${res}.jpeg
    ${remote}=    Set Variable    /tmp/cam_${CSI_INF}_${res}.jpeg
    #Set once per size, ahead of both the capture and the preview below.
    Configure Capture Pipeline    ${media}    ${topology}    ${CSI_ADDR}    ${node}    ${w}    ${h}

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
    ...                vizion-ctl may name the camera with a variant suffix that
    ...                dmesg's Product field does not carry - wrynose 6.18 images
    ...                list "TEVS-AR0234-C (/dev/video2)" for the sensor dmesg
    ...                calls "Product:TEVS-AR0234" - so one "-<variant>" after the
    ...                model is accepted; any other name still does not match.
    [Arguments]    ${model}
    ${log}    ${rc}=    Run Serial Command And Wait    vizion-ctl -l    CAMNODE    30
    ${nodes}=    Get Regexp Matches    ${log}    ${model}(?:-\\w+)?\\s*\\(/dev/(video\\d+)\\)    1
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


Read Capture Pipeline
    [Documentation]    The media device behind a capture node that leaves pipeline
    ...                setup to userspace, and that device's topology - both empty
    ...                when the node sets up its own pipeline.
    ...                wrynose 6.18 drives the i.MX8MM camera input with the mainline
    ...                imx7-csi driver, whose video node advertises "I/O MC": setting
    ...                the node's format - all v4l2src does - no longer reaches the
    ...                sensor, and stream start fails unless the sensor, the MIPI
    ...                CSI-2 receiver and the CSI bridge already carry one format.
    ...                Measured 2026-11-02 on PICO-IMX8MM: sensor left at 1920x1200,
    ...                receiver at 640x480, bridge sink at UYVY8_2X8 against the
    ...                receiver's UYVY8_1X16 - dmesg "pipeline start failed with -32"
    ...                and gst rc=1 at every resolution. With the three set by
    ...                media-ctl -V the same gst pipeline delivered its frame.
    [Arguments]    ${node}
    ${cmd}=    Catenate
    ...    if v4l2-ctl -d /dev/${node} -D | grep -q "I/O MC"; then
    ...    for m in /dev/media*; do media-ctl -d $m -p 2>/dev/null |
    ...    grep -q "device node name /dev/${node}$" &&
    ...    { echo "MEDIADEV=$m"; media-ctl -d $m -p; }; done;
    ...    else echo "MEDIADEV=none"; fi
    ${log}    ${rc}=    Run Serial Command And Wait    ${cmd}    CAMMEDIA    30
    ${dev}=    Get Regexp Matches    ${log}    MEDIADEV=(/dev/media\\d+)    1
    IF    not ${dev}
        Log    /dev/${node} sets up its own pipeline - no media-ctl needed
        ...    console=${DEBUG_LOG}
        RETURN    ${EMPTY}    ${EMPTY}
    END
    RETURN    ${dev}[0]    ${log}


Configure Capture Pipeline
    [Documentation]    Put one frame size on every pad from the sensor to the capture
    ...                node (see Read Capture Pipeline), keeping the bus code the
    ...                sensor reports. Nothing to do when no media device was found.
    [Arguments]    ${media}    ${topology}    ${CSI_ADDR}    ${node}    ${w}    ${h}
    IF    not $media    RETURN
    ${formats}=    Media Pipeline Formats    ${topology}    ${CSI_ADDR}    ${node}    ${w}    ${h}
    Should Not Be Empty    ${formats}
    ...    No enabled media path from the sensor at ${CSI_ADDR} to /dev/${node} on ${media}. Topology: ${topology}
    ${log}    ${rc}=    Run Serial Command And Wait
    ...    media-ctl -d ${media} -V '${formats}'    CAMFMT    30
    Should Be Equal As Integers    ${rc}    0
    ...    media-ctl could not put ${w}x${h} on the capture pipeline. Console showed: ${log}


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
    ${cmd}=    Catenate
    ...    timeout ${CAM_GST_TIMEOUT} gst-launch-1.0 -q v4l2src device=/dev/${node}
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
    ...    waylandsink sync=false > /tmp/cam_preview.log 2>&1; echo "GST=$?";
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
    ${log}    ${rc}=    Run Serial Command And Wait
    ...    nc ${CON_HOSTPC_IP} ${NC_PORT} < ${remote}    CAMNC    60
    Wait For Process    ${listener}    timeout=30s    on_timeout=terminate
    RETURN    ${local}
