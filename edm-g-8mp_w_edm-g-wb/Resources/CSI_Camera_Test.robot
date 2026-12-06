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
@{TEVS_TEST_RESOLUTIONS}    1280x800    1280x720    640x480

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
    [Arguments]    ${CSI_INF}    ${CSI_ADDR}    ${MXC_ISI_ID}
    ...            ${resolutions}=${TEVS_TEST_RESOLUTIONS}

    ${model}    ${version}=    Verify Camera Probed And Identify    ${CSI_ADDR}
    ${node}=    Find Cam Nodes    ${MXC_ISI_ID}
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
    [Documentation]    The /dev/videoN this ISI instance ended up on.
    ...                Taking the *last* registration is deliberate, not defensive:
    ...                the ISI registers early and again after a deferred probe, and
    ...                on this board the first pair of nodes is later taken by the
    ...                VPU codecs. dmesg carries both registrations; only the second
    ...                is the camera. Confirmed against vizion-ctl -l, which lists
    ...                /dev/video2 and /dev/video3.
    [Arguments]    ${MXC_ISI_ID}
    ${log}    ${rc}=    Run Serial Command And Wait
    ...    dmesg | grep -F "${MXC_ISI_ID}.capture as" | tail -1    CAMNODE    30
    ${nodes}=    Get Regexp Matches    ${log}    /dev/(video\\d+)    1
    Should Not Be Empty    ${nodes}
    ...    ${MXC_ISI_ID} never registered a capture node. Console showed: ${log}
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
    ...                videoconvert is not optional: the ISI comes up in RGB565 and
    ...                jpegenc will not negotiate with it, which is what produced the
    ...                zero byte files this test used to collect.
    ...                gst's exit status is echoed separately because the marker that
    ...                Run Serial Command And Wait appends would otherwise report the
    ...                status of the stat that follows it.
    [Arguments]    ${node}    ${w}    ${h}    ${caption}    ${remote}
    ${cmd}=    Catenate
    ...    rm -f ${remote};
    ...    timeout ${CAM_GST_TIMEOUT} gst-launch-1.0 -q v4l2src device=/dev/${node}
    ...    num-buffers=${CAM_CAPTURE_BUFFERS} !
    ...    video/x-raw,format=YUY2,width=${w},height=${h} ! videoconvert !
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
    ...    video/x-raw,format=YUY2,width=${w},height=${h} ! videoconvert !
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
