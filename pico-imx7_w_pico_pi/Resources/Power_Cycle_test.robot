*** Settings ***
Resource        ../Resources/Common_Params.robot

*** Variables ***
${FORMAT}        epoch
${TIME_FORMAT}   %Y-%m-%d %H:%M:%S 
#Lineage of this spec: 60s calibrated on the 8M-series boards, raised to 75s for
#edm-imx6 (i.MX6Q, observed ~62s power-cycle-to-relogin on 2026-09-12).
#
#Relaxed to 120s for PICO-IMX7D on 2026-09-17. i.MX7D is a dual Cortex-A7 at
#996 MHz - half the cores of the i.MX6Q this was last tuned for, and a smaller
#core - so it has no business being held to the same bar. This board also boots
#through the legacy mxcfb/fbdev path rather than DRM.
#
#NOTE: 120 is a deliberately generous provisional bar, NOT a measurement. The
#run that prompted this never reached the timing step (it died earlier on
#"SSHException: Timeout opening channel" talking to the power relay), so no
#power-cycle-to-relogin figure for this board exists yet. Once a green run
#records a real number, tighten this to that value plus headroom the way the
#60 -> 75 step was done, instead of leaving a bar so loose it cannot fail.
${BOOT_UP_TIME_SPEC}   120
#The kernel's final message after a clean soft shutdown, which differs by SoC.
#The 8M-series rigs (pico-imx8mm, edm-g-8mp) expect "reboot: Power down": those
#SoCs have PSCI firmware, so the kernel can drop the rail itself and says so.
#i.MX7D has no PSCI (dmesg greps 0 hits) and no PMIC power-off handler, so the
#kernel completes the shutdown and halts the CPU instead, printing
#"reboot: System halted". Confirmed on this DUT 2026-09-18.
#Kernel 6.18 words the same halt "reboot: Power off not available: System halted
#instead" (wrynose #155, Jenkins #29/#31 waited out the read on the old marker and
#failed after an otherwise complete shutdown), so the marker is the part both
#kernels print.
#
#This is NOT an exemption and the test is not waived - the shutdown itself is
#fully exercised and must succeed. The captured log shows systemd stopping every
#unit, "All filesystems, swaps, loop devices, MD devices and DM devices detached",
#"Syncing filesystems and block devices" and "Powering off" before the halt, so a
#failure to unmount cleanly still fails this test. Only the final platform marker
#differs, and the test then power-cycles the board and logs back in as before.
${PWR_DOWN_KEYWORD}    System halted

*** Keywords ***
Power Cycle And Relogin
   #Device OFF
   DUT Device OFF
   Sleep    3
   ${initial_time}=    Get Time    ${FORMAT}
   Log    ${initial_time}    console=${DEBUG_LOG}
   
   #Device ON
   DUT Device ON

   #This rig's console adapter is powered FROM THE DUT, so the SerialLibrary
   #connection opened in Suite Setup is stale the instant the DUT is
   #power-cycled: the FT232R drops off the USB bus and comes back as a new
   #device node (observed 2026-09-17 as ttyUSB0 -> ttyUSB1 -> ttyUSB0), and
   #every read on the old handle fails with "[Errno 5] Input/output error".
   #Reconnect after waiting for the node to reappear, then let the UART settle.
   #Same condition and same fix as the pico-imx8mm rig; edm-imx6, which this
   #suite was cloned from, needs none of this because its console power is
   #independent of the DUT relay.
   Run Keyword And Ignore Error    Delete Port    ${SERIAL_PORT}
   Wait Until Created    ${SERIAL_PORT}    timeout=15 seconds
   Open Serial Port
   Sleep    1

   ${bootlog}=    SerialLibrary.Read Until     ${LOGIN_PROMPT}
   Log    ${bootlog}    console=${DEBUG_LOG}
   ${is_login}=    Run Keyword And Return Status    Should Contain    ${bootlog}   ${LOGIN_PROMPT}

    IF    ${is_login} == $True
        SerialLibrary.Write Data    ${LOGIN_ACC}${\n}
        ${loginlog}=    SerialLibrary.Read Until    ${TERMINATOR}
        Run Keyword And Continue On Failure    Should Contain    ${loginlog}    ${TERMINATOR}
        ${final_time}=    Get Time    ${FORMAT}
        Log    ${final_time}    console=${DEBUG_LOG}
    ELSE
        Log    Fail to enter Login prompt    console=${DEBUG_LOG}
        ${final_time}=    Get Time    ${FORMAT}
        Log    ${final_time}    console=${DEBUG_LOG}
    END

    ${time_diff}=    Evaluate    ${final_time} - ${initial_time}
    Log    Time difference: ${time_diff} seconds.    console=${DEBUG_LOG}

    ${time_diff}=    Convert To Integer    ${time_diff}
    Should Be True    ${time_diff} <= ${BOOT_UP_TIME_SPEC}
 
    
