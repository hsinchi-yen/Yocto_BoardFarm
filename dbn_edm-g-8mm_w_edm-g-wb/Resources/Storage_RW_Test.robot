*** Settings ***
Resource          ../Resources/Common_Params.robot
Library         Collections

*** Variables ***
${TEST_SIZE}=        200m
${CHK_WORD}=         Disk stats (read/write):
#sd mmc in imx8mp mmc1
${SDCARD_LOC}=       /dev/mmcblk1
${SDCARD_BUSINFO}=   /sys/kernel/debug/mmc1/ios 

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
Ensure Fio Installed
    [Documentation]    fio is not in the base Debian 12/NXP-SDK image and a re-flash
    ...                wipes it, so ensure it before the storage tests - idempotently,
    ...                so it is a no-op once present. fio IS in Debian apt (Candidate
    ...                3.33-3) and the package pulls in its libaio runtime, so a plain
    ...                apt install covers the --ioengine=libaio the fio commands use.
    ...                Runs as root (the suite's default account); install output goes
    ...                to a mktemp log so only the exit-status marker crosses serial.
    ${chk}    ${rc}=    Run Serial Command And Wait    which fio    FIOCHK    20
    Return From Keyword If    '${rc}' == '0'
    Log    fio missing - installing from apt (once per flash)...    console=${DEBUG_LOG}
    ${log}    ${rc}=    Run Serial Command And Wait
    ...    L=$(mktemp); { apt-get -o DPkg::Lock::Timeout=120 update -qq && apt-get -o DPkg::Lock::Timeout=120 install -y -qq fio; } >"$L" 2>&1; RC=$?; tail -12 "$L"; (exit $RC)    FIOINST    300
    Should Be Equal    ${rc}    0    fio apt install failed on DUT: ${log}

USB Devices Read And Write Test
    Ensure Fio Installed
    @{test_blks}=    Get Mounted USB Devices
    
    FOR    ${test_blk}    IN    @{test_blks}
        Execute Fio Read Test    ${test_blk}
        Sleep    1
        Execute Fio Write Test   ${test_blk}
        Sleep    1
        Get USB Device Info    ${test_blk}
    END

SDCARD Read And Write Test
    Ensure Fio Installed
    SDCARD Sdio Bus Info Check
    Execute Fio Read Test    ${SDCARD_LOC}
    Execute Fio Write Test   ${SDCARD_LOC}

Emmc Read And Write Test
    Ensure Fio Installed
    Emmc Sdio Bus Info Check
    Execute Fio File Read Test     ${EMMC_FILE_LOC}
    Execute Fio File Write Test    ${EMMC_FILE_LOC}

Nvme Read and Write Test
    Ensure Fio Installed
    Execute Fio Read Test    ${NVME_LOC}
    Execute Fio Write Test   ${NVME_LOC}
    
Get Mounted USB Devices
    [Documentation]    List whole-disk USB block devices (/dev/sd*) to run the raw
    ...                fio read/write against. The old lsblk|grep + regex + "replace
    ...                the leading \n with /dev/" only produced /dev/sda because
    ...                Yocto's serial output was \n-terminated; Debian uses \r\n, so
    ...                the captured name kept a stray control char and fio saw an
    ...                empty --filename=. Parse clean names instead (lsblk -dno NAME,
    ...                whole disks only) and prefix /dev/ ourselves. sd\w+ ignores the
    ...                echoed grep pattern, which has no word char after "sd".
    @{blks}=    Create List
    ${log}    ${rc}=    Run Serial Command And Wait    lsblk -dno NAME | grep '^sd'    USBLSBLK    20
    @{names}=    Get Regexp Matches    ${log}    sd\\w+
    FOR    ${name}    IN    @{names}
        Append To List    ${blks}    /dev/${name}
    END
    Log    USB block devices: ${blks}    console=${DEBUG_LOG}
    RETURN    ${blks}

Execute Fio Read Test
    [Arguments]    ${location}
    SerialLibrary.Write Data    fio --loops=1 --size=${TEST_SIZE} --filename=${location} --stonewall --ioengine=libaio --direct=1 --name=Seqread --bs=1m --rw=read${\n}
    ${Seq_read_log}=    SerialLibrary.Read Until    ${TERMINATOR}
    Log    ${Seq_read_log}    console=${DEBUG_LOG}
    Should Contain    ${Seq_read_log}    ${CHK_WORD}
    Sleep    1

Execute Fio Write Test
    [Arguments]    ${location}
    SerialLibrary.Write Data    fio --loops=1 --size=${TEST_SIZE} --filename=${location} --stonewall --ioengine=libaio --direct=1 --name=Seqwrite --bs=1m --rw=write --allow_mounted_write=1${\n}
    ${Seq_write_log}=    SerialLibrary.Read Until    ${TERMINATOR}
    Log    ${Seq_write_log}    console=${DEBUG_LOG}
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
    #check bus clock - 200MHz and 208MHz are both valid SDR104 rates; 200MHz
    #measured on kernel 6.6 2026-08-31, 208MHz (the spec maximum) on others.
    #Not a defect either way, so accept both instead of failing on the one
    #this board/kernel combination happens not to hit.
    Run Keyword And Continue On Failure    Should Match Regexp    ${sd_businfo_log}    200000000 Hz|208000000 Hz
    #check spec. comply with SDR104
    Run Keyword And Continue On Failure    Should Contain    ${sd_businfo_log}    6 (sd uhs SDR104)
    #check singnal voltage 1.8
    Run Keyword And Continue On Failure    Should Contain    ${sd_businfo_log}    1 (1.80 V)

Emmc Sdio Bus Info Check
    SerialLibrary.Write Data    cat ${EMMC_BUSINFO}${\n}
    Sleep    2
    ${sd_businfo_log}=    SerialLibrary.Read All Data    UTF-8
    #check bus clock    
    Run Keyword And Continue On Failure    Should Contain    ${sd_businfo_log}    200000000 Hz
    #check spec. comply with SDR104
    Run Keyword And Continue On Failure    Should Contain    ${sd_businfo_log}    10 (mmc HS400 enhanced strobe)
    #check singnal voltage 1.8
    Run Keyword And Continue On Failure    Should Contain    ${sd_businfo_log}    1 (1.80 V)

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