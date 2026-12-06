=====================================================================================
 Copyright 2024 Technexion Ltd.
 Test Case No      : Case TNPT-6
 Category          : Test A-System and Function
 Script name       : SystemInfo_Check_Test.robot
 Author            : Raymond, Lance
----------------------------------------------------------------------------------------
 Changlog : Use SysInfo.sh script on SIT http server instaed of the test implementation.
 Update date : 20250103
 Update date : 20260815 - Read the facts over the serial console instead of downloading
                          SysInfo_test.sh, and assert them instead of printing them.
                          Written to port across SoCs: everything the board decides -
                          how many Ethernet ports, how many thermal zones, which MMC
                          host is the eMMC - is discovered, and the handful of values
                          that differ per board live in the profile block below.
=====================================================================================


*** Settings ***
Library           Collections
Library           Process
Library            String

Resource       ../Resources/Common_Params.robot
Library        ../Libraries/EnvVariablesReturnLib.py


*** Variables ***
# ---------------------------------------------------------------------------
# BOARD PROFILE - the only part that changes when this moves to another board.
# Leave a value empty to skip that check, which is how a board that has no eMMC
# or no fixed part number is handled.
# ---------------------------------------------------------------------------
#/sys/devices/soc0/machine reads "TechNexion PICO-IMX6ULL with QCA WLAN module and
#PI baseboard" on this rig, so match on the SOM part alone - the baseboard and
#radio wording is not worth pinning. Confirmed over the console 2026-10-01.
${PROFILE_BOARD_MATCH}       PICO-IMX6ULL
${PROFILE_SOC_ID}            i.MX6ULL
${PROFILE_SOC_FAMILY}        Freescale i.MX
#i.MX6ULL is a single Cortex-A7. Confirmed via nproc (1) and /proc/cpuinfo
#("Freescale i.MX6 Ultralite").
${PROFILE_CPU_CORES}         1
#Only the part marker is checked. This board carries a 4 GB eMMC whose
#/sys/block/mmcblk0/device/name reads "M62704" (7471104 sectors = ~3.6 GiB).
#Confirmed over the console 2026-10-01.
${PROFILE_EMMC_NAME}         M62704
#This uSDHC tops out at eMMC DDR52, not HS400. Confirmed via
#/sys/kernel/debug/mmc0/ios - "timing spec: 8 (mmc DDR52)", "bus width: 3 (8 bits)".
#Note the eMMC is mmc0 / mmcblk0 here (the SD slot is mmc1), unlike the mmc2 of
#the i.MX6Q/i.MX7D boards this suite was derived from.
${PROFILE_EMMC_TIMING}       DDR52
${PROFILE_EMMC_BUS_WIDTH}    8 bits
#Only the grade actually observed on this board is listed: cpuinfo_max_freq
#reads 900000 kHz (900 MHz). Add a grade here only once a board has been seen
#reporting it, rather than transcribing a datasheet.
@{PROFILE_CPU_MAX_MHZ_GRADES}    900

#Interface counts. Set the EXACT value on a board whose port count is known and
#fixed - on a dual-Ethernet SOM, "exactly 2" catches a port that failed to
#enumerate, which "at least 1" would let through. Leave EXACT empty to fall back
#to the minimum, which is the right check while a board's variants differ.
${PROFILE_MIN_ETH_PORTS}     1
${PROFILE_EXACT_ETH_PORTS}   ${EMPTY}
${PROFILE_MIN_WIFI_PORTS}    1
${PROFILE_EXACT_WIFI_PORTS}  ${EMPTY}

#Taint bits, split into three tiers (see Documentation/admin-guide/tainted-kernels.rst):
# - ALLOWED (pass): 4096 = TAINT_OOT_MODULE ('O'), set by the NXP moal/mlan Wi-Fi and
#   GPU drivers, which are out of tree. This is NXP's expected baseline.
# - WARN (pass, but logged): 1024 = TAINT_CRAP ('C', staging driver) | 512 = TAINT_WARN
#   ('W', kernel emitted a WARN). Outside NXP's baseline and worth noting, but not a
#   hardware/corruption failure - so e.g. taint 5120 (O+C) warns instead of failing.
# - Everything else fails: the serious bits - MACHINE_CHECK (16), BAD_PAGE (32),
#   DIE (128), FORCED_MODULE (2), etc. - which a taint check exists to catch.
${PROFILE_ALLOWED_TAINT}     4096
${PROFILE_WARN_TAINT}        1536

#Units this image is known to leave failed, so that a new one stands out. On this
#build: dnsmasq has no configuration, the ISP daemon has no camera attached, and
#SWUpdate has no update source.
@{PROFILE_KNOWN_FAILED_UNITS}    dnsmasq.service    imx8-isp.service    swupdate.service

#Units that are a "should have," not a "must have": worth a look but not worth
#failing the run over. psplash-systemd.service just times the splash screen off
#the boot sequence - it failing means the splash may linger or exit at the wrong
#moment, cosmetic only, nothing a test elsewhere in this suite depends on.
@{PROFILE_WARN_FAILED_UNITS}    psplash-systemd.service

# ---------------------------------------------------------------------------
# UNIVERSAL LIMITS - these hold for any TechNexion board, so they stay put.
#   eMMC life_time  0x01 = 0-10% of rated write life used, one step per 10%
#   eMMC pre_eol    0x01 = normal, 0x02 = 80% of reserve gone, 0x03 = urgent
# ---------------------------------------------------------------------------
${EMMC_LIFE_MAX_STEPS}       2
${EMMC_PRE_EOL_OK}           0x01
${TEMP_LIMIT_C}              95
${MIN_ROOTFS_FREE_GB}        1
${MAC_PATTERN}               ^[0-9a-f]{2}(:[0-9a-f]{2}){5}$

#Where the flashed image sits, for the build-ID cross-check.
${SYSINFO_IMAGES_DIR}        ./Images


*** Keywords ***
System Info Check
    [Documentation]    Read the board's own account of itself, print it, and check it.
    ...                All of this used to come from SysInfo_test.sh, fetched from
    ...                the download server at run time and then printed. The only
    ...                assertion over the whole snapshot was one Should Contain
    ...                wrapped in Run Keyword And Continue On Failure, so the test
    ...                could not go red whatever the board reported.
    ...                Reading it over the console instead puts the format in this
    ...                repo rather than in a script on a server nobody version
    ...                controls, and lets every fact carry its own assertion and its
    ...                own failure message.
    ...                Every assertion runs under Run Keyword And Continue On Failure
    ...                (2026-10-30, at the user's request): the test is there to
    ...                capture the whole system snapshot, so one wrong fact (e.g. the
    ...                board name) must not stop the checks after it. The test still
    ...                fails at the end and lists every failed check.
    ${facts}=    Collect System Facts
    Report System Facts    ${facts}

    Verify Board Profile           ${facts}
    Verify Storage Health          ${facts}
    Verify Thermal And Clocks      ${facts}
    Verify Network Interfaces      ${facts}
    Verify System Integrity        ${facts}
    Verify Flashed Image           ${facts}

    #Modify the loglevel due to the loglevel is different from previous kernel version, since the kernel 6.6
    Change Console Log Level


# =============================================================================
# Collection
# =============================================================================
Collect System Facts
    [Documentation]    Gather the facts in batched commands, returned as a dictionary.
    ...                Batched rather than one command per fact, because the cost is
    ...                the serial round trip and not the work: measured 2026-08-15,
    ...                22 facts read one at a time took 22.2s - a flat 1.01s each,
    ...                all of it waiting - and the same 22 in one command took 1.1s.
    ...                Batched rather than all in one, because a single command
    ...                carrying every fact reached ~2900 characters and the console
    ...                never answered it at all. Each batch here stays near 800.
    ...                The key prefix lives in a shell variable so the console's echo
    ...                of the command does not read as output: the echo shows
    ...                $P.system.board, and only real replies start with SI.
    ${facts}=    Create Dictionary

    ${batch}=    Catenate    SEPARATOR=${SPACE}
    ...    P=SI; S=/sys/devices/soc0;
    ...    echo "$P.system.board=$(cat $S/machine 2>/dev/null)";
    ...    echo "$P.system.soc_family=$(cat $S/family 2>/dev/null)";
    ...    echo "$P.system.soc_id=$(cat $S/soc_id 2>/dev/null)";
    ...    echo "$P.system.soc_rev=$(cat $S/revision 2>/dev/null)";
    ...    echo "$P.system.soc_serial=$(cat $S/serial_number 2>/dev/null)";
    ...    echo "$P.kernel.release=$(uname -r)";
    ...    echo "$P.kernel.tainted=$(cat /proc/sys/kernel/tainted)";
    ...    echo "$P.boot.uptime_s=$(cut -d. -f1 /proc/uptime)"
    Collect Facts Batch    ${facts}    ${batch}    SI_SYS

    ${batch}=    Catenate    SEPARATOR=${SPACE}
    ...    P=SI; C=/sys/devices/system/cpu/cpu0/cpufreq;
    ...    echo "$P.cpu.cores=$(nproc)";
    ...    echo "$P.cpu.cur_khz=$(cat $C/scaling_cur_freq 2>/dev/null)";
    ...    echo "$P.cpu.max_khz=$(cat $C/cpuinfo_max_freq 2>/dev/null)";
    ...    echo "$P.cpu.min_khz=$(cat $C/cpuinfo_min_freq 2>/dev/null)";
    ...    echo "$P.cpu.governor=$(cat $C/scaling_governor 2>/dev/null)";
    ...    for z in /sys/class/thermal/thermal_zone*; do
    ...    echo "$P.thermal.$(basename $z)=$(cat $z/temp 2>/dev/null)"; done
    Collect Facts Batch    ${facts}    ${batch}    SI_CPU

    #Find the eMMC by asking which MMC host reports type MMC - the index is not
    #fixed. On this board mmc0 is the eMMC and mmc1 the Wi-Fi SDIO; reading
    #"mmc1" would report the radio's link speed as the eMMC's.
    ${batch}=    Catenate    SEPARATOR=${SPACE}
    ...    P=SI;
    ...    E=$(for d in /sys/class/mmc_host/mmc*/mmc*:*; do [ "$(cat $d/type 2>/dev/null)" = MMC ] && echo $d && break; done);
    ...    I=/sys/kernel/debug/$(basename $(dirname $E))/ios;
    ...    echo "$P.emmc.host=$(basename $(dirname $E))";
    ...    echo "$P.emmc.name=$(cat $E/name 2>/dev/null)";
    ...    echo "$P.emmc.life=$(cat $E/life_time 2>/dev/null)";
    ...    echo "$P.emmc.pre_eol=$(cat $E/pre_eol_info 2>/dev/null)";
    ...    echo "$P.emmc.timing=$(awk -F: '/timing spec/{print $2}' $I 2>/dev/null)";
    ...    echo "$P.emmc.bus_width=$(awk -F: '/bus width/{print $2}' $I 2>/dev/null)";
    ...    echo "$P.emmc.clock_hz=$(awk -F: '/^clock/{print $2}' $I 2>/dev/null | tr -dc 0-9)"
    Collect Facts Batch    ${facts}    ${batch}    SI_EMMC

    ${batch}=    Catenate    SEPARATOR=${SPACE}
    ...    P=SI; M=/proc/meminfo;
    ...    echo "$P.mem.total_kb=$(awk '/MemTotal/{print $2}' $M)";
    ...    echo "$P.mem.available_kb=$(awk '/MemAvailable/{print $2}' $M)";
    ...    echo "$P.cma.total_kb=$(awk '/CmaTotal/{print $2}' $M)";
    ...    echo "$P.cma.free_kb=$(awk '/CmaFree/{print $2}' $M)";
    ...    echo "$P.rootfs.size=$(df -h / | awk 'NR==2{print $2}')";
    ...    echo "$P.rootfs.avail_gb=$(df -BG / | awk 'NR==2{print $4}' | tr -dc 0-9)";
    ...    echo "$P.rootfs.mode=$(awk '$2==\"/\"{print $4}' /proc/mounts | cut -d, -f1)";
    ...    echo "$P.systemd.failed=$(systemctl --failed --no-legend 2>/dev/null | awk '{print $2}' | tr '\\n' ',')"
    Collect Facts Batch    ${facts}    ${batch}    SI_MEM

    #Enumerate the interfaces the board actually has rather than assuming eth0.
    #Boards in this family ship with one, two or more Ethernet ports, and the
    #wired/wireless split has to be discovered too.
    ${batch}=    Catenate    SEPARATOR=${SPACE}
    ...    P=SI; for n in /sys/class/net/*; do i=$(basename $n);
    ...    [ "$i" = lo ] && continue; [ -e "$n/device" ] || continue;
    ...    if [ -d "$n/wireless" ] || [ -d "$n/phy80211" ]; then k=wireless; else k=wired; fi;
    ...    echo "$P.net.$i.kind=$k";
    ...    echo "$P.net.$i.arphrd=$(cat $n/type 2>/dev/null)";
    ...    echo "$P.net.$i.mac=$(cat $n/address 2>/dev/null)";
    ...    echo "$P.net.$i.operstate=$(cat $n/operstate 2>/dev/null)";
    ...    echo "$P.net.$i.speed=$(cat $n/speed 2>/dev/null)"; done
    Collect Facts Batch    ${facts}    ${batch}    SI_NET

    #Which part is behind each interface. The driver symlink names it without any
    #guessing from the interface name: an NXP IW416 comes up as wlan_sdio and a
    #QCA9377 as ath10k, on boards where both ship under different interface names.
    #The suite already treats the two differently - BLE throughput expects 80 Mb/s
    #from the IW416 and 25 from the QCA9377 - so recording which one is on the
    #bench belongs in the snapshot.
    ${batch}=    Catenate    SEPARATOR=${SPACE}
    ...    P=SI; for n in /sys/class/net/*; do i=$(basename $n);
    ...    [ "$i" = lo ] && continue; [ -e "$n/device" ] || continue;
    ...    echo "$P.net.$i.driver=$(basename $(readlink -f $n/device/driver 2>/dev/null) 2>/dev/null)";
    ...    echo "$P.net.$i.modalias=$(cat $n/device/modalias 2>/dev/null)"; done
    Collect Facts Batch    ${facts}    ${batch}    SI_DRV

    ${batch}=    Catenate    SEPARATOR=${SPACE}
    ...    P=SI;
    ...    for n in /sys/class/net/*; do i=$(basename $n);
    ...    [ -e "$n/phydev/uevent" ] || continue;
    ...    echo "$P.net.$i.phy=$(awk -F= '/DRIVER/{print $2}' $n/phydev/uevent)"; done;
    ...    for b in /sys/class/bluetooth/hci*; do [ -e "$b" ] || continue; h=$(basename $b);
    ...    echo "$P.bt.$h.mac=$(hciconfig $h 2>/dev/null | awk '/BD Address/{print $3}')"; done;
    ...    echo "$P.os.build_id=$(. /etc/os-release; echo $BUILD_ID)";
    ...    echo "$P.os.version_id=$(. /etc/os-release; echo $VERSION_ID)"
    Collect Facts Batch    ${facts}    ${batch}    SI_ID

    ${count}=    Get Length    ${facts}
    Run Keyword And Continue On Failure    Should Be True    ${count} >= 25
    ...    Only ${count} facts came back from the DUT - the console replies were incomplete
    RETURN    ${facts}

Collect Facts Batch
    [Documentation]    Run one batch and fold its key=value replies into ${facts}.
    [Arguments]    ${facts}    ${command}    ${marker}
    ${log}    ${rc}=    Run Serial Command And Wait    ${command}    ${marker}    30
    Run Keyword And Continue On Failure
    ...    Should Be Equal    ${rc}    0    Reading system facts (${marker}) exited with status ${rc}
    @{lines}=    Split To Lines    ${log}
    FOR    ${line}    IN    @{lines}
        ${entry}=    Strip String    ${line}
        #Skip the console's echo of the command, which repeats the literal text of
        #every echo statement in it.
        Continue For Loop If    '$(' in $entry
        Continue For Loop If    not $entry.startswith('SI.')
        Continue For Loop If    '=' not in $entry
        ${key}    ${value}=    Split String    ${entry}    separator==    max_split=1
        Set To Dictionary    ${facts}    ${key.strip()}    ${value.strip()}
    END

Get Fact
    [Documentation]    Read a fact, returning ${default} when the board does not
    ...                report it. Keeps this suite usable on a board that has, say,
    ...                no CMA or no second thermal zone.
    [Arguments]    ${facts}    ${key}    ${default}=${EMPTY}
    ${value}=    Get From Dictionary    ${facts}    SI.${key}    default=${default}
    RETURN    ${value}

List Interfaces
    [Documentation]    Return the interface names the board reported, optionally
    ...                only the wired or only the wireless ones.
    ...                Only ARPHRD type 1 - Ethernet - is returned. The board also
    ...                exposes can0, which sits in /sys/class/net with a real device
    ...                behind it but has no MAC and no link speed, and would
    ...                otherwise be counted as an Ethernet port and then fail the
    ...                MAC checks for not having one.
    [Arguments]    ${facts}    ${kind}=${EMPTY}
    @{names}=    Create List
    @{keys}=    Get Dictionary Keys    ${facts}
    FOR    ${key}    IN    @{keys}
        Continue For Loop If    not $key.endswith('.kind')
        ${iface}=    Set Variable    ${key.split('.')[2]}
        ${ifkind}=    Get From Dictionary    ${facts}    ${key}
        Continue For Loop If    $kind and $ifkind != $kind
        ${arphrd}=    Get Fact    ${facts}    net.${iface}.arphrd    0
        Continue For Loop If    $arphrd != '1'
        Append To List    ${names}    ${iface}
    END
    Sort List    ${names}
    RETURN    ${names}

Check Interface Count
    [Documentation]    Assert how many interfaces of a kind the board has: the exact
    ...                number when the profile states one, otherwise a floor.
    [Arguments]    ${label}    ${found}    ${names}    ${exact}    ${minimum}
    IF    $exact
        Run Keyword And Continue On Failure    Should Be Equal As Integers    ${found}    ${exact}
        ...    Expected exactly ${exact} ${label}(s), found ${found}: ${names}
    ELSE
        Run Keyword And Continue On Failure    Should Be True    ${found} >= ${minimum}
        ...    Expected at least ${minimum} ${label}(s), found ${found}: ${names}
    END

List Bluetooth Adapters
    [Documentation]    Return the hci names the board reported, enumerated rather
    ...                than assumed to be hci0 - a board can carry more than one,
    ...                or number them differently.
    [Arguments]    ${facts}
    @{names}=    Create List
    @{keys}=    Get Dictionary Keys    ${facts}
    FOR    ${key}    IN    @{keys}
        Continue For Loop If    not $key.startswith('SI.bt.')
        Continue For Loop If    not $key.endswith('.mac')
        Append To List    ${names}    ${key.split('.')[2]}
    END
    Sort List    ${names}
    RETURN    ${names}


# =============================================================================
# Reporting
# =============================================================================
Report System Facts
    [Documentation]    Print the snapshot in reading order - what this board is,
    ...                then whether it is healthy, then how it is configured, then
    ...                its interfaces. Ordered by what matters if it is wrong rather
    ...                than by subsystem, so a console log that gets truncated loses
    ...                the tail rather than the identity.
    ...                Built as one string and logged once, because Log reads its
    ...                second argument as the log level and would take the aligned
    ...                spacing as arguments.
    [Arguments]    ${f}
    ${board}=      Get Fact    ${f}    system.board       ?
    ${soc}=        Get Fact    ${f}    system.soc_id      ?
    ${socrev}=     Get Fact    ${f}    system.soc_rev     ?
    ${socfam}=     Get Fact    ${f}    system.soc_family  ?
    ${serial}=     Get Fact    ${f}    system.soc_serial  ?
    ${build}=      Get Fact    ${f}    os.build_id        ?
    ${osver}=      Get Fact    ${f}    os.version_id      ?
    ${kernel}=     Get Fact    ${f}    kernel.release     ?
    ${taint}=      Get Fact    ${f}    kernel.tainted     ?
    ${emmc}=       Get Fact    ${f}    emmc.name          n/a
    ${life}=       Get Fact    ${f}    emmc.life          n/a
    ${preeol}=     Get Fact    ${f}    emmc.pre_eol       n/a
    ${timing}=     Get Fact    ${f}    emmc.timing        n/a
    ${clock}=      Get Fact    ${f}    emmc.clock_hz      n/a
    ${width}=      Get Fact    ${f}    emmc.bus_width     n/a
    ${fssize}=     Get Fact    ${f}    rootfs.size        ?
    ${fsfree}=     Get Fact    ${f}    rootfs.avail_gb    ?
    ${fsmode}=     Get Fact    ${f}    rootfs.mode        ?
    ${failed}=     Get Fact    ${f}    systemd.failed     ?
    ${uptime}=     Get Fact    ${f}    boot.uptime_s      ?
    ${cores}=      Get Fact    ${f}    cpu.cores          ?
    ${curkhz}=     Get Fact    ${f}    cpu.cur_khz        ?
    ${maxkhz}=     Get Fact    ${f}    cpu.max_khz        ?
    ${minkhz}=     Get Fact    ${f}    cpu.min_khz        ?
    ${gov}=        Get Fact    ${f}    cpu.governor       ?
    ${memtot}=     Get Fact    ${f}    mem.total_kb       ?
    ${memav}=      Get Fact    ${f}    mem.available_kb   ?
    ${cmatot}=     Get Fact    ${f}    cma.total_kb       n/a
    ${cmafree}=    Get Fact    ${f}    cma.free_kb        n/a

    ${lines}=    Create List
    ...    ${EMPTY}
    ...    === IDENTITY ===
    ...    board${SPACE*8}: ${board}
    ...    soc${SPACE*10}: ${soc} rev ${socrev} (${socfam})
    ...    soc serial${SPACE*3}: ${serial}
    ...    image build${SPACE*2}: ${build} (${osver})
    ...    kernel${SPACE*7}: ${kernel}
    ...    ${EMPTY}
    ...    === HEALTH ===
    ...    eMMC${SPACE*9}: ${emmc}, life ${life}, pre-EOL ${preeol}
    ...    eMMC link${SPACE*4}: ${timing} @ ${clock} Hz, ${width}
    ...    rootfs${SPACE*7}: ${fssize} total, ${fsfree}G free, mounted ${fsmode}
    ...    kernel taint : ${taint} (expected mask ${PROFILE_ALLOWED_TAINT})
    ...    failed units : ${failed}
    ...    uptime${SPACE*7}: ${uptime} s
    ...    ${EMPTY}
    ...    === CONFIGURATION ===
    ...    cpu${SPACE*10}: ${cores} cores, ${minkhz}-${maxkhz} kHz, now ${curkhz} kHz
    ...    governor${SPACE*5}: ${gov}
    ...    memory${SPACE*7}: ${memtot} kB total, ${memav} kB available
    ...    cma${SPACE*10}: ${cmatot} kB total, ${cmafree} kB free
    ...    ${EMPTY}
    ...    === INTERFACES ===

    @{ifaces}=    List Interfaces    ${f}
    FOR    ${i}    IN    @{ifaces}
        ${mac}=      Get Fact    ${f}    net.${i}.mac         ?
        ${kind}=     Get Fact    ${f}    net.${i}.kind        ?
        ${state}=    Get Fact    ${f}    net.${i}.operstate   ?
        ${speed}=    Get Fact    ${f}    net.${i}.speed       -
        ${drv}=      Get Fact    ${f}    net.${i}.driver      ?
        ${phy}=      Get Fact    ${f}    net.${i}.phy         ${EMPTY}
        Append To List    ${lines}    ${i} : ${mac} ${kind}, ${state}, ${speed} Mb/s, driver ${drv} ${phy}
    END
    @{radios}=    List Bluetooth Adapters    ${f}
    FOR    ${b}    IN    @{radios}
        ${bmac}=    Get Fact    ${f}    bt.${b}.mac    ?
        Append To List    ${lines}    ${b} : ${bmac} bluetooth
    END

    ${report}=    Catenate    SEPARATOR=\n    @{lines}
    Log    ${report}    console=${DEBUG_LOG}


# =============================================================================
# Verification - board profile
# =============================================================================
Verify Board Profile
    [Documentation]    Check the values that identify this particular board.
    ...                Each is skipped when its profile entry is empty, so porting
    ...                to another SoC means editing the profile block rather than
    ...                this keyword.
    [Arguments]    ${f}
    IF    $PROFILE_BOARD_MATCH
        ${board}=    Get Fact    ${f}    system.board
        Run Keyword And Continue On Failure    Should Contain    ${board}    ${PROFILE_BOARD_MATCH}
        ...    msg=Wrong board: ${board}
    END
    IF    $PROFILE_SOC_ID
        ${soc}=    Get Fact    ${f}    system.soc_id
        Run Keyword And Continue On Failure    Should Be Equal    ${soc}    ${PROFILE_SOC_ID}    Wrong SOC: ${soc}
    END
    IF    $PROFILE_SOC_FAMILY
        ${fam}=    Get Fact    ${f}    system.soc_family
        Run Keyword And Continue On Failure    Should Contain    ${fam}    ${PROFILE_SOC_FAMILY}    msg=Unexpected SOC family: ${fam}
    END
    IF    $PROFILE_CPU_CORES
        ${cores}=    Get Fact    ${f}    cpu.cores
        Run Keyword And Continue On Failure    Should Be Equal    ${cores}    ${PROFILE_CPU_CORES}
        ...    Expected ${PROFILE_CPU_CORES} CPU cores, found ${cores}
    END
    ${serial}=    Get Fact    ${f}    system.soc_serial
    Run Keyword And Continue On Failure    Should Not Be Empty    ${serial}    The SOC serial number is blank

Verify Storage Health
    [Documentation]    Check the eMMC's own wear reporting and the link it settled on.
    ...                Both were already being printed and ignored. They matter more
    ...                on a test rig than in the field: this board is reflashed every
    ...                regression run, so it takes far more write wear than a deployed
    ...                unit, and a drop out of the fastest timing mode shows up first
    ...                as a slower flash with nothing to explain it.
    ...                Skipped entirely on a board with no eMMC.
    [Arguments]    ${f}
    ${name}=    Get Fact    ${f}    emmc.name
    IF    not $name
        Log    No eMMC reported - skipping storage health    console=${DEBUG_LOG}
    ELSE
        IF    $PROFILE_EMMC_NAME
            Run Keyword And Continue On Failure    Should Contain    ${name}    ${PROFILE_EMMC_NAME}
            ...    Unexpected eMMC part: ${name} does not carry the expected '${PROFILE_EMMC_NAME}' size marker
        END
        ${pre_eol}=    Get Fact    ${f}    emmc.pre_eol
        Run Keyword And Continue On Failure    Should Be Equal    ${pre_eol}    ${EMMC_PRE_EOL_OK}
        ...    eMMC PRE_EOL is ${pre_eol} - 0x02 means 80% of the reserve blocks are gone, 0x03 means urgent

        ${life}=    Get Fact    ${f}    emmc.life
        @{estimates}=    Split String    ${life}
        FOR    ${est}    IN    @{estimates}
            ${steps}=    Convert To Integer    ${est}    16
            Run Keyword And Continue On Failure    Should Be True    ${steps} <= ${EMMC_LIFE_MAX_STEPS}
            ...    eMMC life estimate ${est} means ${steps * 10}% or more of rated write life is used
        END

        IF    $PROFILE_EMMC_TIMING
            ${timing}=    Get Fact    ${f}    emmc.timing
            Run Keyword And Continue On Failure    Should Contain    ${timing}    ${PROFILE_EMMC_TIMING}
            ...    msg=eMMC is not running ${PROFILE_EMMC_TIMING}: ${timing}
        END
        IF    $PROFILE_EMMC_BUS_WIDTH
            ${width}=    Get Fact    ${f}    emmc.bus_width
            Run Keyword And Continue On Failure    Should Contain    ${width}    ${PROFILE_EMMC_BUS_WIDTH}
            ...    msg=eMMC bus is not ${PROFILE_EMMC_BUS_WIDTH}: ${width}
        END
    END

    ${free}=    Get Fact    ${f}    rootfs.avail_gb    0
    Run Keyword And Continue On Failure    Should Be True    ${free} >= ${MIN_ROOTFS_FREE_GB}
    ...    Only ${free} GB free on the root filesystem

Verify Thermal And Clocks
    [Documentation]    Every thermal zone the board exposes is under the ceiling, and
    ...                the CPU can still reach its rated clock. The zones are
    ...                enumerated rather than named, since the count differs per SoC.
    ...                The governor is reported but not asserted: which one is correct
    ...                depends on the image, not on the hardware being sound.
    [Arguments]    ${f}
    @{keys}=    Get Dictionary Keys    ${f}
    ${zones}=    Set Variable    ${0}
    FOR    ${key}    IN    @{keys}
        Continue For Loop If    not $key.startswith('SI.thermal.')
        ${milli}=    Get From Dictionary    ${f}    ${key}
        Continue For Loop If    not $milli
        ${celsius}=    Evaluate    int(${milli}) // 1000
        Run Keyword And Continue On Failure    Should Be True    ${celsius} < ${TEMP_LIMIT_C}
        ...    ${key} reads ${celsius} DegC, over the ${TEMP_LIMIT_C} DegC limit
        ${zones}=    Evaluate    ${zones} + 1
    END
    Run Keyword And Continue On Failure    Should Be True    ${zones} > 0    The board reported no thermal zones

    ${max_khz}=    Get Fact    ${f}    cpu.max_khz    0
    IF    $max_khz
        ${max_mhz}=    Evaluate    int(${max_khz}) // 1000
        #The board's own grade list. This used to hard-code [800, 852, 996, 1200] and so
        #rejected the i.MX6ULL's 900 MHz whatever PROFILE_CPU_MAX_MHZ_GRADES said.
        ${is_valid_grade}=    Evaluate    ${max_mhz} in [int(g) for g in $PROFILE_CPU_MAX_MHZ_GRADES]
        Run Keyword And Continue On Failure    Should Be True    ${is_valid_grade}
        ...    CPU max ${max_mhz} MHz is not one of this board's speed grades (PROFILE_CPU_MAX_MHZ_GRADES: ${PROFILE_CPU_MAX_MHZ_GRADES})
    END

Verify Network Interfaces
    [Documentation]    Check what the board actually has, not a fixed eth0.
    ...                Boards in this family ship with one, two or more Ethernet
    ...                ports at anything from 100 Mb to 10 Gb, so the ports are
    ...                enumerated and the checks are about form rather than value.
    ...                The MAC is checked for shape and uniqueness, not for the
    ...                TechNexion OUI: MACs are not burned in during testing, so a
    ...                locally-administered address is expected here rather than a
    ...                fault.
    [Arguments]    ${f}
    @{wired}=       List Interfaces    ${f}    wired
    @{wireless}=    List Interfaces    ${f}    wireless
    ${n_wired}=     Get Length    ${wired}
    ${n_wireless}=  Get Length    ${wireless}

    Check Interface Count    Ethernet port    ${n_wired}    ${wired}
    ...    ${PROFILE_EXACT_ETH_PORTS}    ${PROFILE_MIN_ETH_PORTS}
    Check Interface Count    Wi-Fi interface    ${n_wireless}    ${wireless}
    ...    ${PROFILE_EXACT_WIFI_PORTS}    ${PROFILE_MIN_WIFI_PORTS}

    @{all}=    Combine Lists    ${wired}    ${wireless}
    ${seen}=    Create Dictionary
    FOR    ${iface}    IN    @{all}
        ${mac}=    Get Fact    ${f}    net.${iface}.mac
        ${mac}=    Convert To Lower Case    ${mac}
        Run Keyword And Continue On Failure    Should Match Regexp    ${mac}    ${MAC_PATTERN}
        ...    ${iface} has a malformed MAC address: '${mac}'
        Run Keyword And Continue On Failure    Should Not Be Equal    ${mac}    00:00:00:00:00:00
        ...    ${iface} has an all-zero MAC - the address was never programmed
        Run Keyword And Continue On Failure    Should Not Be Equal    ${mac}    ff:ff:ff:ff:ff:ff
        ...    ${iface} has the broadcast address as its MAC
        ${dup}=    Get From Dictionary    ${seen}    ${mac}    ${EMPTY}
        Run Keyword And Continue On Failure    Should Be Empty    ${dup}
        ...    ${iface} and ${dup} share the MAC ${mac} - two interfaces cannot both use it
        Set To Dictionary    ${seen}    ${mac}    ${iface}
    END

    @{radios}=    List Bluetooth Adapters    ${f}
    FOR    ${radio}    IN    @{radios}
        ${bt}=    Get Fact    ${f}    bt.${radio}.mac
        Continue For Loop If    not $bt
        ${bt}=    Convert To Lower Case    ${bt}
        Run Keyword And Continue On Failure    Should Match Regexp    ${bt}    ${MAC_PATTERN}
        ...    ${radio} has a malformed address: '${bt}'
    END

Verify System Integrity
    [Documentation]    Three cheap signs that the board did not boot cleanly, none of
    ...                which anything else in the suite looks at.
    ...                A read-only rootfs is the quiet one: the board keeps running
    ...                and most tests keep passing, while anything that writes fails
    ...                for reasons that look unrelated.
    [Arguments]    ${f}
    ${mode}=    Get Fact    ${f}    rootfs.mode
    Run Keyword And Continue On Failure    Should Be Equal    ${mode}    rw
    ...    The root filesystem is mounted ${mode} - it was remounted read-only, usually after an I/O error

    #Compared against the bits this image is known to set rather than against zero:
    #the Wi-Fi driver is out of tree and taints every boot, so a flat "must be 0"
    #would fail on a healthy board and teach everyone to ignore it. Masking the
    #known bits leaves any new one visible.
    ${taint}=    Get Fact    ${f}    kernel.tainted    0
    #Fail only on bits outside BOTH the allowed (pass) and warn tiers - the serious
    #ones (machine check, bad page, die, forced module, ...).
    ${serious}=    Evaluate    int(${taint}) & ~(int(${PROFILE_ALLOWED_TAINT}) | int(${PROFILE_WARN_TAINT}))
    Run Keyword And Continue On Failure    Should Be Equal As Integers    ${serious}    0
    ...    Kernel taint is ${taint}; serious bits ${serious} are outside the allowed (${PROFILE_ALLOWED_TAINT}) and warn (${PROFILE_WARN_TAINT}) masks. See Documentation/admin-guide/tainted-kernels.rst
    #Non-fatal but notable (staging / kernel WARN): log at WARN and pass, e.g. 5120 (O+C).
    ${warn_bits}=    Evaluate    int(${taint}) & int(${PROFILE_WARN_TAINT})
    IF    ${warn_bits} != 0
        Log    Kernel taint ${taint} carries non-fatal warn bits ${warn_bits} (staging/WARN) - passing but worth investigating. See Documentation/admin-guide/tainted-kernels.rst    level=WARN    console=True
    END

    #Same reasoning for services: this image leaves a few units failed by design,
    #so the check is that no *new* one has joined them. A unit on the warn-only
    #list (should-have, not must-have) logs at WARN and still passes; anything
    #else unrecognised fails, same as before.
    #Continue-on-failure (2026-09-04, at the user's request): a plain Fail here
    #stopped this FOR loop at the first unrecognised unit - any others in the
    #same array went unreported - and aborted System Info Check outright, so
    #Verify Flashed Image and Change Console Log Level never ran either. Every
    #bad unit is now reported, and the checks after this one still run.
    ${failed}=    Get Fact    ${f}    systemd.failed
    @{units}=    Split String    ${failed}    ,
    FOR    ${unit}    IN    @{units}
        ${unit}=    Strip String    ${unit}
        Continue For Loop If    not $unit
        IF    "${unit}" in ${PROFILE_WARN_FAILED_UNITS}
            Log    ${unit} failed to start - on the warn-only list (should-have, not must-have), so this does not fail the test.    level=WARN    console=True
        ELSE IF    "${unit}" not in ${PROFILE_KNOWN_FAILED_UNITS}
            Run Keyword And Continue On Failure    Fail
            ...    ${unit} failed to start, and is neither one of the units this image is known to leave failed nor on the warn-only list
        END
    END

Verify Flashed Image
    [Documentation]    Prove the running image is the one the suite deployed.
    ...                The image filename carries its build timestamp - for example
    ...                imx-image-full-...rootfs-20260717130210.wic.bz2 - and
    ...                /etc/os-release reports the same digits as BUILD_ID, so the
    ...                two compare directly. Without this, a flash that wrote the
    ...                wrong file, or did not write at all, leaves every other test
    ...                passing against whatever image was already there.
    ...                The filename comes from the image on disk rather than from
    ...                ${TEST_IMAGE}: that variable carries a hardcoded default in
    ...                Common_Params, so when TS01 has not run in this invocation it
    ...                still holds a stale name and would report a mismatch that is
    ...                not one.
    [Arguments]    ${f}
    ${build_id}=    Get Fact    ${f}    os.build_id
    Run Keyword And Continue On Failure    Should Not Be Empty    ${build_id}    /etc/os-release reports no BUILD_ID

    ${found}=    Run Keyword And Return Status
    ...    OperatingSystem.Directory Should Exist    ${SYSINFO_IMAGES_DIR}
    IF    not ${found}
        Log    No ${SYSINFO_IMAGES_DIR} directory - build ID ${build_id} not cross-checked
        ...    console=${DEBUG_LOG}
        RETURN
    END

    @{images}=    OperatingSystem.List Files In Directory    ${SYSINFO_IMAGES_DIR}    pattern=*.wic.bz2
    ${count}=    Get Length    ${images}
    IF    ${count} != 1
        Log    ${count} images in ${SYSINFO_IMAGES_DIR} - build ID ${build_id} not cross-checked
        ...    console=${DEBUG_LOG}
        RETURN
    END

    @{stamps}=    Get Regexp Matches    ${images}[0]    (\\d{14})    1
    IF    not @{stamps}
        Log    No build stamp in '${images}[0]' - build ID ${build_id} not cross-checked
        ...    console=${DEBUG_LOG}
        RETURN
    END
    Run Keyword And Continue On Failure    Should Be Equal    ${build_id}    ${stamps}[0]
    ...    The DUT is running build ${build_id} but ${images}[0] is the image on disk - the running image is not the one under test
    #The check above no longer stops the keyword, so only claim a match when there is one.
    IF    $build_id == $stamps[0]
        Log    Running image confirmed against ${images}[0]    console=${DEBUG_LOG}
    END
