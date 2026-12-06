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
#Default test image source, used for direct/manual runs (Jenkins CI overrides
#this via -v JENKINS_WEB_PATH:... per build, so this only matters outside CI).
#Set 2026-09-03 to the latest available pico-imx8mm-pi-mipi5 build at the time:
#yocto-whinlatter_6.18.y-nightly build 140 (image built 2026-08-28). The
#previous default here (via OS_Image_Download_Via_SCP.robot) pointed at
#edm-g-8mm's image path entirely - copied from that project and never valid
#for this board. Overrides that file's own default since this resource is
#loaded after it.
${JENKINS_WEB_PATH}    view/ubuntu-debian/job/debian-12_v25.06_6.6.y/12/artifact/pico-imx8mm/

# command share variables between DUT and Test PC
#Required test parameters in DUT
#Corrected 2026-09-03: was "root@edm-g-imx8mm:~#" (copied from the edm-g-8mm
#project). This board's real Yocto MACHINE name is pico-imx8mm, confirmed
#against actual build artifacts (imx-image-full-pico-imx8mm.rootfs...) on the
#image archive server - not yet confirmed against a live boot log, since that
#needs TS01 to succeed first.
${TERMINATOR}            root@pico-imx8mm:~#
#This rig's DUT console adapter is a Silicon Labs CP2105 Dual UART Bridge
#(10c4:ea70, serial 012921EF) - a single chip exposing two tty interfaces
#(ttyUSB0=if00, ttyUSB1=if01), not two separate adapters, so a plain
#per-adapter serial match isn't enough to tell them apart. edm-g-8mp hit
#a related class of bug when a second adapter's enumeration order swapped
#across a host reboot. /dev/ttyDUT1 is a udev SYMLINK
#(/etc/udev/rules.d/98-dut-console.rules) keyed to this adapter's serial
#number AND USB interface number (ENV{ID_USB_INTERFACE_NUM}=="00", i.e.
#if00/ttyUSB0), so it stays correct regardless of which raw ttyUSBn
#number that interface lands on. The raw ttyUSB0 device node is untouched
#by this rule and still works as before.
${SERIAL_PORT}           /dev/ttyDUT1
#DUT kernel console tty, checked by Console_Check. Centralised 2026-08-18.
${console_ttymxcid}      ttymxc1
#Debian 12/NXP-SDK uses systemd predictable interface names: the FEC ethernet
#enumerates as end0, not eth0 (confirmed live 2026-09-06 - "fec ...ethernet end0:
#Link is Up" and NetworkManager's "Wired connection 1" is on end0). WiFi is still
#wlan0.
${ETH_INF}               end0
#Filled at runtime by Ensure Eth Interface Detected (end0 on Debian 12,
#eth0 on Debian 13, etc.). The value above is only the pre-detection default.
${ETH_INF_DETECTED}    ${False}
#DUT Bluetooth HCI interface, used by the BT up/down, MAC and reliability tests.
#Centralised 2026-08-18 (was defined twice: Bluetooth_Inf_Up_Down + Mac_Id_Check).
${BT_INF}                hci0
${LOGIN_PROMPT}          pico-imx8mm login:
${LOGIN_ACC}             root

#Debian login. This image (Debian 12, NXP SDK 2506) is unlike the Yocto one:
#the serial console autologs in as the unprivileged user ${Debian_ACC}
#(${Debian_TERMINATOR}), not root, and sudo needs a password. The rest of the
#suite expects a root shell (${TERMINATOR} = root@pico-imx8mm:~#), so after
#login we escalate once with `sudo -i` (see Escalate To Root Over Serial).
#Confirmed live 2026-09-06: hostname is still pico-imx8mm, so ${LOGIN_PROMPT}
#above is unchanged; only the account/escalation differ.
${Debian_ACC}            debian
${Debian_PW}             CHANGE_ME_DEBIAN_PASSWORD
${Debian_TERMINATOR}     debian@pico-imx8mm:~$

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

#your test pc
${CONSOLE_ETH_INF}    enp3s0
#Host Wi-Fi NIC used as the client against the DUT's AP (driven by nmcli, by
#ifname). Set empty to auto-pick the single managed radio. Centralised 2026-08-18
#from Wifi_Connection_test.
${HOST_WIFI_INTERFACE}    wlp4s0
${HOST_WIFI_TIMEOUT}    45
#Static address for the host on the DUT's AP subnet, used instead of DHCP.
#Migrated connman tether -> nmcli hotspot 2026-09-06: NM's hotspot serves the
#10.42.0.0/24 subnet (gateway ${WIFI_TETHER_SERVIP}=10.42.0.1 in
#Wifi_Connection_test.robot), so the host takes a static 10.42.0.x address in it.
#Historically (connman) a static address was needed because connman's tethering
#DHCP server's final ACK never reached the host; keeping the static approach with
#nmcli too sidesteps any DHCP-timing flakiness and keeps the host-side WiFi AP
#connection method identical across all three rigs.
${HOST_WIFI_STATIC_IP}    10.42.0.51/24

#remote iperf server ip
${IPERF_SERV}    10.88.92.193

#Shared iperf3 parameters - identical in the wired and Wi-Fi iperf suites, so kept
#here once (centralised 2026-08-18). The per-link pass/fail rate specs stay in
#Eth_Iperf_test / Wifi_Iperf_test - those are not shared.
${P_STREAMS}       4
${TEST_SECONDS}    10
${CRITERION_UNIT}    Mbits/sec

#The test host itself, as the DUT sees it - the far end of ${CONSOLE_ETH_INF}.
#Same machine as ${IPERF_SERV}; named separately because the DUT uses it for two
#different jobs, and a lab that splits them across two boxes should not have to
#hunt for which of the two a given test meant.
#Corrected 2026-09-03: this file was copied from the edm-g-8mm project and still
#had that rig's own host IP (10.88.92.118) here. This rig's real address is
#10.88.92.193 - confirmed against this host's own SSH address.
${CON_HOSTPC_IP}    10.88.92.193


#TestHost BT device MAC address
#Corrected 2026-09-03: was 9C:C7:D3:39:11:B6, copied from edm-g-8mm's config -
#BT MAC is burned into each chip, so that was never this host's real address.
#Confirmed via `hciconfig -a` / `bluetoothctl list` on this host (Realtek
#adapter). This fixed TS08 Bluetooth L2Ping (HostBluetoothError: adapter did
#not return after USB recovery) and very likely TS08 BLE Throughput 1M PHY
#(IndexError on ${ble_result[0]}), both seen failing in the first full-suite
#run with the old address.
${HOST_BT_MAC}    9C:C7:D3:38:76:E8

#Power relay IP for DUT - Device ON/OFF control
#This rig has its own relay board and channel, separate from edm-g-8mm/8mp's
#board at 10.88.88.117 - confirmed 2026-09-03. Uses DOUT1 (chip5 line13).
${PWR_SW_IP}    10.88.91.212
${PWR_USERID}    root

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

#Test Images
#These two are placeholder defaults only - Flash_Image.robot overwrites both
#via Find Image Files Bz2 Bmap + Set Global Variable before use, based on
#whatever is actually downloaded into ${IMAGES_DIR}. Left as inherited from
#edm-g-8mm's config; harmless since they're never read as-is, but don't take
#the filenames below as this board's real image name.
${TEST_IMAGE_BMAP}        imx-image-full-edm-g-imx8mm.rootfs-20260717140210.wic.bmap
${TEST_IMAGE}             imx-image-full-edm-g-imx8mm.rootfs-20260717140210.wic.bz2

@{NXP_DEV_NAME}           Netchip Technology, Inc. Linux-USB File-backed Storage Gadget     
...    \NXP Semiconductors USB download gadget


#Power Relay GPIO Mapping
#NAME	PIN_NAME	GPIO_PIN_MAPPING
#DOUT1  GPIO_P250	chip5, line13
#DOUT2	GPIO_P252	chip5, line12
#DOUT3	GPIO_P240   chip4, line0
#DOUT4  GPIO_P248	chip1, line7
#DOUT5  GPIO_P242   chip1, line1

#Power Relay channels (same on every pico-imx7 relay box). Each value is the FULL
#persistent gpioset command for that DCOUT channel - `-m signal` makes gpioset hold
#the line until it is replaced (libgpiod allows one owner per line). Pin map:
#NAME	PIN_NAME	GPIO_PIN_MAPPING
#DOUT1  GPIO_P250	chip5, line13
#DOUT2	GPIO_P252	chip5, line12
#DOUT3	GPIO_P240   chip4, line0
#DOUT4  GPIO_P248	chip1, line7
#DOUT5  GPIO_P242   chip1, line1

#Sysfs GPIO numbers, NOT libgpiod chip/line pairs. Converted 2026-09-18 after the
#same fault was found on all three relay boxes (10.88.88.117 "IMX7D-PWR-Relay1",
#10.88.91.212 "IMX7D-PWR-Relay2", 10.88.88.137): `gpioset -m signal ... &` followed
#by pkill LEAKS the line request. The kernel still shows the line as
#'"gpioset" output [used]' with no gpioset process alive, after which gpioget
#returns "Device or resource busy" and every later write is silently ignored -
#`gpioset 5 12=0` returns rc=0 while the line never changes and the DUT never
#loses power. Surveyed 2026-09-18: .137 had DCOUT1/2 latched, .117 had DCOUT1/2/3
#latched (DCOUT3 is edm-imx6's own channel, so that rig's power recovery was dead),
#.212 had DCOUT1 latched.
#
#Writing sysfs directly does not LEAK: there is no holder process, the value
#persists on its own, and it can be read back. Verified on the pico-imx7 rig by
#console evidence - value=0 gives a silent console (board off), value=1 gives a
#full U-Boot -> "Normal Boot" -> login in ~28s, repeated back to back.
#
#IMPORTANT correction (2026-09-18, learned the hard way): sysfs is NOT a way out of
#an EXISTING leaked claim. While a line still shows '"gpioset" ... [used]',
#`echo <n> > /sys/class/gpio/export` fails with rc=1 (EBUSY) and this keyword cannot
#drive the channel at all - the DUT then cannot be power-cycled and, if it is dark,
#cannot be recovered remotely. Clearing the claim needs a reboot of the relay box
#(which drops every channel that box serves, so coordinate it).
#
#So: this change stops NEW leaks, it does not heal old ones. Any box whose channel
#is already latched must be rebooted once before this code can drive it. Latched at
#the time of the survey: .117 DCOUT1/2/3 and .212 DCOUT1.
#
#Number = chip base + line. All three boxes are the same i.MX7D hardware and report
#identical bases (chip0=0 chip1=32 chip2=64 chip3=96 chip4=128 chip5=160 chip6=192):
#  DCOUT1 GPIO-250  chip5 line13 -> 173
#  DCOUT2 GPIO-252  chip5 line12 -> 172
#  DCOUT3 GPIO-240  chip4 line0  -> 128
#  DCOUT4 GPIO-248  chip1 line7  -> 39
#  DCOUT5 GPIO-242  chip1 line1  -> 33
&{PWR_RELAY_GPIO}    DCOUT1=173
...    DCOUT2=172
...    DCOUT3=128
...    DCOUT4=39
...    DCOUT5=33

#This DUT's power-control channel - the ONLY knob to change to move this rig to a
#different relay channel (e.g. DCOUT3 -> DCOUT2). No need to touch the pin map above.
${DUT_PWR_DCOUT}    DCOUT1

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
    ...    pkilled first. The relay box (${PWR_SW_IP}) may be shared with other rigs;
    ...    each rig owns its own DCOUT channel.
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
        #that can leak the line request and wedge the channel.
        #
        #A live `gpioset -m signal` holder left over from the old implementation is
        #released FIRST, by pid. libgpiod allows one owner per line, so while such a
        #holder lives the sysfs export returns EBUSY and this keyword cannot drive
        #the channel at all - which is exactly what stopped every i.MX8 rig on
        #2026-09-19 (edm-g-8mm/8mp on .117, pico-imx8mm on .212). The holder is
        #matched on ps fields rather than `pkill -f`, because a -f pattern also
        #matches the very shell running it and kills the session instead.
        #
        #Measured 2026-09-19 on .117 and .212: killing a LIVE holder returns the
        #line to "unused" and the sysfs export then succeeds. Lines released this
        #way did not leak, so the earlier note that an existing claim can only be
        #cleared by rebooting the relay box does not hold for the live-holder case.
        #A genuinely orphaned claim - line still [used] with no process alive - was
        #never observed, so whether that needs a reboot remains untested.
        ${command}=    Set Variable
        ...    N=${gpio_num}; C=$((N/32)); L=$((N%32)); for P in $(ps -eo pid,args | awk -v c=$C -v l=$L '$2=="gpioset" && $5==c && $6 ~ ("^"l"=") {print $1}'); do kill $P; done; sleep 1; [ -d /sys/class/gpio/gpio$N ] || echo $N > /sys/class/gpio/export; sleep 0.2; echo out > /sys/class/gpio/gpio$N/direction; echo ${state} > /sys/class/gpio/gpio$N/value; cat /sys/class/gpio/gpio$N/value
        ${stdout}    ${stderr}    ${rc}=    SSHLibrary.Execute Command    ${command}
        ...    return_stdout=True    return_stderr=True    return_rc=True
        Should Be Equal As Integers    ${rc}    0
        ...    Failed to drive ${DUT_PWR_DCOUT} (gpio${gpio_num}): ${stderr}
        #Read the line back rather than trusting the exit status. This is the whole
        #point of the sysfs move: gpioset returned rc=0 on these boxes while the
        #line never changed, so only a read-back proves the relay actually switched.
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
    [Documentation]    Configure network settings based on tags.
    ...
    ...                Migrated from connmanctl to nmcli 2026-09-06: this Debian
    ...                12/NXP-SDK image has no connman - NetworkManager owns the
    ...                interfaces. Per the operating rule the console stays on the
    ...                ${Debian_ACC} user; only the interface changes (which need
    ...                root) go through a transient `sudo -S` (password ${Debian_PW}
    ...                on stdin), after which the shell is back to ${Debian_ACC}.
    ...                connman verbs map as: enable/disable ethernet -> nmcli device
    ...                connect/disconnect ${ETH_INF}; enable/disable wifi -> nmcli
    ...                radio wifi on/off; "restart ethernet" -> device connect
    ...                (NetworkManager already auto-connects ${ETH_INF} as "Wired
    ...                connection 1" on boot, so connect just re-activates it).
    [Arguments]    ${TEST TAGS}
    IF    'WiredNetConfig' in $TEST_TAGS
        Log    Configuring network settings for Ethernet test
        SerialLibrary.Write Data    echo ${Debian_PW} | sudo -S nmcli device connect ${ETH_INF}${\n}
        Sleep    2
        SerialLibrary.Write Data    echo ${Debian_PW} | sudo -S nmcli radio wifi off${\n}
        Sleep    1
        ${output}=    SerialLibrary.Read All Data    UTF-8
        Log    Network configuration output: ${output}
        Get Online Status

    ELSE IF    'WIFIConcurrentConfig' in $TEST_TAGS
        Log    Configuring Wi-Fi test with Ethernet disabled
        SerialLibrary.Write Data    echo ${Debian_PW} | sudo -S nmcli device disconnect ${ETH_INF}${\n}
        Sleep    2
        SerialLibrary.Write Data    echo ${Debian_PW} | sudo -S nmcli radio wifi on${\n}
        Sleep    1
        ${output}=    SerialLibrary.Read All Data    UTF-8
        Log    Wi-Fi-only network configuration output: ${output}
        Ethernet Connection Should Be Disabled

    ELSE IF    'WIFIOnlyConfig' in $TEST_TAGS
        Log    Configuring Wi-Fi-only client test with Ethernet disabled
        SerialLibrary.Write Data    echo ${Debian_PW} | sudo -S nmcli device disconnect ${ETH_INF}${\n}
        Sleep    2
        SerialLibrary.Write Data    echo ${Debian_PW} | sudo -S nmcli radio wifi on${\n}
        Sleep    1
        ${output}=    SerialLibrary.Read All Data    UTF-8
        Log    Wi-Fi-only network configuration output: ${output}
        Ethernet Connection Should Be Disabled

    ELSE IF    'WIFIConfig' in $TEST_TAGS
        Log    Configuring network settings with Ethernet and Wi-Fi enabled
        SerialLibrary.Write Data    echo ${Debian_PW} | sudo -S nmcli device connect ${ETH_INF}${\n}
        Sleep    3
        SerialLibrary.Write Data    echo ${Debian_PW} | sudo -S nmcli radio wifi on${\n}
        Sleep    1
        ${output}=    SerialLibrary.Read All Data    UTF-8
        Log    Network configuration output: ${output}
        Ethernet Connection Should Be Enabled

    ELSE IF    'NoNetConfig' in $TEST_TAGS
        Log    Configuring network settings NC

    ELSE
        #Default for a test that did not declare what it needs: bring the wired
        #link back and leave the radio alone. NetworkManager auto-connects
        #${ETH_INF} on boot, but the Wi-Fi branches above disconnect it and nothing
        #else turns it back on, so reconnect here or a later download would find the
        #DUT offline. The Wi-Fi restart that used to sit here was deliberately not
        #kept: bouncing the radio makes the driver write "wlan: SCAN COMPLETED" onto
        #the shared serial line, which lands in the middle of the next test's read.
        #Tests that genuinely need no network should carry NoNetConfig and skip this.
        SerialLibrary.Write Data    echo ${Debian_PW} | sudo -S nmcli device connect ${ETH_INF}${\n}
        Sleep    2
        ${output}=    SerialLibrary.Read All Data    UTF-8
        Log    Network configuration output: ${output}
        Get Online Status

    END

Get Online Status
    [Documentation]    Get the online status of the device.
    ...                The interface filter must include end[0-9]: Debian's systemd
    ...                predictable naming calls the FEC ethernet ${ETH_INF}=end0, and
    ...                the old eth[0-9] pattern never matched it - so this loop saw no
    ...                inet line and reported "Device is offline" even when end0 was
    ...                up with a 10.88.x address. That false-offline was the real
    ...                trigger of the setup cascade on Debian, not connman alone.
    FOR    ${counter}    IN RANGE    1    11
        SerialLibrary.Write Data    ifconfig -a | grep -iE "end[0-9]|eth[0-9]|wlan[0-9]|mlan[0-9]" -A 3${\n}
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
    ...    max($clean.rfind('U-Boot'), $clean.rfind('Hit any key to stop autoboot'), $clean.rfind('u-boot=>'))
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
    ${ready}=    Evaluate    bool(re.search(r'(?:^|\\n)u-boot=>\\s*$', $clean, flags=re.IGNORECASE))    modules=re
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

Ensure Build Toolchain
    [Documentation]    Shared prerequisite for every test that compiles on the DUT
    ...                (ramsmp in TS02, spidev_test in TS06, and the stressapptest
    ...                source fallback). Lives here because every suite imports this
    ...                file. Ported from edm-g-8mm, where the same defect was found
    ...                and fixed on 2026-09-10.
    ...
    ...                This Debian 13 image ships libc6-dev marked installed
    ...                (ii 2.41-12+deb13u2) but with its multiarch headers absent
    ...                after a fresh flash: /usr/include/aarch64-linux-gnu/sys/
    ...                cdefs.h is missing on disk - confirmed on this DUT
    ...                2026-09-11. Every gcc compile then dies on sys/cdefs.h, and
    ...                autotools reports it as "C compiler cannot create
    ...                executables" and exits 77, which is what TS02's
    ...                STRESSAPPBUILD_rc_77_end actually meant.
    ...
    ...                The probe compiles a translation unit that really includes
    ...                stdlib.h, so this is a no-op wherever the toolchain is sound
    ...                - `which gcc` would not catch it, since gcc is present and
    ...                only the libc headers are missing.
    ${chk}    ${rc}=    Run Serial Command And Wait
    ...    echo '#include <stdlib.h>' > /tmp/cc-probe.c; echo 'int main(void){return 0;}' >> /tmp/cc-probe.c; gcc -o /tmp/cc-probe /tmp/cc-probe.c    CCPROBE    90
    Return From Keyword If    '${rc}' == '0'
    Log    on-DUT toolchain broken (missing libc headers) - reinstalling libc6-dev...    console=${DEBUG_LOG}
    ${log}    ${rc}=    Run Serial Command And Wait
    ...    L=$(mktemp); { apt-get -o DPkg::Lock::Timeout=120 update -qq && apt-get -o DPkg::Lock::Timeout=120 install -y -qq --reinstall libc6-dev; } >"$L" 2>&1; RC=$?; tail -12 "$L"; (exit $RC)    LIBCFIX    300
    Should Be Equal    ${rc}    0    libc6-dev reinstall failed on DUT: ${log}
    ${chk2}    ${rc2}=    Run Serial Command And Wait
    ...    gcc -o /tmp/cc-probe /tmp/cc-probe.c    CCPROBE2    90
    Should Be Equal    ${rc2}    0
    ...    on-DUT gcc still cannot compile after reinstalling libc6-dev: ${chk2}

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
    END
    RETURN    ${log}    ${rc}[-1]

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
    #Debian's serial console autologs in as ${Debian_ACC}, which lands here at a
    #debian@...$ shell - not the root ${TERMINATOR} and not a login prompt. Report
    #it as its own phase so Ensure Serial Root Shell escalates to root rather than
    #mistaking a perfectly healthy board for a dead one and power-cycling it.
    ${at_debian}=    Run Keyword And Return Status    Should Contain    ${console}    ${Debian_TERMINATOR}
    Return From Keyword If    ${at_debian}    DEBIAN
    ${at_login}=    Run Keyword And Return Status
    ...    Should Match Regexp    ${console}    (?:login:|Password:)
    Return From Keyword If    ${at_login}    LOGIN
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

    #Debian: console is at the ${Debian_ACC} shell (autologin). Escalate to root.
    IF    '${state}' == 'DEBIAN'
        ${ok}=    Escalate To Root Over Serial
        IF    ${ok}
            Set Suite Variable    ${DUT_OFFLINE}    ${False}
            RETURN
        END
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
    #After a cold boot Debian autologs in as ${Debian_ACC}, so the recovered
    #console is usually DEBIAN (escalate) rather than LOGIN (full login) - handle
    #both, or the probe below fails on a board that actually came back fine.
    IF    '${state}' == 'DEBIAN'
        Escalate To Root Over Serial
    ELSE IF    '${state}' == 'LOGIN'
        Log In Over Serial
    END
    ${online}=    Probe DUT Root Shell    15
    Set Suite Variable    ${DUT_OFFLINE}    ${{not $online}}
    Should Be True    ${online}
    ...    DUT has no usable root shell after clearing the console and one power cycle

Log In Over Serial
    [Documentation]    Answer a Debian login prompt and return with a root shell.
    ...                Debian 12/NXP-SDK: log in as ${Debian_ACC} with password
    ...                ${Debian_PW}, which lands at ${Debian_TERMINATOR}, then
    ...                Escalate To Root Over Serial takes it to ${TERMINATOR}. If
    ...                the board is already at the autologin ${Debian_ACC} shell
    ...                (no prompt shown), skip straight to escalation.
    FOR    ${attempt}    IN RANGE    1    4
        ${console}=    Read Serial Text
        #Already at the debian shell (autologin, or a previous attempt logged in)?
        ${at_debian}=    Run Keyword And Return Status    Should Contain    ${console}    ${Debian_TERMINATOR}
        IF    ${at_debian}
            ${ok}=    Escalate To Root Over Serial
            Return From Keyword If    ${ok}    ${True}
        END
        #A stray line can be eaten as the username, leaving a lone 'Password:'; a
        #blank line clears it so the real username is offered next.
        ${at_pw}=    Run Keyword And Return Status    Should Contain    ${console}    Password:
        IF    ${at_pw}
            SerialLibrary.Write Data    ${\n}
            Sleep    1
            Read Serial Text
        END
        SerialLibrary.Write Data    ${Debian_ACC}${\n}
        Sleep    2
        ${console}=    Read Serial Text
        ${wants_pw}=    Run Keyword And Return Status    Should Contain    ${console}    Password:
        IF    ${wants_pw}
            SerialLibrary.Write Data    ${Debian_PW}${\n}
            Sleep    2
            ${console}=    Read Serial Text
        END
        ${at_debian}=    Run Keyword And Return Status    Should Contain    ${console}    ${Debian_TERMINATOR}
        IF    ${at_debian}
            ${ok}=    Escalate To Root Over Serial
            Return From Keyword If    ${ok}    ${True}
        END
        SerialLibrary.Write Data    ${\n}
        Sleep    1
    END
    RETURN    ${False}

Escalate To Root Over Serial
    [Documentation]    From the ${Debian_ACC} user's shell, become root and hand
    ...                back a persistent ${TERMINATOR} prompt.
    ...
    ...                Deliberately interactive: `sudo -i` alone, then the password
    ...                on its own line. Piping it (`echo pw | sudo -S -i`) does NOT
    ...                work here - the pipe becomes the root shell's stdin, so
    ...                `bash -l` hits EOF and exits straight back to ${Debian_ACC}
    ...                after only flashing the root prompt. Answering the tty
    ...                prompt instead leaves the serial line as the shell's stdin,
    ...                so the root shell stays. sudo may not prompt at all if its
    ...                timestamp is still cached, so the password is only sent when
    ...                a prompt actually appears. Bracketed paste is turned off in
    ...                the new shell (Disable Bracketed Paste) because Debian's bash
    ...                enables it and it corrupts the markers Run Serial Command And
    ...                Wait greps for. A final id -u check confirms we are really
    ...                root, not sitting at a transient prompt that already exited.
    FOR    ${attempt}    IN RANGE    1    3
        Reset Input Buffer    ${SERIAL_PORT}
        SerialLibrary.Write Data    sudo -i${\n}
        Sleep    1.5
        ${console}=    Read Serial Text
        ${wants_pw}=    Run Keyword And Return Status    Should Match Regexp    ${console}    (?i)password
        IF    ${wants_pw}
            SerialLibrary.Write Data    ${Debian_PW}${\n}
            Sleep    1.5
            ${console}=    Read Serial Text
        END
        ${at_root}=    Run Keyword And Return Status    Should Contain    ${console}    ${TERMINATOR}
        IF    ${at_root}
            Disable Bracketed Paste
            ${uid}    ${rc}=    Run Serial Command And Wait    id -u    ROOTUID    10
            ${is_root}=    Run Keyword And Return Status    Should Match Regexp    ${uid}    (?m)^0\\s*$
            IF    ${is_root}
                Settle Serial Console
                RETURN    ${True}
            END
        END
        SerialLibrary.Write Data    ${\n}
        Sleep    1
    END
    RETURN    ${False}

Disable Bracketed Paste
    [Documentation]    Debian's interactive bash turns on bracketed-paste mode,
    ...                which wraps input the suite writes to the tty in
    ...                \\e[200~ .. \\e[201~ escapes. Those escapes land inside the
    ...                echoed command and the marker Run Serial Command And Wait
    ...                greps for, so the marker match fails and otherwise-fine
    ...                commands look like they never returned. Off for the session.
    SerialLibrary.Write Data    bind 'set enable-bracketed-paste off' 2>/dev/null${\n}
    Sleep    0.5
    Read Serial Text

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
    #Debian 12/NXP-SDK does not ship `iw` (libgpiod-era images left it out), and it
    #uses NetworkManager, so ask nmcli for the radio instead. `nmcli device status`
    #lists every managed device with its type; the one typed 'wifi' is the physical
    #radio (wlan0). The virtual p2p control device is type 'wifi-p2p', so the exact
    #$2=="wifi" match excludes it and we still get a single interface. Read-only, so
    #no sudo is needed regardless of whether the console is on ${Debian_ACC} or root.
    ${iw_log}=    Set Variable    ${EMPTY}
    FOR    ${attempt}    IN RANGE    1    4
        Reset Input Buffer    ${SERIAL_PORT}
        SerialLibrary.Write Data    nmcli -t -f DEVICE,TYPE device status | awk -F: '$2=="wifi"{print $1}'${\n}
        Sleep    2
        ${iw_log}=    Read Serial Text
        ${seen}=    Run Keyword And Return Status
        ...    Should Match Regexp    ${iw_log}    \\b(?:wlan|mlan)\\d+\\b
        Exit For Loop If    ${seen}
        Ensure Serial Root Shell
    END
    Log    Wi-Fi interface detection output: ${iw_log}    console=${DEBUG_LOG}
    ${wifi_inf_matches}=    Get Regexp Matches    ${iw_log}    \\b(?:wlan|mlan)\\d+\\b
    Should Not Be Empty    ${wifi_inf_matches}    Unable to detect Wi-Fi interface via 'nmcli device status'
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


Ensure Eth Interface Detected
    [Documentation]    Detect the DUT's wired Giga-LAN interface once, after flash,
    ...                and cache it in ${ETH_INF}. The netdev NAME differs by image -
    ...                systemd-predictable naming calls the i.MX8MM FEC "end0"
    ...                (Debian 12 / 6.6), classic naming calls it "eth0" (Debian 13) -
    ...                but it is always the same FEC at device-tree address
    ...                30be0000.ethernet. So this selects the interface by that
    ...                hardware path, not by name or OS version: it returns whatever
    ...                the FEC is currently called, so the tests never break when the
    ...                naming scheme changes. Mirrors Ensure Wifi Interface Detected;
    ...                called from Boot Freshly Flashed Image. Non-fatal: if detection
    ...                fails it warns and keeps the current ${ETH_INF} default rather
    ...                than failing the flash for every downstream test.
    Return From Keyword If    ${ETH_INF_DETECTED}
    Ensure Serial Root Shell
    ${eth_log}=    Set Variable    ${EMPTY}
    FOR    ${attempt}    IN RANGE    1    4
        Reset Input Buffer    ${SERIAL_PORT}
        SerialLibrary.Write Data    for n in /sys/class/net/*; do case "$(readlink -f $n/device 2>/dev/null)" in *30be0000.ethernet*) echo FEC=$(basename $n);; esac; done${\n}
        Sleep    2
        ${eth_log}=    Read Serial Text
        ${seen}=    Run Keyword And Return Status
        ...    Should Match Regexp    ${eth_log}    FEC=[a-z][a-z0-9-]*[0-9]
        Exit For Loop If    ${seen}
        Ensure Serial Root Shell
    END
    Log    Wired interface detection output: ${eth_log}    console=${DEBUG_LOG}
    #The loop prints FEC=<name>; the echoed command line contains FEC=$(basename ...
    #so requiring a letter right after '=' matches only the real result, not the echo.
    ${eth_matches}=    Get Regexp Matches    ${eth_log}    FEC=([a-z][a-z0-9-]*[0-9])    1
    IF    ${eth_matches}
        ${detected}=    Get From List    ${eth_matches}    0
        Set Suite Variable    ${ETH_INF}    ${detected}
        Set Suite Variable    ${ETH_INF_DETECTED}    ${True}
        Log    Detected wired interface: ${ETH_INF}    console=${DEBUG_LOG}
    ELSE
        Log    Could not auto-detect the FEC wired interface (30be0000.ethernet); keeping default ${ETH_INF}. Output: ${eth_log}    level=WARN    console=${DEBUG_LOG}
    END
