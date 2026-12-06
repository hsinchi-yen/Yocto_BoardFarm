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

#Explicit hardware-decode pipeline per clip, ported from the working Debian Pico
#rig. Naming the container/parser/decoder elements avoids gst-play's autoplug, which
#on this Debian image invokes gst-plugin-scanner and dies in the broken python3-gi
#binding (undefined symbol PyExc_NotImplementedError) before it ever reaches the VPU.
#Spelling the chain out also proves vpudec - the i.MX8MP VPU decoder - rather than a
#software fallback supplies the frames waylandsink shows.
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

#Where clips are downloaded. Both the wget and the decode run on the root console,
#so the path is not permission-sensitive; /home/debian is just a disk-backed
#location the root pipeline can read.
${VIDEO_DIR}            /home/debian

#Upper bound on how long each clip is decoded. Clips shorter than this play through
#to EOS; longer ones are stopped here. Playing every clip to its end costs 30m10s of
#pure playback for the ten clips - most of it re-proving what the first seconds
#already showed - so the window is capped and the assertions below cover both
#outcomes.
#
#Window sizing on the 8MP (glimagesink path). `timeout` starts counting at process
#launch, but the printed position only advances once the pipeline reaches PLAYING, so
#every clip loses a FIXED startup cost off the top: VPUDEC firmware load + GL/EGL context
#init. Measured live 2026-09-09 this is ~2-3s and it varies run to run (Peru_1080p_H264
#reached 17.0s one run, 18.2s the next in a 20s window - straddling a 0.9 ratio). The cost
#is roughly constant, so a bigger window shrinks it as a fraction: at 30s a 3s startup is
#0.1 of the window, and even a 6s spike still leaves ratio 0.8. Hence 30s here rather than
#the Pico's 20s (whose waylandsink startup was only ~1s), paired with the 0.8 floor below.
${PLAY_WINDOW}          30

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
    #that it wrote the file. Match a bare "saved" rather than "'<file>' saved":
    #Debian's wget wraps the name in Unicode curly quotes, not the ASCII quotes the
    #literal expected, so the old check failed on a download that had succeeded.
    Should Contain    ${vid_dl_log}    saved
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
    [Arguments]    ${video_file}    ${decode_chain}
    #This SoC has an audio codec (wm8960), but this test deliberately builds only the
    #video branch: the point is to prove the VPU/display path, and audio is covered by
    #the dedicated audio test. Keeping the container/parser explicit (${decode_chain})
    #also sidesteps gst-play's autoplug, which on this image crashes in gst-plugin-scanner
    #(broken python3-gi) before any decode starts.
    #The sink is glimagesink, NOT waylandsink. On the 8MP's GNOME/Mutter compositor
    #waylandsink's linux-dmabuf handshake fails fatally - "wl_display error 1: invalid
    #method 4, object zwp_linux_buffer_params_v1", a protocol opcode this Mutter does not
    #implement - so the frame never shows and playback freezes at 0:00:00 / 0%. Confirmed
    #live 2026-09-09. glimagesink renders through the same GL/EGL path glmark2 uses, which
    #this compositor accepts, and the clock-driven position then advances normally.
    #vpudec (the i.MX8MP VPU decoder) still must run as ROOT: it allocates contiguous
    #VPU/DMA memory the debian user cannot get. So root keeps VPU ownership while borrowing
    #the debian session's runtime/display/D-Bus env for the GL sink.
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
    ...                Note this catches stalls, not dropped frames - gst-launch slaves the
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
    #Floor is 0.8, not the Pico's 0.9: the glimagesink path carries a larger, variable
    #fixed startup cost (see ${PLAY_WINDOW}), so a clip that decoded cleanly through a 30s
    #window still only reaches ~26-28s. 0.8 clears that with margin while a genuinely
    #stalled decoder - which freezes near 0s - stays far below and still fails.
    #Continue-on-failure so one clip's miss does not hide the other nine's results.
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
