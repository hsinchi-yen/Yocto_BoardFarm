=========================================================================
 Copyright 2025 Technexion Ltd.
 Test Case No      : Case TNPT-TBD
 Category          : Function - GPIO Control Test
 Script name       : Gpio_Control_Test.robot
 Author            : Lance
 Date created      : 20250331
=========================================================================

*** Settings ***
# Imported by Common_Params.robot, which also loads the FT232H library.
# Keeping these imports here would create a circular resource dependency.
#Resource        ../Resources/Common_Params.robot
#Library         ../Libraries/Adfruit_FT232_GPIO.py
Library         OperatingSystem

*** Variables ***
# External Adafruit FT232H wired to the DUT GPIO header, C-bus pins only. GPIO-only since
# 2026-10-06: the reserved-UART test has its own USB-UART adapter (/dev/ttyEXTUART). Initialize
# GPIO Mode unbinds ftdi_sio for MPSSE; Release FT232H GPIO Mode resets the chip and rebinds it.
#
# Naming: the DUT pins are the GPIO_Pnn names the device tree publishes (as on pico-imx6).
# Chip and line come from `gpioinfo` on this SoC (i.MX6ULL, kernel 6.18.20, 2026-10-05) -
# none of it carries over from i.MX6/i.MX8 suites, where the same names sit on other lines:
#
#   FT232H   DUT pin     gpiochip  line   SoC GPIO     pad
#   C1  <>   GPIO_P26    3         21     GPIO4_IO21   CSI_DATA00
#   C2  <>   GPIO_P28    3         22     GPIO4_IO22   CSI_DATA01
#   C3  <>   GPIO_P30    3         23     GPIO4_IO23   CSI_DATA02
#   C5  <>   GPIO_P48    4         2      GPIO5_IO02   SNVS_TAMPER2
#   C0  <>   GPIO_P24    3         19     GPIO4_IO19   CSI_VSYNC
#   C4  <>   GPIO_P34    0         18     GPIO1_IO18   UART1_CTS_B
#
# To re-derive the chip/line after a rewiring, on the DUT:
#     gpioinfo | grep -E "^gpiochip|GPIO_P24|GPIO_P26|GPIO_P28|GPIO_P30|GPIO_P34|GPIO_P48"
#
# The rig owner gave the wiring on 2026-10-05 as P34<>C4, P24<>C0, P26<>C1, P28<>C2,
# P30<>C3, P48<>C5, and all six pair exactly that way. Checked both directions (DUT gpioset
# -> which FT232H pin follows; FT232H pin -> DUT gpioget) and, for C0/C4, with the FT232H
# only listening: neither moves during Wi-Fi SDIO, UART3 or I2C traffic. An earlier pass the
# same afternoon saw C0 on NAND_RE_B (the USDHC2 Wi-Fi SDIO clock) and C4 on nothing - the
# connections were not seated then. If a pair fails after rewiring, repeat the listen-only
# check before blaming the line: driving a pin that has landed on the SDIO clock fights it.
#
# History: inherited from edm-imx6/Fairy (C7/C4/C6/C5/C2 to gpiochip0/2/5), which was never
# right for this SoC.

&{GPIO_P26}      ft232_pin=C1    chip=3    line=21    vh_pin=GPIO_P26
&{GPIO_P28}      ft232_pin=C2    chip=3    line=22    vh_pin=GPIO_P28
&{GPIO_P30}      ft232_pin=C3    chip=3    line=23    vh_pin=GPIO_P30
&{GPIO_P48}      ft232_pin=C5    chip=4    line=2     vh_pin=GPIO_P48
&{GPIO_P24}      ft232_pin=C0    chip=3    line=19    vh_pin=GPIO_P24
&{GPIO_P34}      ft232_pin=C4    chip=0    line=18    vh_pin=GPIO_P34

&{GPIO_MAP}    GPIO_P26=${GPIO_P26}    GPIO_P28=${GPIO_P28}    GPIO_P30=${GPIO_P30}    GPIO_P48=${GPIO_P48}    GPIO_P24=${GPIO_P24}    GPIO_P34=${GPIO_P34}



*** Keywords ***
Test GPIO Input Mode
    [Arguments]    ${gpio_name}
    #${ft232_pin}=    Set Variable    ${GPIO_MAP[${gpio_name}]["ft232_pin"]}
    #${chip}=    Set Variable    ${GPIO_MAP[${gpio_name}]["chip"]}
    #${line}=    Set Variable    ${GPIO_MAP[${gpio_name}]["line"]}
    ${gpio_dict}=    Get From Dictionary    ${GPIO_MAP}    ${gpio_name}
    ${ft232_pin}=       Get From Dictionary    ${gpio_dict}    ft232_pin
    ${chip}=        Get From Dictionary    ${gpio_dict}    chip
    ${line}=        Get From Dictionary    ${gpio_dict}    line    
    ${vh_pin}=        Get From Dictionary    ${gpio_dict}    vh_pin
    
    # Test High State
    Log    VH PIN High: ${vh_pin}    console=${DEBUG_LOG}
    Set_Pin_As_Output    ${ft232_pin}
    Set_Pin_High    ${ft232_pin}
    Sleep    0.2
    SerialLibrary.Reset Input Buffer    ${SERIAL_PORT}
    SerialLibrary.Write Data    gpioget -c ${chip} ${line}${\n}
    ${output}=    SerialLibrary.Read Until    ${TERMINATOR}
    Should Contain    ${output}    "${line}"=active

    # Test Low State
    Log    VH PIN Low : ${vh_pin}    console=${DEBUG_LOG}
    Set_Pin_Low    ${ft232_pin}
    Sleep    0.2
    SerialLibrary.Reset Input Buffer    ${SERIAL_PORT}
    SerialLibrary.Write Data    gpioget -c ${chip} ${line}${\n}
    ${output}=    SerialLibrary.Read Until    ${TERMINATOR}
    Should Contain    ${output}    "${line}"=inactive

Test GPIO Output Mode
    [Arguments]    ${gpio_name}
    ${gpio_dict}=    Get From Dictionary    ${GPIO_MAP}    ${gpio_name}
    ${ft232_pin}=       Get From Dictionary    ${gpio_dict}    ft232_pin
    ${chip}=        Get From Dictionary    ${gpio_dict}    chip
    ${line}=        Get From Dictionary    ${gpio_dict}    line    
    ${vh_pin}=        Get From Dictionary    ${gpio_dict}    vh_pin
    
    # Test Pull High
    Set Pin As Input    ${ft232_pin}
    SerialLibrary.Reset Input Buffer    ${SERIAL_PORT}
    SerialLibrary.Write Data    gpioset -c ${chip} ${line}=1&${\n}
    ${gpioset_log}=    SerialLibrary.Read Until    ${TERMINATOR}
    Sleep    0.2
    ${pin_state}=    Read_Pin    ${ft232_pin}
    Run Keyword And Continue On Failure    Should Be True    ${pin_state}
    SerialLibrary.Reset Input Buffer    ${SERIAL_PORT}
    SerialLibrary.Write Data    killall gpioset${\n}
    ${gpioset_kill_log}=    SerialLibrary.Read Until    ${TERMINATOR}

    # Test Pull Low
    Set Pin As Input    ${ft232_pin}
    SerialLibrary.Reset Input Buffer    ${SERIAL_PORT}
    SerialLibrary.Write Data    gpioset -c ${chip} ${line}=0&${\n}
    ${gpioset_log}=    SerialLibrary.Read Until    ${TERMINATOR}
    Sleep    0.2
    ${pin_state}=    Read_Pin    ${ft232_pin}
    Run Keyword And Continue On Failure    Should Not Be True    ${pin_state}
    SerialLibrary.Reset Input Buffer    ${SERIAL_PORT}
    SerialLibrary.Write Data    killall gpioset${\n}
    ${gpioset_kill_log}=    SerialLibrary.Read Until    ${TERMINATOR}

Verify GPIO Input Functionality
    [Arguments]    ${gpio_name}
    [Documentation]    Verifies that the GPIO pin works correctly in input mode
    Test GPIO Input Mode    ${gpio_name}

Verify GPIO Output Functionality
    [Arguments]    ${gpio_name}
    [Documentation]    Verifies that the GPIO pin works correctly in output mode
    Test GPIO Output Mode    ${gpio_name}


GPIO Pin IO Verification
    FOR    ${gpio_name}    IN    @{GPIO_MAP.keys()}
        Log    Testing ${gpio_name}    console=${DEBUG_LOG}
        
        # Test Input Mode
        Run Keyword And Continue On Failure    Verify GPIO Input Functionality    ${gpio_name}
        Sleep    1
        
        # Test Output Mode
        Run Keyword And Continue On Failure    Verify GPIO Output Functionality    ${gpio_name}
        Sleep    1
    END


#----orginal test case  and keywords
#VH_22 GPIO_249 - Input Test
#    Set Pin As Output    C0
#    Set Pin High    C0
#    SerialLibrary.Write Data    gpioget -c 3 6${\n}
#    Sleep    1
#    ${output}=    SerialLibrary.Read All Data    UTF-8
#    Log    ${output}
#    Should Contain    ${output}    active

#    Set Pin As Output    C0
#    Set Pin Low    C0
#    SerialLibrary.Write Data    gpioget -c 3 6${\n}
#    Sleep    1
#    ${output}=    SerialLibrary.Read All Data    UTF-8
#    Log    ${output}
#    Should Contain    ${output}    inactive

#VH_26 GPIO_251 - Input Test
#    Set Pin As Output    C1
#    Set Pin High    C1
#    SerialLibrary.Write Data    gpioget -c 3 7${\n}
#    Sleep    1
#    ${output}=    SerialLibrary.Read All Data    UTF-8
#    Should Contain    ${output}    active

#    Set Pin As Output    C1
#    Set Pin Low    C1
#    SerialLibrary.Write Data    gpioget -c 3 7${\n}
#    Sleep    1
#    ${output}=    SerialLibrary.Read All Data    UTF-8
#    Log    ${output}
#    Should Contain    ${output}    inactive

#VH_32 GPIO_255 - Input Test
#    Set Pin As Output    C2
#    Set Pin High    C2
#    SerialLibrary.Write Data    gpioget -c 3 9${\n}
#    Sleep    1
#    ${output}=    SerialLibrary.Read All Data    UTF-8
#    Log    ${output}
#    Should Contain    ${output}    active

#    Set Pin As Output    C2
#    Set Pin Low    C2
#    SerialLibrary.Write Data    gpioget -c 3 9${\n}
#    Sleep    1
#    ${output}=    SerialLibrary.Read All Data    UTF-8
#    Log    ${output}
#    Should Contain    ${output}    inactive


#VH_22 GPIO_249 - Output Test
#    Set Pin As Input    C0
    
    #Pull High
#    Sleep    0.5
#    SerialLibrary.Write Data    gpioset -c 3 6=0&${\n}
#    ${vh22_pin_state}=    Read Pin    C0
#    Log    ${vh22_pin_state}    console=${DEBUG_LOG}
#    #Pull Low
#    SerialLibrary.Write Data    killall gpioset${\n}
#    Sleep    1
#    ${gpioset_kill_log}=    SerialLibrary.Read All Data    UTF-8
#    Log    ${gpioset_kill_log}    console=${DEBUG_LOG}
#    #Pull Low
#    Sleep    0.5
#    SerialLibrary.Write Data    gpioset -c 3 6=1&${\n}
#    ${vh22_pin_state}=    Read Pin    C0
#    Log    ${vh22_pin_state}    console=${DEBUG_LOG}
#    #Pull Low
#    SerialLibrary.Write Data    killall gpioset${\n}
#    Sleep    1
#    ${gpioset_kill_log}=    SerialLibrary.Read All Data    UTF-8













