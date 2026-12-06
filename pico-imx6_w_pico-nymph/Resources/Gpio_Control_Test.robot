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
# This test requires the external Adafruit FT232H adapter wired to the DUT's
# J4 GPIO header. The FT232H is dedicated to this GPIO test: the reserved-UART
# test (VH40_Uart_Test.robot) uses its own USB-UART adapter on /dev/ttyEXTUART,
# so there is no GPIO<->UART MPSSE mode switch to coordinate on this FT232H.
#
# Naming: the DUT pins are the GPIO_Pnn names the device tree itself publishes -
# `gpioinfo` prints them, so they can be looked up rather than guessed. The chip
# and line below come straight from that output, read on kernel 6.6 (scarthgap
# 6.6.52) on 2026-09-24:
#
#   FT232H   DUT pin      gpiochip   line
#   C0  <>   GPIO_P28     4          20
#   C1  <>   GPIO_P30     4          26
#   C2  <>   GPIO_P32     4          27
#   C3  <>   GPIO_P34     5          0
#
# Note gpiochip4 holds three of the four and gpiochip5 the last one - the pin
# numbers on the header are consecutive but the controller lines are not, so
# nothing here can be extrapolated from a neighbour.
#
# To re-derive this list after a rewiring, on the DUT:
#     gpioinfo | grep -E "^gpiochip|GPIO_P28|GPIO_P30|GPIO_P32|GPIO_P34"
# and read the chip from the nearest preceding gpiochip header. (gpiofind would
# be tidier but is not present in this image.)
#
# History: an earlier bench wired five different pins - C7/C4/C6/C5/C2 to
# GPIO_P262/P259/P258/P256/P260 - and that pairing had to be found empirically
# on 2026-09-14 by driving each FT232H pin and watching which line followed,
# because the pins in use then were not the ones the device tree names. The
# EDM-G-WB template before that used C0/C1/C2 against gpiochip3 lines 6/7/9,
# which was never right for i.MX6.

&{GPIO_P28}     ft232_pin=C0    chip=4    line=20    vh_pin=J4_GPIO_P28
&{GPIO_P30}     ft232_pin=C1    chip=4    line=26    vh_pin=J4_GPIO_P30
&{GPIO_P32}     ft232_pin=C2    chip=4    line=27    vh_pin=J4_GPIO_P32
&{GPIO_P34}     ft232_pin=C3    chip=5    line=0     vh_pin=J4_GPIO_P34

&{GPIO_MAP}    GPIO_P28=${GPIO_P28}    GPIO_P30=${GPIO_P30}    GPIO_P32=${GPIO_P32}    GPIO_P34=${GPIO_P34}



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













