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

#Use the same explicit hardware-rendering path as VideoPlay. Keeping the
#container and codec elements explicit proves that vpudec, rather than a
#software autoplugged decoder, supplies the frames shown by waylandsink.
#This image does not provide vp8parse; vpudec accepts video/x-vp8 directly.
&{VIDEO_DECODE_CHAINS}    H264_HD_24FPS=qtdemux ! h264parse
...    H264_HD_25FPS=qtdemux ! h264parse
...    H264_FHD_30FPS=matroskademux ! h264parse
...    H264_FHD_25FPS=qtdemux ! h264parse
...    H265_FHD_30FPS=qtdemux ! h265parse
...    H265_FHD_24FPS=matroskademux ! h265parse
...    H265_HD_30FPS=qtdemux ! h265parse
...    VP8_HD_25FPS=matroskademux
...    VP8_FHD_25FPS=matroskademux
...    VP9_FHD_59FPS=matroskademux ! vp9parse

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
#fixed second: 20s allows 2s of it, 15s only 1.5s.
#
#Raised 20 -> 30 on 2026-09-11 together with the waylandsink -> glimagesink change
#below, mirroring edm-g-8mp. The measurements above were taken with waylandsink,
#whose startup was ~1s; glimagesink's is larger and variable, so a 20s window
#straddles the old 0.9 floor (the 8MP bench saw 17.0s one run and 18.2s the next).
#A 30s window makes that startup ~0.1 of the window and pairs with the 0.8 floor.
${PLAY_WINDOW}          30

#Budget for reading back the playback result: the window plus pipeline teardown
${PLAY_READ_TIMEOUT}    90

#wget budget for the largest clip - Peru_1080p_VP9_59_94fps.webm is ~290 MB. Measured
#throughput from the test server is ~1 MB/s, so 180 s was too short: the download hit
#96-97% and then timed out, failing the test before the VPU even decoded anything.
#420 s covers the ~290 MB clip (~290 s at 1 MB/s) with margin; it is a ceiling, not a
#wait - the read returns as soon as the download completes.
${DOWNLOAD_TIMEOUT}     420

#Where clips are downloaded. Both the wget and the decode run on the root console,
#so the path is not permission-sensitive; /home/debian is just a fine disk-backed
#location (kept from when playback briefly ran as the debian user).
${VIDEO_DIR}            /home/debian

@{PLAY_ERRORS}          ERROR    error    Error


*** Keywords *** 
Test Video Downloader
    [Documentation]    Fetch one clip onto the DUT and prove it landed.
    ...                wget's own exit status is echoed back inside a marker so the
    ...                result is read from the shell rather than inferred from the
    ...                progress bar, and so a slow download cannot leave the buffer
    ...                desynchronised for the playback that follows.
    [Arguments]    ${video_file}
    ${vid_dl_log}    ${rc}=    Run Serial Command And Wait
    ...    wget -O ${VIDEO_DIR}/${video_file} http://${DL_SERVER_IP}/Videos/${video_file}
    ...    DL_PROBE    ${DOWNLOAD_TIMEOUT}
    Log    ${vid_dl_log}    console=${DEBUG_LOG}
    Should Be Equal    ${rc}    0    wget failed for ${video_file}
    #wget's exit status (rc 0 above) already proves the download; only sanity-check
    #that it wrote the file. Match a bare "saved" rather than the old
    #'<file>' saved: Debian's wget wraps the name in fancy Unicode quotes ('...'),
    #not the ASCII quotes the literal expected, so the old check failed on a
    #download that had actually succeeded.
    Should Contain    ${vid_dl_log}    saved
    SerialLibrary.Write Data    sync${\n}
    Sleep    2

Test Video Playback
    [Documentation]    Decode and display ${video_file} until it ends or
    ...                ${PLAY_WINDOW}s elapse, then judge the run by what the
    ...                hardware pipeline actually reported.
    ...                Running it under `timeout` in the foreground replaces the previous
    ...                background-launch-then-kill dance, which had to scrape a PID out of
    ...                the shell's "[n] pid" job notification - a notification the shell
    ...                defers until its next prompt, so it arrived a whole iteration late
    ...                and the read could return a stale PID or nothing at all.
    [Arguments]    ${video_file}    ${decode_chain}
    #This board has no sound card at all (confirmed 2026-09-03: `aplay -l`
    #reports "no soundcards found"). This test therefore builds only the video
    #branch; audio availability cannot obscure the VPU/display result.
    #vpudec (the i.MX8MM VPU decoder) must run as ROOT: it allocates ~16MB of
    #contiguous VPU/DMA memory that the debian user cannot get - as debian every
    #codec dies at gst_vpu_allocate_internal_mem with "Could not initialize
    #supporting library", and this image has no software decoder to fall back on.
    #The sink must connect to the active debian compositor, so root keeps VPU
    #ownership while borrowing that session's runtime and D-Bus environment.
    #
    #The sink is glimagesink, NOT waylandsink - ported from edm-g-8mp 2026-09-11.
    #waylandsink's linux-dmabuf handshake is rejected by this image's compositor:
    #every clip froze at "0:00:00.0 / <duration> (0.0 %)" and the console showed
    #   wl_display#1: error 1: invalid method 4, object zwp_linux_buffer_params_v1#18
    #on all ten clips in build #12, so no frame was ever presented. glimagesink
    #renders through the same GL/EGL path glmark2 already exercises on this board.
    ${play_log}    ${rc}=    Run Serial Command And Wait
    ...    timeout ${PLAY_WINDOW} env XDG_RUNTIME_DIR=/run/user/1000 WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus gst-launch-1.0 -e filesrc location=${VIDEO_DIR}/${video_file} ! ${decode_chain} ! vpudec ! imxvideoconvert_g2d ! glimagesink sync=true
    ...    PLAY_PROBE    ${PLAY_READ_TIMEOUT}
    Log    ${play_log}    console=${DEBUG_LOG}
    ${decoder_output}=    Strip Kernel Messages    ${play_log}
    Should Not Contain Any    ${decoder_output}    @{PLAY_ERRORS}
    ...    msg=The VPU display pipeline reported an error while decoding ${video_file}
    #Not ${rc}[-1]: Run Serial Command And Wait returns the exit status already
    #reduced to a single value, so indexing it takes the last *character* of the
    #number - which silently turned a healthy 124 into 4 and failed the test.
    Verify Decode Progress    ${play_log}    ${rc}    ${video_file}
    #The clip is deliberately left on the DUT. `wget -O` overwrites the same ten names
    #every pass, so they sit at a steady ~944 MB rather than accumulating, and
    #overwriting in place spares the eMMC the erase churn of delete-then-reallocate.

Verify Decode Progress
    [Documentation]    gst-launch prints "<position> / <duration>" as it plays. There are
    ...                two healthy outcomes and this keyword pins down both:
    ...                rc 0 - the clip reached EOS inside the window, so the position must
    ...                have arrived at the clip's duration; rc 124 - `timeout` stopped a
    ...                still-running decode, so the position must have advanced to roughly
    ...                the window length. Anything else is a decoder that gave up early,
    ...                which the previous fixed-sleep-then-kill version could not detect:
    ...                it killed whatever PID it had and passed regardless.
    ...                Note this catches stalls, not dropped frames - GStreamer slaves the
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
        Fail    gst-launch exited with status ${rc} for ${video_file}
    END
    Should Be True    ${target} > 0
    ...    Could not determine expected playback progress for ${video_file}
    ${ratio}=    Evaluate    ${pos} / ${target}
    #Continue on failure: the underlying VPU daemon stall (see Test Video
    #Playback) is intermittent per clip, not per suite. Stopping the whole test
    #at the first stalled clip would hide whether the other nine clips in
    #Video Decode Test are fine - Run Keyword And Continue On Failure lets the
    #FOR loop keep going so every clip still gets a result.
    #Floor lowered 0.9 -> 0.8 on 2026-09-11 with the glimagesink change, mirroring
    #edm-g-8mp: glimagesink samples the printed position irregularly (it drops late
    #buffers, so the reported stream jumps) and its startup cost is larger and more
    #variable than waylandsink's ~1s. 0.8 of a 30s window still means the VPU -> G2D
    #-> GL path ran ~24s deep, which is the thing being proved; a stall shows up as
    #0.0, nowhere near the floor.
    Run Keyword And Continue On Failure    Should Be True    ${ratio} >= 0.8
    ...    ${video_file} stalled: reached ${pos}s but expected about ${target}s

Video Decode Test
    FOR    ${vid_file}    IN    @{VIDEO_FILE_MAPS}
        Log    VPU TEST : ${vid_file}    console=${DEBUG_LOG}
        Log    Video File Download : ${VIDEO_FILE_MAPS}[${vid_file}]    console=${DEBUG_LOG}
        Test Video Downloader    ${VIDEO_FILE_MAPS}[${vid_file}]
        Log    Play file : ${VIDEO_FILE_MAPS}[${vid_file}]    console=${DEBUG_LOG}
        Run Keyword And Continue On Failure    Test Video Playback
        ...    ${VIDEO_FILE_MAPS}[${vid_file}]    ${VIDEO_DECODE_CHAINS}[${vid_file}]
    END
