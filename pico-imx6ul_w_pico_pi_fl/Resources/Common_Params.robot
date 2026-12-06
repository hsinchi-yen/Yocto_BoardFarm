*** Settings ***
Library    SerialLibrary    encoding=UTF-8
Library    SSHLibrary

Library    String
Library    ../Libraries/EnvVariablesReturnLib.py
#Library    ../Libraries/find_serial.py
Library    ../Libraries/FlashImageLibrary.py
Library    ../Libraries/Adfruit_FT232_GPIO.py
Library    ../Libraries/Adfruit_FT232_UART.py
Library    ../Libraries/Host_Bluetooth_Manager.py


# add All test operation robots script
Resource          ../Resources/OS_Image_Download_Via_SCP.robot
Resource          ../Resources/Eth_Inf_Down_Up.robot
Resource          ../Resources/WatchDog_Test.robot
Resource          ../Resources/Console_Check.robot
Resource          ../Resources/SW_Reboot.robot
Resource          ../Resources/Gpio_Led_Test.robot
Resource          ../Resources/Bluetooth_Inf_Up_Down.robot
Resource          ../Resources/Wlan_Inf_Up_Down.robot
Resource          ../Resources/Uboot_Boot_Test.robot
Resource          ../Resources/Gpio_Pin_Mapping_check.robot
Resource          ../Resources/Mac_Id_Check.robot
Resource          ../Resources/Suspend_Resume_Eth_Check.robot
Resource          ../Resources/Eth_Ip_Ping.robot
Resource          ../Resources/Eth_Inf_Down_Up.robot
Resource          ../Resources/Eth_Speed_Change.robot
Resource          ../Resources/Eth_Iperf_test.robot
Resource          ../Resources/Spi_Device_Test.robot
Resource          ../Resources/I2c_Bus_Test.robot
Resource          ../Resources/Audio_Test.robot
Resource          ../Resources/Audio_Codec_Sample_Rate_Test.robot
Resource          ../Resources/Storage_RW_Test.robot
Resource          ../Resources/Wifi_Iperf_test.robot
Resource          ../Resources/Wifi_Connection_test.robot
Resource          ../Resources/Display_test.robot
Resource          ../Resources/Memory_test.robot
Resource          ../Resources/Power_Cycle_test.robot
Resource          ../Resources/Bluetooth_Test.robot
Resource          ../Resources/IO_operation_on_multi_core_Stress_NG.robot
Resource          ../Resources/GPU_Test.robot
Resource          ../Resources/LAN_Interface_Up_Down_Stress.robot
Resource          ../Resources/SW_Reboot_audio_issue.robot
Resource          ../Resources/CPU_MEM_GPU_WIFI_Stress.robot
Resource          ../Resources/CPU_Benchmark.robot
Resource	      ../Resources/Flash_Image.robot
Resource          ../Resources/Memory_Benchmark.robot
Resource          ../Resources/BLE_throughput_test.robot
Resource          ../Resources/SystemInfo_Check_Test.robot
Resource          ../Resources/SSH_Conn_Test.robot
Resource          ../Resources/Can_Bus_Test.robot
Resource          ../Resources/CSI_Camera_Test.robot
Resource          ../Resources/LTE_Modem_Test.robot
Resource          ../Resources/GPP_PSU_Operation.robot
Resource          ../Resources/Video_Decode_Test.robot
Resource          ../Resources/Video_Encode_Test.robot
Resource          ../Resources/Pwr_Consumption_Meas.robot
Resource          ../Resources/Vizionviewer_SDK_Test.robot
Resource          ../Resources/Gpio_Control_Test.robot
Resource          ../Resources/VH40_Uart_Test.robot
Resource          ../Resources/Dump_Dmesg_Info.robot
Resource          ../Resources/Device_Reliability_Cycle.robot
Resource          ../Resources/Full_Device_Power_ON_OFF_Test.robot
Resource          ../Resources/Full_Device_Suspend_Wake_Up_Test.robot
Resource          ../Resources/Full_Device_Reboot_Test.robot
Resource          ../Resources/Idle_Behaviour_Test.robot
Resource          ../Resources/System_State_Capture.robot
Resource          ../Resources/Pwm_Test.robot


*** Variables ***
# command share variables between DUT and Test PC
#Required test parameters in DUT
${TERMINATOR}            root@pico-imx6ul:~#
# 現場 FT232R 序號 AK05MPU8；使用穩定 by-id 路徑，避免 ttyUSB 編號變動。
${SERIAL_PORT}           /dev/serial/by-id/usb-FTDI_FT232R_USB_UART_AK05MPU8-if00-port0
# DUT /proc/cmdline: console=ttymxc5,115200。
${console_ttymxcid}      ttymxc5
${ETH_INF}               eth0
#DUT Bluetooth HCI interface, used by the BT up/down, MAC and reliability tests.
#Centralised 2026-08-18 (was defined twice: Bluetooth_Inf_Up_Down + Mac_Id_Check).
${BT_INF}                hci0
${LOGIN_PROMPT}          pico-imx6ul login:
${LOGIN_ACC}             root

#Interrupt character. Defined here because Abort Previous Operations and the
#console recovery below both need it, and every suite imports this file. It used
#to resolve only because Audio_Test.robot and Flash_Image.robot each declared
#their own - Audio_Test's carries a trailing space, so which value arrived
#depended on resource import order, and one of the two sent "Ctrl-C space".
${CTRL_C}                \x03

#The shell's continuation prompt. A command that reaches the DUT with an unclosed
#quote - one dropped byte is enough, and the root-shell probe used to send six
#double-quotes per call - leaves the shell here, silently swallowing every later
#line as more of the unfinished command. Reads then return empty, so the test
#that caused it and every test after it fail on '' with no hint why. Ctrl-C is
#the only way out: a newline or a login name is just more continuation text.
${PS2_PROMPT}            ${SPACE}>${SPACE}

#iw sdio - mlan , qca9377 - wlan
#This is only a pre-detection placeholder. The real interface (wlan0 or mlan0
#depending on the radio) is filled in by Ensure Wifi Interface Detected after the
#image is flashed; ${WIFI_INF_DETECTED} guards that so detection runs exactly once.
${WIFI_INF}    wlan0
${WIFI_INF_DETECTED}    ${False}

#Flipped true once TS01 has flashed and booted the image (Boot Freshly Flashed
#Image). Before that there is no root shell to expect - TS00 downloads and TS01
#flashes - so the Ensure Serial Root Shell guard stays silent instead of warning.
${DUT_FLASHED}    ${False}
#Set only when one bounded hard-recovery attempt still cannot produce a shell.
#Subsequent DUT-dependent tests are skipped instead of reported as independent
#failures caused by the same offline board.
${DUT_OFFLINE}    ${False}

# 新 Test Host：enp3s0=10.88.91.210/21；Wi-Fi=wlp4s0。
#Test Host box MSB0A9-7 (OS hostname <rig-user>-PRO-ADL-N-Cubi-N-MS-B0A9-7).
#Its IP comes from DHCP and can move; enp3s0 MAC fc:9d:05:6d:3c:a5 does not.
${CONSOLE_ETH_INF}    enp3s0
${HOST_WIFI_INTERFACE}    wlp4s0
${HOST_WIFI_TIMEOUT}    45
# 原 tether 靜態位址僅沿用原測試設定，尚未驗證本 DUT AP 子網。
${HOST_WIFI_STATIC_IP}    192.168.0.51/24
#iperf3 server on the Test Host: iperf3-server.service (iperf3 --server, port 5201),
#enabled 2026-10-01. Checked from the DUT: 97.9 Mbit/s over eth0 - a 10/100 link.
${IPERF_SERV}    10.88.91.210

#Shared iperf3 parameters - identical in the wired and Wi-Fi iperf suites, so kept
#here once (centralised 2026-08-18). The per-link pass/fail rate specs stay in
#Eth_Iperf_test / Wifi_Iperf_test - those are not shared.
${P_STREAMS}       4
${TEST_SECONDS}    10
${CRITERION_UNIT}    Mbits/sec

# 相機檔案接收用 Test Host IP，和 enp3s0 一致。
${CON_HOSTPC_IP}    10.88.91.210
# bluetoothctl show 已核對此 Host 的控制器地址。
${HOST_BT_MAC}    EC:3A:56:07:92:C2

#Power relay for DUT ON/OFF: box 10.88.91.212 (hostname IMX7D-PWR-Relay2), channel
#DCOUT3 (labelled DOUT3), set 2026-10-12 at the rig owner's request when the DUT
#moved to the testbench. Before that it was box 10.88.88.137 DCOUT3 (2026-10-01;
#10.88.88.133 and 10.88.91.90 were wrong addresses from a DHCP mix-up). Relay boxes
#are shared between rigs, one DCOUT channel each - never drive any channel here
#but ${DUT_PWR_DCOUT}.
#A relay that switches and reads back is not proof that it powers THIS board.
#After any change here, confirm that switching ${DUT_PWR_DCOUT} off takes the DUT
#dark and switching it on boots it with a new boot_id; TS12 System Cold Boot
#exercises the same path. (The standalone relay pre-test suite that checked this
#was removed 2026-10-05 at the rig owner's request.)
${PWR_SW_IP}    10.88.91.212
${PWR_USERID}    root

#Sysfs GPIO number for each DCOUT channel - the pin map of the relay boxes the
#sibling rigs use (.117, .137, .212). Number = chip base + line:
#  DCOUT1 GPIO-250  chip5 line13 -> 173
#  DCOUT2 GPIO-252  chip5 line12 -> 172
#  DCOUT3 GPIO-240  chip4 line0  -> 128
#  DCOUT4 GPIO-248  chip1 line7  -> 39
#  DCOUT5 GPIO-242  chip1 line1  -> 33
#Confirmed read-only on the .212 box 2026-10-12: gpiochip128 has base 128 and
#gpio-128 is labelled GPIO-240 (DCOUT3); the other four labels match too.
&{PWR_RELAY_GPIO}    DCOUT1=173
...    DCOUT2=172
...    DCOUT3=128
...    DCOUT4=39
...    DCOUT5=33

#This DUT's power-control channel - the ONLY knob to change to move this rig to a
#different channel on the same box.
${DUT_PWR_DCOUT}    DCOUT3

#GPP-1326 control port
#${GPP_CON}      /dev/ttyS0

#Test download server
${DL_SERVER_IP}    10.88.88.251

#Lab gateway the DUT pings to prove the link is up after suspend/resume.
#Centralised 2026-08-18 from Suspend_Resume_Eth_Check.
${IP_GATEWAY}    10.88.88.1

#How long eth0 is given to come up and hold a DHCP lease after Initial Network
#Settings re-enables it. A ceiling for a slow round, not a wait: the checks that
#use it return the moment the lease appears. Tests are ordered so that a Wi-Fi-only
#case can precede a wired one, which means the wired case starts by waiting on a
#fresh lease rather than finding one already there.
${ETH_DHCP_TIMEOUT}    60

#debug flag for log to print output in console
${DEBUG_LOG}        no

#Default image pair: PICO-IMX6UL from scarthgap 6.6.y-nightly #393, the build
#JENKINS_WEB_PATH points at (kernel 6.6.52). Confirmed on the Jenkins host over SSH
#2026-10-01: .wic.bz2 is 474559224 bytes. TS01's Find BZ2 And BMAP Files looks up
#the pair actually present in ./Images at run time; these names are the defaults.
${TEST_IMAGE_BMAP}    imx-image-full-pico-imx6ul.rootfs-20260611181325.wic.bmap
${TEST_IMAGE}         imx-image-full-pico-imx6ul.rootfs-20260611181325.wic.bz2

@{NXP_DEV_NAME}           Netchip Technology, Inc. Linux-USB File-backed Storage Gadget     
...    \NXP Semiconductors USB download gadget


#define swtich state for power relay board
&{SWITCH_STATE}    ON=1    OFF=0

*** Keywords ***
Open Serial Port
    #${SERIAL_PORT}=    find_serial_port
    
    Add Port   ${SERIAL_PORT}
    ...        baudrate=115200
    ...        bytesize=8
    ...        parity=N
    ...        stopbits=1
    ...        timeout=60
    Reset Input Buffer     ${SERIAL_PORT}
    Reset Output Buffer    ${SERIAL_PORT}
    # SerialLibrary.Write Data    ${LOGIN_ACC}${\n}
    # ${loginlog}=    SerialLibrary.Read Until    ${TERMINATOR}

#    Add Port   ${GPP_CON}
#    ...        baudrate=115200
#    ...        bytesize=8
#    ...        parity=N
#    ...        stopbits=1
#    ...        timeout=60
#    Reset Input Buffer     ${SERIAL_PORT}
#    Reset Output Buffer    ${SERIAL_PORT}

Close Serial Port
    Delete All Ports

SSH Open Connection And Log In
   SSHLibrary.Open Connection     ${PWR_SW_IP}    alias=PowerSW
   SSHLibrary.Login               ${PWR_USERID}

SSH Close All Connections
    SSHLibrary.Close All Connections

#Remote DUT Power Relay Board controller
Set DUT Power Relay
    [Documentation]    Drive the DUT's relay channel (${DUT_PWR_DCOUT}) to ${state} and
    ...    verify the new state owns the GPIO line. The gpioset command comes from
    ...    ${PWR_RELAY_GPIO}[${DUT_PWR_DCOUT}], so moving this rig to another relay
    ...    channel needs ONLY ${DUT_PWR_DCOUT} changed - there are no hardcoded
    ...    chip/line numbers in this keyword. libgpiod permits one owner per line;
    ...    starting another gpioset while the old `-m signal` process lives returns
    ...    EBUSY and silently prevents the power-cycle, so the previous holder is
    ...    pkilled first. Relay boxes are shared between rigs; each rig owns
    ...    its own DCOUT channel and must never drive another.
    [Arguments]    ${state}
    ${gpio_num}=    Set Variable    ${PWR_RELAY_GPIO}[${DUT_PWR_DCOUT}]
    ${prev_conn}=    SSHLibrary.Switch Connection    PowerSW
    TRY
        #Export is idempotent - the line usually stays exported between runs, and
        #re-exporting an exported line returns EBUSY, so only export when absent.
        #Direction is re-asserted every time: a relay reboot resets the line to an
        #input, and writing a value to an input silently does nothing.
        #
        #No background holder process here, unlike the old gpioset approach: a
        #sysfs value persists on its own, so there is nothing to pkill and nothing
        #that can die halfway through a run and quietly restore power.
        #
        #A live `gpioset -m signal` holder left over from the old implementation is
        #released FIRST, by pid. libgpiod allows one owner per line, so while such a
        #holder lives the sysfs export returns EBUSY and this keyword cannot drive
        #the channel at all. Matched on ps fields rather than `pkill -f`, because a
        #-f pattern also matches the shell running it and kills the session instead.
        #Measured 2026-09-19: killing a live holder returns the line to "unused" and
        #the export then succeeds.
        ${command}=    Set Variable
        ...    N=${gpio_num}; C=$((N/32)); L=$((N%32)); for P in $(ps -eo pid,args | awk -v c=$C -v l=$L '$2=="gpioset" && $5==c && $6 ~ ("^"l"=") {print $1}'); do kill $P; done; sleep 1; [ -d /sys/class/gpio/gpio$N ] || echo $N > /sys/class/gpio/export; sleep 0.2; echo out > /sys/class/gpio/gpio$N/direction; echo ${state} > /sys/class/gpio/gpio$N/value; cat /sys/class/gpio/gpio$N/value
        ${stdout}    ${stderr}    ${rc}=    SSHLibrary.Execute Command    ${command}
        ...    return_stdout=True    return_stderr=True    return_rc=True
        Should Be Equal As Integers    ${rc}    0
        ...    Failed to drive ${DUT_PWR_DCOUT} (gpio${gpio_num}): ${stderr}
        #Read back the line rather than trusting the exit status. This is the whole
        #point of the sysfs move: gpioset returned rc=0 on this box while the line
        #never changed, so only a read-back proves the relay actually switched.
        Should Be Equal As Strings    ${stdout.strip()}    ${state}
        ...    ${DUT_PWR_DCOUT} (gpio${gpio_num}) did not reach state ${state}; reads ${stdout.strip()}. ${stderr}
        Log    ${DUT_PWR_DCOUT} (gpio${gpio_num}) now reads ${stdout.strip()}    console=${DEBUG_LOG}
    FINALLY
        SSHLibrary.Switch Connection    ${prev_conn}
    END

DUT Device OFF
    [Documentation]    Device POWER OFF
    ${SWITCH_OFF}=    Get From Dictionary    ${SWITCH_STATE}    OFF
    Set DUT Power Relay    ${SWITCH_OFF}
    Sleep    1

DUT Device ON
    [Documentation]    Device POWER ON
    ${SWITCH_ON}=    Get From Dictionary    ${SWITCH_STATE}     ON
    Set DUT Power Relay    ${SWITCH_ON}
    Sleep    1

#Remote Power Relay Board controller
#Device ON
#    [Documentation]    Device POWER ON
#    SSHLibrary.Write    ./DOUT_CTRL.sh ON
#    #SSHLibrary.Write    gpioset gpiochip2 6=1\n
#    ${read_output}=     SSHLibrary.Read
#    Log to Console      ${read_output}
#    Sleep    0.5

#Remote Power Relay Board controller
#Device OFF
#    [Documentation]    Device POWER OFF
#    SSHLibrary.Write    ./DOUT_CTRL.sh OFF
#    #SSHLibrary.Write    gpioset gpiochip2 6=0\n
#    ${read_output}=     SSHLibrary.Read
#    sleep     0.25
#    Log to Console      ${read_output}
#    Sleep    0.5

#Use Serial Port
#    [Arguments]    ${port}
#    Log    Using serial port: ${port}


Initial Network Settings
    [Documentation]    Configure network settings based on tags
    [Arguments]    ${TEST TAGS}
    IF    'WiredNetConfig' in $TEST_TAGS
        Log    Configuring network settings for Ethernet test
        SerialLibrary.Write Data    connmanctl enable ethernet${\n}
        Sleep    1
        SerialLibrary.Write Data    connmanctl disable wifi${\n}
        Sleep    1
        ${output}=    SerialLibrary.Read All Data    UTF-8
        Log    Network configuration output: ${output}
        Get Online Status

    ELSE IF    'WIFIConcurrentConfig' in $TEST_TAGS
        Log    Configuring Wi-Fi test with Ethernet disabled
        SerialLibrary.Write Data    connmanctl disable ethernet${\n}
        Sleep    1
        SerialLibrary.Write Data    connmanctl enable wifi${\n}
        Sleep    1
        ${output}=    SerialLibrary.Read All Data    UTF-8
        Log    Wi-Fi-only network configuration output: ${output}
        Ethernet Connection Should Be Disabled

    ELSE IF    'WIFIOnlyConfig' in $TEST_TAGS
        Log    Configuring Wi-Fi-only client test with Ethernet disabled
        SerialLibrary.Write Data    connmanctl disable ethernet${\n}
        Sleep    1
        SerialLibrary.Write Data    connmanctl enable wifi${\n}
        Sleep    1
        ${output}=    SerialLibrary.Read All Data    UTF-8
        Log    Wi-Fi-only network configuration output: ${output}
        Ethernet Connection Should Be Disabled

    ELSE IF    'WIFIConfig' in $TEST_TAGS
        Log    Configuring network settings with Ethernet and Wi-Fi enabled
        SerialLibrary.Write Data    connmanctl enable ethernet${\n}
        Sleep    3
        SerialLibrary.Write Data    connmanctl enable wifi${\n}
        Sleep    1
        ${output}=    SerialLibrary.Read All Data    UTF-8
        Log    Network configuration output: ${output}
        Ethernet Connection Should Be Enabled
    
    ELSE IF    'NoNetConfig' in $TEST_TAGS
        Log    Configuring network settings NC

    ELSE
        #Default for a test that did not declare what it needs: bring the wired
        #link back and leave the radio alone.
        #Ethernet still has to be restored here because the Wi-Fi branches above
        #disable it and nothing else turns it back on, so a later download would
        #find the DUT offline.
        #The Wi-Fi restart that used to sit here did not: it ran before all 34
        #untagged tests, including CAN bus and GPIO ones that never touch the
        #network. The cost was not the two seconds - bouncing the radio makes the
        #driver write "wlan: SCAN COMPLETED" onto the shared serial line whenever
        #it finishes, and that lands in the middle of whatever the next test is
        #reading. Tests that genuinely need no network should carry NoNetConfig
        #and skip this branch entirely.
        SerialLibrary.Write Data    ifconfig ${ETH_INF}${SPACE}up${\n}
        SerialLibrary.Write Data    connmanctl restart ethernet${\n}
        Sleep    1
        ${output}=    SerialLibrary.Read All Data    UTF-8
        Log    Network configuration output: ${output}
        Get Online Status

    END

Get Online Status
    [Documentation]    Get the online status of the device
    FOR    ${counter}    IN RANGE    1    11
        SerialLibrary.Write Data    ifconfig -a | grep -iE "eth[0-9]|wlan[0-9]|mlan[0-9]" -A 3${\n}
        Sleep    3
        ${ifup_log}=    SerialLibrary.Read All Data    UTF-8
        Log    Network status: ${ifup_log}    console=${DEBUG_LOG}
        ${on_status}=   Run Keyword And Return Status    Should Match Regexp    ${ifup_log}    inet 10.88.\\w+.\\w+
        IF    ${on_status} == ${True}
            #Log    Device is online
            Exit For Loop
        END
    END
    Should Be True    ${on_status}    Device is offline

Read Serial Text
    [Documentation]    Read serial output with ANSI/terminal control sequences removed.
    ...                An interactive console session on the DUT can leave readline's
    ...                bracketed-paste mode and colorized command output enabled, which
    ...                injects escape codes mid-value (e.g. "inet <ESC>[35m10.88.94.190")
    ...                and silently breaks regexp and substring assertions.
    ${raw}=    SerialLibrary.Read All Data    UTF-8
    ${clean}=    Sanitize Serial Text    ${raw}
    RETURN    ${clean}

Sanitize Serial Text
    [Documentation]    Remove terminal protocol sequences while preserving boot,
    ...                login and shell text. systemd/agetty emits CSI, OSC and DCS
    ...                records; matching only color CSI leaves metadata in the
    ...                stream and can hide a valid login prompt.
    [Arguments]    ${raw}
    ${clean}=    Evaluate
    ...    re.sub(r'\\x1b\\].*?(?:\\x07|\\x1b\\\\)', '', $raw, flags=re.DOTALL)
    ...    modules=re
    ${clean}=    Evaluate
    ...    re.sub(r'\\x1b[P^_].*?\\x1b\\\\', '', $clean, flags=re.DOTALL)
    ...    modules=re
    ${clean}=    Evaluate
    ...    re.sub(r'\\x1b\\[[0-?]*[ -/]*[@-~]', '', $clean)
    ...    modules=re
    ${clean}=    Evaluate
    ...    re.sub(r'[\\x00-\\x08\\x0b-\\x1a\\x1c-\\x1f\\x7f]', '', $clean)
    ...    modules=re
    RETURN    ${clean}

Classify Boot Console State
    [Documentation]    Return the most recent console phase: SHELL, LOGIN,
    ...                PASSWORD, UBOOT, LINUX or WAIT. Last occurrence matters:
    ...                a warm reboot buffer legitimately contains old Linux output
    ...                followed by a newer U-Boot prompt.
    [Arguments]    ${text}
    ${clean}=    Sanitize Serial Text    ${text}
    ${shell_pos}=       Evaluate    $clean.rfind($TERMINATOR)
    ${login_pos}=       Evaluate    $clean.rfind($LOGIN_PROMPT)
    ${password_pos}=    Evaluate    $clean.rfind('Password:')
    ${uboot_pos}=       Evaluate
    ...    max($clean.rfind('U-Boot'), $clean.rfind('Hit any key to stop autoboot'), $clean.rfind('\\n=> '))
    ${linux_pos}=       Evaluate
    ...    max($clean.lower().rfind('linux version'), $clean.lower().rfind('starting kernel'), $clean.lower().rfind('welcome to'))
    ${positions}=    Create Dictionary
    ...    SHELL=${shell_pos}    LOGIN=${login_pos}    PASSWORD=${password_pos}
    ...    UBOOT=${uboot_pos}    LINUX=${linux_pos}
    ${latest}=    Evaluate    max($positions, key=$positions.get)
    ${latest_pos}=    Get From Dictionary    ${positions}    ${latest}
    IF    ${latest_pos} >= 0
        RETURN    ${latest}
    END
    RETURN    WAIT

Boot Console May Be Probed
    [Documentation]    Permit active serial probing only after Linux output is
    ...                visible. WAIT and UBOOT are intentionally never touched:
    ...                a key during U-Boot's countdown stops autoboot.
    [Arguments]    ${state}    ${elapsed}    ${safe_delay}
    ${allowed}=    Evaluate    '${state}' == 'LINUX'
    RETURN    ${allowed}

Uboot Prompt May Be Resumed
    [Documentation]    Return true only for the actual U-Boot command prompt,
    ...                never for the autoboot countdown. Some warm reboots with a
    ...                default/bad-CRC environment stop at this prompt; issuing boot
    ...                there is safe and restores the intended normal-boot flow.
    [Arguments]    ${text}
    ${clean}=    Sanitize Serial Text    ${text}
    ${ready}=    Evaluate    bool(re.search(r'(?:^|\\n)=>\\s*$', $clean, flags=re.IGNORECASE))    modules=re
    RETURN    ${ready}

Probe DUT Root Shell
    [Documentation]    Prove Linux UID 0 executes the command. U-Boot also supports
    ...                echo and semicolon syntax, so a generic completion marker can
    ...                falsely classify the U-Boot prompt as a Linux root shell.
    [Arguments]    ${timeout}=10
    ${ok}=    Run Keyword And Return Status    DUT Root Shell Probe Must Pass    ${timeout}
    RETURN    ${ok}

DUT Root Shell Probe Must Pass
    [Arguments]    ${timeout}=10
    ${marker}=    Evaluate    'ROOT_PROBE_' + uuid.uuid4().hex    modules=uuid
    #Deliberately free of quotes. This keyword is called at exactly the moments
    #the console is least reliable - straight after a boot, a login, a reboot or
    #a resume - and that is when the tty drops leading bytes: measured on
    #2026-08-26, "echo BASE_$((6*7))" arrived at the DUT as "cho BASE_$((6*7))".
    #The previous form spent six double-quotes to print ROOT_UID=<0>, so a single
    #dropped quote left the shell at ${PS2_PROMPT} and wedged the whole run. A
    #dropped byte here still fails the probe, but it fails a command the shell has
    #already finished with, and the next attempt starts from a clean prompt.
    ${log}    ${rc}=    Run Serial Command And Wait
    ...    uid=$(id -u 2>/dev/null); echo ROOT_UID_is_$uid; test $uid = 0
    ...    ${marker}    ${timeout}
    Validate Root Shell Probe    ${log}    ${rc}

Validate Root Shell Probe
    [Arguments]    ${log}    ${rc}
    ${valid}=    Evaluate    str($rc) == '0' and 'ROOT_UID_is_0' in $log
    Should Be True    ${valid}
    ...    Console is not a verified Linux root shell (exit ${rc}). Output: ${log}

Strip Kernel Messages
    [Documentation]    Remove kernel printk lines - "[ 8153.062899] ..." - from serial
    ...                output, leaving only what the command itself wrote.
    ...                Change Console Log Level deliberately raises the console loglevel
    ...                to 7, so the kernel shares the serial line with the program under
    ...                test. Assertions that scan for words like "error" must not read
    ...                that second channel: stopping a decoder mid-ioctl makes the VPU
    ...                driver log "error=-512" (-ERESTARTSYS, i.e. "interrupted by a
    ...                signal"), which is normal teardown, not a decode failure.
    [Arguments]    ${text}
    #Not anchored to line start: on a shared serial line a printk can land part way
    #through whatever the program was writing at the time.
    ${clean}=    Remove String Using Regexp    ${text}    \\[\\s*\\d+\\.\\d+\\][^\\n]*
    RETURN    ${clean}

Read Serial Until Regexp
    [Documentation]    Poll the serial port until ${pattern} matches the accumulated
    ...                output, or ${timeout} seconds elapse. Returns everything read.
    ...                Prefer this over SerialLibrary's Read Until whenever the command
    ...                being waited on has an unpredictable duration (a large wget, a
    ...                benchmark). Read Until is bound to the port's fixed timeout and
    ...                stops at the first literal match, so a late reply is left sitting
    ...                in the buffer and gets mis-read as the *next* command's output -
    ...                the desync drifts forward and the failure surfaces in a later
    ...                test rather than the one that caused it.
    ...
    ...                How often this reads is a correctness constraint, not a tuning
    ...                knob. The kernel's tty input buffer holds 4096 bytes; at 115200
    ...                baud the DUT fills it in 0.36 s, and whatever is still unread when
    ...                it overflows is dropped by the driver, not queued. Sleeping a fixed
    ...                second between reads - as this did until 2026-08-16 - therefore
    ...                lost data from every command that printed more than about 4 kB.
    ...                The loss landed at the *end* of the output, taking the exit-status
    ...                marker with it, so the symptom was a timeout on a command that had
    ...                actually completed: it read as a slow DUT rather than a truncated
    ...                read, which is why it went unnoticed.
    ...                So the loop does not sleep while data is arriving. It drains at
    ...                full speed for as long as the DUT keeps talking and only waits when
    ...                the line has gone quiet, which keeps the buffer well clear of the
    ...                limit no matter how much a command prints.
    ...
    ...                The match is done with Evaluate rather than Should Match Regexp
    ...                for the same reason. A failing Should Match Regexp logs the string
    ...                it was given, so testing a growing buffer once per pass wrote the
    ...                whole buffer to the log on every pass - quadratic log output, and
    ...                slow enough on a large reply that the tty overflowed while Robot
    ...                was still writing about the previous read.
    [Arguments]    ${pattern}    ${timeout}=120    ${poll}=0.2
    ${buffer}=    Set Variable    ${EMPTY}
    ${deadline}=    Evaluate    time.time() + float(${timeout})    modules=time
    WHILE    True    limit=NONE
        #Checked every pass, including the busy ones, so a permanently chatty
        #console cannot hold the loop open past its timeout.
        ${now}=    Evaluate    time.time()    modules=time
        IF    ${now} >= ${deadline}    BREAK
        ${chunk}=    Read Serial Text
        IF    $chunk
            ${buffer}=    Set Variable    ${buffer}${chunk}
            ${found}=    Evaluate    bool(re.search($pattern, $buffer))    modules=re
            IF    ${found}    BREAK
        ELSE
            Sleep    ${poll}
        END
    END
    RETURN    ${buffer}

Wait For Serial Quiet
    [Documentation]    Wait until the DUT stops writing to the console.
    ...                Several tests used to sleep a fixed number of seconds after
    ...                touching a radio or an interface, to let the driver finish
    ...                whatever it was doing. That wait is real - connman and the
    ...                Wi-Fi driver keep printing scan and link messages onto the
    ...                shared serial line for a while - but its length is not
    ...                knowable in advance, and a sleep that guesses short leaves
    ...                the tail of that output in the buffer, where the next test
    ...                reads it as its own.
    ...                This watches instead of guessing: it returns once nothing
    ...                new has arrived for ${quiet} seconds, and gives up after
    ...                ${timeout} so a permanently chatty console cannot stall the
    ...                run. On a settled DUT it costs ${quiet} seconds; on a busy
    ...                one it waits as long as it genuinely needs to.
    [Arguments]    ${quiet}=2    ${timeout}=20
    ${poll}=    Set Variable    ${0.3}
    ${needed}=    Evaluate    max(1, int(${quiet} / ${poll}))
    ${iterations}=    Evaluate    max(1, int(${timeout} / ${poll}))
    ${silent}=    Set Variable    ${0}
    FOR    ${i}    IN RANGE    ${iterations}
        ${chunk}=    Read Serial Text
        IF    $chunk.strip()
            ${silent}=    Set Variable    ${0}
        ELSE
            ${silent}=    Evaluate    ${silent} + 1
        END
        Exit For Loop If    ${silent} >= ${needed}
        Sleep    ${poll}
    END

Run Serial Command And Wait
    [Documentation]    Send a command and wait for the shell's own exit status.
    ...                Returns everything the command printed. Use this wherever
    ...                a command's duration is not knowable in advance: the wait
    ...                ends when the shell says it is done, so the command is
    ...                never cut short and never waited on longer than it took.
    ...
    ...                When the marker does not arrive this raises, but never
    ...                before putting the console back at a prompt. Whatever went
    ...                wrong - an unclosed quote, a command still running, a pager
    ...                waiting on a key - belongs to the test that caused it. Left
    ...                in place it is inherited by every later test, which then
    ...                fails on empty output for reasons that have nothing to do
    ...                with what they were testing. See Clear Serial Console.
    [Arguments]    ${command}    ${marker}    ${timeout}=60
    Reset Input Buffer    ${SERIAL_PORT}
    #The marker is deliberately free of quotes and of < >: unquoted redirection
    #characters would make the shell create files, and a quote that loses a byte
    #in transit leaves the shell at ${PS2_PROMPT}. Underscores survive both.
    SerialLibrary.Write Data    ${command}; echo ${marker}_rc_$?_end${\n}
    ${log}=    Read Serial Until Regexp    ${marker}_rc_\\d+_end    ${timeout}
    ${rc}=    Get Regexp Matches    ${log}    ${marker}_rc_(\\d+)_end    1
    IF    not ${rc}
        ${state}=    Clear Serial Console
        Fail    '${command}' did not finish within ${timeout}s (console recovered: ${state}). Console showed: ${log}
    ELSE
        #In ELSE, not after END: in a teardown Robot carries on past a Fail, and the
        #RETURN then died on the empty ${rc} - "List '${rc}' has no item in index -1"
        #replaced the real message (the WoL recovery probe, 2026-10-01).
        RETURN    ${log}    ${rc}[-1]
    END

Clear Serial Console
    [Documentation]    Put the console back at a usable prompt and report what it
    ...                took. Returns SHELL, LOGIN or DEAD.
    ...
    ...                Ctrl-C first, and it is not optional. Measured on the bench
    ...                2026-08-26: with the shell parked at ${PS2_PROMPT}, sending
    ...                a newline returns "> ", sending "root" returns "> ", and
    ...                sending another newline returns "> " - the login path this
    ...                keyword replaces could not escape it at all, which is how a
    ...                single wedged command turned into nine failed tests. One
    ...                Ctrl-C returns "^C root@edm-g-imx8mp:~#" immediately.
    ...
    ...                Cheap enough to call before anything that matters: two
    ...                writes and about a second when the console is already fine.
    ...
    ...                Never call this while U-Boot is counting down to autoboot:
    ...                like any other keypress, Ctrl-C stops it. Every caller runs
    ...                either after Linux has been confirmed or after a boot wait
    ...                has already completed.
    #Look before clearing, so the log says what was wrong rather than only that
    #something was. A run that needed this is worth noticing: it means a test left
    #the console mid-command, and the test that did it is the one to fix.
    ${before}=    Read Serial Text
    ${wedged}=    Run Keyword And Return Status
    ...    Should Match Regexp    ${before}    (?m)^\\s*>\\s*$
    IF    ${wedged}
        Log    Console was at a continuation prompt (${PS2_PROMPT}); a previous command reached the DUT incomplete
        ...    level=WARN    console=${DEBUG_LOG}
    END
    SerialLibrary.Write Data    ${CTRL_C}
    Sleep    0.3
    #A second one: the first aborts a running foreground job, and only once that
    #is gone does the shell act on the next. Two also covers a pager.
    SerialLibrary.Write Data    ${CTRL_C}
    Sleep    0.3
    Reset Input Buffer     ${SERIAL_PORT}
    Reset Output Buffer    ${SERIAL_PORT}
    SerialLibrary.Write Data    ${\n}
    Sleep    1
    ${console}=    Read Serial Text
    ${at_shell}=    Run Keyword And Return Status    Should Contain    ${console}    ${TERMINATOR}
    Return From Keyword If    ${at_shell}    SHELL
    ${at_login}=    Run Keyword And Return Status
    ...    Should Match Regexp    ${console}    (?:login:|Password:)
    Return From Keyword If    ${at_login}    LOGIN

    #A board sitting at the U-Boot prompt is not dead - it simply never autobooted,
    #and the usual reason is a keypress during the countdown. This keyword's own
    #Ctrl-C is one such keypress, which makes DEAD here self-perpetuating: the
    #caller escalates to a power cycle, the next Clear Serial Console fires Ctrl-C
    #into the fresh countdown, and the board is parked at "=>" again. Observed
    #2026-09-17: 13 consecutive tests failed with "no usable root shell" while the
    #board sat at "=>" the entire time, and it took a manual `boot` to recover.
    #Resuming the boot is safe - Uboot Prompt May Be Resumed matches only the real
    #command prompt, never the countdown.
    ${at_uboot}=    Uboot Prompt May Be Resumed    ${console}
    IF    ${at_uboot}
        Log    Console is at the U-Boot prompt; issuing boot to resume the normal boot flow
        ...    level=WARN    console=${DEBUG_LOG}
        SerialLibrary.Write Data    boot${\n}
        ${booted}=    Run Keyword And Return Status    Booting time record and wait for login
        IF    ${booted}
            ${console}=    Read Serial Text
            ${now_shell}=    Run Keyword And Return Status
            ...    Should Contain    ${console}    ${TERMINATOR}
            Return From Keyword If    ${now_shell}    SHELL
            RETURN    LOGIN
        END
    END
    RETURN    DEAD

Ensure Serial Root Shell
    [Documentation]    Guarantee the DUT serial console is at a logged-in root shell.
    ...                TS01 flashes the image and several later tests reboot or
    ...                suspend the DUT; each drops the console back to
    ...                ${LOGIN_PROMPT}, which also times out after 60s. A test that
    ...                types into a login prompt loses its first command and fails
    ...                for the wrong reason, so every test's setup calls this first.
    ...                The image logs root in with no password ("Type 'root' to
    ...                login ... no password will be asked").
    ...                Before the image is flashed (TS00 download, TS01 flash) there
    ...                is no shell to expect, so it returns silently and does not warn.
    ...
    ...                Recovery escalates, and each step is only reached because the
    ...                cheaper one below it did not work: clear the console, log in,
    ...                then power-cycle the board. The point is that a test which
    ...                leaves the DUT unusable costs one test, not the rest of the
    ...                run - before 2026-08-26 this returned after a warning, so the
    ...                next test ran against a dead console, failed on empty output,
    ...                left it dead, and so on to the end of the suite.
    Return From Keyword If    not ${DUT_FLASHED}
    #${DUT_OFFLINE} is a memo from the previous test, not a verdict. Re-probe: a
    #board that was unreachable ten minutes ago may well be back, and skipping the
    #whole tail of a run on stale information loses exactly the coverage the run
    #exists to provide.
    ${state}=    Clear Serial Console
    IF    '${state}' == 'SHELL'
        Set Suite Variable    ${DUT_OFFLINE}    ${False}
        RETURN
    END

    IF    '${state}' == 'LOGIN'
        ${ok}=    Log In Over Serial
        IF    ${ok}
            Set Suite Variable    ${DUT_OFFLINE}    ${False}
            RETURN
        END
    END

    Log    No root shell after clearing the console (state ${state}); power-cycling the DUT once
    ...    level=WARN    console=${DEBUG_LOG}
    Run Keyword And Ignore Error    Cold Boot DUT
    ${state}=    Clear Serial Console
    IF    '${state}' == 'LOGIN'
        Log In Over Serial
    END
    ${online}=    Probe DUT Root Shell    15
    Set Suite Variable    ${DUT_OFFLINE}    ${{not $online}}
    Should Be True    ${online}
    ...    DUT has no usable root shell after clearing the console and one power cycle

Log In Over Serial
    [Documentation]    Answer a login prompt and confirm a root shell came back.
    ...                The image asks for no password ("Type 'root' to login with
    ...                superuser privileges"), so a 'Password:' prompt means an
    ...                earlier stray line was eaten as the username - a blank line
    ...                clears it before ${LOGIN_ACC} is offered.
    FOR    ${attempt}    IN RANGE    1    4
        ${console}=    Read Serial Text
        ${at_pw}=    Run Keyword And Return Status    Should Contain    ${console}    Password:
        IF    ${at_pw}
            SerialLibrary.Write Data    ${\n}
            Sleep    1
            Read Serial Text
        END
        SerialLibrary.Write Data    ${LOGIN_ACC}${\n}
        Sleep    2
        ${console}=    Read Serial Text
        ${at_shell}=    Run Keyword And Return Status    Should Contain    ${console}    ${TERMINATOR}
        IF    ${at_shell}
            #agetty has just handed the line to the shell and drops bytes written
            #into that handover - measured 2026-08-26, "echo" arrived as "cho".
            #One throwaway line absorbs the loss so the caller's first real command
            #is not the one that gets truncated.
            Settle Serial Console
            RETURN    ${True}
        END
        SerialLibrary.Write Data    ${\n}
        Sleep    1
    END
    RETURN    ${False}

Settle Serial Console
    [Documentation]    Absorb the bytes a freshly attached tty drops. Sacrifices one
    ...                harmless command so the next real one arrives whole.
    SerialLibrary.Write Data    ${\n}
    Sleep    0.5
    SerialLibrary.Write Data    ${\n}
    Sleep    0.5
    Reset Input Buffer    ${SERIAL_PORT}

Ensure Wifi Interface Detected
    [Documentation]    Detect the DUT's physical Wi-Fi radio (wlan0 or mlan0) once,
    ...                after the image is flashed and the console is logged in, and
    ...                cache it in ${WIFI_INF}. This used to run in Suite Setup -
    ...                before the image was even downloaded - which required a
    ...                healthy, logged-in DUT the run had not produced yet. Now it is
    ...                called from Boot Freshly Flashed Image. Cheap to call again:
    ...                it returns immediately once detection has succeeded.
    Return From Keyword If    ${WIFI_INF_DETECTED}
    Ensure Serial Root Shell
    ${iw_log}=    Set Variable    ${EMPTY}
    FOR    ${attempt}    IN RANGE    1    4
        Reset Input Buffer    ${SERIAL_PORT}
        SerialLibrary.Write Data    iw dev | awk '$1=="Interface"{print $2}'${\n}
        Sleep    2
        ${iw_log}=    Read Serial Text
        ${seen}=    Run Keyword And Return Status
        ...    Should Match Regexp    ${iw_log}    \\b(?:wlan|mlan)\\d+\\b
        Exit For Loop If    ${seen}
        Ensure Serial Root Shell
    END
    Log    Wi-Fi interface detection output: ${iw_log}    console=${DEBUG_LOG}
    ${wifi_inf_matches}=    Get Regexp Matches    ${iw_log}    \\b(?:wlan|mlan)\\d+\\b
    Should Not Be Empty    ${wifi_inf_matches}    Unable to detect Wi-Fi interface via 'iw dev'
    Length Should Be    ${wifi_inf_matches}    1    Expected exactly one Wi-Fi radio on DUT
    ${detected_inf}=    Get From List    ${wifi_inf_matches}    0
    Set Suite Variable    ${WIFI_INF}    ${detected_inf}
    Set Suite Variable    ${WIFI_INF_DETECTED}    ${True}
    Log    Detected Wi-Fi interface: ${WIFI_INF}    console=${DEBUG_LOG}

Detect Wifi Interface
    [Documentation]    Backwards-compatible alias. Detection is now lazy and runs
    ...                after the DUT is flashed - see Ensure Wifi Interface Detected.
    Ensure Wifi Interface Detected

Change Console Log Level
    [Documentation]    Change the console log level to 7 for newer kernels 6.6
    SerialLibrary.Write Data    echo "7 4 1 7" > /proc/sys/kernel/printk${\n}
    Sleep    0.5
    SerialLibrary.Write Data    cat /proc/sys/kernel/printk${\n}
    Sleep    1
    ${log_lv_dump$}=    SerialLibrary.Read All Data    UTF-8
    Log    ${log_lv_dump$}    console=${DEBUG_LOG}

Abort Previous Operations
    [Documentation]    Leave nothing of the previous test running on the console.
    ...                Now shares Clear Serial Console with the rest of the suite,
    ...                so there is one definition of "put the console back" and a
    ...                fix to it reaches every caller. It also reports what it
    ...                found, which the old version discarded.
    ${state}=    Clear Serial Console
    Log    Console state before this test: ${state}    console=${DEBUG_LOG}

# Compress With Python
# Compresses the specified file using gzip, encodes the compressed data in base64,
# and generates an HTML download link for the compressed file.
#
# Arguments:
#   ${file_path}    Path to the file to be compressed.
#   ${description}  (Optional) Description to display in the download link. Defaults to "Log File".
#
# The resulting HTML link allows users to download the compressed file directly from the log.
# Compresses a file using gzip and encodes it in base64, then logs a download link in HTML format.
Compress Log With Python
    [Arguments]    ${file_path}     ${description}=Log File

    ${compressed_data}=    Evaluate
    ...    __import__('base64').b64encode(__import__('gzip').compress(open(r'''${file_path}''', 'rb').read())).decode('utf-8')

    ${download_link}=    Set Variable
    ...    <a href="data:application/gzip;base64,${compressed_data}" download="compressed_log.gz">📁 Download ${description}</a>

    Log    ${download_link}    HTML

Require Output Line
    [Documentation]    Pull one line out of a command's output, failing with what was
    ...                actually there when the output is too short to hold it.
    ...                `Get From List` on a short list raises "list index out of
    ...                range", which reads like a script bug and hides the real
    ...                condition - the command produced nothing to measure.
    [Arguments]    ${lines}    ${index}    ${what}
    ${count}=     Get Length    ${lines}
    ${needed}=    Evaluate    abs(int(${index})) if int(${index}) < 0 else int(${index}) + 1
    IF    ${count} < ${needed}
        Fail    No ${what} was produced: the command returned only ${count} line(s), too few to contain the result. Nothing was measured - this is not a low reading.
    END
    ${line}=    Get From List    ${lines}    ${index}
    RETURN    ${line}

Require Parsed Value
    [Documentation]    Return the first regexp match, or fail saying the value was
    ...                absent rather than letting `${matches}[0]` raise "has no item
    ...                in index 0". An empty match list means the measurement
    ...                produced no figure at all, which is a different fault from a
    ...                figure below target and needs a different investigation.
    ...
    ...                Added 2026-09-26. TS08 BLE spent this whole session being
    ...                misdiagnosed behind "IndexError: list index out of range" -
    ...                the real cause was that btmon captured no ACL Data RX packets,
    ...                which the message never hinted at. The Wi-Fi iperf cases carry
    ...                the identical pattern and failed the same opaque way on
    ...                edm-g-8mm in build #62.
    [Arguments]    ${matches}    ${what}    ${line}=${EMPTY}
    ${count}=    Get Length    ${matches}
    IF    ${count} == 0
        Fail    No ${what} was reported - the line carried no value, so nothing was measured (this is not a low reading). Line was: ${line}
    END
    RETURN    ${matches}[0]
