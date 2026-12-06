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
    
    #gpiodetect on PICO-IMX7D + PI baseboard. Like edm-imx6/Fairy this is seven
    #native SoC banks and no external I2C GPIO expanders (the edm-g-8mp/WB rig's
    #gpiochip5/6 are PCA9555-style expanders at 1-0021/1-0023; here they are the
    #SoC's own GPIO6/GPIO7). Same bank count as i.MX6, different base addresses:
    #i.MX7D maps GPIO1-7 at 30200000-30260000, not i.MX6's 209c000-20b4000.
    #Confirmed via gpiodetect over the console 2026-09-17.

    @{gpio_list}=    Create List
    ...    gpiochip0 [30200000.gpio] (32 lines)
    ...    gpiochip1 [30210000.gpio] (32 lines)
    ...    gpiochip2 [30220000.gpio] (32 lines)
    ...    gpiochip3 [30230000.gpio] (32 lines)
    ...    gpiochip4 [30240000.gpio] (32 lines)
    ...    gpiochip5 [30250000.gpio] (32 lines)
    ...    gpiochip6 [30260000.gpio] (32 lines)
    
    FOR    ${gpio_element}    IN    @{gpio_list}
        Run Keyword And Continue On Failure    Should Contain    ${gpiodetectinfo}   ${gpio_element}
    END
    
   