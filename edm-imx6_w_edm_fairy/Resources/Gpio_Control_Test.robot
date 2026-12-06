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
# J4 GPIO header. The FT232H is now dedicated to this GPIO test: the reserved-UART
# test (VH40_Uart_Test.robot) was moved to its own FT232R USB-UART adapter
# (serial FT0EC00P -> /dev/ttyEXTUART), so there is no longer any GPIO<->UART MPSSE
# mode switch to coordinate on this FT232H.
# The FT232H<->DUT pin pairing below was determined empirically on 2026-09-14 by a
# one-to-one comparison (drive each FT232H pin, read which J4 GPIO followed).
# edm-imx6/Fairy J4 GPIOs and their FT232H pin (unchanged - verified, passes in the
# full run):
#   C7 <> GPIO_P262   gpiochip0 line24
#   C4 <> GPIO_P259   gpiochip2 line26
#   C6 <> GPIO_P258   gpiochip2 line27
#   C5 <> GPIO_P256   gpiochip5 line2
#   C2 <> GPIO_P260   gpiochip5 line31
# (The EDM-G-WB template used C0/C1/C2 <> gpiochip3 line6/7/9 - wrong for i.MX6.)

&{GPIO_P262}    ft232_pin=C7    chip=0    line=24    vh_pin=J4_GPIO_P262
&{GPIO_P259}    ft232_pin=C4    chip=2    line=26    vh_pin=J4_GPIO_P259
&{GPIO_P258}    ft232_pin=C6    chip=2    line=27    vh_pin=J4_GPIO_P258
&{GPIO_P256}    ft232_pin=C5    chip=5    line=2     vh_pin=J4_GPIO_P256
&{GPIO_P260}    ft232_pin=C2    chip=5    line=31    vh_pin=J4_GPIO_P260

&{GPIO_MAP}    GPIO_P262=${GPIO_P262}    GPIO_P259=${GPIO_P259}    GPIO_P258=${GPIO_P258}    GPIO_P256=${GPIO_P256}    GPIO_P260=${GPIO_P260}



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













