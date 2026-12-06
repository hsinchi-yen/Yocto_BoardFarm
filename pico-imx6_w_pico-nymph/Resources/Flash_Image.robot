*** Settings ***
Resource        ../Resources/Common_Params.robot
Resource        ../Resources/Boot_Outcome.robot
Library         OperatingSystem

# Host PC Environment configuration
# For better handling dd and bmaptool flash image process, we need to use serial port to control the UMS mode.
# Thd dd and bmaptool flash image process will be executed in UMS mode.
# In the process of flash image, the Host PC's auto mount function should be disabled prior to the flash image process.
# Disable the auto mount function by using the following command:
# Use the utility - dconf-editor to check the setting.
# sudo gsettings set org.gnome.desktop.media-handling automount false
# sudo gsettings set org.gnome.desktop.media-handling automount-open false
# sudo gsettings set org.gnome.desktop.media-handling autorun-never true
# The Host PC should be rebooted after the setting is changed.

# For the root permission, the Host PC should be configured to allow the user to access the serial port.
# Directly modify the /etc/sudoers file to allow the user to grand root permission.
# Add the following line to the /etc/sudoers file:
# username ALL=(ALL) NOPASSWD: ALL
Library    XML

*** Variables ***
#UMS stop key strokes
${CTRL_C}                 \x03
@{RESIZE_MSGS}    Resizing storage    Resizing task completes.    
#${RESIZE_MSGS}    Resizing task completes.   

#add for newer kernel version
${MSG_AFTER_RESIZE}    reboot: Restarting system
${RESIZE_COMPLETE_RX}  Resizing task completes\\.
${IMAGES_DIR}    ./Images

#Budgets for the first boot after flashing. These are ceilings, not waits: the
#monitor returns as soon as a valid phase outcome arrives. They exist so a board
#that never comes back fails with a readable message instead of hanging the suite.
${RESIZE_TIMEOUT}    300
${BOOT_TIMEOUT}      240
#A 6.18 board can print its login prompt after "Resizing task completes." and
#only then reboot, when the resize unit itself finishes (EDM-G-8MM / EDM-G-8MP on
#6.18 #202, 2026-12-04: TS01 typed root into the first prompt and the reboot took
#the session away). Before logging in on that path, wait for the resize unit to
#finish and check that no reboot follows. See Wait Out Delayed Resize Reboot.
${RESIZE_UNIT_DONE_RX}     Finished Resize root filesystem
${RESIZE_SHUTDOWN_RX}      Stopped target Multi-User System|reboot: Restarting system
${RESIZE_UNIT_GRACE}       90
${RESIZE_REBOOT_SETTLE}    5
${UBOOT_HANDOFF_TIMEOUT}          120
${UBOOT_HANDOFF_SILENCE_TIMEOUT}  45
${FIRST_BOOT_SILENCE_TIMEOUT}     120
${POST_RESIZE_SILENCE_TIMEOUT}    90

*** Keywords ***
Find BZ2 And BMAP Files
    #${TEST_IMAGE}    ${TEST_IMAGE_BMAP}=    JenkinsImgLoad.Find_bz2_and_bmap    ${IMAGES_DIR} 
    ${TEST_IMAGE}    ${TEST_IMAGE_BMAP}=    Find Image Files Bz2 Bmap
    Set Global Variable    ${TEST_IMAGE}
    Set Global Variable    ${TEST_IMAGE_BMAP}

Find And Validate UMS Device
    [Documentation]    Finds the UMS device path and validates it matches the expected
    ...    /dev/sdx format via regex. Aborts the whole test suite with Fatal Error if
    ...    the device is empty, not found, or does not match the expected pattern.
    ${device}=    Find UMS Device
    ${device}=    Strip String    ${device}
    ${regexp_matches}=    Get Regexp Matches    ${device}    ^/dev/sd[a-z]+$
    IF    not ${regexp_matches}
        Fatal Error    UMS device not found or invalid device path: '${device}'. Expected a path matching /dev/sdx.
    END
    Log    found device:${device}    console=${DEBUG_LOG}
    RETURN    ${device}

Wait For Normal Boot Or Fail
    [Documentation]    Waits for the 'Normal Boot' message on the serial console and
    ...    aborts the whole test suite with Fatal Error if it is not seen before
    ...    Wait For Boot Message times out. On success, sends the UMS command.
    ${autobootlog}=    Wait For Boot Message    Normal Boot
    IF    not ${autobootlog}
        Fatal Error    Timed out waiting for 'Normal Boot' message from device.
    END
    Send UMS Command

Flash Image With Managed Serial Ports
    [Documentation]    Give the flash library exclusive ownership of the UART,
    ...                then restore SerialLibrary even when any flash step fails.
    ...
    ...                TS01 used to close the port, flash, and reopen it as three
    ...                separate statements. A flash that failed never reached the
    ...                third, so the port stayed shut and every later test in the
    ...                run failed against a console nothing could read - the same
    ...                shape of cascade as a wedged shell, from a different cause.
    ...
    ...                Defined here rather than in a suite because both the main
    ...                and the Gherkin suite need it, and one definition is what
    ...                keeps them from drifting apart.
    SerialLibrary.Close Port
    TRY
        Perform Flash Image Process with Bmaptool
    FINALLY
        Run Keyword And Ignore Error    Disconnect Serial
        Run Keyword And Ignore Error    SerialLibrary.Open Port
    END

Prepare DUT For Test
    [Documentation]    Do not send Ctrl-C or Linux commands before TS01 has
    ...                produced a flashed, booted DUT. Such input can stop an
    ...                unknown board at U-Boot while initialization is running.
    Ensure Serial Root Shell
    IF    ${DUT_FLASHED}
        Abort Previous Operations
    END
    Initial Network Settings    ${TEST TAGS}
    IF    ${DUT_FLASHED}
        Change Console Log Level
    END

Perform Flash Image Process with Bmaptool
    [Documentation]    Write the image in ./Images to the DUT's eMMC over UMS.
    ...                Every wait here is now a wait for something observable.
    ...                The fixed sleeps this replaced were each a bet that the
    ...                board would be ready in time, and one of them was already
    ...                losing: the 7s allowed for the UMS gadget to enumerate is
    ...                short of the 9.0s it actually takes, and the flash only
    ...                worked because later delays happened to cover the gap.
    Find BZ2 And BMAP Files
    ${img_stat}=    Check Images Existence    ${IMAGES_DIR}/${TEST_IMAGE_BMAP}    ${IMAGES_DIR}/${TEST_IMAGE}
    IF    not ${img_stat}
        Fail    Image files do not exist: ${IMAGES_DIR}/${TEST_IMAGE_BMAP}, ${IMAGES_DIR}/${TEST_IMAGE}
    END

    #Do this before power-cycling anything. sudo -n is also used by the
    #copy itself, so Jenkins can never stop at an invisible password prompt.
    Verify Flash Host Prerequisites

    Connect Serial    ${SERIAL_PORT}
    Power Cycle DUT For Flashing

    Wait For Normal Boot Or Fail
    ${device_found}=    Check USB Device Connected    @{NXP_DEV_NAME}
    Log    ${device_found}
    Should Contain Any    ${device_found}    @{NXP_DEV_NAME}
    ...    msg=The DUT never presented its eMMC as a USB mass storage gadget
    ${device}=    Find And Validate UMS Device
    Unmount UMS Partitions    ${device}
    #Bmaptool Flash Image To Device raises on a non-zero exit now, so a failed
    #copy fails the test here instead of being noticed further down as a missing
    #resize message.
    ${bmapflash_log}=    Bmaptool Flash Image To Device    ${IMAGES_DIR}/${TEST_IMAGE_BMAP}     ${IMAGES_DIR}/${TEST_IMAGE}     ${device}
    Log    ${bmapflash_log}

    Leave UMS Mode
    ${bootlog_fromuboot}    ${booglog_afterresize}=    Boot Freshly Flashed Image
    Log    ${bootlog_fromuboot}
    Log    ${booglog_afterresize}

    Should Contain Any    ${bootlog_fromuboot}    @{RESIZE_MSGS}
    ...    msg=The first boot never reported resizing the rootfs
    Dump df output


Power Cycle DUT For Flashing
    [Documentation]    Cut the DUT's power long enough that it really goes down.
    ...                One second was not: the rails hold up briefly, so a cycle
    ...                that short can leave the board running the old image while
    ...                the test believes it rebooted, and the flash then lands on
    ...                a system that is still using the device.
    DUT Device OFF
    Sleep    3
    DUT Device ON

Leave UMS Mode
    [Documentation]    Stop the mass-storage gadget and return to U-Boot.
    ...                Confirms the prompt came back instead of sending Ctrl-C
    ...                twice and assuming it worked - if the gadget is still
    ...                running, the `boot` that follows goes nowhere and the
    ...                failure surfaces much later as a missing login prompt.
    Disconnect Serial
    Sleep    2
    SerialLibrary.Open Port
    Reset Input Buffer     ${SERIAL_PORT}
    Reset Output Buffer    ${SERIAL_PORT}
    ${back}=    Set Variable    ${False}
    FOR    ${attempt}    IN RANGE    1    4
        SerialLibrary.Write Data    ${CTRL_C}
        ${log}=    Read Serial Until Regexp    =>    10
        ${back}=    Run Keyword And Return Status
        ...    Should Match Regexp    ${log}    =>
        Exit For Loop If    ${back}
        Log    Ctrl-C attempt ${attempt} did not reach U-Boot    console=${DEBUG_LOG}
    END
    Should Be True    ${back}
    ...    UMS mode did not stop - no U-Boot prompt after 3 attempts

Create First Boot Trace
    [Documentation]    Put the normalized UART stream beside Robot's output.xml. Robot
    ...                truncates long assignment values in its report, so the
    ...                standalone trace is the searchable failure artifact.
    ${stamp}=    Evaluate    time.strftime('%Y%m%d_%H%M%S')    modules=time
    ${trace_file}=    Set Variable    ${OUTPUT DIR}${/}first_boot_${stamp}.log
    Create File    ${trace_file}    ${EMPTY}
    Set Test Variable    ${BOOT_TRACE_FILE}    ${trace_file}
    RETURN    ${trace_file}

Fail First Boot Phase
    [Arguments]    ${phase}    ${classification}    ${trace_file}    ${text}
    Set Test Variable    ${BOOT_PHASE}    ${phase}
    ${tail}=    Evaluate    str($text)[-4000:]
    Fatal Error    Boot failed: phase=${phase}; class=${classification}; trace=${trace_file}\nLast serial output:\n${tail}

Monitor First Boot Through Login
    [Documentation]    Drain UART continuously and enforce one deadline per boot
    ...                phase. Terminal U-Boot/kernel evidence fails immediately;
    ...                a timeout is never followed by a second unrelated wait.
    [Arguments]    ${trace_file}
    ${phase}=    Set Variable    UBOOT_KERNEL_HANDOFF
    Set Test Variable    ${BOOT_PHASE}    ${phase}
    ${all_text}=    Set Variable    ${EMPTY}
    ${scan_tail}=    Set Variable    ${EMPTY}
    ${linux_seen}=    Set Variable    ${False}
    ${resize_seen}=    Set Variable    ${False}
    ${now}=    Evaluate    time.monotonic()    modules=time
    ${last_activity}=    Set Variable    ${now}
    ${phase_deadline}=    Evaluate
    ...    $now + float($UBOOT_HANDOFF_TIMEOUT)

    WHILE    True    limit=NONE
        ${chunk}=    Read Serial Text
        ${now}=    Evaluate    time.monotonic()    modules=time
        IF    $chunk
            Append To File    ${trace_file}    ${chunk}
            ${all_text}=    Set Variable    ${all_text}${chunk}
            ${scan_tail}=    Evaluate    ($scan_tail + $chunk)[-65536:]
            ${last_activity}=    Set Variable    ${now}

            ${classification}    ${linux_now}=    Classify Boot Evidence
            ...    ${scan_tail}    ${True}    ${linux_seen}
            IF    '${classification}' != 'NONE'
                Fail First Boot Phase
                ...    ${phase}    ${classification}    ${trace_file}    ${scan_tail}
            END

            IF    not ${linux_seen} and ${linux_now}
                ${linux_seen}=    Set Variable    ${True}
                IF    '${phase}' == 'UBOOT_KERNEL_HANDOFF'
                    ${phase}=    Set Variable    LINUX_FIRST_BOOT_RESIZE
                    Set Test Variable    ${BOOT_PHASE}    ${phase}
                    ${phase_deadline}=    Evaluate
                    ...    $now + float($RESIZE_TIMEOUT)
                END
            END

            IF    '${phase}' == 'LINUX_FIRST_BOOT_RESIZE'
                ${resize_seen}=    Resize Marker Has Been Seen
                ...    ${all_text}    ${RESIZE_MSGS}    ${resize_seen}
                ${resize_outcome}=    Classify Resize Outcome
                ...    ${all_text}    ${RESIZE_COMPLETE_RX}
                ...    ${MSG_AFTER_RESIZE}    ${LOGIN_PROMPT}
                IF    '${resize_outcome}' == 'AUTO_REBOOT'
                    IF    not ${resize_seen}
                        Fail First Boot Phase
                        ...    ${phase}    RESIZE_MARKER_MISSING
                        ...    ${trace_file}    ${scan_tail}
                    END
                    ${phase}=    Set Variable    POST_RESIZE_BOOT
                    Set Test Variable    ${BOOT_PHASE}    ${phase}
                    ${linux_seen}=    Set Variable    ${False}
                    ${scan_tail}=    Evaluate
                    ...    $scan_tail.split($MSG_AFTER_RESIZE, 1)[-1]
                    ${phase_deadline}=    Evaluate
                    ...    $now + float($BOOT_TIMEOUT)
                    ${last_activity}=    Set Variable    ${now}
                    Set Test Variable    ${BOOT_PATH}    AUTO_REBOOT
                    ${post_restart_classification}    ${post_restart_linux}=    Classify Boot Evidence
                    ...    ${scan_tail}    ${True}    ${False}
                    IF    '${post_restart_classification}' != 'NONE'
                        Fail First Boot Phase
                        ...    ${phase}    ${post_restart_classification}
                        ...    ${trace_file}    ${scan_tail}
                    END
                    ${linux_seen}=    Set Variable    ${post_restart_linux}
                    ${post_restart_login}=    Evaluate
                    ...    bool(re.search($LOGIN_PROMPT, $scan_tail))
                    ...    modules=re
                    IF    ${post_restart_login}
                        RETURN    ${all_text}    ${scan_tail}
                    END
                ELSE IF    '${resize_outcome}' == 'RESIZE_TO_LOGIN'
                    ${after_resize_complete}=    Evaluate
                    ...    re.split($RESIZE_COMPLETE_RX, $all_text, maxsplit=1)[-1]
                    ...    modules=re
                    Set Test Variable    ${BOOT_PATH}    RESIZE_TO_LOGIN
                    Log    Resize completed and reached login without an automatic reboot
                    RETURN    ${all_text}    ${after_resize_complete}
                END
            ELSE IF    '${phase}' == 'POST_RESIZE_BOOT'
                ${login_seen}=    Evaluate
                ...    bool(re.search($LOGIN_PROMPT, $scan_tail))
                ...    modules=re
                IF    ${login_seen}
                    RETURN    ${all_text}    ${scan_tail}
                END
            END
        ELSE
            Sleep    0.2
        END

        IF    '${phase}' == 'UBOOT_KERNEL_HANDOFF'
            ${silence_timeout}=    Set Variable    ${UBOOT_HANDOFF_SILENCE_TIMEOUT}
        ELSE IF    '${phase}' == 'LINUX_FIRST_BOOT_RESIZE'
            ${silence_timeout}=    Set Variable    ${FIRST_BOOT_SILENCE_TIMEOUT}
        ELSE
            ${silence_timeout}=    Set Variable    ${POST_RESIZE_SILENCE_TIMEOUT}
        END
        ${idle}=    Evaluate    $now - $last_activity
        IF    ${idle} >= ${silence_timeout}
            Fail First Boot Phase
            ...    ${phase}    SERIAL_SILENCE    ${trace_file}    ${scan_tail}
        END
        IF    ${now} >= ${phase_deadline}
            Fail First Boot Phase
            ...    ${phase}    PHASE_TIMEOUT    ${trace_file}    ${scan_tail}
        END
    END

Boot Freshly Flashed Image
    [Documentation]    Boot the image just written and require U-Boot handoff,
    ...                resize completion, login, and a verified root prompt.
    ...                Supports both the 6.6 auto-reboot path and the 6.18
    ...                resize-complete-to-login path. Each phase has its own bound.
    ${trace_file}=    Create First Boot Trace
    Reset Input Buffer    ${SERIAL_PORT}
    Reset Output Buffer    ${SERIAL_PORT}
    SerialLibrary.Write Data    boot${\n}
    ${bootlog_fromuboot}    ${booglog_afterresize}=    Monitor First Boot Through Login
    ...    ${trace_file}
    ${bootlog_fromuboot}    ${booglog_afterresize}=    Wait Out Delayed Resize Reboot
    ...    ${trace_file}    ${bootlog_fromuboot}    ${booglog_afterresize}
    SerialLibrary.Write Data    ${LOGIN_ACC}${\n}
    ${root_log}=    Read Serial Until Regexp    ${TERMINATOR}    30
    Should Match Regexp    ${root_log}    ${TERMINATOR}
    ...    Login prompt appeared, but a verified root prompt did not follow
    #The image is now flashed and the console is a logged-in root shell. From here
    #on every test's setup should guarantee a shell, so arm the Ensure Serial Root
    #Shell guard (before this point it stays silent - TS00/TS01 have no shell yet).
    Set Suite Variable    ${DUT_FLASHED}    ${True}
    #This is also the one point in the run where the Wi-Fi radio is guaranteed
    #present and reachable, so detect it here rather than in Suite Setup.
    Ensure Wifi Interface Detected
    RETURN    ${bootlog_fromuboot}    ${booglog_afterresize}

Dump df output
    [Documentation]    Record how the rootfs came out, and prove it is there.
    ...                The previous version slept, read whatever happened to be
    ...                in the buffer and logged it without looking - an empty
    ...                read looked exactly like a healthy filesystem.
    SerialLibrary.Reset Output Buffer   ${SERIAL_PORT}
    #Shares the suite's command runner rather than repeating the marker dance:
    #this runs moments after the first boot of a freshly flashed image, which is
    #where the tty drops bytes, and the shared runner is the one that clears the
    #console when a command does not answer instead of leaving it mid-quote.
    ${df_output}    ${rc}=    Run Serial Command And Wait    df -h /    DF_PROBE    30
    Log    ${df_output}
    Should Be Equal    ${rc}    0    df could not stat the root filesystem
    Should Match Regexp    ${df_output}    \\s/\\s*$|\\s/\\r?\\n
    ...    df returned no entry for the root filesystem:\n${df_output}

Perform Flash Image Process with dd
    [Documentation]    The dd route to the same result. Nothing in the suite uses
    ...                it - TS01 flashes with bmaptool - but it shares the UMS
    ...                and boot steps, so it uses the same keywords rather than
    ...                keeping a second, drifting copy of them.
    ...                dd writes all 10.3 GiB instead of the 6.0 GiB bmaptool
    ...                writes, so expect it to take roughly 70% longer.
    Find BZ2 And BMAP Files
    Connect Serial    ${SERIAL_PORT}
    Power Cycle DUT For Flashing
    Wait For Normal Boot Or Fail
    ${device_found}=    Check USB Device Connected    @{NXP_DEV_NAME}
    Should Contain Any    ${device_found}    @{NXP_DEV_NAME}
    ...    msg=The DUT never presented its eMMC as a USB mass storage gadget
    ${device}=    Find And Validate UMS Device
    Unmount UMS Partitions    ${device}
    ${flash_log}=    Dd Flash Image To Device    ${IMAGES_DIR}/${TEST_IMAGE}     ${device}
    Log    ${flash_log}

    Leave UMS Mode
    ${bootlog_fromuboot}    ${booglog_afterresize}=    Boot Freshly Flashed Image
    Log    ${bootlog_fromuboot}
    Log    ${booglog_afterresize}
    
    Run Keyword And Continue On Failure    Should Contain Any    ${bootlog_fromuboot}    @{RESIZE_MSGS}
    Dump df output

Check Images Existence
    [Arguments]    ${prog_image_bmap_file}    ${prog_image_file}
    [Documentation]    Report whether both image files are present.
    ...                Returns a real boolean. It used to return the strings
    ...                "True"/"False", which the caller compared against ${False};
    ...                that only behaved because Robot pastes the variable into
    ...                the condition as text, and it would have started passing
    ...                a missing image straight through the moment anyone
    ...                returned a proper boolean.
    Log    ${prog_image_bmap_file}
    Log    ${prog_image_file}

    ${is_bmap_OK}=    Run Keyword And Return Status    OperatingSystem.File Should Exist    ${prog_image_bmap_file}
    ${is_image_OK}=    Run Keyword And Return Status    OperatingSystem.File Should Exist    ${prog_image_file}

    IF    ${is_bmap_OK} and ${is_image_OK}
        Log    Image files exist: ${prog_image_bmap_file}, ${prog_image_file}
        RETURN    ${True}
    END
    Log    Image files do not exist: ${prog_image_bmap_file}, ${prog_image_file}
    RETURN    ${False}

Find Image Files Bz2 Bmap
    [Documentation]    Pick the image and its block map out of ./Images.
    ...                Both lists are checked for exactly one entry, and the two
    ...                names are required to share a stem. Taking [0] of each
    ...                list unchecked meant a leftover image from an earlier
    ...                build could be paired with the current bmap - and a bmap
    ...                describes which blocks of *its own* image hold data, so
    ...                that mismatch writes the wrong blocks and produces a
    ...                corrupt rootfs that only shows up as odd failures later.
    ${found_bz2}=     OperatingSystem.List Files In Directory    ${IMAGES_DIR}    pattern=*.bz2
    ${found_bmap}=    OperatingSystem.List Files In Directory    ${IMAGES_DIR}    pattern=*.bmap
    Length Should Be    ${found_bz2}    1
    ...    Expected exactly one .bz2 in ${IMAGES_DIR}, found: ${found_bz2}
    Length Should Be    ${found_bmap}    1
    ...    Expected exactly one .bmap in ${IMAGES_DIR}, found: ${found_bmap}

    ${trim_found_bz2}=     Strip String    ${found_bz2}[0]
    ${trim_found_bmap}=    Strip String    ${found_bmap}[0]

    ${bz2_stem}=     Remove String    ${trim_found_bz2}     .bz2
    ${bmap_stem}=    Remove String    ${trim_found_bmap}    .bmap
    Should Be Equal    ${bz2_stem}    ${bmap_stem}
    ...    Image and block map are from different builds: ${trim_found_bz2} vs ${trim_found_bmap}

    Log    found bz2 file : ${trim_found_bz2}
    Log    found bmap file : ${trim_found_bmap}
    RETURN    ${trim_found_bz2}    ${trim_found_bmap}

Unmount UMS Partitions
    [Documentation]    Release the UMS device before the copy starts.
    ...
    ...                udisks2 auto-mounts the DUT's eMMC partitions the moment the
    ...                gadget appears, and bmaptool opens the whole device O_EXCL, so
    ...                the copy dies with "cannot open block device ... [Errno 16]
    ...                Device or resource busy" before writing a byte - and every
    ...                later test then runs against an unflashed board.
    ...
    ...                Seen 2026-09-23: /dev/sdb1 and /dev/sdb2 were mounted at
    ...                /media/<rig-user>/boot and /media/<rig-user>/root while TS01 tried
    ...                to flash /dev/sdb. Earlier runs escaped it only because no
    ...                desktop session was around to auto-mount. Note the device
    ...                letter is not fixed either: a USB card reader on the bench had
    ...                taken /dev/sda, moving the DUT to /dev/sdb.
    ...
    ...                Unmounting is safe at this point - the image under those mounts
    ...                is about to be overwritten anyway.
    [Arguments]    ${device}
    ${before}=    Run    lsblk -ln -o MOUNTPOINT ${device} 2>/dev/null | grep -v '^[[:space:]]*$' || true
    ${before}=    Strip String    ${before}
    IF    '${before}' == ''
        Log    ${device} has no mounted partitions    console=${DEBUG_LOG}
        RETURN
    END
    Log    Auto-mounted partitions on ${device}: ${before}    console=${DEBUG_LOG}
    ${out}=    Run    sync; for m in $(lsblk -ln -o MOUNTPOINT ${device} 2>/dev/null | grep -v '^[[:space:]]*$'); do sudo -n umount "$m" 2>&1 || sudo -n umount -l "$m" 2>&1; done; echo UMOUNT_DONE
    Log    ${out}    console=${DEBUG_LOG}
    ${after}=    Run    lsblk -ln -o MOUNTPOINT ${device} 2>/dev/null | grep -v '^[[:space:]]*$' || true
    ${after}=    Strip String    ${after}
    Should Be Empty    ${after}
    ...    msg=${device} still has mounted partitions after unmounting: ${after}. bmaptool needs the device exclusively.

Wait Out Delayed Resize Reboot
    [Documentation]    Only for the RESIZE_TO_LOGIN path: a login prompt printed
    ...                after "Resizing task completes." is not yet stable, because the
    ...                resize unit may still reboot the board when it finishes. Seen on
    ...                EDM-G-8MM and EDM-G-8MP with 6.18 #202 (2026-12-04): root was
    ...                typed into the first prompt, the unit finished ~10 s later and
    ...                rebooted, and every later test read a login prompt instead of a
    ...                shell. PICO-IMX8MM on the same build did not reboot.
    ...                So before logging in: wait for the resize unit to finish. If a
    ...                shutdown follows within ${RESIZE_REBOOT_SETTLE}s, wait for the
    ...                post-reboot login prompt and return that boot instead. If the
    ...                unit finishes and nothing follows, keep the first prompt.
    ...                Other boot paths return at once.
    [Arguments]    ${trace_file}    ${all_text}    ${after_resize}
    IF    '${BOOT_PATH}' != 'RESIZE_TO_LOGIN'
        RETURN    ${all_text}    ${after_resize}
    END
    ${seen}=    Set Variable    ${after_resize}
    ${now}=    Evaluate    time.monotonic()    modules=time
    ${deadline}=    Evaluate    $now + float($RESIZE_UNIT_GRACE)
    ${unit_done_at}=    Set Variable    ${None}
    WHILE    True    limit=NONE
        ${now}=    Evaluate    time.monotonic()    modules=time
        ${restarting}=    Evaluate    bool(re.search($RESIZE_SHUTDOWN_RX, $seen))    modules=re
        IF    ${restarting}    BREAK
        IF    $unit_done_at is None
            ${done}=    Evaluate    bool(re.search($RESIZE_UNIT_DONE_RX, $seen))    modules=re
            IF    ${done}
                ${unit_done_at}=    Set Variable    ${now}
            END
        END
        IF    $unit_done_at is not None and $now - $unit_done_at >= float($RESIZE_REBOOT_SETTLE)
            Log    Resize unit finished and no reboot followed within ${RESIZE_REBOOT_SETTLE}s - keeping the first login prompt.    console=True
            RETURN    ${all_text}    ${after_resize}
        END
        IF    ${now} >= ${deadline}
            Log    Resize unit completion not seen within ${RESIZE_UNIT_GRACE}s and no reboot started - keeping the first login prompt.    level=WARN
            RETURN    ${all_text}    ${after_resize}
        END
        ${chunk}=    Read Serial Text
        IF    $chunk
            Append To File    ${trace_file}    ${chunk}
            ${all_text}=    Set Variable    ${all_text}${chunk}
            ${seen}=    Evaluate    ($seen + $chunk)[-65536:]
        ELSE
            Sleep    0.2
        END
    END
    Set Test Variable    ${BOOT_PATH}    RESIZE_TO_LOGIN_THEN_REBOOT
    Set Test Variable    ${BOOT_PHASE}    POST_RESIZE_BOOT
    Log    The resize unit rebooted the board after the first login prompt - waiting for the post-reboot login prompt.    console=True
    ${post}=    Evaluate    re.split($RESIZE_SHUTDOWN_RX, $seen, maxsplit=1)[-1]    modules=re
    ${deadline}=    Evaluate    time.monotonic() + float($BOOT_TIMEOUT)    modules=time
    WHILE    True    limit=NONE
        ${ready}=    Evaluate
        ...    bool(re.search(re.escape($MSG_AFTER_RESIZE) + '.*' + re.escape($LOGIN_PROMPT), $post, re.S))
        ...    modules=re
        IF    ${ready}
            ${after_restart}=    Evaluate    $post.split($MSG_AFTER_RESIZE, 1)[-1]
            RETURN    ${all_text}    ${after_restart}
        END
        ${now}=    Evaluate    time.monotonic()    modules=time
        IF    ${now} >= ${deadline}
            Fail First Boot Phase    POST_RESIZE_BOOT    PHASE_TIMEOUT    ${trace_file}    ${post}
        END
        ${chunk}=    Read Serial Text
        IF    $chunk
            Append To File    ${trace_file}    ${chunk}
            ${all_text}=    Set Variable    ${all_text}${chunk}
            ${post}=    Evaluate    ($post + $chunk)[-65536:]
        ELSE
            Sleep    0.2
        END
    END
