*** Settings ***
Library         String
Library    DateTime
Resource        ../Resources/Common_Params.robot

*** Variables ***
#Fallback only - Check Spi Device Instance discovers the real node at run
#time. This board enumerates /dev/spidev1.0 (spi_master spi1, device spi1.0),
#confirmed on the DUT 2026-09-23; the old 0.1 default matched neither the bus
#nor the chip select here.
${SPI_DEVICE}    /dev/spidev1.0
#loop n=n+1, test for 3 times, use loop as 4
${LOOP_TIME}     4
${SPI_FOLDER}    spidev-test
${SPI_Tool}    spidev_test
@{spi_test_results}    #Save result for each count
*** Keywords ***
# Spi Device Test
   
#     ${SPI_DEVICE}=    Check Spi Device Instance
#     Log    spi device: ${SPI_DEVICE}

#     FOR    ${test_counter}    IN RANGE    1    ${LOOP_TIME}
#         ${test pattern}=    Generate Random String    32    [NUMBERS]abcdef
#         SerialLibrary.Write Data    ./spidev_test -D ${SPI_DEVICE} -p ${test pattern} -v${\n}
#         Sleep    1
#         ${spi_test_log}=    Seriallibrary.Read All Data    UTF-8
#         Log    ${spi_test_log}     
#         Pattern Correctness Verification    ${test pattern}    ${spi_test_log}   
#     END
#     SerialLibrary.Write Data    cd ~${\n}

Spi Device Test
    ${SPI_DEVICE}=    Check Spi Device Instance
    Log    spi device: ${SPI_DEVICE}    console=${DEBUG_LOG}

    FOR    ${test_counter}    IN RANGE    1    ${LOOP_TIME}
        ${test pattern}=    Generate Random String    32    [NUMBERS]abcdef
        SerialLibrary.Write Data    spidev_test -D ${SPI_DEVICE} -p ${test pattern} -v${\n}
        Sleep    1
        ${spi_test_log}=    Seriallibrary.Read All Data    UTF-8
        Log    ${spi_test_log}    console=${DEBUG_LOG}
        Pattern Correctness Verification    ${test pattern}    ${spi_test_log}

        # save each result for each count
        ${html_row}=    Catenate
        ...    <td style="width:80px;"><b>Count${test_counter}</b></td>
        ...    <td><pre>${spi_test_log}</pre></td>
        Append To List    ${spi_test_results}    ${html_row}
    END

    SerialLibrary.Write Data    cd ~${\n}

    
Print SPI Test HTML Table
    # Create a list to hold the HTML table elements
    ${table}=    Create List
    # Add the opening table tag with styling for borders and alignment
    Append To List    ${table}    <table border="1" style="border-collapse:collapse;text-align:left;">
    # Add the header row with column titles
    Append To List    ${table}    <tr><th style="width:80px;">Count</th><th style="width:960px;">SPI Test Result</th></tr>

    # Loop through each test result and add as a table row
    FOR    ${row}    IN    @{spi_test_results}
        Append To List    ${table}    <tr>${row}</tr>
    END

    # Add the closing table tag
    Append To List    ${table}    </table>
    # Join all table elements with newlines and log as HTML
    ${html}=    Catenate    SEPARATOR=\n    @{table}
    Log    ${html}    html=True

Git Clone SPI and Test
    SerialLibrary.Write Data    ifconfig -a | grep -E "end|eth|mlan|wlan" -A 2${\n}
    Sleep    1
    ${chklog}=    SerialLibrary.Read All Data    UTF-8
    Log    ${chklog}    console=${DEBUG_LOG}

    ${conn_stat}=    Run Keyword And Return Status    Should Match Regexp    ${chklog}    inet\ \\w+.\\w+.\\w+.\\w+

    IF    ${conn_stat} == $True
        ${isfolder}=    Check SPI Folder and Tool    ${SPI_FOLDER}
        
        IF    ${isfolder} == $True
            SerialLibrary.Write Data    cd ${SPI_FOLDER}${\n}
            Spi Device Test
        ELSE
            SerialLibrary.Write Data    git clone https://github.com/rm-hull/spidev-test.git${\n}
            Sleep    20
            ${dl_log}=    SerialLibrary.Read Until    ${TERMINATOR}
            Log    ${dl_log}    console=${DEBUG_LOG}

            ${isfolder}=    Check SPI Folder and Tool    ${SPI_FOLDER}  
            SerialLibrary.Write Data    cd ${SPI_FOLDER}${\n}
            SerialLibrary.Write Data    chmod 775 *${\n}
            SerialLibrary.Write Data    gcc spidev_test.c -o spidev_test${\n}
            Sleep    1
            ${istool}=    Check SPI Folder and Tool    ${SPI_Tool}
            Spi Device Test
        END
          
    ELSE    
        Log    Internal LAN/WLAN Connection is ${conn_stat}    console=${DEBUG_LOG}
        Fail
    END
    
Check SPI Folder and Tool
    [Arguments]    ${SPI_ITEM}
    
    SerialLibrary.Write Data    ls${\n}
    Sleep    2
    ${item_chk}=    Seriallibrary.Read All Data    UTF-8
    ${isitem}=    Run Keyword And Return Status    Should Contain    ${item_chk}    ${SPI_ITEM}
    
    RETURN     ${isitem}


Pattern Correctness Verification
    [Arguments]    ${verify_pattern}    ${test_log}

   @{lines}=    Split To Lines    ${test_log}
    ${tx_line}=      Get From List    ${lines}    -3
    ${rx_line}=      Get From List    ${lines}    -2

    Log    sender_content:${tx_line}    console=${DEBUG_LOG}
    Log    receiver_content:${rx_line}    console=${DEBUG_LOG}
    
    ${tx_verify_pattern}=    Get Regexp Matches    ${tx_line}         ${verify_pattern}
    ${rx_verify_pattern}=    Get Regexp Matches    ${tx_line}         ${verify_pattern}

    ${tx_verify_pattern}=    Convert To String    @{tx_verify_pattern}
    ${rx_verify_pattern}=    Convert To String    @{rx_verify_pattern}

    ${tx_pattern}=        Get Regexp Matches    ${tx_line}         (\\s\\w{2}){32}
    ${rx_pattern}=        Get Regexp Matches    ${rx_line}         (\\s\\w{2}){32}

    ${tx_pattern}=        Convert To String    @{tx_pattern}      
    ${rx_pattern}=        Convert To String    @{rx_pattern}        

    
    Log    ${tx_verify_pattern}    console=${DEBUG_LOG}
    Log    ${rx_verify_pattern}    console=${DEBUG_LOG}
    Should Be Equal As Strings    ${tx_verify_pattern}    ${verify_pattern}
    Should Be Equal As Strings    ${rx_verify_pattern}    ${verify_pattern}
    
    Log    ${tx_pattern}    console=${DEBUG_LOG}
    Log    ${rx_pattern}    console=${DEBUG_LOG}
    Should Be Equal As Strings       ${tx_pattern}    ${rx_pattern}

Check Spi Device Instance
    [Documentation]    Return the DUT's spidev node.
    ...
    ...                The previous form wrote `ls /dev/spi*`, slept a flat 1s, read
    ...                whatever had arrived and took line -2 of it. On 2026-09-23 what
    ...                had arrived was the command echo alone - the captured value was
    ...                exactly 'ls /dev/spi*' plus a newline - so Get From List raised
    ...                "Given index -2 is out of the range 0-0" and the test died
    ...                before it ever touched the bus. The node was present all along.
    ...
    ...                Two assumptions are dropped here: that one second is enough, and
    ...                that the node is always the second-to-last line. Waiting on a
    ...                marker ends the read when the DUT is actually done, and a regex
    ...                finds the node wherever it appears.
    ${log}    ${rc}=    Run Serial Command And Wait    ls /dev/spidev*    SPIDEV    20
    #Character class, not \d: Robot strips a single backslash from an argument,
    #so /dev/spidev\d+ reaches re as /dev/spidevd+ and matches nothing. Proven
    #2026-09-23 with a probe suite: single gave [], double gave the node.
    ${nodes}=    Get Regexp Matches    ${log}    /dev/spidev[0-9]+[.][0-9]+
    Should Not Be Empty    ${nodes}
    ...    msg=No /dev/spidev* node found on the DUT. Console showed: ${log}
    Log    spidev nodes seen: ${nodes}    console=${DEBUG_LOG}
    RETURN   ${nodes}[0]