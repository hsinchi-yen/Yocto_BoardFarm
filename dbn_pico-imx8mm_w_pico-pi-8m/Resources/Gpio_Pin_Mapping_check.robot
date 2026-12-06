*** Settings ***
Resource        ../Resources/Common_Params.robot

*** Variables ***


*** Keywords ***
Dump GPIO Port Mapping info
   SerialLibrary.Write Data    gpiodetect${\n}
   Sleep    1
   ${gpiodetectinfo}=    Seriallibrary.Read All Data    UTF-8
   GPIO Port Mapping Checker    ${gpiodetectinfo}
   Log    ${gpiodetectinfo}    console=${DEBUG_LOG}
   
   SerialLibrary.Write Data    gpioinfo${\n}
   ${gpioinfolog}=    Seriallibrary.Read Until    ${TERMINATOR}
    Log    ${gpioinfolog}    console=${DEBUG_LOG}

GPIO Port Mapping Checker
    [Arguments]    ${gpiodetectinfo}
    #Log to Console    ${gpiodetectinfo}
    #Log    ${gpiodetectinfo}
    
    #Corrected 2026-09-03: this was edm-g-8mp - WB's gpiochip list (see the old
    #comment this replaced), copied wholesale and never valid for this board.
    #This board's `gpiodetect` only ever reports gpiochip0-4, the SoC's own
    #native GPIO banks - confirmed live on the DUT.
    #
    #gpiochip5 [1-0021] and gpiochip6 [1-0023] were edm-g-8mp's two external
    #I2C GPIO expanders. Checked both addresses directly with `i2cdetect -y 1`
    #on this board: 0x23 gets no response at all (genuinely absent), but 0x21
    #DOES respond - something is physically on the bus there, it just has no
    #kernel driver bound to it on this image, so it never becomes a gpiochip.
    #Worth a look if this board is expected to have that expander wired up;
    #for this test (which checks `gpiodetect` output, i.e. what the running
    #kernel actually exposes) neither belongs in the expected list as long as
    #that's the case.
    @{gpio_list}=    Create List
    ...    gpiochip0 [30200000.gpio] (32 lines)
    ...    gpiochip1 [30210000.gpio] (32 lines)
    ...    gpiochip2 [30220000.gpio] (32 lines)
    ...    gpiochip3 [30230000.gpio] (32 lines)
    ...    gpiochip4 [30240000.gpio] (32 lines)
    
    FOR    ${gpio_element}    IN    @{gpio_list}
        Run Keyword And Continue On Failure    Should Contain    ${gpiodetectinfo}   ${gpio_element}
    END
    
   