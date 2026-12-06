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
Suite Setup       Initialize Test Environment

#The snapshot goes first: it needs the serial port, and it is the thing a
#software engineer reads before anything else when a run comes back red.
Suite Teardown    Cleanup Test Environment

Test Setup        Prepare DUT For Test


*** Variables ***
${poweroff_log}    ${EMPTY}
${TS00_TIMEOUT}    20 minutes
${TS01_TIMEOUT}    45 minutes
${SERIAL_READY}    ${False}

#TS12 loop counts. Overridable with --variable so a diagnostic run can be short
#without editing the test.
${TS12_COLD_BOOT_LOOPS}    20
${TS12_REBOOT_LOOPS}       10
${TS12_SUSPEND_LOOPS}      10
#${SERIAL_PORT}      /dev/ttyS0
#${TERMINATOR}       root@edm-g-imx8mp:~#

*** Keywords ***
Initialize Test Environment
    Open Serial Port
    Set Suite Variable    ${SERIAL_READY}    ${True}
    SSH Open Connection And Log In

Cleanup Test Environment
    [Documentation]    Never probe a serial port that suite setup failed to open.
    ...                Each cleanup is independent so one unavailable interface
    ...                cannot prevent the other connections from being closed.
    IF    ${SERIAL_READY} and ${DUT_FLASHED}
        Run Keyword And Ignore Error    Capture System State Snapshot
    END
    Run Keyword And Ignore Error    Close Serial Port
    Run Keyword And Ignore Error    SSH Close All Connections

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

Flash Image With Managed Serial Ports
    [Documentation]    Give the flash library exclusive ownership of the UART,
    ...                then restore SerialLibrary even when any flash step fails.
    SerialLibrary.Close Port
    TRY
        Perform Flash Image Process with Bmaptool
    FINALLY
        Run Keyword And Ignore Error    Disconnect Serial
        Run Keyword And Ignore Error    SerialLibrary.Open Port
    END

*** Test Cases ***
TS00 Load Image from Jenkins Server via SCP
    [Tags]              TS00-Initialization    NoNetConfig    RequiresUSBPassthrough
    [Documentation]     Download Test Imagege from Jenkins Server
    [Timeout]           ${TS00_TIMEOUT}
    Download Image From Remote Server Using SCP

TS01 bmaptool - Linux
    [Tags]              TS01-Software Deployment, OTA & OS Tools    NoNetConfig    RequiresUSBPassthrough
    [Documentation]     bmaptool - Linux
    ...                 Needs the DUT's UMS gadget passed through from the
    ...                 VMware host into this guest, which today only happens
    ...                 via a manual VM > Removable Devices click. Excluded
    ...                 from runs with --exclude RequiresUSBPassthrough until
    ...                 that passthrough is automated or done by hand first.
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
    #即使 10/100Mb 階段失敗，也必須恢復 Auto-Negotiation；否則後續
    #1Gbps throughput 會沿用低速 link，形成 10~12 Mbit/s 的連鎖假失敗。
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

#Commented out at the user's request: this test asserts the Ethernet connection
#goes down while WIFI tethering is active, but on this rig there is no physical
#way to disconnect the Ethernet cable, so that half of the check can never be
#satisfied. Skipped on all platforms for the same reason.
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

TS04 Disk Benchmark - eMMC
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

#This SoC has no HDMI output, so there is no audio-hdmi ALSA card for this test
#to find - confirmed 2026-08-26: aplay -l correctly detects the board's one
#real card (card 0: wm8960audio), and that same card is what Audio Jack Test
#and Audio Codec Sample Rate Test both play through successfully, so this is
#a missing-hardware case, not a broken audio path. Commented out rather than
#deleted for the same reason as CAN Bus and the HDMI display test above.
#TS05 HDMI Audio Test
#    [Tags]              TS05-Audio Interfaces & Sample Rates    NoNetConfig
#    [Documentation]     HDMI-audio
#    HDMI Audio Test

#This SoC has no HDMI transmitter at all - its display path is MIPI-DSI through
#an sn65dsi84 bridge to an LVDS panel, confirmed 2026-08-27 by dmesg ("Valid
#sn65dsi84 chip id") once a panel was actually attached. Parse HDMI EDID's
#Find HDMI I2C Bus has no HDMI chip to find on any I2C bus, so it always
#returns an empty match list and ${matches[0]} always raises IndexError -
#connecting the panel fixed TS03 GPU Benchmark's glmark2 timeout, but cannot
#fix this one, because the test is asking for hardware this board never had.
#Commented out rather than deleted for the same reason as the other HDMI
#tests above: a future board variant on this platform might add an HDMI path.
#TS03 HDMI Display Test - EDID, Resolution Check, Color Bar Test
#    [Tags]              TS03-Multimedia, Display, Touch & Graphics
#    [Documentation]     HDMI EDID
#    Parse HDMI EDID
#    Cur Resolution Check
#    Stop the weston service
#    Color Bar Test
#    Sleep    3
#    Start the weston service

#This SoC has no HDMI output, so weston has nowhere to present a frame -
#matches gst-play-1.0 segfaulting with "EGL: No default display support on
#wayland". Commented out rather than deleted for the same reason as CAN Bus
#above: a future board variant on this platform might add the interface back.
#TS03 HDMI Display Test - Play Video & Glmark
#    [Tags]              TS03-Multimedia, Display, Touch & Graphics
#    [Documentation]     HDMI LCD Display - Play Video & Glmark
#    GPU Short Test Play
#    VPU Short Test Clip Play

#This board's display path is what the HDMI cases above cannot exercise -
#MIPI-DSI through an sn65dsi84 bridge to an LVDS panel with an I2C touch
#overlay. Adapted 2026-08-28 from the two HDMI display cases above with the
#EDID step dropped (LVDS carries no EDID line to read) and Backlight/I2C-Touch
#split out as their own cases rather than folded into one long one, so a
#failure in one does not hide whether the others still work.
#
#Deliberately calling Check LVDS Panel Connected as the first line of each
#test body rather than as [Setup]: a test case's own [Setup] replaces the
#suite-level Test Setup for that test instead of running alongside it, which
#would silently skip Prepare DUT For Test's root-shell guarantee.
TS03 LVDS Display Test - Resolution Check, Color Bar Test
    [Tags]              TS03-Multimedia, Display, Touch & Graphics
    [Documentation]     LVDS Resolution Check, Color Bar Test
    Check LVDS Panel Connected
    Cur Resolution Check
    #Removed the Stop/Start-weston calls around the color bar: weston.service
    #declares Conflicts=gdm.service in its own unit file, so starting it forcibly
    #stops GDM - killing the debian GNOME-Shell/Wayland session this Debian image
    #actually runs on (weston is not the system compositor here, unlike the Yocto
    #image this was ported from). The color bar is now generated with ImageMagick
    #and shown fullscreen through the live debian Wayland session instead.
    Generate Color Bar Image
    Display Color Bar Image

TS03 LVDS Display Test - Play Video & Glmark
    [Tags]              TS03-Multimedia, Display, Touch & Graphics
    [Documentation]     LVDS Display - Play Video & Glmark
    Check LVDS Panel Connected
    GPU Short Test Play
    VPU Short Test Clip Play

TS03 LVDS Display Test - Backlight
    [Tags]              TS03-Multimedia, Display, Touch & Graphics
    [Documentation]     LVDS Backlight Control
    Check LVDS Panel Connected
    LVDS Backlight Control

TS03 LVDS Display Test - I2C - Touch
    [Tags]              TS03-Multimedia, Display, Touch & Graphics
    [Documentation]     LVDS I2C touch: confirm the driver probed and evtest
    ...                 enumerates it. No human interaction is available on
    ...                 this rig, so this cannot confirm touches themselves
    ...                 are received.
    Check LVDS Panel Connected
    LVDS Touch Check

TS03 VPU Decode Test
    [Tags]              TS03-Multimedia, Display, Touch & Graphics
    [Documentation]     Video Decode
    Video Decode Test
    
#LIKELY KNOWN FAIL on this Debian image - FLAGGED, NOT YET VERIFIED ON 8MM.
#Inferred from the completed pico Debian project: on that i.MX8MM the H1 hardware
#encoder works under Yocto (TS03 VPU Encode passes) but the Debian preload does
#not expose the encoder - gst vpuenc_* aborts in VCEncInit with 'ERROR Invalid HW
#ID' because the hantrodec encoder half / device node is not set up on the Debian
#kernel+DT. edm-g-8mm is the same SoC and (per decision) the same NXP Debian
#preload, so the same gap is expected here - but this has NOT been confirmed on
#8mm hardware. Left running and tagged ParkedVPU so the suite can park it; if the
#8MM Debian image DOES expose the encoder it will simply pass. A userspace apt
#cannot add a kernel driver/device node, so a real fix is a BSP-repackaged Debian
#image. Re-check on the first real 8MM Debian run and remove this note if it passes.
TS03 VPU Encode Test
    [Tags]              TS03-Multimedia, Display, Touch & Graphics    ParkedVPU
    [Documentation]     Video Encode - H.264 and VP8, the two formats this SoC
    ...                 encodes in hardware.
    Check RAW File
    Video Encode Test
    Video Encode Test    ${VPU_ENC_VP8}    ${VPU_MUXER_VP8}    ${DST_FILE_VP8}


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

#This SoC family has no CAN bus interface, so this board never carries the
#transceiver TS06 CAN Bus - Transmission needs. Commented out rather than
#deleted, since a future board variant on this same platform might add it back.
#TS06 CAN Bus - Transmission
#    [Tags]              TS06-Industrial Peripherals & Low-Speed I/O    NoNetConfig
#    [Documentation]     CAN BUS - transmission
#    #Check CAN Nodes
#    Classic Canbus Test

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


#Waive the test for EDM-G-8MM, the SD1_DATA5, SD1_DATA6 and SD1_STROBE pins are shared with the GPIO_P249, GPIO_P251 and GPIO_P255.
#TS06 GPIO PIN Test - Input/Output Mode
#    [Tags]              TS06-Industrial Peripherals & Low-Speed I/O    NoNetConfig
#    [Documentation]     Verify GPIO operation and always return FT232H to UART mode.
#    [Setup]             Initialize GPIO Mode
#    [Teardown]          Release FT232H GPIO Mode
#    GPIO Pin IO Verification


#Waive the test for EDM-G-8MM, same reason as GPIO PIN Test above: this rig's
#FT232H is being removed. Also waived on its own merits - this test's entire
#purpose is verifying UART recovery after the GPIO test put the FT232H into
#MPSSE mode, so with that test gone there is nothing left to recover from.
#TS06 Reserved UART Function Check
#    [Tags]              TS06-Industrial Peripherals & Low-Speed I/O    NoNetConfig
#    [Documentation]     Verify bidirectional UART after restoring FT232H from GPIO/MPSSE mode.
#    [Setup]             Open Test Uart Port
#    [Teardown]          Run Keyword And Ignore Error    Close Test Uart Port
#    Send Test Pattern to Ext Uart Test
#    Receive Test Pattern from Ext Uart Test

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

#The i.MX8M Mini has no native second MIPI CSI-2 receiver - confirmed
#2026-08-27: dmesg has no csi/mipi_csi/tevs entries at all, and I2C bus 4
#(where this test looks for the sensor at 4-0048) has no devices registered
#on it whatsoever. CSI1 (1-0048, mxc_isi.0) is the SoC's only camera input.
#Commented out rather than deleted for the same reason as the other
#hardware-absent tests above: a future board variant might add a second port.
#TS09 CSI2 TEVS Camera Test For All TEVS/VLS
#    [Tags]              TS09-VisionSystem(TEVS Cameras)
#    [Documentation]     TEVS Camera Test For All TEVS/VLS
#    CSI Cam Test    CSI2    4-0048    mxc_isi.1

TS12 System Cold Boot (Power Cycle) - 20 times
    [Tags]              TS12-Stress, Reliability & Performance    NoNetConfig
    [Documentation]     System Cold Boot (Power Cycle) - 20 times
    [Teardown]          Recover DUT After Reliability Test
    Full device ON OFF  ${TS12_COLD_BOOT_LOOPS}

TS12 Full Device Reset Test - 10 times
    [Tags]              TS12-Stress, Reliability & Performance    NoNetConfig
    [Documentation]     Full Device Reset Test - 10 times
    [Teardown]          Recover DUT After Reliability Test
    Full device reboot  ${TS12_REBOOT_LOOPS}

TS12 Full Device suspend/resume Test - 10 times
    [Tags]              TS12-Stress, Reliability & Performance    NoNetConfig
    [Documentation]     Full Device suspend/resume Test - 10 times
    [Teardown]          Recover DUT After Reliability Test
    Full device Suspend Wake Up Test    ${TS12_SUSPEND_LOOPS}
    
