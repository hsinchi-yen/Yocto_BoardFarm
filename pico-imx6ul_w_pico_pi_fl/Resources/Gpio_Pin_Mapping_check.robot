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
    
    #gpiodetect on PICO-IMX6ULL + PI baseboard: five native SoC banks (GPIO1-5)
    #and no external I2C GPIO expanders. i.MX6UL/ULL maps them at 209c000-20ac000,
    #which is the same base as i.MX6Q but with two banks fewer.
    #Confirmed via gpiodetect over the console 2026-10-01.

    @{gpio_list}=    Create List
    ...    gpiochip0 [209c000.gpio] (32 lines)
    ...    gpiochip1 [20a0000.gpio] (32 lines)
    ...    gpiochip2 [20a4000.gpio] (32 lines)
    ...    gpiochip3 [20a8000.gpio] (32 lines)
    ...    gpiochip4 [20ac000.gpio] (32 lines)

    FOR    ${gpio_element}    IN    @{gpio_list}
        Run Keyword And Continue On Failure    Should Contain    ${gpiodetectinfo}   ${gpio_element}
    END
    
   