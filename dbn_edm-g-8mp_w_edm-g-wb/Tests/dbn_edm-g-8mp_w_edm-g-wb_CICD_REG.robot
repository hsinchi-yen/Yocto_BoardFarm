*** Settings ***
Library           Collections
Library           String
Library           Process

#include resource
Resource          ../Resources/Common_Params.robot

#Suite Setup deliberately does not touch the DUT console. The run starts by
#downloading (TS00) and flashing (TS01) a fresh image, so at this point the
#console may be at a login prompt, at U-Boot, or an unflashed board - none of
#which the setup should depend on. The console is logged in and the Wi-Fi radio
#is detected after the flash, in Boot Freshly Flashed Image; every test's setup
#then re-guarantees a root shell via Ensure Serial Root Shell.
Suite Setup       Run Keywords     Open Serial Port
...    AND     SSH Open Connection And Log In

#The snapshot goes first: it needs the serial port, and it is the thing a
#software engineer reads before anything else when a run comes back red.
Suite Teardown    Run Keywords    Capture System State Snapshot
...    AND    Close Serial Port
...    AND    SSH Close All Connections

Test Setup        Prepare DUT For Test


*** Variables ***
${poweroff_log}    ${EMPTY}

#Outer budgets for the two tests that talk to something other than the DUT: a
#Jenkins fileserver and a flashing tool. Both are deliberately looser than the
#budgets inside ImageDownloadLibrary (900s) and FlashImageLibrary (1800s), so a
#stuck transfer or a stuck flash reports its own specific reason and these only
#catch a hang neither library anticipated.
${TS00_TIMEOUT}    20 minutes
${TS01_TIMEOUT}    45 minutes

#TS12 loop counts. Overridable with --variable so a diagnostic run can be short
#without editing the test.
${TS12_COLD_BOOT_LOOPS}    20
${TS12_REBOOT_LOOPS}       10
${TS12_SUSPEND_LOOPS}      10
#${SERIAL_PORT}      /dev/ttyS0
#${TERMINATOR}       root@edm-g-imx8mp:~#

*** Keywords ***
#Prepare DUT For Test and Flash Image With Managed Serial Ports live in
#Resources/Flash_Image.robot, so the Gherkin suite runs the same code rather
#than its own copy of it.

*** Test Cases ***
TS00 Load Image from Jenkins Server via SCP
    [Tags]              TS00-Initialization    NoNetConfig
    [Documentation]     Download Test Imagege from Jenkins Server
    [Timeout]           ${TS00_TIMEOUT}
    Download Image From Remote Server Using SCP

TS01 bmaptool - Linux
    [Tags]              TS01-Software Deployment, OTA & OS Tools    NoNetConfig
    [Documentation]     bmaptool - Linux
    [Timeout]           ${TS01_TIMEOUT}
    Flash Image With Managed Serial Ports

TS02 MAC ID check
    [Tags]              TS02-System Core, Memory & Bootloader    NoNetConfig
    [Documentation]     MAC ID check
    Ethernet MAC Check
    WIFI MAC Check
    BT MAC Check

TS06 UART console check
    [Tags]              TS06-Industrial Peripherals & Low-Speed I/O    NoNetConfig
    [Documentation]     UART console check
    Check Console State Dmesg
    Check Console ID in virtual filesystem directory

TS02 Enter Uboot Mode and Uboot boot Test 
    [Tags]              TS02-System Core, Memory & Bootloader  
    [Documentation]     Enter Uboot Mode and Uboot boot Test 
    Enter Uboot Mode then Check Uboot prompt and boot

TS02 Software Reboot
    [Tags]              TS02-System Core, Memory & Bootloader
    [Documentation]     Software reboot
    Send Reboot command then Check Reboot State And Relogin

TS02 Software Shutdown
    #Refer to Power_Cycle_test.robot
    [Tags]              TS02-System Core, Memory & Bootloader
    [Documentation]     Software Shutdown
    SerialLibrary.Write Data    poweroff${\n}
    Sleep    1
    ${poweroff_log}=    SerialLibrary.Read Until    ${PWR_DOWN_KEYWORD}
    Log    ${poweroff_log}
    Should Contain    ${poweroff_log}    ${PWR_DOWN_KEYWORD}
    Power Cycle And Relogin

TS07 Giga LAN - Ethernet Interface UP/DOWN 
    [Tags]              TS07-Wired Networking    WiredNetConfig    
    [Documentation]     Giga LAN - Ethernet Interface UP/DOWN
    ETH Interface DOWN Test
    ETH Interface UP Test

TS07 Giga LAN - DHCP, ICMP Ping (IPv4)
    [Tags]              TS07-Wired Networking    WiredNetConfig    
    [Documentation]     Giga LAN - DHCP, ICMP Ping (IPv4)
    IPv4 Ping Test

TS07 Giga LAN - DHCP, ICMP Ping (IPv6)   
    [Tags]              TS07-Wired Networking    WiredNetConfig    
    [Documentation]     Giga LAN - DHCP, ICMP Ping (IPv6)
    IPv6 Ping Test

TS07 Giga LAN - Auto-Negotiation 10/100/1000 Base-T / LED indicators
    [Tags]              TS07-Wired Networking   WiredNetConfig
    [Documentation]     Giga LAN - Auto-Negotiation 10/100/1000 Base-T / LED indicators
    #Teardown restores full autonegotiation (Gigabit): if a per-speed step fails,
    #the interface must not be left forced at 10/100 Mb/s, or every later throughput
    #test would inherit that slow link and fail.
    [Teardown]          Restore Ethernet Autoneg
    Set 10Mb Test
    ETH Iperf3 10Base Tx Test
    Set 100Mb Test
    ETH Iperf3 100Base Tx Test
    Set 1000Mb Test
    ETH Iperf3 Tx Test

TS07 Giga LAN - TX Ethernet performance (upload)
    [Tags]              TS07-Wired Networking    WiredNetConfig
    [Documentation]     Giga LAN - TX Ethernet performance (upload)    
    ETH Iperf3 Tx Test

TS07 Giga LAN - RX Ethernet performance (Download)
    [Tags]              TS07-Wired Networking    WiredNetConfig   
    [Documentation]     Giga LAN - RX Ethernet performance (Download)    
    ETH Iperf3 Rx Test

TS07 Giga LAN - TX/RX Ethernet performance (Bi-Direction) 
    [Tags]              TS07-Wired Networking    WiredNetConfig
    [Documentation]     Giga LAN - TX/RX Ethernet performance (Bi-Direction)    
    ETH Iperf3 Bidirection Test

TS08 Bluetooth Interface UP/DOWN
    [Tags]              TS08-Wireless Connectivity (WiFi & Bluetooth & Cellular)
    [Documentation]     Bluetooth - Interface UP/DOWN
    BT Init State Check
    BT Interface Down Test
    BT Interface Up Test

TS08 Bluetooth L2Ping
    [Tags]              TS08-Wireless Connectivity (WiFi & Bluetooth & Cellular)
    [Documentation]     Bluetooth - L2Ping
    [Setup]             Ensure Host Bluetooth Ready    ${HOST_BT_MAC}    13d3:3558
    Wait Until Keyword Succeeds    5x    3s    Execute L2Ping And Verify

TS08 Bluetooth BLE Throughput 1M PHY
    [Tags]              TS08-Wireless Connectivity (WiFi & Bluetooth & Cellular)
    [Documentation]     Bluetooth BLE Throughput 1M PHY
    ...                 Carried only a bare "Bluetooth" tag until 2026-08-14, so
    ...                 every wireless run selected with -i TS08* skipped it
    ...                 silently - the test looked fine because nothing reported
    ...                 it missing.
    #Widened from "3x 5" because edm-g-8mm and edm-g-8mp share one BLE
    #simulator and their Jenkins jobs run concurrently, so both reach this test
    #at about the same time. A peripheral serves one central at a time, so one
    #rig necessarily loses the race; three attempts 5s apart (~15s) is far
    #shorter than a single run of the script (~40s), so the loser used to give
    #up while the winner was still measuring. Five attempts 30s apart outlasts
    #the other rig's run and its teardown release. Costs nothing when the test
    #succeeds first time, which is the normal case.
    Wait Until Keyword Succeeds    5x    30s    BLE throughput Test
    [Teardown]    Release BLE Simulator

# --- Wi-Fi: association ------------------------------------------------------

TS08 Wi-Fi Connectivity - 11g (2.4G - BW 20MHz) & Channel Test
    [Tags]              TS08-Wireless Connectivity (WiFi & Bluetooth & Cellular)    WIFIOnlyConfig
    [Documentation]     Wi-Fi Connectivity - 11g (2.4G - BW 20MHz) & Channel Test
    #Connect to 2.4Ghz AP - TECHNEXION-RDTEST
    Wifi Connection test    TECHNEXION-RDTEST

TS08 Wifi Connectiviy - 11ac (5G BW 20/40/80Mhz) and Channel Test
    [Tags]              TS08-Wireless Connectivity (WiFi & Bluetooth & Cellular)    WIFIOnlyConfig
    [Documentation]     Wifi Connectiviy - 11ac (5G BW 20/40/80Mhz) and Channel Test
    #Connect to 5Ghz AP - TECHNEXION-RDTEST-5G
    Wifi Connection test    TECHNEXION-RDTEST-5G

# --- Wi-Fi: throughput -------------------------------------------------------

TS08 WIFI Connection and Performance (TX)
    [Tags]              TS08-Wireless Connectivity (WiFi & Bluetooth & Cellular)    WIFIOnlyConfig
    [Documentation]     WIFI Connection and Performance (TX)
    Wifi Iperf3 Tx Test

TS08 WIFI Connection and Performance (RX)
    [Tags]              TS08-Wireless Connectivity (WiFi & Bluetooth & Cellular)    WIFIOnlyConfig
    [Documentation]     WIFI Connection and Performance (RX)
    Wifi Iperf3 Rx Test

TS08 WIFI Connection and Performance (Bi-Direction)
    [Tags]              TS08-Wireless Connectivity (WiFi & Bluetooth & Cellular)    WIFIOnlyConfig
    [Documentation]     WIFI Connection and Performance (Bi-Direction)
    Wifi Iperf3 Bidirection Test

# --- Wi-Fi: interface --------------------------------------------------------
# Runs after the association/throughput cases: cycling wlan0 down/up forces a
# re-association and a fresh DHCP lease, which the tests above would other-
# wise have to wait out.

TS08 WIFI Interface UP/DOWN
    [Tags]              TS08-Wireless Connectivity (WiFi & Bluetooth & Cellular)    WIFIOnlyConfig
    [Documentation]     WLAN - Interface UP/DOWN
    WIFI Init State Check
    WIFI Interface Down Test
    Wait Until Keyword Succeeds     3x    3s    WIFI Interface Up Test

# --- Wi-Fi: AP / tethering modes ---------------------------------------------

TS08 Wi-Fi AP mode — nmcli hotspot
    #Refer to wifi_Connection_test.robot. Migrated connmanctl tether -> nmcli
    #hotspot (no connman on this Debian image).
    [Tags]              TS08-Wireless Connectivity (WiFi & Bluetooth & Cellular)    WIFIConfig
    [Documentation]     Wi-Fi AP mode — nmcli hotspot
    [Teardown]          Cleanup Wifi Tether Test
    Wifi Tether Mode Activate
    Ethernet Connection Should Be Enabled
    sleep    3
    Wifi Client Connect Test
    sleep   5

#Commented out: this test asserts the Ethernet connection goes down while WiFi
#tethering is active, but on this rig there is no physical way to disconnect the
#Ethernet cable, so that half of the check can never be satisfied. Skipped on all
#platforms for the same reason.
#TS08 WIFI concurrenct mode test with connmanctl
#    #Refer to wifi_Connection_test.robot
#    [Tags]              TS08-Wireless Connectivity (WiFi & Bluetooth & Cellular)    WIFIConcurrentConfig
#    [Documentation]     WIFI concurrenct mode test with connmanctl
#    [Teardown]          Cleanup Wifi Tether Test
#    Wifi Tether Mode Activate
#    Ethernet Connection Should Be Disabled
#    sleep    10
#    Wifi Client Connect Test
#    sleep    5

TS04 On Board SDCARD Function Test
    [Tags]              TS04-Storage, USB, PCIE and Expansions    NoNetConfig
    [Documentation]     On Board SDCARD Function Test 
    SDCARD Read And Write Test

TS02 CPU Benchmark
    [Tags]              TS02-System Core, Memory & Bootloader    NoNetConfig
    [Documentation]     CPU Benchmark
    Run CPU benchmark Command  

TS03 GPU Benchmark(list GPU Library version)
    [Tags]              TS03-Multimedia, Display, Touch & Graphics
    [Documentation]     GPU Benchmark(list GPU Library version)
    3D Glmark Benchmark Test

TS03 Disk Benchmark - eMMC
    [Tags]              TS03-Multimedia, Display, Touch & Graphics    NoNetConfig
    [Documentation]     Disk Benchmark (eMMC) 
    Emmc Read And Write Test 

TS02 Memory Benchmark
    [Tags]              TS02-System Core, Memory & Bootloader    NoNetConfig
    [Documentation]     Memory Benchmark
    Run memory benchmark Command 

TS02 Memory Test - memtester - fixed mem size
    [Tags]              TS02-System Core, Memory & Bootloader    NoNetConfig
    [Documentation]     Memory Test - memtester - fixed mem size
    Memtester Test 

TS02 Memory Test - stressapptest
    [Tags]              TS02-System Core, Memory & Bootloader    NoNetConfig
    [Documentation]     Memory stress Test - stressapptest 
    Stressapptest Test

TS01 SSH connection
    [Tags]              TS01-Software Deployment, OTA & OS Tools
    [Documentation]     SSH connection
    SSH connection test

TS04 USB2.0/3.0 Host 1/2 , USB Type-C OTG-Peripherial
    [Tags]              TS04-Storage, USB, PCIE and Expansions    NoNetConfig
    [Documentation]     USB2.0/3.0 Host 1/2 , USB Type-C OTG-Peripherial
    USB Devices Read and Write Test 

TS05 HDMI Audio Test
    [Tags]              TS05-Audio Interfaces & Sample Rates    NoNetConfig
    [Documentation]     HDMI-audio
    HDMI Audio Test

TS03 HDMI Display Test - EDID, Resolution Check, Color Bar Test
    [Tags]              TS03-Multimedia, Display, Touch & Graphics
    [Documentation]     HDMI EDID 
    Parse HDMI EDID
    Cur Resolution Check
    #Debian GNOME/Wayland: weston is not the system compositor here, and stopping it
    #would kill the GDM/GNOME session, so the fb-test color bar (writes to /dev/fb0,
    #invisible while the compositor owns the screen) is replaced by generating images
    #and displaying them fullscreen through the debian user's live Wayland session.
    Generate Color Bar Image
    Display Color Bar Image

TS03 HDMI Display Test - Play Video & Glmark
    [Tags]              TS03-Multimedia, Display, Touch & Graphics
    [Documentation]     HDMI LCD Display - Play Video & Glmark 
    GPU Short Test Play
    VPU Short Test Clip Play

TS03 VPU Decode Test
    [Tags]              TS03-Multimedia, Display, Touch & Graphics
    [Documentation]     Video Decode
    Video Decode Test

TS03 VPU Encode Test
    [Tags]              TS03-Multimedia, Display, Touch & Graphics
    [Documentation]     Video Encode
    Check RAW File
    Video Encode Test

TS03 VPU Encode Test (HEVC)
    [Tags]              TS03-Multimedia, Display, Touch & Graphics
    [Documentation]     Video Encode - HEVC
    Check RAW File
    Video Encode Test    ${VPU_ENC_HEVC}    ${VPU_MUXER_HEVC}    ${DST_FILE_HEVC}

TS05 Audio Jack Test
    [Tags]              TS05-Audio Interfaces & Sample Rates    NoNetConfig
    [Documentation]     Audio Jack / Speaker headers
    ...                 Share the same test case TN35, use the headphone set for test
    Audio Codec PCM Volume Control
    Audio Jack Test

TS05 Audio Codec Sample Rate Test
    [Tags]              TS05-Audio Interfaces & Sample Rates    
    [Documentation]     Audio Codec Sample Rate Test
    Audio Codec PCM Volume Control
    Audio Codec Sample Rate Test

TS02 System Info Check
    [Tags]              TS02-System Core, Memory & Bootloader   
    [Documentation]     SOM and baseboard Information
    System Info Check

TS02 Capture System Errors Using dmesg on Error Events
    [Tags]              TS02-System Core, Memory & Bootloader    NoNetConfig
    [Documentation]     Capture System Errors Using dmesg on Error Events
    Dump Dmesg Info 

TS02 System Boot Time Test
    [Tags]              TS02-System Core, Memory & Bootloader
    [Documentation]     System Boot Time Test 
    Power Cycle And Relogin

TS06 CAN Bus - Transmission
    [Tags]              TS06-Industrial Peripherals & Low-Speed I/O    NoNetConfig
    [Documentation]     CAN BUS - transmission
    #Check CAN Nodes
    Classic Canbus Test

TS06 GPIO-LED - LED5
    [Tags]              TS06-Industrial Peripherals & Low-Speed I/O    NoNetConfig
    [Documentation]     GPIO-LED - LED5
    GPIO_LED_Test

TS06 GPIO - PINS mapping correctness
    [Tags]              TS06-Industrial Peripherals & Low-Speed I/O    NoNetConfig
    [Documentation]     GPIO - PINS mapping correctness 
    Dump GPIO Port Mapping info

TS06 SPI Bus Loopback Test
    [Tags]              TS06-Industrial Peripherals & Low-Speed I/O    NoNetConfig
    [Documentation]     SPI Bus Loopback Test
    Spi Device Test
    Print SPI Test HTML Table

TS06 GPIO PIN Test - Input/Output Mode
    [Tags]              TS06-Industrial Peripherals & Low-Speed I/O    NoNetConfig
    [Documentation]     Verify GPIO operation and always return FT232H to UART mode.
    [Setup]             Initialize GPIO Mode
    [Teardown]          Release FT232H GPIO Mode
    GPIO Pin IO Verification

TS06 Reserved UART Function Check
    [Tags]              TS06-Industrial Peripherals & Low-Speed I/O    NoNetConfig
    [Documentation]     Verify bidirectional UART after restoring FT232H from GPIO/MPSSE mode.
    [Setup]             Open Test Uart Port
    [Teardown]          Run Keyword And Ignore Error    Close Test Uart Port
    Send Test Pattern to Ext Uart Test
    Receive Test Pattern from Ext Uart Test

#Added 2026-10-29, ported from PICO-IMX6UL, where it was validated on 6.18 and 6.6.
#Every free PWM channel is exported, set to period 10000 ns / duty_cycle 6000 ns /
#enable 1, read back with cat and from /sys/kernel/debug/pwm, then disabled and
#unexported again. A chip another driver already holds (a backlight, for example)
#refuses the export and is logged as skipped. See Resources/Pwm_Test.robot.
TS06 PWM
    [Tags]              TS06-Industrial Peripherals & Low-Speed I/O    NoNetConfig
    [Documentation]     PWM from the Linux shell: export, set period/duty_cycle/enable, read back with cat and debugfs, restore
    PWM Sysfs Test

TS09 Check VizionSDK & VizionViewer tools
    [Tags]              TS09-VisionSystem(TEVS Cameras)    NoNetConfig
    [Documentation]      Check VizionSDK & VizionViewer tools
    Check VizionViewer SDK packages

TS09 CSI1 TEVS Camera Test For All TEVS/VLS
    [Tags]              TS09-VisionSystem(TEVS Cameras)
    [Documentation]     TEVS Camera Test For All TEVS/VLS
    CSI Cam Test    CSI1     1-0048    mxc_isi.0
    #Find Cam Nodes    mxc_isi.0

TS09 CSI2 TEVS Camera Test For All TEVS/VLS
    [Tags]              TS09-VisionSystem(TEVS Cameras)
    [Documentation]     TEVS Camera Test For All TEVS/VLS
    CSI Cam Test    CSI2    4-0048    mxc_isi.1

TS07 Giga LAN - Wake on LAN
    [Tags]              TS07-Wired Networking    WiredNetConfig
    [Documentation]     Giga LAN - Wake on LAN
    [Teardown]          Recover DUT After Wake On Lan
    ${dut_mac}=    Get DUT MAC
    Set Wake On Lan and Set DUT to Sleep
    Wake Up DUT via Ethernet Magic Packet    ${dut_mac}
    Verify Wake On Lan Network Recovery

TS10 Giga LAN - Suspend/Resume and check ethernet function   
    [Tags]              TS10-Power Management    WiredNetConfig    
    [Documentation]     Suspend/Resume and check ethernet function
    Wait Until Keyword Succeeds    3x    3    Set Resume DUT from Console And Set DUT to Sleep
    Wake Up DUT from Sleep
    Sleep    3
    Ethernet Interface Check

TS10 WIFI PM suspend/resume test
    [Tags]              TS10-Power Management    WIFIConfig
    [Documentation]     WIFI PM suspend/resume test
    ...                 Named TS11 until 2026-08-14 while tagged TS10, so the name
    ...                 and the tag sorted it into different categories. The tag was
    ...                 the correct one - this is power management, alongside
    ...                 TS10 Giga LAN Suspend/Resume - so the name moved to match.
    Wait Until Keyword Succeeds    3x    3    Set Resume DUT from Console And Set DUT to Sleep
    Wake Up DUT from Sleep
    Sleep    3
    Wifi Interface Check


# =============================================================================
# TS08 Wireless Connectivity (WiFi & Bluetooth & Cellular)
# Bluetooth first, then Wi-Fi. Within each radio the order builds up:
# bring the interface up, prove the link, then measure it. The Wi-Fi AP/tether
# cases run last because they reconfigure the DUT into an access point.
# =============================================================================

# --- Bluetooth ---------------------------------------------------------------

TS02 Watch Dog Timer
    [Tags]              TS02-System Core, Memory & Bootloader    NoNetConfig
    [Documentation]     Watch Dog Timer
    Enable The Watchdog Via Devfs
    Trigger The Watchdog Via Test Commandline

TS12 Idle Behaviour - System At Rest
    [Tags]              TS12-Stress, Reliability & Performance    NoNetConfig
    [Documentation]     Reboot, settle, then watch the board do nothing and check that
    ...                 it complies. Covers the defects that only appear at rest and
    ...                 that no functional test can see: a unit stuck restarting, an
    ...                 interrupt storm, a kernel object leak, a descriptor leak, a
    ...                 daemon writing to eMMC forever, and unprovoked kernel errors.
    ...
    ...                 Runs first in TS12 because it is the reference condition. Every
    ...                 other measurement in the suite is taken on a board that has just
    ...                 been made to work hard; this one establishes what the board looks
    ...                 like when it is not, and the numbers are only comparable between
    ...                 kernel versions if that starting point is the same each time.
    ...                 It must not follow a stress test - the cooldown would be measured
    ...                 instead of the idle.
    ...
    ...                 Nothing is waived. If this fails on the PMIC, the board is
    ...                 almost certainly running a DTB without the pad pull-up fix:
    ...                 pinctrl_pmic for GPIO1_IO03 must be 0x1c0, and an image built
    ...                 before that landed carries 0x41, which leaves the PCA9450's
    ...                 open-drain INT_B floating low so a level-triggered interrupt
    ...                 never deasserts - about 1700/s from the PMIC and another 6800/s
    ...                 of I2C servicing it.
    ...
    ...                 Measured on this rig 2026-08-17, before and after swapping the
    ...                 DTB on the boot partition: pca9450-irq 1727/s to absent,
    ...                 30a20000.i2c 6917/s to 6.4/s, CPU idle 96.41 % to 98.97 %. The
    ...                 thresholds needed no adjustment either way, so this check now
    ...                 guards against the fix being lost rather than reporting a defect.
    ...
    ...                 Window and settle are ${IDLE_SETTLE}s and ${IDLE_WINDOW}s, both
    ...                 overridable with --variable for a smoke-length or soak-length run.
    Idle Behaviour Test

TS12 Full Device suspend/resume Test - 10 times
    [Tags]              TS12-Stress, Reliability & Performance    NoNetConfig
    [Documentation]     Full Device suspend/resume Test - 10 times
    [Teardown]          Recover DUT After Reliability Test
    Full device Suspend Wake Up Test    ${TS12_SUSPEND_LOOPS}

TS12 Full Device Reset Test - 10 times
    [Tags]              TS12-Stress, Reliability & Performance    NoNetConfig
    [Documentation]     Full Device Reset Test - 10 times
    [Teardown]          Recover DUT After Reliability Test
    Full device reboot  ${TS12_REBOOT_LOOPS}

TS12 System Cold Boot (Power Cycle) - 20 times
    [Tags]              TS12-Stress, Reliability & Performance    NoNetConfig
    [Documentation]     System Cold Boot (Power Cycle) - 20 times
    [Teardown]          Recover DUT After Reliability Test
    Full device ON OFF  ${TS12_COLD_BOOT_LOOPS}

