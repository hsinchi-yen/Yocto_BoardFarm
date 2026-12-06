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
#Default GPIO PIN Define in EDM-G-WB and EDM-G-WIZARD
#GPIO_P249    gpiochip1    line8
#GPIO_P251    gpiochip1    line9
#GPIO_P255    gpiochip1    line11


# This test is required the external device is the Adafruit FH232H
# GPIO Pin Mapping - EDM-G-WB, need to check with the baseboard's GPIO Pin Mapping
#follwing rule are the pin mappings
#C0 <> VH_22    GPIO_249    gpiochip1    line8
#C1 <> VH_26    GPIO_251    gpiochip1    line9
#C2 <> VH_32    GPIO_255    gpiochip1    line11
#Corrected 2026-08-28: `gpioinfo`/`/sys/kernel/debug/gpio` on the DUT itself
#show GPIO_P249/P251/P255 named on gpiochip1 lines 8/9/11 - the chip3
#line6/7/9 this table previously pointed at are unnamed, unconsumed lines on
#a different controller entirely, unconnected to the VH40 header. That
#mismatch, not the wiring, is what every prior GPIO/UART investigation on
#this test case was chasing.

&{GPIO_249}    ft232_pin=C0    chip=1    line=8     vh_pin=VH_22
&{GPIO_251}    ft232_pin=C1    chip=1    line=9     vh_pin=VH_26
&{GPIO_255}    ft232_pin=C2    chip=1    line=11    vh_pin=VH_32

&{GPIO_MAP}    GPIO_249=${GPIO_249}    GPIO_251=${GPIO_251}    GPIO_255=${GPIO_255}



*** Keywords ***
Wait For Pin State
    [Documentation]    Poll Read_Pin for up to 1s (10 x 0.1s) for the expected
    ...                state instead of a single fixed-delay sample. Returns
    ...                whatever the last read was, so a pin that never gets
    ...                there still fails with the real final value.
    [Arguments]    ${ft232_pin}    ${expected}
    FOR    ${attempt}    IN RANGE    1    11
        ${pin_state}=    Read_Pin    ${ft232_pin}
        Exit For Loop If    ${pin_state} == ${expected}
        Sleep    0.1
    END
    RETURN    ${pin_state}

Extract Gpio Read Value
    [Documentation]    Pull the bare 0/1 that libgpiod v1's gpioget prints out of
    ...                the serial capture, ignoring the echoed command, the
    ...                bracketed-paste escape lines, and the shell prompt. Returns
    ...                the last standalone-digit line (gpioget prints exactly one).
    [Arguments]    ${output}
    @{lines}=    Split To Lines    ${output}
    ${value}=    Set Variable    ${EMPTY}
    FOR    ${ln}    IN    @{lines}
        ${s}=    Strip String    ${ln}
        IF    '${s}' == '0' or '${s}' == '1'
            ${value}=    Set Variable    ${s}
        END
    END
    Should Not Be Empty    ${value}    gpioget produced no 0/1 value line. Console showed: ${output}
    RETURN    ${value}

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
    SerialLibrary.Write Data    gpioget ${chip} ${line}${\n}
    ${output}=    SerialLibrary.Read Until    ${TERMINATOR}
    # libgpiod v1.6.3 (this Debian image) has no -c flag and prints a bare 1/0,
    # not v2's "<line>"=active/inactive. High reads as 1.
    ${value}=    Extract Gpio Read Value    ${output}
    Should Be Equal    ${value}    1    ${vh_pin} (chip ${chip} line ${line}) driven high but gpioget read '${value}'

    # Test Low State
    Log    VH PIN Low : ${vh_pin}    console=${DEBUG_LOG}
    Set_Pin_Low    ${ft232_pin}
    Sleep    0.2
    SerialLibrary.Reset Input Buffer    ${SERIAL_PORT}
    SerialLibrary.Write Data    gpioget ${chip} ${line}${\n}
    ${output}=    SerialLibrary.Read Until    ${TERMINATOR}
    # v1.6.3: low reads as 0 (v2 said "<line>"=inactive).
    ${value}=    Extract Gpio Read Value    ${output}
    Should Be Equal    ${value}    0    ${vh_pin} (chip ${chip} line ${line}) driven low but gpioget read '${value}'

Test GPIO Output Mode
    [Arguments]    ${gpio_name}
    ${gpio_dict}=    Get From Dictionary    ${GPIO_MAP}    ${gpio_name}
    ${ft232_pin}=       Get From Dictionary    ${gpio_dict}    ft232_pin
    ${chip}=        Get From Dictionary    ${gpio_dict}    chip
    ${line}=        Get From Dictionary    ${gpio_dict}    line    
    ${vh_pin}=        Get From Dictionary    ${gpio_dict}    vh_pin
    
    # Test Pull High
    # The real bug that made this read unreliable was Set Pin As Input not
    # reaching the FT232H at all (fixed in Adfruit_FT232_GPIO.py - see that
    # file's set_pin_as_input()). Polling here instead of one fixed-delay
    # sample is kept anyway: it costs nothing when the pin is already
    # correct, and gives a real settling margin instead of a guessed one for
    # whatever normal propagation delay remains.
    Set Pin As Input    ${ft232_pin}
    SerialLibrary.Reset Input Buffer    ${SERIAL_PORT}
    # v1.6.3 gpioset has no -c and, with the default mode, releases the line the
    # instant it exits - so it must hold with --mode=signal (--background detaches
    # so the prompt returns), and killall below sends the SIGTERM that releases it.
    SerialLibrary.Write Data    gpioset --mode=signal --background ${chip} ${line}=1${\n}
    ${gpioset_log}=    SerialLibrary.Read Until    ${TERMINATOR}
    ${pin_state}=    Wait For Pin State    ${ft232_pin}    ${True}
    Run Keyword And Continue On Failure    Should Be True    ${pin_state}
    SerialLibrary.Reset Input Buffer    ${SERIAL_PORT}
    SerialLibrary.Write Data    killall gpioset${\n}
    ${gpioset_kill_log}=    SerialLibrary.Read Until    ${TERMINATOR}

    # Test Pull Low
    Set Pin As Input    ${ft232_pin}
    SerialLibrary.Reset Input Buffer    ${SERIAL_PORT}
    SerialLibrary.Write Data    gpioset --mode=signal --background ${chip} ${line}=0${\n}
    ${gpioset_log}=    SerialLibrary.Read Until    ${TERMINATOR}
    ${pin_state}=    Wait For Pin State    ${ft232_pin}    ${False}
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













