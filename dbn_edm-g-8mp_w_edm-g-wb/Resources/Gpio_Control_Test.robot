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
#GPIO_P249    gpiochip3    line6
#GPIO_P251    gpiochip3    line7
#GPIO_P255    gpiochip3    line9


# This test is required the external device is the Adafruit FH232H 
# GPIO Pin Mapping - EDM-G-WB, need to check with the baseboard's GPIO Pin Mapping
#follwing rule are the pin mappings
#C0 <> VH_22    GPIO_249    gpiochip3    line6
#C1 <> VH_26    GPIO_251    gpiochip3    line7
#C2 <> VH_32    GPIO_255    gpiochip3    line9

&{GPIO_249}    ft232_pin=C0    chip=3    line=6    vh_pin=VH_22
&{GPIO_251}    ft232_pin=C1    chip=3    line=7    vh_pin=VH_26
&{GPIO_255}    ft232_pin=C2    chip=3    line=9    vh_pin=VH_32

&{GPIO_MAP}    GPIO_249=${GPIO_249}    GPIO_251=${GPIO_251}    GPIO_255=${GPIO_255}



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
    
    # Both levels are read before anything is asserted, so the two can be
    # compared. Asserting on the high read straight away hides the most common
    # rig fault: with the link open, the DUT pin sits at whatever its own pull
    # gives it, the high check passes on that by luck, and only the low check
    # fails - which then reads as "the board's pin is broken" when nothing ever
    # reached the pin at all. See the state comparison below.
    Log    VH PIN High: ${vh_pin}    console=${DEBUG_LOG}
    Set_Pin_As_Output    ${ft232_pin}
    Set_Pin_High    ${ft232_pin}
    Sleep    0.2
    ${high_state}    ${high_out}=    Read Gpio Line State    ${chip}    ${line}

    Log    VH PIN Low : ${vh_pin}    console=${DEBUG_LOG}
    Set_Pin_Low    ${ft232_pin}
    Sleep    0.2
    ${low_state}    ${low_out}=    Read Gpio Line State    ${chip}    ${line}

    # A pin reporting the same level whether the harness drives it high or low is
    # not a pin that misbehaved - nothing reached it. Naming that sends whoever
    # reads the report to the jumper instead of to the board. This is a real
    # fault, not a hypothetical: the pico rig's C0 <> J8_37 link stopped
    # conducting between 2026-09-08 and 2026-09-11 (Yocto build #19 passed, #20
    # failed) and has failed on both Yocto and Debian since, while the other four
    # pins on the same harness kept working.
    IF    '${high_state}' == '${low_state}' and '${high_state}' != 'unknown'
        Fail    ${vh_pin} (chip ${chip} line ${line}) read "${high_state}" with ${ft232_pin} driven BOTH high and low - the level never followed the harness, so the ${ft232_pin} <> ${vh_pin} link is most likely open. Check that jumper before suspecting the board or the image.
    END
    Should Be Equal    ${high_state}    active
    ...    ${vh_pin} (chip ${chip} line ${line}) driven high but gpioget reported "${high_state}". Console showed: ${high_out}
    Should Be Equal    ${low_state}    inactive
    ...    ${vh_pin} (chip ${chip} line ${line}) driven low but gpioget reported "${low_state}". Console showed: ${low_out}

Read Gpio Line State
    [Documentation]    Report the DUT's view of one line as "active", "inactive"
    ...                or "unknown", without asserting, so the caller can compare
    ...                the two drive states before deciding what actually failed.
    ...                The pattern anchors on the quoted line number, which the
    ...                echoed command line does not contain, so the echo cannot be
    ...                mistaken for a reading.
    [Arguments]    ${chip}    ${line}
    SerialLibrary.Reset Input Buffer    ${SERIAL_PORT}
    SerialLibrary.Write Data    gpioget -c ${chip} ${line}${\n}
    ${output}=    SerialLibrary.Read Until    ${TERMINATOR}
    ${matches}=    Get Regexp Matches    ${output}    "${line}"=(active|inactive)    1
    ${state}=    Set Variable If    ${matches}    ${matches}[-1]    unknown
    RETURN    ${state}    ${output}

Test GPIO Output Mode
    [Arguments]    ${gpio_name}
    ${gpio_dict}=    Get From Dictionary    ${GPIO_MAP}    ${gpio_name}
    ${ft232_pin}=       Get From Dictionary    ${gpio_dict}    ft232_pin
    ${chip}=        Get From Dictionary    ${gpio_dict}    chip
    ${line}=        Get From Dictionary    ${gpio_dict}    line    
    ${vh_pin}=        Get From Dictionary    ${gpio_dict}    vh_pin
    
    # Both directions are sampled before anything is asserted, for the same reason
    # as the input-mode test above: with the link open the FT232H reads whatever
    # its own pin floats to, one of the two checks passes on that by luck, and the
    # other gets reported as a DUT fault. The releases happen before the asserts
    # too, so a failure never leaves gpioset holding the line for the next pin.
    # Test Pull High
    Set Pin As Input    ${ft232_pin}
    SerialLibrary.Reset Input Buffer    ${SERIAL_PORT}
    SerialLibrary.Write Data    gpioset -c ${chip} ${line}=1&${\n}
    ${gpioset_log}=    SerialLibrary.Read Until    ${TERMINATOR}
    Sleep    0.2
    ${high_read}=    Read_Pin    ${ft232_pin}
    SerialLibrary.Reset Input Buffer    ${SERIAL_PORT}
    SerialLibrary.Write Data    killall gpioset${\n}
    ${gpioset_kill_log}=    SerialLibrary.Read Until    ${TERMINATOR}

    # Test Pull Low
    Set Pin As Input    ${ft232_pin}
    SerialLibrary.Reset Input Buffer    ${SERIAL_PORT}
    SerialLibrary.Write Data    gpioset -c ${chip} ${line}=0&${\n}
    ${gpioset_log}=    SerialLibrary.Read Until    ${TERMINATOR}
    Sleep    0.2
    ${low_read}=    Read_Pin    ${ft232_pin}
    SerialLibrary.Reset Input Buffer    ${SERIAL_PORT}
    SerialLibrary.Write Data    killall gpioset${\n}
    ${gpioset_kill_log}=    SerialLibrary.Read Until    ${TERMINATOR}

    IF    ${high_read} == ${low_read}
        Run Keyword And Continue On Failure    Fail
        ...    ${vh_pin} (chip ${chip} line ${line}) read back ${high_read} at ${ft232_pin} whether the DUT drove it high or low - the level never followed the DUT, so the ${ft232_pin} <> ${vh_pin} link is most likely open. Check that jumper before suspecting the board or the image.
    ELSE
        Run Keyword And Continue On Failure    Should Be True    ${high_read}
        ...    ${vh_pin} (chip ${chip} line ${line}) was driven high by the DUT but ${ft232_pin} read back low
        Run Keyword And Continue On Failure    Should Not Be True    ${low_read}
        ...    ${vh_pin} (chip ${chip} line ${line}) was driven low by the DUT but ${ft232_pin} read back high
    END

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













