=========================================================================
 Copyright 2026 Technexion Ltd.
 Test Case         : TS06 PWM
 Category          : Function
 Script name       : Pwm_Test.robot
 Author            : lance.yen
 Date created      : 20261029
=========================================================================

*** Settings ***
Documentation     TS06 PWM: drive every free PWM channel from the Linux shell, as in the
...               "Using PWM from a Linux Shell" guide, and check that each value written
...               really took effect.
...               For every /sys/class/pwm/pwmchipN: echo 0 > export (creates pwm0), then
...               echo the period, duty_cycle and enable values; cat each file back, and
...               look the channel up in /sys/kernel/debug/pwm as a second, independent
...               read-back. The channel is then disabled and unexported again, so the DUT
...               is left as it was found.
...               A chip whose channel another driver already holds (on PICO-IMX6ULL
...               pwmchip0 = 2088000.pwm is the LCD backlight) refuses the export with
...               "Device or resource busy". The guide documents that case, so it is
...               logged and skipped, not failed. The test fails only on a wrong
...               read-back, a refused write, or when no chip is free to test -
...               unless ${PWM_NO_FREE_CHANNEL} says SKIP, for a board whose device
...               tree gives every PWM to another driver.
...               Every command, its exit status and the raw console output are written
...               to the log, and a table at the end lists each step with the expected
...               and read-back values, so the result can be checked by hand.
Library           Collections
Library           String
Resource          ../Resources/Common_Params.robot


*** Variables ***
${PWM_SYSFS_DIR}            /sys/class/pwm
${PWM_DEBUGFS_DIR}          /sys/kernel/debug
${PWM_DEBUGFS_FILE}         /sys/kernel/debug/pwm
#The i.MX PWM controllers have one channel each, so every pwmchipN exports channel 0.
${PWM_CHANNEL}              0
#Values from the PWM test instructions (2026-10-29): 10000 ns period, 6000 ns duty cycle.
${PWM_PERIOD_NS}            10000
${PWM_DUTY_CYCLE_NS}        6000
${PWM_ENABLE}               1
#debugfs reports what the driver read back from the controller, and the
#controller counts whole input-clock cycles, so that value may be rounded.
#Measured exact on PICO-IMX6ULL, 6.18.37 (6000/10000 ns); anything further off than this
#share of the period means the setting did not reach the hardware.
${PWM_HW_TOLERANCE_PCT}     1
${PWM_STEP_MARKER}          PWMSTEP
#What to report when every channel is held by another driver and there is nothing
#to export. EDM-IMX6/Fairy only: its device tree enables just two PWM controllers
#and gives both to backlights - 2088000.pwm to backlight_lvds, 208c000.pwm to
#backlight_lcd (debugfs, 6.18.37, 2026-10-29) - so no channel is ever free. The
#case still runs and logs both channels, then reports SKIP. Other boards use FAIL.
${PWM_NO_FREE_CHANNEL}      SKIP


*** Keywords ***
PWM Sysfs Test
    [Documentation]    Export, program, read back and restore every PWM channel the
    ...                kernel lists in ${PWM_SYSFS_DIR}. Chip numbers are discovered on
    ...                the DUT rather than hard-coded: they follow probe order and may
    ...                differ between kernels.
    @{rows}=        Create List
    @{failures}=    Create List
    Set Test Variable    @{PWM_ROWS}        @{rows}
    Set Test Variable    @{PWM_FAILURES}    @{failures}
    @{tested}=      Create List
    @{skipped}=     Create List

    ${cmd}=    Set Variable    grep -q debugfs /proc/mounts || mount -t debugfs none ${PWM_DEBUGFS_DIR}
    ${out}    ${rc}=    PWM Run Step    -    Mount debugfs if needed    ${cmd}
    PWM Record    -    Mount debugfs if needed    ${cmd}    exit status 0    exit status ${rc} ${out}    ${{ $rc == '0' }}

    ${listing}    ${rc}=    PWM Run Step    -    List PWM controllers    ls -l ${PWM_SYSFS_DIR}/
    #e.g. on PICO-IMX6ULL:
    #pwmchip1 -> ../../devices/platform/soc/2000000.bus/20f8000.pwm/pwm/pwmchip1
    ${chips}=    Get Regexp Matches    ${listing}    (pwmchip\\d+) -> \\S*/([^/\\s]+)/pwm/pwmchip\\d+    1    2
    ${names}=    Evaluate    ", ".join(f"{c} ({d})" for c, d in $chips) or "none"
    PWM Record    -    List PWM controllers    ls -l ${PWM_SYSFS_DIR}/
    ...    at least one pwmchip    ${names}    ${{ bool($chips) }}
    IF    not $chips
        Fail    No PWM controller is listed in ${PWM_SYSFS_DIR}. Console showed: ${listing}
    END

    ${before}    ${rc}=    PWM Run Step    -    PWM state before the test (debugfs)    cat ${PWM_DEBUGFS_FILE}

    FOR    ${item}    IN    @{chips}
        ${chip}    ${controller}=    Set Variable    ${item}
        ${result}=    Test One PWM Chip    ${chip}    ${controller}
        IF    $result == 'TESTED'
            Append To List    ${tested}     ${chip} (${controller})
        ELSE IF    $result.startswith('SKIPPED')
            Append To List    ${skipped}    ${chip} (${controller}): ${result[8:]}
        END
    END

    ${after}    ${rc}=    PWM Run Step    -    PWM state after the test (debugfs)    cat ${PWM_DEBUGFS_FILE}
    Print PWM Test HTML Table
    ${tested_txt}=     Evaluate    "; ".join($tested) or "none"
    ${skipped_txt}=    Evaluate    "; ".join($skipped) or "none"
    Log    PWM channels tested: ${tested_txt}\nPWM channels skipped: ${skipped_txt}    console=${DEBUG_LOG}
    IF    $PWM_FAILURES
        ${msg}=    Evaluate    "\\n".join($PWM_FAILURES)
        Fail    PWM test failed - see the PWM step table in the log:\n${msg}
    END
    IF    not $tested
        ${msg}=    Set Variable    No free PWM channel to test: every pwmchip is held by another driver (${skipped_txt}).
        IF    $PWM_NO_FREE_CHANNEL == 'SKIP'
            Skip    ${msg}
        END
        Fail    ${msg}
    END

Test One PWM Chip
    [Documentation]    Run the guide's steps on one chip. Returns TESTED, SKIPPED <reason>,
    ...                or FAILED; read-back mismatches are collected in @{PWM_FAILURES}
    ...                rather than raised, so every step of every chip ends up in the log.
    [Arguments]    ${chip}    ${controller}
    ${tag}=     Set Variable    ${chip} (${controller})
    ${base}=    Set Variable    ${PWM_SYSFS_DIR}/${chip}
    ${pwm}=     Set Variable    ${base}/pwm${PWM_CHANNEL}

    ${out}    ${rc}=    PWM Run Step    ${tag}    Number of channels    cat ${base}/npwm
    ${npwm}=    Strip String    ${out}
    PWM Record    ${tag}    Number of channels    cat ${base}/npwm    1 or more    ${npwm}
    ...    ${{ $rc == '0' and $npwm.isdigit() and int($npwm) > int($PWM_CHANNEL) }}

    #A pwm0 directory before the export means an earlier run (or a person) exported
    #the channel and never released it; export would then fail with "busy" and look
    #like a driver owns it. Release it first, and say so.
    ${out}    ${rc}=    PWM Run Step    ${tag}    Check for a leftover export    ls ${base}
    ${leftover}=    Evaluate    re.search(r"\\bpwm${PWM_CHANNEL}\\b", $out) is not None    modules=re
    IF    ${leftover}
        Log    ${tag}: pwm${PWM_CHANNEL} was already exported before the test - releasing it first    level=WARN    console=${DEBUG_LOG}
        PWM Write    ${tag}    Release leftover export (disable)     0                ${pwm}/enable
        PWM Write    ${tag}    Release leftover export (unexport)    ${PWM_CHANNEL}    ${base}/unexport
    END

    ${cmd}=    Set Variable    echo ${PWM_CHANNEL} > ${base}/export
    ${out}    ${rc}=    PWM Run Step    ${tag}    Export channel ${PWM_CHANNEL}    ${cmd}
    IF    $rc != '0'
        ${state}=    PWM Debugfs Channel State    ${controller}
        ${held}=    Evaluate    $state['requested'] and $state['label'] not in ('', 'sysfs', '(null)')
        IF    ${held}
            PWM Record    ${tag}    Export channel ${PWM_CHANNEL}    ${cmd}    exit status 0
            ...    exit status ${rc} ${out} - channel is in use by '${state}[label]' (debugfs)    SKIP
            RETURN    SKIPPED in use by '${state}[label]' (export refused: ${out})
        END
        PWM Record    ${tag}    Export channel ${PWM_CHANNEL}    ${cmd}    exit status 0
        ...    exit status ${rc} ${out} - no driver holds the channel in debugfs    ${False}
        RETURN    FAILED
    END
    PWM Record    ${tag}    Export channel ${PWM_CHANNEL}    ${cmd}    exit status 0    exit status ${rc}    ${True}

    TRY
        ${out}    ${rc}=    PWM Run Step    ${tag}    List the exported channel    ls ${pwm}
        ${has_files}=    Evaluate    {"period", "duty_cycle", "enable"}.issubset($out.split())
        PWM Record    ${tag}    List the exported channel    ls ${pwm}
        ...    period, duty_cycle, enable    ${out}    ${{ $rc == '0' and $has_files }}
        IF    not ${has_files}
            RETURN    FAILED
        END

        #This order matters: the kernel rejects a duty cycle longer than the period,
        #so the period goes first, as in the guide.
        PWM Write    ${tag}    Set period        ${PWM_PERIOD_NS}        ${pwm}/period
        PWM Write    ${tag}    Set duty_cycle    ${PWM_DUTY_CYCLE_NS}    ${pwm}/duty_cycle
        PWM Write    ${tag}    Set enable        ${PWM_ENABLE}           ${pwm}/enable

        PWM Read Back    ${tag}    period        ${pwm}/period        ${PWM_PERIOD_NS}
        PWM Read Back    ${tag}    duty_cycle    ${pwm}/duty_cycle    ${PWM_DUTY_CYCLE_NS}
        PWM Read Back    ${tag}    enable        ${pwm}/enable        ${PWM_ENABLE}

        PWM Check Debugfs    ${tag}    ${controller}
    FINALLY
        #Put the chip back the way it was found: disabled and not exported.
        PWM Write    ${tag}    Restore: disable     0                ${pwm}/enable
        PWM Write    ${tag}    Restore: unexport    ${PWM_CHANNEL}    ${base}/unexport
        ${out}    ${rc}=    PWM Run Step    ${tag}    Restore: pwm${PWM_CHANNEL} removed    ls ${base}
        ${gone}=    Evaluate    re.search(r"\\bpwm${PWM_CHANNEL}\\b", $out) is None    modules=re
        PWM Record    ${tag}    Restore: pwm${PWM_CHANNEL} removed    ls ${base}
        ...    no pwm${PWM_CHANNEL}    ${out}    ${gone}
    END
    RETURN    TESTED

PWM Write
    [Documentation]    echo a value into a sysfs file; the write passes when the shell reports exit status 0.
    [Arguments]    ${tag}    ${step}    ${value}    ${file}
    ${cmd}=    Set Variable    echo ${value} > ${file}
    ${out}    ${rc}=    PWM Run Step    ${tag}    ${step}    ${cmd}
    PWM Record    ${tag}    ${step}    ${cmd}    exit status 0    exit status ${rc} ${out}    ${{ $rc == '0' }}

PWM Read Back
    [Documentation]    cat a sysfs file and compare it with the value echoed into it.
    [Arguments]    ${tag}    ${name}    ${file}    ${expected}
    ${out}    ${rc}=    PWM Run Step    ${tag}    Read back ${name}    cat ${file}
    ${value}=    Strip String    ${out}
    PWM Record    ${tag}    Read back ${name}    cat ${file}    ${expected}    ${value}
    ...    ${{ $rc == '0' and $value == $expected }}

PWM Check Debugfs
    [Documentation]    The second read-back, from ${PWM_DEBUGFS_FILE}. The 6.18 kernel
    ...                prints an "actual configuration" line, which the driver reads back
    ...                from the controller registers; that is the line checked. The 6.6
    ...                kernel prints one line per channel with the state the PWM core
    ...                holds, and the log says which of the two was checked.
    [Arguments]    ${tag}    ${controller}
    ${state}=    PWM Debugfs Channel State    ${controller}
    ${step}=    Set Variable    Read back from debugfs (${state}[source])
    ${expected}=    Set Variable    enabled, ${PWM_DUTY_CYCLE_NS}/${PWM_PERIOD_NS} ns
    ${seen}=    Set Variable    ${state}[enabled], ${state}[duty]/${state}[period] ns
    ${tol}=    Evaluate    ${PWM_PERIOD_NS} * ${PWM_HW_TOLERANCE_PCT} / 100
    ${ok}=    Evaluate    $state['found'] and $state['enabled'] == 'enabled' and abs(int($state['period'] or -1) - ${PWM_PERIOD_NS}) <= ${tol} and abs(int($state['duty'] or -1) - ${PWM_DUTY_CYCLE_NS}) <= ${tol}
    PWM Record    ${tag}    ${step}    cat ${PWM_DEBUGFS_FILE}    ${expected} (+/- ${tol} ns)    ${seen}    ${ok}

PWM Debugfs Channel State
    [Documentation]    Read ${PWM_DEBUGFS_FILE} and return the channel's owner and state
    ...                as a dictionary: found, label, requested, enabled, period, duty,
    ...                source. Understands both formats:
    ...                6.18:            "1: platform/20f8000.pwm, npwm: 1"
    ...                                 " pwm-0 (sysfs ): requested"
    ...                                 "  actual configuration: enabled, 6000/10000 ns, normal polarity"
    ...                6.6:             "platform/20f8000.pwm, 1 PWM device"
    ...                                 " pwm-0 (sysfs ): requested enabled period: 10000 ns duty: 6000 ns polarity: normal"
    [Arguments]    ${controller}
    ${out}    ${rc}=    PWM Run Step    ${controller}    Look up the channel in debugfs    cat ${PWM_DEBUGFS_FILE}
    ${ctl}=    Regexp Escape    ${controller}
    #A controller's block runs from its header line to the next header ("N: " in
    #front on 6.18 only) or the end of the file.
    ${blocks}=    Get Regexp Matches    ${out}    (?ms)^[^\\n]*/${ctl}, .*?(?=^\\s*(?:\\d+: )?[\\w-]+/\\S+, |\\Z)
    &{state}=    Create Dictionary    found=${False}    label=${EMPTY}    requested=${False}
    ...    enabled=${EMPTY}    period=${EMPTY}    duty=${EMPTY}    source=channel not found in debugfs
    IF    not $blocks
        RETURN    ${state}
    END
    ${block}=    Set Variable    ${blocks}[0]
    ${line}=    Get Regexp Matches    ${block}    pwm-${PWM_CHANNEL}\\s+\\((.*?)\\s*\\):([^\\r\\n]*)    1    2
    IF    not $line
        RETURN    ${state}
    END
    ${label}    ${flags}=    Set Variable    ${line}[0]
    Set To Dictionary    ${state}    label=${label}    requested=${{ 'requested' in $flags }}
    ${actual}=    Get Regexp Matches    ${block}    actual configuration:\\s+(enabled|disabled), (\\d+)/(\\d+) ns    1    2    3
    ${legacy}=    Get Regexp Matches    ${flags}    period: (\\d+) ns duty: (\\d+) ns    1    2
    IF    $actual
        Set To Dictionary    ${state}    found=${True}    enabled=${actual}[0][0]
        ...    duty=${actual}[0][1]    period=${actual}[0][2]    source=actual configuration
    ELSE IF    $legacy
        Set To Dictionary    ${state}    found=${True}    enabled=${{ 'enabled' if ' enabled' in $flags else 'disabled' }}
        ...    period=${legacy}[0][0]    duty=${legacy}[0][1]
        ...    source=PWM core state, this kernel prints no actual configuration
    END
    RETURN    ${state}

PWM Run Step
    [Documentation]    Run one shell command on the DUT console and put the command, its
    ...                exit status and everything it printed in the log. Returns the
    ...                printed lines only (no command echo, marker, prompt or kernel
    ...                messages) and the exit status.
    [Arguments]    ${tag}    ${step}    ${command}
    ${log}    ${rc}=    Run Serial Command And Wait    ${command}    ${PWM_STEP_MARKER}    30
    ${clean}=    Strip Kernel Messages    ${log}
    #Only what comes before the marker belongs to the command: the next prompt can
    #arrive in the same read. The console's echo of the command line comes first and
    #is dropped, up to the last line that carries the marker name, "_rc_" or "$?"
    #(nothing these commands print contains one). No single string will do: a line
    #longer than the 80-column console comes back with one artifact where it wrapped,
    #and where that falls depends on the prompt length. Seen 2026-10-29: a doubled
    #character on PICO-IMX6ULL ("PWMSTEEP_rc_$?_end"), an inserted space on PICO-IMX7D
    #("PWMSTEP_rc_$ ?_end", which let the echo into the duty_cycle read-back) and on
    #EDM-G-IMX8MM ("PWMSTEP_r c_$?_end"). One artifact breaks at most one of the
    #three, so the echo still carries the other two.
    ${printed}=    Evaluate    re.split(r"${PWM_STEP_MARKER}_rc_\\d+_end", $clean)[0]    modules=re
    ${lines}=    Evaluate    [l.strip() for l in $printed.replace("\\r", "").split("\\n") if l.strip()]
    ${echo}=    Evaluate    max([i for i, l in enumerate($lines) if any(t in l for t in ("${PWM_STEP_MARKER}", "_rc_", "$?"))], default=-1)
    ${out}=    Evaluate    "\\n".join($lines[$echo + 1:])
    Log    [${tag}] ${step}\n# ${command}\nexit status: ${rc}\nconsole:\n${log}    console=${DEBUG_LOG}
    RETURN    ${out}    ${rc}

PWM Record
    [Documentation]    Add one row to the PWM step table. ${ok} is a boolean, or SKIP for a
    ...                chip held by another driver; a false ${ok} is a failure.
    [Arguments]    ${tag}    ${step}    ${command}    ${expected}    ${seen}    ${ok}
    IF    $ok == 'SKIP'
        ${verdict}=    Set Variable    SKIP
    ELSE
        ${verdict}=    Set Variable If    $ok is True    PASS    FAIL
    END
    IF    $verdict == 'FAIL'
        Append To List    ${PWM_FAILURES}    ${tag} - ${step}: expected '${expected}', read back '${seen}'
    END
    ${cells}=    Evaluate    "".join(f"<td>{html.escape(str(c))}</td>" for c in ($tag, $step, $command, $expected, $seen, $verdict))    modules=html
    Append To List    ${PWM_ROWS}    <tr>${cells}</tr>

Print PWM Test HTML Table
    ${table}=    Create List
    Append To List    ${table}    <table border="1" style="border-collapse:collapse;text-align:left;">
    Append To List    ${table}    <tr><th>PWM chip</th><th>Step</th><th>Command</th><th>Expected</th><th>Read back</th><th>Result</th></tr>
    FOR    ${row}    IN    @{PWM_ROWS}
        Append To List    ${table}    ${row}
    END
    Append To List    ${table}    </table>
    ${html}=    Catenate    SEPARATOR=\n    @{table}
    Log    ${html}    html=True
