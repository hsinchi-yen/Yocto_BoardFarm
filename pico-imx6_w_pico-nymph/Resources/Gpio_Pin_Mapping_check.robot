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
    
    #gpiopinfo in pico-imx6 - Nymph. i.MX6 exposes its 7 native GPIO banks
    #directly (confirmed via gpiodetect on 2026-09-11) - unlike edm-g-8mp/WB,
    #this baseboard has no external I2C GPIO expanders (gpiochip5/6 there are
    #PCA9555-style expanders at 1-0021/1-0023; here they're just the SoC's own
    #GPIO6/GPIO7 banks).

    @{gpio_list}=    Create List
    ...    gpiochip0 [209c000.gpio] (32 lines)
    ...    gpiochip1 [20a0000.gpio] (32 lines)
    ...    gpiochip2 [20a4000.gpio] (32 lines)
    ...    gpiochip3 [20a8000.gpio] (32 lines)
    ...    gpiochip4 [20ac000.gpio] (32 lines)
    ...    gpiochip5 [20b0000.gpio] (32 lines)
    ...    gpiochip6 [20b4000.gpio] (32 lines)
    
    FOR    ${gpio_element}    IN    @{gpio_list}
        Run Keyword And Continue On Failure    Should Contain    ${gpiodetectinfo}   ${gpio_element}
    END
    
   