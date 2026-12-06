=========================================================================
 Copyright 2025 Technexion Ltd.
 Test Case No      : TNPT-125 VPU Video Decode Test
 Category          : Functional Test  
 Script name       : Video_Decode_Test.robot
 Author            : Raymond
 Date created      : 20250217
=========================================================================
Revised: 20250325, Lance Yen
For Better Readability and test flow handling.
-------------------------------------------------------------------------

*** Settings ***
Library    String
Resource          ../Resources/Common_Params.robot

*** Variables ***
&{VIDEO_FILE_MAPS}    H264_HD_24FPS=blackpink_720_H264_23_97fps.mp4    
...    H264_HD_25FPS=big_buck_bunny_720p_H264_AAC_25fps_3400K.mp4
...    H264_FHD_30FPS=Peru_1080p_H264_30fps.mkv
...    H264_FHD_25FPS=big_buck_bunny_1080p_H264_AAC_25fps_7200K.mp4
...    H265_FHD_30FPS=Jellyfish_1080_H265_30fps.mp4
...    H265_FHD_24FPS=elephants-dream_1080p_H265_24fps.mkv
...    H265_HD_30FPS=Big_Buck_Bunny_720_H265_30fps.mp4
...    VP8_HD_25FPS=big_buck_bunny_720p_VP8_VORBIS_25fps_3900K.webm
...    VP8_FHD_25FPS=big_buck_bunny_1080p_VP8_VORBIS_25fps_7800K.webm
...    VP9_FHD_59FPS=Peru_1080p_VP9_59_94fps.webm 

#${DL_SERVER_IP} is defined centrally in Common_Params.robot.

#Upper bound on how long each clip is decoded. Clips shorter than this play through
#to EOS; longer ones are stopped here. Playing every clip to its end costs 30m10s of
#pure playback for the ten clips - most of it re-proving what the first seconds
#already showed - so the window is capped and the assertions below cover both
#outcomes.
#
#Chosen by measurement on 2026-08-15, three runs of the whole test:
#   30s -> 319.8s, worst ratio 0.900   (no margin left at all)
#   20s -> 248.1s, worst ratio 0.950
#   15s -> 207.8s, worst ratio 0.933
#The shortfall between the window and the position reached is a flat ~1s - the last
#position gst-play printed before timeout stopped it - and does not shrink with the
#window. Since the check below is a ratio, a shorter window tolerates less of that
#fixed second: 20s allows 2s of it, 15s only 1.5s. 20s is where the run is
#meaningfully shorter and the margin is still twice what the overhead actually is.
${PLAY_WINDOW}          20

#How many seconds a clip may finish short of its target before it counts as a
#stall. Covers the flat ~1s position-reporting lag described above, which a pure
#ratio penalises far more heavily on a short clip than on a long one.
${PLAY_SHORTFALL_TOLERANCE}    3

#Budget for reading back the playback result: the window plus pipeline teardown
${PLAY_READ_TIMEOUT}    90

#wget budget for the largest clip - Peru_1080p_VP9_59_94fps.webm is ~290 MB. Measured
#throughput from the test server is ~1 MB/s, so 180 s was too short: the download hit
#96-97% and then timed out, failing the test before the VPU even decoded anything.
#420 s covers the ~290 MB clip (~290 s at 1 MB/s) with margin; it is a ceiling, not a
#wait - the read returns as soon as the download completes.
${DOWNLOAD_TIMEOUT}     420

@{PLAY_ERRORS}          ERROR    error    Error


*** Keywords *** 
Ensure Wired Download Path
    [Documentation]    Take Wi-Fi out of the picture, then prove the wired path is
    ...                actually up, before fetching anything large.
    ...
    ...                Once the TS08 wireless tests connect wlan0 the DUT holds an
    ...                address in the SAME subnet as the clip server, so the kernel
    ...                routes to it over Wi-Fi and every later download crawls.
    ...                Measured on edm-g-8mp 2026-09-16 - same DUT, same clip, same
    ...                60s budget:
    ...                    over wlan0 : 4,443,657 bytes then killed (~74 kB/s)
    ...                    over eth0  : 99,296,460 bytes, "saved", under a second
    ...                That is why TS03 VPU Decode failed with "wget failed", the
    ...                display clip stalled at 62%, and all three suites overran the
    ...                180-minute Jenkins cap - none of which was a video, GPU or VPU
    ...                fault.
    ...
    ...                Disabling the radio outright is more certain than a routing
    ...                hint: with no wlan0 address there is no competing path at all.
    ...                The host route stays as a belt-and-braces for a board where
    ...                the radio cannot be disabled. Restore Wifi Radio puts it back
    ...                afterwards, because TS10 WIFI PM suspend/resume later pings
    ...                the gateway over wlan0 and does not re-associate on its own.
    ...
    ...                Idempotent: ten clips in a row cost one disable, not ten.
    ${state}    ${rc}=    Run Serial Command And Wait
    ...    connmanctl technologies 2>/dev/null | grep -A3 "/net/connman/technology/wifi" | grep -q "Powered = True"    WIFISTATE    40
    IF    '${rc}' == '0'
        Log    Disabling Wi-Fi so it cannot carry the download    console=${DEBUG_LOG}
        Run Serial Command And Wait    connmanctl disable wifi    WIFIOFF    60
        Sleep    3
    END
    #Belt-and-braces for a board that would not disable: name the wire explicitly.
    Run Serial Command And Wait
    ...    ip route replace ${DL_SERVER_IP}/32 dev ${ETH_INF} 2>/dev/null || true    DLROUTE    40

    #Confirm the wire is genuinely usable before trusting the download to it.
    ${ok}=    Set Variable    ${False}
    ${diag}=    Set Variable    ${EMPTY}
    FOR    ${attempt}    IN RANGE    1    ${WIRED_READY_POLLS} + 1
        ${diag}    ${rc}=    Run Serial Command And Wait
        ...    ip -o -4 addr show ${ETH_INF} scope global | grep -q inet && ping -c 2 -W 3 ${DL_SERVER_IP} >/dev/null 2>&1    WIREDOK    50
        ${ok}=    Evaluate    '${rc}' == '0'
        Exit For Loop If    ${ok}
        Log    Wired path not ready yet (${attempt}/${WIRED_READY_POLLS})    console=${DEBUG_LOG}
        Sleep    5
    END
    Should Be True    ${ok}
    ...    ${ETH_INF} has no usable route to the clip server ${DL_SERVER_IP} after ${WIRED_READY_POLLS} checks, so a download would fall back to Wi-Fi or fail. Console showed: ${diag}
    Log    Wired download path confirmed on ${ETH_INF}    console=${DEBUG_LOG}

Restore Wifi Radio
    [Documentation]    Re-enable the radio that Ensure Wired Download Path turned
    ...                off. TS10 WIFI PM suspend/resume runs later and pings the
    ...                gateway over wlan0 without re-associating first, so leaving
    ...                the radio off would fail a test that has nothing to do with
    ...                downloads. Best-effort: restoring state must never be the
    ...                thing that fails a test.
    Run Keyword And Ignore Error    Run Serial Command And Wait
    ...    connmanctl enable wifi 2>/dev/null; true    WIFION    60


Test Video Downloader
    [Documentation]    Fetch one clip onto the DUT and prove it landed.
    ...                wget's own exit status is echoed back inside a marker so the
    ...                result is read from the shell rather than inferred from the
    ...                progress bar, and so a slow download cannot leave the buffer
    ...                desynchronised for the playback that follows.
    [Arguments]    ${video_file}
    Ensure Wired Download Path
    ${vid_dl_log}    ${rc}=    Run Serial Command And Wait
    ...    wget -O ${video_file} http://${DL_SERVER_IP}/Videos/${video_file}
    ...    DL_PROBE    ${DOWNLOAD_TIMEOUT}
    Log    ${vid_dl_log}    console=${DEBUG_LOG}
    Should Be Equal    ${rc}    0    wget failed for ${video_file}
    Should Contain    ${vid_dl_log}    '${video_file}' saved
    SerialLibrary.Write Data    sync${\n}
    Sleep    2

Test Video Playback
    [Documentation]    Decode ${video_file} until it ends or ${PLAY_WINDOW}s elapse,
    ...                then judge the run by what the decoder actually reported.
    ...                Running it under `timeout` in the foreground replaces the previous
    ...                background-launch-then-kill dance, which had to scrape a PID out of
    ...                the shell's "[n] pid" job notification - a notification the shell
    ...                defers until its next prompt, so it arrived a whole iteration late
    ...                and the read could return a stale PID or nothing at all.
    [Arguments]    ${video_file}
    #gst-play (no version suffix) predates --audiosink and rejects it outright -
    #gst-play-1.0 is the same GStreamer 1.24.7 player, built the same day, but
    #with the flag.
    #This board has no sound card at all (confirmed 2026-09-03: `aplay -l`
    #reports "no soundcards found"). edm-g-8mm/8mp pin alsasink device=hw:0,0
    #here instead, because on those boards autoaudiosink's default probing
    #re-probes the wm8960 codec's PLL 5-8 times in the first ~1.5s and that
    #was shifting when the VPU decoder daemon's playback freeze landed enough
    #to fail the 0.9 ratio check below. This board has no codec for that
    #probing to hit, and pinning the same hw:0,0 device here would just fail
    #outright since it doesn't exist - a video test failing over audio
    #hardware that was never part of what it's testing. fakesink discards
    #audio output instead of routing it anywhere, which is the correct
    #choice when there is no audio output path to route it to.
    ${play_log}    ${rc}=    Run Serial Command And Wait
    ...    timeout ${PLAY_WINDOW} gst-play-1.0 --audiosink=fakesink ${video_file}
    ...    PLAY_PROBE    ${PLAY_READ_TIMEOUT}
    Log    ${play_log}    console=${DEBUG_LOG}
    ${decoder_output}=    Strip Kernel Messages    ${play_log}
    Should Not Contain Any    ${decoder_output}    @{PLAY_ERRORS}
    ...    msg=gst-play reported an error while decoding ${video_file}
    #Not ${rc}[-1]: Run Serial Command And Wait returns the exit status already
    #reduced to a single value, so indexing it takes the last *character* of the
    #number - which silently turned a healthy 124 into 4 and failed the test.
    Verify Decode Progress    ${play_log}    ${rc}    ${video_file}
    #The clip is deliberately left on the DUT. `wget -O` overwrites the same ten names
    #every pass, so they sit at a steady ~944 MB rather than accumulating, and
    #overwriting in place spares the eMMC the erase churn of delete-then-reallocate.

Verify Decode Progress
    [Documentation]    gst-play prints "<position> / <duration>" as it plays. There are
    ...                two healthy outcomes and this keyword pins down both:
    ...                rc 0 - the clip reached EOS inside the window, so the position must
    ...                have arrived at the clip's duration; rc 124 - `timeout` stopped a
    ...                still-running decode, so the position must have advanced to roughly
    ...                the window length. Anything else is a decoder that gave up early,
    ...                which the previous fixed-sleep-then-kill version could not detect:
    ...                it killed whatever PID it had and passed regardless.
    ...                Note this catches stalls, not dropped frames - gst-play slaves the
    ...                position to the pipeline clock, so it keeps advancing even when the
    ...                decoder drops frames to keep up.
    [Arguments]    ${play_log}    ${rc}    ${video_file}
    ${pairs}=    Get Regexp Matches    ${play_log}
    ...    (\\d+):(\\d\\d):(\\d\\d)\\.\\d+ / (\\d+):(\\d\\d):(\\d\\d)\\.\\d+    1    2    3    4    5    6
    Should Not Be Empty    ${pairs}
    ...    No playback progress from ${video_file} - decoder never started
    ${last}=    Get From List    ${pairs}    -1
    ${pos}=    Evaluate    int("${last}[0]")*3600 + int("${last}[1]")*60 + int("${last}[2]")
    ${dur}=    Evaluate    int("${last}[3]")*3600 + int("${last}[4]")*60 + int("${last}[5]")
    Log    ${video_file}: reached ${pos}s of ${dur}s, exit ${rc}    console=${DEBUG_LOG}

    IF    "${rc}" == "0"
        ${target}=    Set Variable    ${dur}
    ELSE IF    "${rc}" == "124"
        ${target}=    Set Variable    ${PLAY_WINDOW}
    ELSE
        Fail    gst-play exited with status ${rc} for ${video_file}
    END
    Should Be True    ${target} > 0
    ...    Could not determine expected playback progress for ${video_file}
    ${ratio}=    Evaluate    ${pos} / ${target}
    #Continue on failure: the underlying VPU daemon stall (see Test Video
    #Playback) is intermittent per clip, not per suite. Stopping the whole test
    #at the first stalled clip would hide whether the other nine clips in
    #Video Decode Test are fine - Run Keyword And Continue On Failure lets the
    #FOR loop keep going so every clip still gets a result.
    #Judged on an absolute shortfall as well as a ratio, because the shortfall is
    #absolute. The note on PLAY_WINDOW above records it: the last position
    #gst-play prints lags the real end by a flat ~1s and does not shrink with the
    #clip. A pure ratio therefore holds short clips to a far stricter standard
    #than long ones - the same 2s of lag is 5% of a 20s truncated window but 20%
    #of a 10s clip that played right through to EOS. That is what failed
    #Jellyfish_1080_H265_30fps.mp4 on 2026-09-14: rc 0, so it reached the end,
    #reported 8s of 10s, ratio 0.80, and was called a stall despite having
    #decoded the whole clip. Either test passes it now; a real stall - a clip
    #that stops a long way short - still fails both.
    ${shortfall}=    Evaluate    ${target} - ${pos}
    ${progressed}=    Evaluate    ${shortfall} <= ${PLAY_SHORTFALL_TOLERANCE} or ${ratio} >= 0.9
    Run Keyword And Continue On Failure    Should Be True    ${progressed}
    ...    ${video_file} stalled: reached ${pos}s of about ${target}s - short by ${shortfall}s, and tolerance is ${PLAY_SHORTFALL_TOLERANCE}s or 10%

Video Decode Test
    FOR    ${vid_file}    IN    @{VIDEO_FILE_MAPS}
        Log    VPU TEST : ${vid_file}    console=${DEBUG_LOG}
        Log    Video File Download : ${VIDEO_FILE_MAPS}[${vid_file}]    console=${DEBUG_LOG}
        Test Video Downloader    ${VIDEO_FILE_MAPS}[${vid_file}]
        Log    Play file : ${VIDEO_FILE_MAPS}[${vid_file}]    console=${DEBUG_LOG}
        Test Video Playback      ${VIDEO_FILE_MAPS}[${vid_file}]
    END
