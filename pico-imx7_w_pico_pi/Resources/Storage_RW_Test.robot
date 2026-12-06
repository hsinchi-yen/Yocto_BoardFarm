*** Settings ***
Resource          ../Resources/Common_Params.robot
Library         Collections

*** Variables ***
${TEST_SIZE}=        200m
#Upper bound for a single fio run, used by Execute Fio Read/Write Test. Generous
#on purpose: it only bounds a hang. The slowest medium here is the SD card at
#~2.6 MB/s, where a 200m pass takes ~77s, so 60s was far too tight.
${FIO_TIMEOUT}=      600
#fio on this board (3.36) completes the run cleanly but does not emit the
#"Disk stats (read/write):" line for these raw mmc block devices, so keying on
#it gave a false failure. "Run status group 0 (all jobs):" is fio's end-of-run
#summary header, printed for both read and write passes, so it's the reliable
#completion marker here.
${CHK_WORD}=         Run status group 0 (all jobs):
#SATA read/write speed floor (MB/s). Measured ~113 MB/s read on this i.MX6 board
#with an ADATA SU800 - the i.MX6 SATA controller is the bottleneck, not the SSD.
#The floor is ~90% of that demonstrated speed; a drive below it is flagged as
#defective. Set per-board.
${SATA_READ_MIN_MBPS}     100
${SATA_WRITE_MIN_MBPS}    90
#sd mmc in imx8mp mmc1
#SD card slot. Corrected 2026-09-18 from /dev/mmcblk1 + mmc1, which were wrong for
#this board in a way that produced a GREEN test that never touched an SD card:
#  - mmc1 here is the SDIO bus for the QCA9377 Wi-Fi module, not the SD slot
#    (dmesg: "mmc1: queuing unknown CIS tuple", device mmc1:0001). Its ios happens
#    to read 50 MHz / sd high-speed / 3.30 V too, so every bus assertion below
#    passed while describing the Wi-Fi link.
#  - /dev/mmcblk1 does not exist at all, and `fio --filename=` CREATES a regular
#    file when the path is missing - so the read/write test benchmarked a file in
#    /dev on the eMMC rootfs and reported success.
#Per the schematic the SD card is mmcblk0, confirmed on the DUT: 29.1 G with p1/p2,
#and /sys/kernel/debug/mmc0/ios reads clock 50000000 Hz, timing spec 2 (sd
#high-speed), signal voltage 0 (3.30 V) - the values this test actually wants.
${SDCARD_LOC}=       /dev/mmcblk0
${SDCARD_BUSINFO}=   /sys/kernel/debug/mmc0/ios

#emmc in imx8mp mmc2
${EMMC_FILE_LOC}=    /home/root/testfile.tmp
${EMMC_BUSINFO}=     /sys/kernel/debug/mmc2/ios 

#Nvme storage in imx8mp
${NVME_LOC}=         /dev/nvme0n1
#lspci in yocto 4.0 
#${LSPCI_CMD}=        /usr/sbin/lspci
#lspci in yocto 5.0
${LSPCI_CMD}=        lspci

*** Keywords ***
USB Devices Read And Write Test 
    @{test_blks}=    Get Mounted USB Devices
    
    FOR    ${test_blk}    IN    @{test_blks}
        Execute Fio Read Test    ${test_blk}
        Sleep    1
        Execute Fio Write Test   ${test_blk}
        Sleep    1
        Get USB Device Info    ${test_blk}
    END

SATA Devices Read And Write Test
    [Documentation]    Same raw-device fio read/write method as the USB storage
    ...                test, targeted at the connected SATA SSD/HDD. A SATA drive
    ...                enumerates as /dev/sdX just like USB, so it is selected by
    ...                transport (lsblk TRAN column = sata) to avoid also hitting
    ...                the USB sticks.
    @{test_blks}=    Get Mounted SATA Devices
    Should Not Be Empty    ${test_blks}
    ...    No SATA (transport=sata) block device found - is the SSD/HDD connected?
    FOR    ${test_blk}    IN    @{test_blks}
        Get SATA Device Info    ${test_blk}
        Execute SATA Fio Read Test     ${test_blk}
        Sleep    1
        Execute SATA Fio Write Test    ${test_blk}
        Sleep    1
    END

Execute SATA Fio Read Test
    [Documentation]    Same raw fio read as the USB test, plus a speed floor:
    ...                a read below ${SATA_READ_MIN_MBPS} MB/s is flagged defective.
    [Arguments]    ${location}
    SerialLibrary.Write Data    fio --loops=1 --size=${TEST_SIZE} --filename=${location} --stonewall --ioengine=libaio --direct=1 --name=Seqread --bs=1m --rw=read${\n}
    ${Seq_read_log}=    SerialLibrary.Read Until    ${TERMINATOR}
    Log    ${Seq_read_log}    console=${DEBUG_LOG}
    Should Contain    ${Seq_read_log}    ${CHK_WORD}
    ${mbps}=    Parse Fio MBps    ${Seq_read_log}    READ
    Log    SATA read speed: ${mbps} MB/s (floor ${SATA_READ_MIN_MBPS} MB/s)    console=${DEBUG_LOG}
    Should Be True    ${mbps} >= ${SATA_READ_MIN_MBPS}
    ...    SATA read ${mbps} MB/s is below the ${SATA_READ_MIN_MBPS} MB/s floor - drive/interface may be defective

Execute SATA Fio Write Test
    [Documentation]    Same raw fio write as the USB test, plus a speed floor:
    ...                a write below ${SATA_WRITE_MIN_MBPS} MB/s is flagged defective.
    [Arguments]    ${location}
    SerialLibrary.Write Data    fio --loops=1 --size=${TEST_SIZE} --filename=${location} --stonewall --ioengine=libaio --direct=1 --name=Seqwrite --bs=1m --rw=write --allow_mounted_write=1${\n}
    ${Seq_write_log}=    SerialLibrary.Read Until    ${TERMINATOR}
    Log    ${Seq_write_log}    console=${DEBUG_LOG}
    Should Contain    ${Seq_write_log}    ${CHK_WORD}
    ${mbps}=    Parse Fio MBps    ${Seq_write_log}    WRITE
    Log    SATA write speed: ${mbps} MB/s (floor ${SATA_WRITE_MIN_MBPS} MB/s)    console=${DEBUG_LOG}
    Should Be True    ${mbps} >= ${SATA_WRITE_MIN_MBPS}
    ...    SATA write ${mbps} MB/s is below the ${SATA_WRITE_MIN_MBPS} MB/s floor - drive/interface may be defective

Parse Fio MBps
    [Documentation]    Extract the MB/s value from fio's end-of-run summary line,
    ...                e.g. "READ: bw=108MiB/s (113MB/s), ..." -> 113.
    [Arguments]    ${fio_log}    ${direction}
    ${m}=    Get Regexp Matches    ${fio_log}    ${direction}: bw=[\\d.]+\\w+/s \\((\\d+)MB/s\\)    1
    Should Not Be Empty    ${m}    Could not parse ${direction} MB/s from fio output
    ${val}=    Convert To Number    ${m}[0]
    RETURN    ${val}

Get SATA Device Info
    [Documentation]    Read the drive identity and the SATA interface link speed
    ...                (SATA 2.0 negotiates ~3.0 Gbps, SATA 3.0 ~6.0 Gbps) for the
    ...                connected SSD/HDD. Informational, logged to the report.
    [Arguments]    ${location}
    SerialLibrary.Write Data    udevadm info --query=property --name=${location} | grep -iE "ID_MODEL|ID_SERIAL_SHORT|ID_REVISION|ID_BUS|ID_ATA"${\n}
    Sleep    2
    ${sata_info}=    SerialLibrary.Read All Data    UTF-8
    Log    SATA drive ${location} info:\n${sata_info}    console=${DEBUG_LOG}
    #SATA interface negotiated link speed, read straight from the ATA link sysfs.
    SerialLibrary.Write Data    for l in /sys/class/ata_link/link*/sata_spd; do echo "$l = $(cat $l 2>/dev/null)"; done${\n}
    Sleep    2
    ${sata_spd}=    SerialLibrary.Read All Data    UTF-8
    Log    SATA link speed:\n${sata_spd}    console=${DEBUG_LOG}

Get Mounted SATA Devices
    [Documentation]    Return the SATA-transport block disks (e.g. /dev/sda).
    ...                lsblk -S lists SCSI disks; its TRAN column separates sata
    ...                from usb/mmc/nvme, so only the SATA drive is returned.
    @{blks}=    Create List
    SerialLibrary.Write Data   lsblk -S -o NAME,TRAN | grep sata${\n}
    Sleep    1
    ${lsblk_log}=    SerialLibrary.Read All Data    UTF-8
    ${blk_que}=      Get Regexp Matches     ${lsblk_log}    (?m)^sd\\w+
    FOR    ${element}    IN    @{blk_que}
        Log    SATA device: /dev/${element}    console=${DEBUG_LOG}
        Append To List    ${blks}    /dev/${element}
    END
    RETURN    ${blks}

SDCARD Read And Write Test
    [Documentation]    DESTRUCTIVE: Execute Fio Write Test writes RAW to the whole
    ...                ${SDCARD_LOC} disk with --allow_mounted_write=1, so it
    ...                overwrites the card's partition table and contents every run.
    ...                Use a scratch card in this slot, never one holding anything
    ...                worth keeping. Confirmed as the intended behaviour by the rig
    ...                owner 2026-09-18.
    ...
    ...                This became real when ${SDCARD_LOC} was corrected to mmcblk0:
    ...                while it still pointed at the non-existent /dev/mmcblk1, fio
    ...                merely created a regular file there and nothing was destroyed -
    ...                which is also why the test passed without an SD card present.
    ...
    ...                Note the card's partitions are normally auto-mounted under
    ...                /run/media; the raw write goes in underneath them.
    SDCARD Availability Check
    SDCARD Sdio Bus Info Check
    Execute Fio Read Test    ${SDCARD_LOC}
    Execute Fio Write Test   ${SDCARD_LOC}

SDCARD Availability Check
    [Documentation]    Prove the SD card is really present as a BLOCK DEVICE before fio
    ...                is allowed near it. This gate exists because of a specific false
    ...                pass: `fio --filename=<path>` creates a regular FILE when the path
    ...                does not exist, so with the old ${SDCARD_LOC} of /dev/mmcblk1 - a
    ...                node that does not exist on this board - fio quietly created a file
    ...                in /dev on the eMMC rootfs, benchmarked that, and reported success.
    ...                An absent or unseated SD card produced a green test.
    ...
    ...                lsblk is the right check rather than `ls`: it answers only for real
    ...                block devices, so a stray regular file at the same path cannot
    ...                satisfy it. TYPE must be "disk" - a partition or a missing node
    ...                fails here with a message naming what was actually found.
    #Run Serial Command And Wait, not a hand-rolled marker: it waits on the shell's
    #own exit status and its regexp (_rc_<digits>_end) cannot be satisfied by the
    #echoed command line, which carries a literal _rc_$?_end. A first attempt here
    #used `Read Until <marker>_end` and matched the echo instead of the output,
    #failing with the command text as its "result" - a false negative.
    ${marker}=    Evaluate    'SDCHK_' + uuid.uuid4().hex    modules=uuid
    ${lsblk_log}    ${rc}=    Run Serial Command And Wait
    ...    lsblk -dn -o NAME,TYPE,SIZE ${SDCARD_LOC}    ${marker}    30
    ${clean}=    Sanitize Serial Text    ${lsblk_log}
    Log    ${clean}    console=${DEBUG_LOG}
    #lsblk exits non-zero when the path is not a block device, which covers both a
    #missing SD card and a stray regular file sitting at ${SDCARD_LOC}.
    Should Be Equal As Integers    ${rc}    0
    ...    msg=lsblk could not read ${SDCARD_LOC} (exit ${rc}) - no SD card block device present. Check the card is seated. Console showed: ${clean}
    Should Contain    ${clean}    disk
    ...    msg=lsblk did not report ${SDCARD_LOC} as TYPE=disk - no usable SD card. Console showed: ${clean}
    Log    SD card present as a block device: ${clean}    console=${DEBUG_LOG}

Emmc Read And Write Test
    Emmc Sdio Bus Info Check
    Execute Fio File Read Test     ${EMMC_FILE_LOC}
    Execute Fio File Write Test    ${EMMC_FILE_LOC}

Nvme Read and Write Test
    Execute Fio Read Test    ${NVME_LOC}
    Execute Fio Write Test   ${NVME_LOC}
    
Get Mounted USB Devices
    [Documentation]    Get a list of mounted USB storage devices.
    @{blks}=    Create List
    SerialLibrary.Write Data   lsblk | grep -E 'sd'${\n}
    Sleep    1
    ${lsblk_log}=    SerialLibrary.Read All Data    UTF-8
    ${blk_que}=      Get Regexp Matches     ${lsblk_log}    [^\/]sd\\w
    
    FOR    ${element}    IN    @{blk_que}
        ${new_element}=    Replace String    ${element}    \n    /dev/
        Log    ${new_element}    console=${DEBUG_LOG}
        Append To List    ${blks}    ${new_element}   
    END

    RETURN    ${blks}

Execute Fio Read Test
    [Arguments]    ${location}
    #Wait on the shell's own exit status rather than Read Until ${TERMINATOR}, whose
    #window is the serial port's timeout=60 (set in Open Serial Port). That is not
    #enough for slow media: the SD card on this rig reads at ~2.6 MB/s, so a 200m
    #read takes ~77s. fio completed fine (err= 0) but the read returned truncated
    #output before the final "Run status group 0" line, and the test failed on a
    #successful run. Measured 2026-09-18: 200MiB/76972msec.
    ${marker}=    Evaluate    'FIORD_' + uuid.uuid4().hex    modules=uuid
    ${Seq_read_log}    ${rc}=    Run Serial Command And Wait
    ...    fio --loops=1 --size=${TEST_SIZE} --filename=${location} --stonewall --ioengine=libaio --direct=1 --name=Seqread --bs=1m --rw=read
    ...    ${marker}    ${FIO_TIMEOUT}
    Log    ${Seq_read_log}    console=${DEBUG_LOG}
    Should Be Equal As Integers    ${rc}    0
    ...    msg=fio sequential read on ${location} exited ${rc}. Console showed: ${Seq_read_log}
    Should Contain    ${Seq_read_log}    ${CHK_WORD}
    Sleep    1

Execute Fio Write Test
    [Arguments]    ${location}
    #Same reason as Execute Fio Read Test: wait on the shell's exit status, not the
    #60s serial port timeout, so slow media cannot fail a successful run.
    ${marker}=    Evaluate    'FIOWR_' + uuid.uuid4().hex    modules=uuid
    ${Seq_write_log}    ${rc}=    Run Serial Command And Wait
    ...    fio --loops=1 --size=${TEST_SIZE} --filename=${location} --stonewall --ioengine=libaio --direct=1 --name=Seqwrite --bs=1m --rw=write --allow_mounted_write=1
    ...    ${marker}    ${FIO_TIMEOUT}
    Log    ${Seq_write_log}    console=${DEBUG_LOG}
    Should Be Equal As Integers    ${rc}    0
    ...    msg=fio sequential write on ${location} exited ${rc}. Console showed: ${Seq_write_log}
    Should Contain    ${Seq_write_log}    ${CHK_WORD}
    Sleep    1

Get USB Device Info
    [Arguments]    ${location}
    SerialLibrary.Write Data    udevadm info --query=all --name=${location} | grep -iE "E:"${\n}
    Sleep    2
    ${usb_info}=    Seriallibrary.Read All Data    UTF-8
    Log    ${usb_info}    console=${DEBUG_LOG}

Execute Fio File Read Test
    [Arguments]    ${location}
    SerialLibrary.Write Data    fio --loops=1 --size=${TEST_SIZE} --filename=${location} --stonewall --ioengine=libaio --direct=1 --name=Seqread --bs=1m --rw=read${\n}
    ${Seq_read_log}=    SerialLibrary.Read Until    ${TERMINATOR}
    Log    ${Seq_read_log}    console=${DEBUG_LOG}
    Should Contain    ${Seq_read_log}    ${CHK_WORD}
    Sleep    1

Execute Fio File Write Test
    [Arguments]    ${location}
    SerialLibrary.Write Data    fio --loops=1 --size=${TEST_SIZE} --filename=${location} --stonewall --ioengine=libaio --direct=1 --name=Seqwrite --bs=1m --rw=write --allow_mounted_write=1${\n}
    ${Seq_write_log}=    SerialLibrary.Read Until    ${TERMINATOR}
    Log    ${Seq_write_log}    console=${DEBUG_LOG}
    Should Contain    ${Seq_write_log}    ${CHK_WORD}

SDCARD Sdio Bus Info Check
    SerialLibrary.Write Data    cat ${SDCARD_BUSINFO}${\n}
    Sleep    2
    ${sd_businfo_log}=    SerialLibrary.Read All Data    UTF-8
    #edm-imx6's uSDHC does not support UHS speed modes - it tops out at SD
    #high-speed (50 MHz, 3.3V), unlike the 8M-series boards' SDR104/1.8V.
    #check bus clock
    Run Keyword And Continue On Failure    Should Contain    ${sd_businfo_log}    50000000 Hz
    #check spec. comply with SD high-speed
    Run Keyword And Continue On Failure    Should Contain    ${sd_businfo_log}    2 (sd high-speed)
    #check singnal voltage 3.3
    Run Keyword And Continue On Failure    Should Contain    ${sd_businfo_log}    0 (3.30 V)

Emmc Sdio Bus Info Check
    SerialLibrary.Write Data    cat ${EMMC_BUSINFO}${\n}
    Sleep    2
    ${sd_businfo_log}=    SerialLibrary.Read All Data    UTF-8
    #edm-imx6's uSDHC does not support HS400 - it tops out at eMMC DDR52
    #(52 MHz, 3.3V), unlike the 8M-series boards' HS400/1.8V.
    #check bus clock
    Run Keyword And Continue On Failure    Should Contain    ${sd_businfo_log}    52000000 Hz
    #check spec. comply with DDR52
    Run Keyword And Continue On Failure    Should Contain    ${sd_businfo_log}    8 (mmc DDR52)
    #check singnal voltage 3.3
    Run Keyword And Continue On Failure    Should Contain    ${sd_businfo_log}    0 (3.30 V)

Nvme Info checker And Dumper
    SerialLibrary.Write Data    ${LSPCI_CMD}${\n}
    Sleep    1
    ${nvme_chk_log}=    SerialLibrary.Read All Data    UTF-8
    Should Contain    ${nvme_chk_log}    Non-Volatile memory

    ${fetch_id}=    Get Regexp Matches    ${nvme_chk_log}g    ..+\\sNon-Volatile memory
    ${pcie_id}=    Strip String   @{fetch_id}    characters=Non-Volatile memory
    SerialLibrary.Write Data    ${LSPCI_CMD} -s ${pcie_id} -vvv${\n}
    #Sleep    5     
    ${pcie_chk_log}=    SerialLibrary.Read Until    ${TERMINATOR}
    Log    ${pcie_chk_log}    console=${DEBUG_LOG}
    Should Contain   ${pcie_chk_log}    LnkSta:	Speed 8GT/s (ok), Width x1
    Sleep    1