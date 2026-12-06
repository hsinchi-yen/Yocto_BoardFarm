*** Settings ***
Documentation       Pure boot-transcript classification shared by the hardware
...                 monitor and hardware-free replay tests.
Library             String


*** Variables ***
${UBOOT_FDT_FATAL_RX}       (?im)^[ \\t]*(?:ERROR:[ \\t]*(?:Did not find a cmdline Flattened Device Tree|FDT image is corrupted|image is not a fdt|fdt overwritten|fdt move failed)|Could not find a valid device tree|failed on fdt_overlay_apply\\(\\):[ \\t]*FDT_ERR_[A-Z0-9_]+|libfdt[ \\t]+fdt_check_header\\(\\):[ \\t]*FDT_ERR_[A-Z0-9_]+)[ \\t]*\\r?$
${UBOOT_IMAGE_FATAL_RX}     (?im)^[ \\t]*(?:Bad Linux ARM64 Image magic!|Wrong Image Format for bootm command|ERROR:[ \\t]*can't get kernel image!)[ \\t]*\\r?$
${UBOOT_IDLE_PROMPT_RX}     (?im)^u-boot=>[ \\t]*\\r?$
${LINUX_START_RX}           (?im)(?:Booting Linux on physical CPU|Linux version[ \\t]+\\d)
${KERNEL_PANIC_RX}          (?i)\\bKernel panic - not syncing\\b|\\bFatal exception\\b
${KERNEL_OOPS_RX}           (?im)(?:^|\\n)(?:\\[[^\\]]+\\][ \\t]*)?(?:Oops:|BUG:[ \\t]*unable to handle|Unable to handle kernel (?:NULL pointer dereference|paging request)|Internal error:[ \\t]*Oops)
${KERNEL_LOCKUP_RX}         (?im)(?:watchdog:[ \\t]*BUG:[ \\t]*(?:soft|hard) LOCKUP|NMI watchdog:[ \\t]*Watchdog detected hard LOCKUP|rcu:[ \\t]*INFO:[ \\t]*rcu_.*detected stalls)


*** Keywords ***
Classify Boot Evidence
    [Documentation]    Return a narrow terminal classification and whether Linux
    ...                has actually emitted an early kernel banner. Generic EFI,
    ...                FDT, Failed, ERROR, and watchdog text is intentionally not
    ...                fatal because the known-good 6.6 boot contains all of it.
    [Arguments]    ${text}    ${expect_linux}=${True}    ${linux_seen}=${False}
    ${linux_now}=    Evaluate
    ...    bool($linux_seen) or bool(re.search($LINUX_START_RX, $text))
    ...    modules=re

    IF    ${expect_linux} and not ${linux_now}
        ${fdt_error}=    Evaluate
        ...    bool(re.search($UBOOT_FDT_FATAL_RX, $text))
        ...    modules=re
        IF    ${fdt_error}
            RETURN    UBOOT_FDT_ERROR    ${linux_now}
        END

        ${image_error}=    Evaluate
        ...    bool(re.search($UBOOT_IMAGE_FATAL_RX, $text))
        ...    modules=re
        IF    ${image_error}
            RETURN    UBOOT_IMAGE_ERROR    ${linux_now}
        END

        ${returned}=    Evaluate
        ...    bool(re.search($UBOOT_IDLE_PROMPT_RX, $text))
        ...    modules=re
        IF    ${returned}
            RETURN    UBOOT_RETURNED_TO_PROMPT    ${linux_now}
        END
    END

    ${panic}=    Evaluate
    ...    bool(re.search($KERNEL_PANIC_RX, $text))
    ...    modules=re
    IF    ${panic}
        RETURN    KERNEL_PANIC    ${linux_now}
    END

    ${oops}=    Evaluate
    ...    bool(re.search($KERNEL_OOPS_RX, $text))
    ...    modules=re
    IF    ${oops}
        RETURN    KERNEL_OOPS    ${linux_now}
    END

    ${lockup}=    Evaluate
    ...    bool(re.search($KERNEL_LOCKUP_RX, $text))
    ...    modules=re
    IF    ${lockup}
        RETURN    WATCHDOG_OR_LOCKUP    ${linux_now}
    END

    RETURN    NONE    ${linux_now}

Classify Resize Outcome
    [Documentation]    Distinguish the 6.6 auto-reboot path from the 6.18
    ...                resize-complete-to-login path. A login printed before
    ...                completion is not stable: 6.6 does that, then reboots.
    [Arguments]    ${text}    ${complete_rx}    ${restart_rx}    ${login_rx}
    ${restarting}=    Evaluate
    ...    bool(re.search($restart_rx, $text))
    ...    modules=re
    IF    ${restarting}
        RETURN    AUTO_REBOOT
    END

    ${completed}=    Evaluate
    ...    bool(re.search($complete_rx, $text))
    ...    modules=re
    IF    not ${completed}
        RETURN    WAITING
    END

    ${after_complete}=    Evaluate
    ...    re.split($complete_rx, $text, maxsplit=1)[-1]
    ...    modules=re
    ${login_after}=    Evaluate
    ...    bool(re.search($login_rx, $after_complete))
    ...    modules=re
    IF    ${login_after}
        RETURN    RESIZE_TO_LOGIN
    END
    RETURN    WAITING

Resize Marker Has Been Seen
    [Documentation]    Scope-safe list scan for Robot's Evaluate namespace.
    ...                A generator comprehension cannot see Robot's injected
    ...                $variables on Python 3, so use map with a bound method.
    [Arguments]    ${text}    ${markers}    ${previous}=${False}
    ${seen}=    Evaluate
    ...    bool($previous) or any(map($text.__contains__, $markers))
    RETURN    ${seen}
