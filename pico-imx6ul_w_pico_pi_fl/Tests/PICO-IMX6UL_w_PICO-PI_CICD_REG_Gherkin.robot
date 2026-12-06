*** Settings ***
Documentation     Gherkin/BDD-style mirror of PICO-IMX6UL_w_PICO-PI_CICD_REG.robot.
...               Every test case, tag and order matches the main suite; the bodies use
...               Given/When/Then steps so a red run reads as a sentence and R&D can see
...               which step failed. Each step forwards to the exact same underlying
...               keyword(s), arguments and log output as the main suite, so behaviour and
...               TEST LOGS are identical - only the report wording differs.
...               Extra vs the main suite: a final "TS02 Software Shutdown" case.
Library           Collections
Library           String
Library           Process

#include resource
Resource          ../Resources/Common_Params.robot

#Suite Setup deliberately does not touch the DUT console (same as the main suite): the
#run downloads (TS00) and flashes (TS01) first, so the console state before that must not
#be depended on. Login and Wi-Fi detection happen after the flash; every test's setup
#re-guarantees a root shell via Ensure Serial Root Shell.
Suite Setup       Run Keywords     Open Serial Port
...    AND     SSH Open Connection And Log In

Suite Teardown    Run Keywords    Capture System State Snapshot
...    AND    Close Serial Port
...    AND    SSH Close All Connections

Test Setup        Prepare DUT For Test


*** Variables ***
${poweroff_log}    ${EMPTY}

#TS12 loop counts. Overridable with --variable so a diagnostic run can be short.
${TS12_COLD_BOOT_LOOPS}    20
${TS12_REBOOT_LOOPS}       10
${TS12_SUSPEND_LOOPS}      10

#Outer budgets for the two tests that talk to something other than the DUT.
#Looser than the budgets inside ImageDownloadLibrary (900s) and
#FlashImageLibrary (1800s), so those report the specific reason first.
${TS00_TIMEOUT}    20 minutes
${TS01_TIMEOUT}    45 minutes


*** Test Cases ***
TS00 Load Image from Jenkins Server via SCP
    [Tags]              TS00-Initialization    NoNetConfig    PreflashedSkip
    [Documentation]     Download Test Imagege from Jenkins Server
    [Timeout]           ${TS00_TIMEOUT}
    Given a test image is published on the Jenkins server
    When the test image is downloaded from the Jenkins server via SCP
    Then the image should be available on the test host for flashing

TS01 bmaptool - Linux
    [Tags]              TS01-Software Deployment, OTA & OS Tools    NoNetConfig    PreflashedSkip
    [Documentation]     bmaptool - Linux
    [Timeout]           ${TS01_TIMEOUT}
    Given the downloaded image is ready to write to the DUT
    When the serial port is released
    And the image is written to the DUT with bmaptool
    And the serial port is reopened
    Then the DUT should boot the freshly flashed image

TS02 MAC ID check
    [Tags]              TS02-System Core, Memory & Bootloader    NoNetConfig
    [Documentation]     MAC ID check
    Given the device under test is powered on and accessible
    When the Ethernet MAC address is checked
    And the WIFI MAC address is checked
    And the BT MAC address is checked
    Then all MAC addresses should be valid and correctly reported

TS06 UART console check
    [Tags]              TS06-Industrial Peripherals & Low-Speed I/O    NoNetConfig
    [Documentation]     UART console check
    Given the device console is accessible
    When the console state is checked via dmesg
    And the console ID is checked in the virtual filesystem directory
    Then the UART console should be verified

TS02 Enter Uboot Mode and Uboot boot Test
    [Tags]              TS02-System Core, Memory & Bootloader
    [Documentation]     Enter Uboot Mode and Uboot boot Test
    Given the device is ready to enter Uboot mode
    When the device enters Uboot mode and the Uboot prompt is checked
    Then the device should boot successfully

TS02 Software Reboot
    [Tags]              TS02-System Core, Memory & Bootloader
    [Documentation]     Software reboot
    Given the device under test is running
    When the reboot command is sent and the reboot state is checked
    Then the device should relogin successfully

#Renamed 2026-10-05 at the rig owner's request: "Giga LAN" -> "10/100M LAN" and
#"10/100/1000 Base-T" -> "10/100 Base-T". The PICO-IMX6UL Ethernet port is 10/100 only;
#the gigabit names came from the pico-imx7 suite this one was cloned from and read as a
#1G test.
TS07 10/100M LAN - Ethernet Interface UP/DOWN
    [Tags]              TS07-Wired Networking    WiredNetConfig
    [Documentation]     10/100M LAN - Ethernet Interface UP/DOWN
    Given the Ethernet interface is available
    When the Ethernet interface is set down
    And the Ethernet interface is set up
    Then the Ethernet interface UP/DOWN transition should succeed

TS07 10/100M LAN - DHCP, ICMP Ping (IPv4)
    [Tags]              TS07-Wired Networking    WiredNetConfig
    [Documentation]     10/100M LAN - DHCP, ICMP Ping (IPv4)
    Given the Ethernet interface has a DHCP-assigned IPv4 address
    When an ICMP ping is performed over IPv4
    Then the ping should succeed

TS07 10/100M LAN - DHCP, ICMP Ping (IPv6)
    [Tags]              TS07-Wired Networking    WiredNetConfig
    [Documentation]     10/100M LAN - DHCP, ICMP Ping (IPv6)
    Given the Ethernet interface has a DHCP-assigned IPv6 address
    When an ICMP ping is performed over IPv6
    Then the ping should succeed

TS07 10/100M LAN - Auto-Negotiation 10/100 Base-T / LED indicators
    [Tags]              TS07-Wired Networking    WiredNetConfig
    [Documentation]     10/100M LAN - Auto-Negotiation 10/100 Base-T / LED indicators
    Given the Ethernet interface supports Auto-Negotiation
    When the link speed is set to 10Mb and throughput is measured
    And the link speed is set to 100Mb and throughput is measured
    And auto-negotiation brings the link back at the top speed
    Then the Auto-Negotiation and LED indicators should be verified across all speeds
    [Teardown]          Restore Ethernet Auto-Negotiation

TS07 10/100M LAN - TX Ethernet performance (upload)
    [Tags]              TS07-Wired Networking    WiredNetConfig
    [Documentation]     10/100M LAN - TX Ethernet performance (upload)
    Given the Ethernet link is established
    When the TX (upload) throughput is measured using iperf3
    Then the TX performance should meet expectations

TS07 10/100M LAN - RX Ethernet performance (Download)
    [Tags]              TS07-Wired Networking    WiredNetConfig
    [Documentation]     10/100M LAN - RX Ethernet performance (Download)
    Given the Ethernet link is established
    When the RX (download) throughput is measured using iperf3
    Then the RX performance should meet expectations

TS07 10/100M LAN - TX/RX Ethernet performance (Bi-Direction)
    [Tags]              TS07-Wired Networking    WiredNetConfig
    [Documentation]     10/100M LAN - TX/RX Ethernet performance (Bi-Direction)
    Given the Ethernet link is established
    When the bi-directional throughput is measured using iperf3
    Then the bi-directional performance should meet expectations

TS08 Bluetooth Interface UP/DOWN
    [Tags]              TS08-Wireless Connectivity (WiFi & Bluetooth & Cellular)
    [Documentation]     Bluetooth - Interface UP/DOWN
    Given the Bluetooth interface initial state is verified
    When the Bluetooth interface is set down
    And the Bluetooth interface is set up
    Then the Bluetooth interface UP/DOWN transition should succeed

TS08 Bluetooth L2Ping
    [Tags]              TS08-Wireless Connectivity (WiFi & Bluetooth & Cellular)
    [Documentation]     Bluetooth - L2Ping
    [Setup]             Ensure Host Bluetooth Ready    ${HOST_BT_MAC}    13d3:3558
    Given a Bluetooth L2Ping target is available on the host
    When the L2Ping is executed and verified, retried up to 5 times at 3s intervals
    Then the Bluetooth L2Ping should succeed

TS08 Bluetooth BLE Throughput 1M PHY
    [Tags]              TS08-Wireless Connectivity (WiFi & Bluetooth & Cellular)
    [Documentation]     Bluetooth BLE Throughput 1M PHY
    Given a BLE throughput peer is available
    When the BLE throughput test is executed, retried up to 3 times at 5s intervals
    Then the BLE 1M PHY throughput should meet expectations

# --- Wi-Fi: association ------------------------------------------------------

TS08 Wi-Fi Connectivity - 11g (2.4G - BW 20MHz) & Channel Test
    [Tags]              TS08-Wireless Connectivity (WiFi & Bluetooth & Cellular)    WIFIOnlyConfig
    [Documentation]     Wi-Fi Connectivity - 11g (2.4G - BW 20MHz) & Channel Test
    Given a 2.4GHz WiFi access point "TECHNEXION-RDTEST" is available
    When the DUT connects to the 2.4GHz access point
    Then the WiFi connection should be established successfully

TS08 Wifi Connectiviy - 11ac (5G BW 20/40/80Mhz) and Channel Test
    [Tags]              TS08-Wireless Connectivity (WiFi & Bluetooth & Cellular)    WIFIOnlyConfig
    [Documentation]     Wifi Connectiviy - 11ac (5G BW 20/40/80Mhz) and Channel Test
    Given a 5GHz WiFi access point "TECHNEXION-RDTEST-5G" is available
    When the DUT connects to the 5GHz access point across 20/40/80MHz bandwidth and channels
    Then the WiFi connection should be established successfully

# --- Wi-Fi: throughput -------------------------------------------------------

TS08 WIFI Connection and Performance (TX)
    [Tags]              TS08-Wireless Connectivity (WiFi & Bluetooth & Cellular)    WIFIOnlyConfig
    [Documentation]     WIFI Connection and Performance (TX)
    Given the WiFi connection is established
    When the TX throughput is measured using iperf3 over WiFi
    Then the WiFi TX performance should meet expectations

TS08 WIFI Connection and Performance (RX)
    [Tags]              TS08-Wireless Connectivity (WiFi & Bluetooth & Cellular)    WIFIOnlyConfig
    [Documentation]     WIFI Connection and Performance (RX)
    Given the WiFi connection is established
    When the RX throughput is measured using iperf3 over WiFi
    Then the WiFi RX performance should meet expectations

TS08 WIFI Connection and Performance (Bi-Direction)
    [Tags]              TS08-Wireless Connectivity (WiFi & Bluetooth & Cellular)    WIFIOnlyConfig
    [Documentation]     WIFI Connection and Performance (Bi-Direction)
    Given the WiFi connection is established
    When the bi-directional throughput is measured using iperf3 over WiFi
    Then the WiFi bi-directional performance should meet expectations

# --- Wi-Fi: interface --------------------------------------------------------

TS08 WIFI Interface UP/DOWN
    [Tags]              TS08-Wireless Connectivity (WiFi & Bluetooth & Cellular)    WIFIOnlyConfig
    [Documentation]     WLAN - Interface UP/DOWN
    Given the WiFi interface initial state is verified
    When the WiFi interface is set down
    And the WiFi interface is set up with retries
    Then the WiFi interface UP/DOWN transition should succeed

# --- Wi-Fi: AP / tethering modes ---------------------------------------------

TS08 WIFI AP mode configuration with connmanctl
    [Tags]              TS08-Wireless Connectivity (WiFi & Bluetooth & Cellular)    WIFIConfig
    [Documentation]     WIFI AP mode configuration with connmanctl
    [Teardown]          Cleanup Wifi Tether Test
    Given the DUT Wi-Fi tether (AP) mode is activated
    When the ethernet connection is confirmed enabled
    And the host Wi-Fi client connects to the DUT access point
    Then the DUT AP mode with ethernet should work concurrently

#Waived on this rig (consistent with the plain suite): the concurrent test
#asserts the Ethernet connection goes DOWN while Wi-Fi tethering is active, but
#this rig has no way to physically disconnect the Ethernet cable, so that half
#of the check can never be satisfied.
#TS08 WIFI concurrenct mode test with connmanctl
#    [Tags]              TS08-Wireless Connectivity (WiFi & Bluetooth & Cellular)    WIFIConcurrentConfig
#    [Documentation]     WIFI concurrenct mode test with connmanctl
#    [Teardown]          Cleanup Wifi Tether Test
#    Given the DUT Wi-Fi tether (AP) mode is activated
#    When the ethernet connection is confirmed disabled
#    And the host Wi-Fi client connects to the DUT access point
#    Then the DUT Wi-Fi concurrent mode should work

#No SD card slot on PICO-IMX6UL(L) + PICO-PI-FL: neither the SOM nor the baseboard has an
#MMC2 (U-Boot mmc list: eMMC on mmc 0, Wi-Fi SDIO on mmc 1) - not applicable to this
#platform. Waived 2026-10-01 at the rig owner's word.
#TS04 On Board SDCARD Function Test
#    [Tags]              TS04-Storage, USB, PCIE and Expansions    NoNetConfig
#    [Documentation]     On Board SDCARD Function Test
#    Given the on-board SDCARD is accessible
#    When the SDCARD read and write test is executed
#    Then the SDCARD function should work correctly

TS02 CPU Benchmark
    [Tags]              TS02-System Core, Memory & Bootloader    NoNetConfig
    [Documentation]     CPU Benchmark
    Given the device under test is ready for benchmarking
    When the CPU benchmark command is executed
    Then the CPU benchmark results should be recorded

#Commented out 2026-09-17: i.MX7D has no GPU. The SoC provides only the PXP 2D
#engine - there is no 3D core, no GPU library and no DRM/GLES stack to benchmark
#(this board drives a parallel RGB panel through the legacy mxcfb/fbdev path,
#per /proc/cmdline "video=mxcfb0:dev=lcd,800x480@60,if=RGB24"). Not applicable to
#this platform rather than a defect, so the case is parked, not deleted.
#TS03 GPU Benchmark(list GPU Library version)
#    [Tags]              TS03-Multimedia, Display, Touch & Graphics
#    [Documentation]     GPU Benchmark(list GPU Library version)
#    Given the GPU library is available
#    When the 3D Glmark benchmark test is executed
#    Then the GPU benchmark and library version should be recorded

#TS03 LCD panel cases added back 2026-09-18, mirroring the main suite. Renamed
#MIPI -> LCD: this board drives an 800x480 parallel RGB panel through mxcfb/fbdev,
#not a MIPI DSI panel.
TS03 LCD Touch Panel Display Test - Resolution Check, Color Bar Test
    [Tags]              TS03-Multimedia, Display, Touch & Graphics
    [Documentation]     LCD Touch Panel Resolution Check, Color Bar Test
    Given the LCD panel is connected
    When the current resolution is checked
    And the weston service is stopped
    And the color bar test is executed
    Then the weston service should be restarted after testing

TS03 LCD Touch Panel Display Test - Backlight
    [Tags]              TS03-Multimedia, Display, Touch & Graphics
    [Documentation]     LCD Touch Panel Backlight Control
    Given the LCD panel is connected
    When the LCD backlight is swept through its range
    Then each backlight level should read back as set

TS03 LCD Touch Panel Display Test - I2C - Touch
    [Tags]              TS03-Multimedia, Display, Touch & Graphics
    [Documentation]     LCD Touch Panel I2C touch: confirm the driver probed and evtest
    ...                 enumerates it. No human interaction is available on
    ...                 this rig, so this cannot confirm touches themselves
    ...                 are received.
    Given the LCD panel is connected
    When the LCD touch controller is checked
    Then the touch controller should be probed and enumerated

#NOT added as an active case - see the main suite for the full reason: the
#"Play Video & Glmark" case needs a GPU and a VPU, and i.MX7D has neither.

TS03 Disk Benchmark - eMMC
    [Tags]              TS03-Multimedia, Display, Touch & Graphics    NoNetConfig
    [Documentation]     Disk Benchmark (eMMC)
    Given the eMMC storage is accessible
    When the eMMC read and write benchmark is executed
    Then the eMMC benchmark results should be recorded

TS02 Memory Benchmark
    [Tags]              TS02-System Core, Memory & Bootloader    NoNetConfig
    [Documentation]     Memory Benchmark
    Given the device under test is ready for benchmarking
    When the memory benchmark command is executed
    Then the memory benchmark results should be recorded

TS02 Memory Test - memtester - fixed mem size
    [Tags]              TS02-System Core, Memory & Bootloader    NoNetConfig
    [Documentation]     Memory Test - memtester - fixed mem size
    Given the device memory is accessible
    When the memtester test is executed with a fixed memory size
    Then the memory test should complete successfully

TS02 Memory Test - stressapptest
    [Tags]              TS02-System Core, Memory & Bootloader    NoNetConfig
    [Documentation]     Memory stress Test - stressapptest
    Given the device memory is accessible
    When the stressapptest memory stress test is executed
    Then the memory stress test should complete successfully

TS01 SSH connection
    [Tags]              TS01-Software Deployment, OTA & OS Tools
    [Documentation]     SSH connection
    Given the device under test is reachable on the network
    When an SSH connection is established
    Then the SSH connection test should succeed

TS04 USB2.0/3.0 Host 1/2 , USB Type-C OTG-Peripherial
    [Tags]              TS04-Storage, USB, PCIE and Expansions    NoNetConfig
    [Documentation]     USB2.0/3.0 Host 1/2 , USB Type-C OTG-Peripherial
    Given USB devices are connected to the DUT
    When the USB read and write test is executed across Host 1/2 and Type-C OTG
    Then the USB devices should function correctly

#Commented out 2026-09-17: i.MX7D has no HDMI controller, so there is no HDMI
#audio endpoint to route to either. (i.MX6 carried the mxc_hdmi block and the
#8M-series a DesignWare HDMI TX; i.MX7D has neither.)
#TS05 HDMI Audio Test
#    [Tags]              TS05-Audio Interfaces & Sample Rates    NoNetConfig
#    [Documentation]     HDMI-audio
#    Given an HDMI display with audio support is connected
#    When the HDMI audio test is executed
#    Then the HDMI audio output should function correctly

#Commented out 2026-09-17: i.MX7D has no HDMI output - there is no EDID to parse
#and no hot-plug-detect state to read. This board's only display path is the
#parallel RGB panel on the PI baseboard, driven through legacy mxcfb/fbdev
#("video=mxcfb0:dev=lcd,800x480@60,if=RGB24" in /proc/cmdline). If panel coverage
#is wanted later it needs a new RGB/fbdev case, not this HDMI one.
#TS03 HDMI Display Test - EDID, Resolution Check, Color Bar Test
#    [Tags]              TS03-Multimedia, Display, Touch & Graphics
#    [Documentation]     HDMI EDID
#    Given an HDMI display is connected
#    When the HDMI EDID is parsed
#    And the current resolution is checked
#    And the weston service is stopped
#    And the color bar test is executed
#    Then the weston service should be restarted after testing

#Commented out 2026-09-17: this case needs BOTH a GPU (Glmark) and a VPU, and
#i.MX7D has neither - see the note on TS03 GPU Benchmark above.
#TS03 HDMI Display Test - Play Video & Glmark
#    [Tags]              TS03-Multimedia, Display, Touch & Graphics
#    [Documentation]     HDMI LCD Display - Play Video & Glmark
#    Given the GPU and VPU are ready for playback testing
#    When a short GPU Glmark test is played
#    And a short VPU video clip is played
#    Then the HDMI display should render video and graphics correctly

#Commented out 2026-09-17: i.MX7D has no VPU. Unlike i.MX6 (CODA960) and the
#8M-series (Hantro/VC8000), i.MX7D ships no video codec block at all, so there is
#no hardware decode path to exercise - only software decode, which is not what
#this case is for. Parked, not deleted.
#TS03 VPU Decode Test
#    [Tags]              TS03-Multimedia, Display, Touch & Graphics
#    [Documentation]     Video Decode
#    Given a video clip is available for decoding
#    When the video decode test is executed
#    Then the video should decode correctly

#Commented out 2026-09-17: i.MX7D has no VPU - see the note on VPU Decode above.
#TS03 VPU Encode Test
#    [Tags]              TS03-Multimedia, Display, Touch & Graphics
#    [Documentation]     Video Encode
#    Given a raw video file is available for encoding
#    When the raw file is checked
#    And the video encode test is executed
#    Then the video should encode correctly

TS05 Audio Jack Test
    [Tags]              TS05-Audio Interfaces & Sample Rates    NoNetConfig
    [Documentation]     Audio Jack / Speaker headers
    ...                 Share the same test case TN35, use the headphone set for test
    Given a headphone set is connected to the audio jack
    When the audio codec PCM volume is controlled
    And the audio jack test is executed
    Then the audio jack/speaker headers should function correctly

TS05 Audio Codec Sample Rate Test
    [Tags]              TS05-Audio Interfaces & Sample Rates
    [Documentation]     Audio Codec Sample Rate Test
    Given the audio codec is accessible
    When the audio codec PCM volume is controlled
    And the audio codec sample rate test is executed
    Then the audio codec should support the correct sample rates

TS02 System Info Check
    [Tags]              TS02-System Core, Memory & Bootloader
    [Documentation]     SOM and baseboard Information
    Given the device under test is accessible
    When the SOM and baseboard system information is checked
    Then the system information should be reported correctly

TS02 Capture System Errors Using dmesg on Error Events
    [Tags]              TS02-System Core, Memory & Bootloader    NoNetConfig
    [Documentation]     Capture System Errors Using dmesg on Error Events
    Given the device under test is running
    When the dmesg log is dumped
    Then any system errors should be captured and reported

TS02 System Boot Time Test
    [Tags]              TS02-System Core, Memory & Bootloader
    [Documentation]     System Boot Time Test
    Given the device under test is powered off
    When the device is power cycled and relogin is performed
    Then the system boot time should be recorded

TS06 CAN Bus - Transmission
    [Tags]              TS06-Industrial Peripherals & Low-Speed I/O    NoNetConfig
    [Documentation]     CAN BUS - transmission
    Given the CAN bus interface is available
    When a classic CAN bus transmission is performed
    Then the CAN bus transmission should succeed

TS06 GPIO-LED - LED2
    [Tags]              TS06-Industrial Peripherals & Low-Speed I/O    NoNetConfig
    [Documentation]     GPIO-LED - LED2
    Given the GPIO-LED2 is accessible
    When the GPIO-LED2 function is tested
    Then the LED2 behavior should be verified

TS06 GPIO - PINS mapping correctness
    [Tags]              TS06-Industrial Peripherals & Low-Speed I/O    NoNetConfig
    [Documentation]     GPIO - PINS mapping correctness
    Given the GPIO ports are accessible
    When the GPIO port mapping information is dumped
    Then the GPIO pin mapping should be correct

TS06 SPI Bus Loopback Test
    [Tags]              TS06-Industrial Peripherals & Low-Speed I/O    NoNetConfig
    [Documentation]     SPI Bus Loopback Test
    Given the SPI device is accessible
    When the SPI bus loopback test is executed
    Then the SPI test results should be reported in the HTML table

#Added 2026-09-18. I2c_Bus_Test.robot shipped with this suite from edm-imx6 and is
#imported by Common_Params, but no test case had ever called it - the library was
#dead code. Scan only: it enumerates the buses with `i2cdetect -l` and walks each
#one until it finds the expected EEPROM row, which is non-destructive.
#
#The inherited TN134 PI-TEST addresses turn out to be correct for this fixture -
#confirmed on the DUT 2026-09-18, i2c-0 (30a20000.i2c) reports exactly
#"50: 50 51 52 53", matching ${Desired_Pattern} unchanged. (i2c-1 carries a second
#set at 0x54-0x57, the old IMX6 addresses; i2c-2 does not exist on this SoC.)
#
#The library's EEPROM keywords - I2C EEPROM write / Write All Zero / Write All Ones
#and I2C EEPROM Value Verification - are deliberately NOT wired up here: they blank
#EEPROM contents with 0x00/0xff, and the two verify patterns are currently identical
#all-ff strings, so verification can only pass after Write All Ones. Enable those
#only once that is sorted and the fixture is known to be expendable.
TS06 I2C Bus Scanning
    [Tags]              TS06-Industrial Peripherals & Low-Speed I/O    NoNetConfig
    [Documentation]     I2C bus enumeration and EEPROM presence scan
    Given the I2C buses are enumerated
    When each I2C bus is scanned for the expected EEPROM addresses
    Then the target I2C bus should be identified

#Added 2026-09-18 at the rig owner's request. Writes BOTH EEPROM banks
#(i2c-1 0x50-0x53 and i2c-2 0x54-0x57) with 0x00, reads back and verifies, then
#repeats with 0xff. Two fills rather than one: a single pattern could pass against
#an EEPROM already sitting in that state, or against a bus that silently drops
#writes - only changing the contents both ways proves a real read/write path.
#
#NOTE this case is destructive by design: it overwrites offsets 0x00-0x0f and
#0xf0-0xff on all eight EEPROMs. They are dedicated test points on the PI fixture,
#not production data. It is also slow - i2cset is one byte per console call.
TS02 I2C Dual EEPROM Read/Write Verification
    [Tags]              TS02-System Core, Memory & Bootloader    NoNetConfig
    [Documentation]     Dual-bank I2C EEPROM write/read-back verification
    Given the dual I2C EEPROM banks are present
    When each EEPROM bank is written and read back with both fill patterns
    Then the EEPROM contents should match what was written

#Re-enabled 2026-10-05: the FT232H is fitted and its C-bus wired to the DUT GPIO header
#(pin pairs measured that day - see Gpio_Control_Test.robot). Since 2026-10-06 the FT232H is
#GPIO-only: the reserved-UART test below has its own USB-UART adapter. The teardown still
#hands the chip back to its serial driver.
TS06 GPIO PIN Test - Input/Output Mode
    [Tags]              TS06-Industrial Peripherals & Low-Speed I/O    NoNetConfig
    [Documentation]     Verify GPIO operation and always return FT232H to UART mode.
    #[Setup] replaces the suite Test Setup, so Prepare DUT For Test (root shell on the
    #console) has to be called here too - without it a logged-out console took every
    #gpioget/stty as a login name (2026-10-05).
    [Setup]             Run Keywords    Prepare DUT For Test    AND    Initialize GPIO Mode
    [Teardown]          Release FT232H GPIO Mode
    Given the FT232H is in GPIO mode
    When the GPIO pin input/output operation is verified
    Then the GPIO pins should behave correctly and FT232H returns to UART mode

#Re-enabled 2026-09-18: the host-side adapter is now fitted (FTDI USB HS SERIAL
#CONVERTER, serial FT0EEN34, pinned by udev to /dev/ttyEXTUART). The DUT-side node
#was confirmed empirically the same day by writing a distinct marker to each
#candidate and watching the host adapter: only ttymxc5 arrived; ttymxc6 and the
#console ttymxc4 produced nothing. The inherited /dev/ttymxc1 was wrong for this SoC.
#VALIDATED 2026-09-18: passes in both directions with different patterns asserted
#at each far end (see the note in the main suite for the captured evidence).
TS06 Reserved UART Function Check
    [Tags]              TS06-Industrial Peripherals & Low-Speed I/O    NoNetConfig
    [Documentation]     Verify bidirectional reserved-UART: DUT /dev/ttymxc2 (UART3) <-> rig USB-UART adapter FT0EBIRK (/dev/ttyEXTUART).
    [Setup]             Run Keywords    Prepare DUT For Test    AND    Open Test Uart Port
    [Teardown]          Run Keyword And Ignore Error    Close Test Uart Port
    Given the reserved test UART port is open
    When a test pattern is sent to the external UART
    And a test pattern is received from the external UART
    Then the bidirectional UART communication should succeed

#Added 2026-10-29 at the rig owner's request, after standalone validation on 6.18 and 6.6.
#Every free PWM channel is exported, set to period 10000 ns / duty_cycle 6000 ns /
#enable 1, read back with cat and from /sys/kernel/debug/pwm, then disabled and
#unexported again. A chip another driver holds (pwmchip0 = 2088000.pwm, the LCD
#backlight) refuses the export and is logged as skipped. See Resources/Pwm_Test.robot.
TS06 PWM
    [Tags]              TS06-Industrial Peripherals & Low-Speed I/O    NoNetConfig
    [Documentation]     PWM from the Linux shell: export, set period/duty_cycle/enable, read back with cat and debugfs, restore
    Given the PWM controllers are listed in /sys/class/pwm
    When each free PWM channel is exported, set and read back with cat and debugfs
    Then every PWM value should read back as written and each channel should be restored

#edm-imx6/Fairy does not support the TEVS vision toolchain - not applicable to this platform.
#TS09 Check VizionSDK & VizionViewer tools
#    [Tags]              TS09-VisionSystem(TEVS Cameras)    NoNetConfig
#    [Documentation]     Check VizionSDK & VizionViewer tools
#    Given the vision toolchain should be installed
#    When the VizionSDK and VizionViewer packages are checked
#    Then the vision tools should be present

#edm-imx6/Fairy has no TEVS camera hardware/CSI connectors for this feature - not applicable to this platform. Waived 2026-09-12.
#TS09 CSI1 TEVS Camera Test For All TEVS/VLS
#    [Tags]              TS09-VisionSystem(TEVS Cameras)
#    [Documentation]     TEVS Camera Test For All TEVS/VLS
#    Given a TEVS camera is connected on CSI1
#    When the CSI1 camera is probed, captured and previewed at each resolution
#    Then the CSI1 camera should deliver usable frames

#TS09 CSI2 TEVS Camera Test For All TEVS/VLS
#    [Tags]              TS09-VisionSystem(TEVS Cameras)
#    [Documentation]     TEVS Camera Test For All TEVS/VLS
#    Given a TEVS camera is connected on CSI2
#    When the CSI2 camera is probed, captured and previewed at each resolution
#    Then the CSI2 camera should deliver usable frames

# Extra vs the main suite (kept at Lance's request): powers the board off, then power-cycles back.

TS07 10/100M LAN - Wake on LAN
    [Tags]              TS07-Wired Networking    WiredNetConfig
    [Documentation]     10/100M LAN - Wake on LAN
    ${dut_mac}=    Given the DUT MAC address is obtained
    And Wake on LAN is enabled and the DUT is set to sleep
    When a magic packet is sent to wake the DUT via Ethernet    ${dut_mac}
    Then the DUT Ethernet network should recover after Wake on LAN

TS10 10/100M LAN - Suspend/Resume and check ethernet function
    [Tags]              TS10-Power Management    WiredNetConfig
    [Documentation]     Suspend/Resume and check ethernet function
    Given the DUT is set to sleep via console with retries
    When the DUT is woken up from sleep
    Then the Ethernet interface should remain functional after resume

TS10 WIFI PM suspend/resume test
    [Tags]              TS10-Power Management    WIFIConfig
    [Documentation]     WIFI PM suspend/resume test
    Given the DUT is set to sleep via console with retries
    When the DUT is woken up from sleep
    Then the WiFi interface should remain functional after resume

# --- Bluetooth ---------------------------------------------------------------

TS02 Watch Dog Timer
    [Tags]              TS02-System Core, Memory & Bootloader    NoNetConfig
    [Documentation]     Watch Dog Timer
    Given the watchdog is available via devfs
    When the watchdog is enabled via devfs
    And the watchdog is triggered via the test command line
    Then the watchdog timer should reset the device as expected

TS12 Idle Behaviour - System At Rest
    [Tags]              TS12-Stress, Reliability & Performance    NoNetConfig
    [Documentation]     Reboot, settle, then watch the board do nothing and check it complies.
    Given the DUT has been rebooted and left to settle at rest
    When the board is watched doing nothing for the idle window
    Then the board should stay quiet with no interrupt storm, leaks or errors

#warm reboots and 20 cold boots, each cold boot costing ~28s of boot time before
#the check even starts, so together they dominate a full run.
#
#Worth knowing before re-enabling: they are also the flaky ones. Two full runs on
#the same code and the same 6.6 image scored 4/4 then 2/4 on this group, so a
#single run cannot score them - the failures seen were a cold boot that never
#reached a login prompt within 240s, and hci0 missing after a warm reset. That is
#the same DUT-darks-or-hangs signature tracked on the other rig, not a porting
#defect. TS12 Idle Behaviour is deliberately left ENABLED below: it is cheap and
#still exercises the at-rest checks.
#ReliabilityLoop marks the three long TS12 loops (suspend/resume, reset, cold boot) so a
#run can leave them out with --skip ReliabilityLoop and still run TS12 Idle Behaviour.
TS12 Full Device suspend/resume Test - 10 times
    [Tags]              TS12-Stress, Reliability & Performance    NoNetConfig    ReliabilityLoop
    [Documentation]     Full Device suspend/resume Test - 10 times
    Given the DUT is running
    When the DUT is suspended and resumed repeatedly    ${TS12_SUSPEND_LOOPS}
    Then every suspend/resume cycle should recover
#
TS12 Full Device Reset Test - 10 times
    [Tags]              TS12-Stress, Reliability & Performance    NoNetConfig    ReliabilityLoop
    [Documentation]     Full Device Reset Test - 10 times
    Given the DUT is running
    When the DUT is rebooted repeatedly    ${TS12_REBOOT_LOOPS}
    Then every reboot should come back up
#
TS12 System Cold Boot (Power Cycle) - 20 times
    [Tags]              TS12-Stress, Reliability & Performance    NoNetConfig    ReliabilityLoop
    [Documentation]     System Cold Boot (Power Cycle) - 20 times
    Given the DUT power relay is available
    When the DUT is fully power-cycled repeatedly    ${TS12_COLD_BOOT_LOOPS}
    Then every cold boot should come back up

TS02 Software Shutdown
    [Tags]              TS02-System Core, Memory & Bootloader
    [Documentation]     Software Shutdown
    Given the device under test is running
    When the poweroff command is sent via serial console
    Then the console log should contain the power-down keyword
    [Teardown]          the device is power cycled and relogin is performed

*** Keywords ***
## Gherkin/BDD step definitions - each step forwards to the main suite's keyword(s)
## with identical arguments so test behaviour and log output are unchanged. Narrative
## Given/Then steps are No Operation.

# --- generic narrative steps (reused) ---------------------------------------
the device under test is running
    No Operation

the DUT is running
    No Operation

the device under test is accessible
    No Operation

the device under test is ready for benchmarking
    No Operation

the device memory is accessible
    No Operation

# TS00 download
a test image is published on the Jenkins server
    No Operation

the test image is downloaded from the Jenkins server via SCP
    Download Image From Remote Server Using SCP

the image should be available on the test host for flashing
    No Operation

# TS01 bmaptool flash
the downloaded image is ready to write to the DUT
    No Operation

the serial port is released
    #The handover happens inside the write step below, which is the only place
    #that can also guarantee the port is handed back. Releasing it here read
    #well as a sentence, but a flash that failed never reached the reopen step
    #and left the port shut for the rest of the run.
    No Operation

the image is written to the DUT with bmaptool
    Flash Image With Managed Serial Ports

the serial port is reopened
    #Guaranteed by the write step's FINALLY, whether or not it succeeded.
    No Operation

the DUT should boot the freshly flashed image
    No Operation

# TS02 MAC ID check
the device under test is powered on and accessible
    No Operation

the Ethernet MAC address is checked
    Ethernet MAC Check

the WIFI MAC address is checked
    WIFI MAC Check

the BT MAC address is checked
    BT MAC Check

all MAC addresses should be valid and correctly reported
    No Operation

# TS06 UART console check
the device console is accessible
    No Operation

the console state is checked via dmesg
    Check Console State Dmesg

the console ID is checked in the virtual filesystem directory
    Check Console ID in virtual filesystem directory

the UART console should be verified
    No Operation

# TS02 Enter Uboot Mode
the device is ready to enter Uboot mode
    No Operation

the device enters Uboot mode and the Uboot prompt is checked
    Enter Uboot Mode then Check Uboot prompt and boot

the device should boot successfully
    No Operation

# TS02 Software Reboot
the reboot command is sent and the reboot state is checked
    Send Reboot command then Check Reboot State And Relogin

the device should relogin successfully
    No Operation

# TS07 Ethernet Interface UP/DOWN
the Ethernet interface is available
    No Operation

the Ethernet interface is set down
    ETH Interface DOWN Test

the Ethernet interface is set up
    ETH Interface UP Test

the Ethernet interface UP/DOWN transition should succeed
    No Operation

# TS07 DHCP ICMP Ping
the Ethernet interface has a DHCP-assigned IPv4 address
    No Operation

an ICMP ping is performed over IPv4
    IPv4 Ping Test

the Ethernet interface has a DHCP-assigned IPv6 address
    No Operation

an ICMP ping is performed over IPv6
    IPv6 Ping Test

the ping should succeed
    No Operation

# TS07 Auto-Negotiation
the Ethernet interface supports Auto-Negotiation
    No Operation

the link speed is set to 10Mb and throughput is measured
    Set 10Mb Test
    ETH Iperf3 10Base Tx Test

the link speed is set to 100Mb and throughput is measured
    Set 100Mb Test
    ETH Iperf3 100Base Tx Test

the link speed is set to 1000Mb and throughput is measured
    Set 1000Mb Test
    ETH Iperf3 Tx Test

auto-negotiation brings the link back at the top speed
    Auto-Negotiate Ethernet To Top Speed

the Auto-Negotiation and LED indicators should be verified across all speeds
    No Operation

# TS07 TX/RX/Bi performance
the Ethernet link is established
    No Operation

the TX (upload) throughput is measured using iperf3
    ETH Iperf3 Tx Test

the TX performance should meet expectations
    No Operation

the RX (download) throughput is measured using iperf3
    ETH Iperf3 Rx Test

the RX performance should meet expectations
    No Operation

the bi-directional throughput is measured using iperf3
    ETH Iperf3 Bidirection Test

the bi-directional performance should meet expectations
    No Operation

# TS07 Wake on LAN
the DUT MAC address is obtained
    ${mac}=    Get DUT MAC
    RETURN    ${mac}

Wake on LAN is enabled and the DUT is set to sleep
    Set Wake On Lan and Set DUT to Sleep

a magic packet is sent to wake the DUT via Ethernet
    [Arguments]    ${mac}
    Wake Up DUT via Ethernet Magic Packet    ${mac}

the DUT Ethernet network should recover after Wake on LAN
    Verify Wake On Lan Network Recovery

# TS10/TS10-WIFI Suspend/Resume
the DUT is set to sleep via console with retries
    Wait Until Keyword Succeeds    3x    3    Set Resume DUT from Console And Set DUT to Sleep

the DUT is woken up from sleep
    Wake Up DUT from Sleep
    Sleep    3

the Ethernet interface should remain functional after resume
    Ethernet Interface Check

the WiFi interface should remain functional after resume
    #Wait for wlan0 to re-associate and get a DHCP lease BEFORE pinging. Waking
    #from suspend leaves the radio down for far longer than the 3s the wake step
    #sleeps, so pinging straight away failed with "Network is unreachable" - a
    #timing artefact, not a Wi-Fi fault (plain Wi-Fi passes all 7 TS08 tests).
    #Wait For Wifi Network Recovery already existed in Suspend_Resume_Eth_Check
    #for exactly this, documented against this very symptom, but nothing ever
    #called it. It polls for an inet address and a gateway ping and returns the
    #instant both pass, so this costs nothing when the radio comes back quickly.
    Wait For Wifi Network Recovery
    Wifi Interface Check

# TS08 Bluetooth
the Bluetooth interface initial state is verified
    BT Init State Check

the Bluetooth interface is set down
    BT Interface Down Test

the Bluetooth interface is set up
    BT Interface Up Test

the Bluetooth interface UP/DOWN transition should succeed
    No Operation

a Bluetooth L2Ping target is available on the host
    No Operation

the L2Ping is executed and verified, retried up to 5 times at 3s intervals
    Wait Until Keyword Succeeds    5x    3s    Execute L2Ping And Verify

the Bluetooth L2Ping should succeed
    No Operation

a BLE throughput peer is available
    No Operation

the BLE throughput test is executed, retried up to 3 times at 5s intervals
    Wait Until Keyword Succeeds    3x    5      BLE throughput Test

the BLE 1M PHY throughput should meet expectations
    No Operation

# TS08 Wi-Fi association
a 2.4GHz WiFi access point "TECHNEXION-RDTEST" is available
    No Operation

the DUT connects to the 2.4GHz access point
    Wifi Connection test    TECHNEXION-RDTEST

a 5GHz WiFi access point "TECHNEXION-RDTEST-5G" is available
    No Operation

the DUT connects to the 5GHz access point across 20/40/80MHz bandwidth and channels
    Wifi Connection test    TECHNEXION-RDTEST-5G

the WiFi connection should be established successfully
    No Operation

# TS08 Wi-Fi throughput
the WiFi connection is established
    No Operation

the TX throughput is measured using iperf3 over WiFi
    Wifi Iperf3 Tx Test

the WiFi TX performance should meet expectations
    No Operation

the RX throughput is measured using iperf3 over WiFi
    Wifi Iperf3 Rx Test

the WiFi RX performance should meet expectations
    No Operation

the bi-directional throughput is measured using iperf3 over WiFi
    Wifi Iperf3 Bidirection Test

the WiFi bi-directional performance should meet expectations
    No Operation

# TS08 Wi-Fi interface
the WiFi interface initial state is verified
    WIFI Init State Check

the WiFi interface is set down
    WIFI Interface Down Test

the WiFi interface is set up with retries
    Wait Until Keyword Succeeds     3x    3s    WIFI Interface Up Test

the WiFi interface UP/DOWN transition should succeed
    No Operation

# TS08 Wi-Fi AP / concurrent
the DUT Wi-Fi tether (AP) mode is activated
    Wifi Tether Mode Activate

the ethernet connection is confirmed enabled
    Ethernet Connection Should Be Enabled
    Sleep    3

the ethernet connection is confirmed disabled
    Ethernet Connection Should Be Disabled
    Sleep    10

the host Wi-Fi client connects to the DUT access point
    Wifi Client Connect Test
    Sleep    5

the DUT AP mode with ethernet should work concurrently
    No Operation

the DUT Wi-Fi concurrent mode should work
    No Operation

# TS04 SDCARD
the on-board SDCARD is accessible
    No Operation

the SDCARD read and write test is executed
    SDCARD Read And Write Test

the SDCARD function should work correctly
    No Operation

# TS02/TS03 benchmarks
the CPU benchmark command is executed
    Run CPU benchmark Command

the CPU benchmark results should be recorded
    No Operation

the GPU library is available
    No Operation

the 3D Glmark benchmark test is executed
    3D Glmark Benchmark Test

the GPU benchmark and library version should be recorded
    No Operation

the eMMC storage is accessible
    No Operation

the eMMC read and write benchmark is executed
    Emmc Read And Write Test

the eMMC benchmark results should be recorded
    No Operation

the memory benchmark command is executed
    Run memory benchmark Command

the memory benchmark results should be recorded
    No Operation

# TS02 Memory tests
the memtester test is executed with a fixed memory size
    Memtester Test

the memory test should complete successfully
    No Operation

the stressapptest memory stress test is executed
    Stressapptest Test

the memory stress test should complete successfully
    No Operation

# TS01 SSH
the device under test is reachable on the network
    No Operation

an SSH connection is established
    SSH connection test

the SSH connection test should succeed
    No Operation

# TS04 USB
USB devices are connected to the DUT
    No Operation

the USB read and write test is executed across Host 1/2 and Type-C OTG
    USB Devices Read and Write Test

the USB devices should function correctly
    No Operation

# TS05 Audio
an HDMI display with audio support is connected
    No Operation

the HDMI audio test is executed
    HDMI Audio Test

the HDMI audio output should function correctly
    No Operation

a headphone set is connected to the audio jack
    No Operation

the audio codec PCM volume is controlled
    Audio Codec PCM Volume Control

the audio jack test is executed
    Audio Jack Test

the audio jack/speaker headers should function correctly
    No Operation

the audio codec is accessible
    No Operation

the audio codec sample rate test is executed
    Audio Codec Sample Rate Test

the audio codec should support the correct sample rates
    No Operation

# TS03 HDMI Display / VPU
an HDMI display is connected
    No Operation

the HDMI EDID is parsed
    Parse HDMI EDID

the current resolution is checked
    Cur Resolution Check

the weston service is stopped
    Stop the weston service

# TS03 LCD panel
the LCD panel is connected
    Check LCD Panel Connected

the LCD backlight is swept through its range
    LCD Panel Backlight Control

each backlight level should read back as set
    No Operation

the LCD touch controller is checked
    LCD Panel Touch Check

the touch controller should be probed and enumerated
    No Operation

the color bar test is executed
    Color Bar Test

the weston service should be restarted after testing
    Sleep    3
    Start the weston service

the GPU and VPU are ready for playback testing
    No Operation

a short GPU Glmark test is played
    GPU Short Test Play

a short VPU video clip is played
    VPU Short Test Clip Play

the HDMI display should render video and graphics correctly
    No Operation

a video clip is available for decoding
    No Operation

the video decode test is executed
    Video Decode Test

the video should decode correctly
    No Operation

a raw video file is available for encoding
    No Operation

the raw file is checked
    Check RAW File

the video encode test is executed
    Video Encode Test

the video should encode correctly
    No Operation

# TS02 System Info / dmesg / Boot Time / Watchdog
the SOM and baseboard system information is checked
    System Info Check

the system information should be reported correctly
    No Operation

the dmesg log is dumped
    Dump Dmesg Info

any system errors should be captured and reported
    No Operation

the device under test is powered off
    No Operation

the device is power cycled and relogin is performed
    Power Cycle And Relogin

the system boot time should be recorded
    No Operation

the watchdog is available via devfs
    No Operation

the watchdog is enabled via devfs
    Enable The Watchdog Via Devfs

the watchdog is triggered via the test command line
    Trigger The Watchdog Via Test Commandline

the watchdog timer should reset the device as expected
    No Operation

# TS12 Reliability
the DUT has been rebooted and left to settle at rest
    No Operation

the board is watched doing nothing for the idle window
    Idle Behaviour Test

the board should stay quiet with no interrupt storm, leaks or errors
    No Operation

the DUT power relay is available
    No Operation

the DUT is fully power-cycled repeatedly
    [Arguments]    ${loops}
    Full device ON OFF    ${loops}

every cold boot should come back up
    No Operation

the DUT is rebooted repeatedly
    [Arguments]    ${loops}
    Full device reboot    ${loops}

every reboot should come back up
    No Operation

the DUT is suspended and resumed repeatedly
    [Arguments]    ${loops}
    Full device Suspend Wake Up Test    ${loops}

every suspend/resume cycle should recover
    No Operation

# TS06 CAN / GPIO / SPI / UART
the CAN bus interface is available
    No Operation

a classic CAN bus transmission is performed
    Classic Canbus Test

the CAN bus transmission should succeed
    No Operation

the GPIO-LED2 is accessible
    No Operation

the GPIO-LED2 function is tested
    GPIO_LED_Test

the LED2 behavior should be verified
    No Operation

the GPIO ports are accessible
    No Operation

the GPIO port mapping information is dumped
    Dump GPIO Port Mapping info

the GPIO pin mapping should be correct
    No Operation

the SPI device is accessible
    No Operation

the SPI bus loopback test is executed
    Spi Device Test

the SPI test results should be reported in the HTML table
    Print SPI Test HTML Table

# TS06 I2C
the I2C buses are enumerated
    No Operation

each I2C bus is scanned for the expected EEPROM addresses
    I2c Bus Scanning Test

the target I2C bus should be identified
    No Operation

the dual I2C EEPROM banks are present
    No Operation

each EEPROM bank is written and read back with both fill patterns
    I2C Dual EEPROM Read Write Verification

the EEPROM contents should match what was written
    No Operation

the FT232H is in GPIO mode
    No Operation

the GPIO pin input/output operation is verified
    GPIO Pin IO Verification

the GPIO pins should behave correctly and FT232H returns to UART mode
    No Operation

the reserved test UART port is open
    No Operation

a test pattern is sent to the external UART
    Send Test Pattern to Ext Uart Test

a test pattern is received from the external UART
    Receive Test Pattern from Ext Uart Test

the bidirectional UART communication should succeed
    No Operation

# TS06 PWM
the PWM controllers are listed in /sys/class/pwm
    No Operation

each free PWM channel is exported, set and read back with cat and debugfs
    PWM Sysfs Test

every PWM value should read back as written and each channel should be restored
    No Operation

# TS09 Vision / Cameras
the vision toolchain should be installed
    No Operation

the VizionSDK and VizionViewer packages are checked
    Check VizionViewer SDK packages

the vision tools should be present
    No Operation

a TEVS camera is connected on CSI1
    No Operation

the CSI1 camera is probed, captured and previewed at each resolution
    CSI Cam Test    CSI1    1-0048    mxc_isi.0

the CSI1 camera should deliver usable frames
    No Operation

a TEVS camera is connected on CSI2
    No Operation

the CSI2 camera is probed, captured and previewed at each resolution
    CSI Cam Test    CSI2    4-0048    mxc_isi.1

the CSI2 camera should deliver usable frames
    No Operation

# TS02 Software Shutdown
the poweroff command is sent via serial console
    SerialLibrary.Write Data    poweroff${\n}
    #The Sleep is part of the main suite's sequence (and pico-imx8mm / edm-g-8mp
    #run it too) - it lets the command reach the DUT before Read Until starts
    #consuming. It was missing here, so this step did NOT behave identically to
    #the main suite despite the claim at the top of this section. Added 2026-09-18.
    Sleep    1

the console log should contain the power-down keyword
    ${poweroff_log}=    SerialLibrary.Read Until    ${PWR_DOWN_KEYWORD}
    Log    ${poweroff_log}    console=${DEBUG_LOG}
    Should Contain    ${poweroff_log}    ${PWR_DOWN_KEYWORD}
