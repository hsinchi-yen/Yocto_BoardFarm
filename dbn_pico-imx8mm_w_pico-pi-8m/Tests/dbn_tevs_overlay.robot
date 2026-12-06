*** Settings ***
Library           Collections
Library           String
Resource          ../Resources/Common_Params.robot
Suite Setup       Open Serial Port
Suite Teardown    Close Serial Port

*** Variables ***
${PRIOR_UBOOT_PROMPT}    Hit any key to stop autoboot:
${UBOOT_PROMPT}          u-boot=>

*** Test Cases ***
Enable TEVS Overlay In Uboot
    [Tags]    NoNetConfig
    Ensure Serial Root Shell
    SerialLibrary.Write Data    reboot${\n}
    ${bootlog}=    SerialLibrary.Read Until    ${PRIOR_UBOOT_PROMPT}
    Should Contain    ${bootlog}    ${PRIOR_UBOOT_PROMPT}    Never reached the autoboot prompt
    SerialLibrary.Write Data    ${\n}${\n}${\n}
    ${uboot_log}=    SerialLibrary.Read Until    ${UBOOT_PROMPT}
    Log    UBOOT_ENTER=${uboot_log}    console=yes
    Should Contain    ${uboot_log}    ${UBOOT_PROMPT}    Failed to drop into U-Boot
    SerialLibrary.Write Data    printenv baseboard${\n}
    ${bb}=    SerialLibrary.Read Until    ${UBOOT_PROMPT}
    Log    BASEBOARD=${bb}    console=yes
    SerialLibrary.Write Data    printenv dtoverlay${\n}
    ${dov}=    SerialLibrary.Read Until    ${UBOOT_PROMPT}
    Log    DTOVERLAY_BEFORE=${dov}    console=yes
    SerialLibrary.Write Data    setenv dtoverlay ili9881c tevs${\n}
    ${set}=    SerialLibrary.Read Until    ${UBOOT_PROMPT}
    SerialLibrary.Write Data    saveenv${\n}
    ${save}=    SerialLibrary.Read Until    ${UBOOT_PROMPT}
    Log    SAVEENV=${save}    console=yes
    SerialLibrary.Write Data    printenv dtoverlay${\n}
    ${dov2}=    SerialLibrary.Read Until    ${UBOOT_PROMPT}
    Log    DTOVERLAY_AFTER=${dov2}    console=yes
    SerialLibrary.Write Data    boot${\n}
    ${bootlog2}=    SerialLibrary.Read Until    ${LOGIN_PROMPT}
    Log    BOOT_AFTER=${bootlog2}    console=yes
    Should Contain    ${bootlog2}    Overlaying tevs    boot.scr did not apply the tevs overlay
    Should Contain    ${bootlog2}    ${LOGIN_PROMPT}    DUT did not reach login after applying the overlay
