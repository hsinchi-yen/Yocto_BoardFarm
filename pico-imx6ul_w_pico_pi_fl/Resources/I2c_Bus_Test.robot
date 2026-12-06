  =========================================================================
 Copyright 2024 Technexion Ltd.
 Test Case No      : Case TNPT-100/101
 Category          : Function 
 Script name       : I2c_Bus_Test.robot
 Author            : Lance
 Date created      : 20240617
=========================================================================
Revised date : 20250120      Raymond  
...    Added Read/Write data into EEPROM function and show progress while writing then compare data 
Revised date : 20250212      Lance
...    Revised the I2C R/W Test case for optimizing the test time and add verification after EEPROM is written


*** Settings ***
Library         String
Library         DateTime
Library         Collections
Resource        ../Resources/Common_Params.robot


*** Variables ***
#EEPROM address on TN134 PI-TEST board 
@{RW_Pattern}    50    51    52    53   #For R/W 
${Desired_Pattern}=        50: 50 51 52 53  #For scan 

${all_zero}=    0x00
${all_one}=     0xff

#Dual-EEPROM test points on the PICO-PI-FL fixture, confirmed by i2cdetect on the
#PICO-IMX6UL DUT 2026-10-02 after the bench rewiring. Used by I2C Dual EEPROM Read
#Write Verification.
#  i2c-1  21a4000.i2c  ->  0x50 0x51 0x52 0x53
#  i2c-2  21a8000.i2c  ->  0x54 0x55 0x56 0x57
#(i2c-0, 21a0000.i2c, carries in-use devices only: 0x08 and the touch panel at
#0x38. Buses 0 and 1 at 30a20000/30a30000 were the pico-imx7 fixture's.)
${I2C_BUS_A}        1
@{RW_PATTERN_A}     50    51    52    53
${I2C_BUS_B}        2
@{RW_PATTERN_B}     54    55    56    57

# Use for EEPROM data verification
${verify_pattern_head}=    f0: ff ff ff ff ff ff ff ff ff ff ff ff ff ff ff ff
${verify_pattern_end}=     f0: ff ff ff ff ff ff ff ff ff ff ff ff ff ff ff ff

#EEPROM address from IMX6 
#@{RW_Pattern}    54    55    56    57   
#${Desired_Pattern}=        50: -- -- -- -- 54 55 56 57  

#EEPROM address from IMX93
#@{RW_Pattern}    51    53
#${Desired_Pattern}=     50: -- 51 -- 53

*** Keywords ***
I2c Bus Scanning Test
    SerialLibrary.Write Data    i2cdetect -l${\n}
    Sleep    1
    ${i2c_test_log}=    Seriallibrary.Read All Data    UTF-8
    Log    ${i2c_test_log}    console=${DEBUG_LOG}
    ${i2cs}=    Get I2c buses     ${i2c_test_log}

    FOR    ${i2c_id}    IN    @{i2cs}
        Seriallibrary.Write Data    i2cdetect -y -r ${i2c_id}${\n}
        Sleep    1
        ${i2c_dump_log}=    Seriallibrary.Read All Data    UTF-8
        Log    ${i2c_dump_log}    console=${DEBUG_LOG}
        ${scan_state}=    Run Keyword And Return Status    Should Contain    ${i2c_dump_log}    ${Desired_Pattern}
        #Log To Console    Scan_state:${scan_state}
        IF   ${scan_state} == ${True}
        Log    \nFound Target I2C bus:${i2c_id}\n${i2c_dump_log}    console=${DEBUG_LOG}
        Set Global Variable    ${i2c_id}
        Exit For Loop
        Continue For Loop If    ${scan_state} == ${False}
        END
    END
    #Log To Console    ext:Scan_state:${scan_state}
    Should Be True    ${scan_state} == ${True}
#    I2C EEPROM write
#    I2C EEPROM read
Get I2c buses
    [Arguments]    ${i2clist_log}
    Log    ${i2clist_log}    console=${DEBUG_LOG}
    @{i2clist}=    Split To Lines    ${i2clist_log}
    ${i2clist}=    Get Slice From List    ${i2clist}    1
    ${i2clist}=    Get Slice From List    ${i2clist}    end=-1

    ${i2c_id_que}=    Create List

    FOR    ${element}    IN    @{i2clist}

        ${i2cid}=    Get Regexp Matches    ${element}    i2c-(\\d+)
        ${i2cid_number}=    Get From List    ${i2cid}    0
        Log    Extracted i2c number: ${i2cid_number}     console=${DEBUG_LOG}

        ${i2c_num}=    Evaluate    __import__('re').search(r'\\d+$', '''${i2cid_number}''').group()
        Log    ${i2c_num}    console=${DEBUG_LOG}
        ${i2c_num}=    Convert To String    ${i2c_num}
        Append To List    ${i2c_id_que}    ${i2c_num}       
    END

    RETURN    ${i2c_id_que}
    


Show Progress
    [Arguments]    ${current}    ${total}
    ${percentage}=    Evaluate    int(${current} / ${total} * 100)
    
    IF    ${percentage} == 100
        Log    \rProgress: ${percentage}%    console=${DEBUG_LOG}
        Log    \nWrite Progress is done !    console=${DEBUG_LOG}
    ELSE
        Log    \rProgress: ${percentage}%    console=${DEBUG_LOG}
        Sleep    0.1s  
    END
    
I2C EEPROM write
    [Arguments]    ${w_pattern}
    Log    \nStart to Write data into EEPROM ....    console=${DEBUG_LOG}
    Sleep    2
    ${pattern_len}=    Get Length    ${RW_Pattern}
    ${first_16}=    Set Variable    0
    ${last_16}=    Evaluate    256-16   

    #Log To Console   last_16:${last_16}

    ${total}=    Evaluate    ${pattern_len} * 32 
    ${count}=    Set Variable    ${0}
    
    FOR    ${p}    IN    @{RW_Pattern}
        FOR    ${hex}    IN RANGE    ${first_16}    16
            ${count}=    Evaluate    ${count} + 1
            Show Progress    ${count}    ${total}
            Seriallibrary.Write Data    i2cset -y ${i2c_id} "0x${p}" ${hex} ${w_pattern}${\n}
            Sleep    0.2
        END
        
        FOR    ${hex}    IN RANGE    ${last_16}    256
            ${count}=    Evaluate    ${count} + 1
            Show Progress    ${count}    ${total}
            Seriallibrary.Write Data    i2cset -y ${i2c_id} "0x${p}" ${hex} ${w_pattern}${\n}
            Sleep    0.2
        END
    END
  

I2C EEPROM read
    Log    \n    console=${DEBUG_LOG}
    Log    \nStart to Read data from EEPROM ....    console=${DEBUG_LOG}
    Reset Input Buffer
    Reset Output Buffer
    Sleep    3
    FOR    ${p}    IN    @{RW_Pattern}
        
        Seriallibrary.Write Data    i2cdump -y ${i2c_id} "0x${p}"${\n}
        Sleep    1
        ${i2c_read_log}=    Seriallibrary.Read All Data    UTF-8
        Log    ${i2c_read_log}    console=${DEBUG_LOG}
    END

I2C EEPROM Value Verification
    Log    \n    console=${DEBUG_LOG}
    Log    \nStart to Read data from EEPROM ....    console=${DEBUG_LOG}
    Reset Input Buffer
    Reset Output Buffer
    Sleep    3
    FOR    ${p}    IN    @{RW_Pattern}
        
        Seriallibrary.Write Data    i2cdump -y ${i2c_id} "0x${p}"${\n}
        Sleep    1
        ${i2c_read_log}=    Seriallibrary.Read All Data    UTF-8
        Log    ${i2c_read_log}    console=${DEBUG_LOG}
        Should Contain    ${i2c_read_log}    ${verify_pattern_head}
        Should Contain    ${i2c_read_log}    ${verify_pattern_end}   
    END

I2C EEPROM Write All Zero
    I2C EEPROM write    ${all_zero}

I2C EEPROM Write All Ones
    I2C EEPROM write    ${all_one}


# ---------------------------------------------------------------------------
# Dual-EEPROM R/W verification (added 2026-09-18)
#
# The keywords above drive a single bus through the global ${i2c_id} that
# I2c Bus Scanning Test happens to leave behind, and I2C EEPROM Value
# Verification hard-codes an all-ff expectation in two identical variables -
# so it can only ever pass after Write All Ones, and cannot check a zero fill
# at all. The keywords below take the bus, the address list and the expected
# byte as arguments instead, so both fixtures can be verified independently
# and a zero fill is a real check rather than an unverifiable write.
#
# Confirmed on this DUT 2026-10-02 (PICO-IMX6UL, after the bench rewiring):
#   i2c-1  21a4000.i2c  EEPROMs at 0x50 0x51 0x52 0x53
#   i2c-2  21a8000.i2c  EEPROMs at 0x54 0x55 0x56 0x57
# Only offsets 0x00-0x0f and 0xf0-0xff are written, matching the original
# keyword's coverage, so the dump rows checked are "00:" and "f0:".
# The bus/address variables live in the Variables table above.
# ---------------------------------------------------------------------------

I2C EEPROM Write Bus
    [Documentation]    Fill the first and last 16 bytes of every EEPROM on ${bus}
    ...                with ${value}. i2cset is one byte per call, so this is
    ...                deliberately paced - the console is the transport.
    [Arguments]    ${bus}    ${addrs}    ${value}
    Log    \nWriting ${value} to EEPROMs on i2c-${bus} ...    console=${DEBUG_LOG}
    FOR    ${p}    IN    @{addrs}
        FOR    ${off}    IN RANGE    0    16
            SerialLibrary.Write Data    i2cset -y ${bus} 0x${p} ${off} ${value}${\n}
            Sleep    0.15
        END
        FOR    ${off}    IN RANGE    240    256
            SerialLibrary.Write Data    i2cset -y ${bus} 0x${p} ${off} ${value}${\n}
            Sleep    0.15
        END
        Log    i2c-${bus} 0x${p}: wrote ${value} to 0x00-0x0f and 0xf0-0xff    console=${DEBUG_LOG}
    END

I2C EEPROM Verify Bus
    [Documentation]    Dump every EEPROM on ${bus} and assert both written rows
    ...                read back as ${expect_byte}. Builds the expected row text
    ...                from the byte rather than hard-coding it, so the same
    ...                keyword verifies a 0x00 fill and a 0xff fill.
    [Arguments]    ${bus}    ${addrs}    ${expect_byte}
    ${b}=    Evaluate    "${expect_byte}".replace("0x","")
    ${row_head}=    Evaluate    "00: " + " ".join(["${b}"]*16)
    ${row_end}=     Evaluate    "f0: " + " ".join(["${b}"]*16)
    Reset Input Buffer
    Reset Output Buffer
    FOR    ${p}    IN    @{addrs}
        SerialLibrary.Write Data    i2cdump -y ${bus} 0x${p}${\n}
        Sleep    1.5
        ${dump}=    SerialLibrary.Read All Data    UTF-8
        Log    ${dump}    console=${DEBUG_LOG}
        Should Contain    ${dump}    ${row_head}
        ...    msg=i2c-${bus} 0x${p}: first 16 bytes did not read back as ${expect_byte}
        Should Contain    ${dump}    ${row_end}
        ...    msg=i2c-${bus} 0x${p}: last 16 bytes did not read back as ${expect_byte}
        Log    i2c-${bus} 0x${p}: verified ${expect_byte}    console=${DEBUG_LOG}
    END

I2C Dual EEPROM Read Write Verification
    [Documentation]    Write-then-read-back both EEPROM banks with two different
    ...                fills. Two patterns matter: a single fill could pass against
    ...                an EEPROM that was already in that state, or against a bus
    ...                that silently ignores writes. Zeros then ones proves the
    ...                contents actually changed under us both ways.
    FOR    ${bus}    ${addrs}    IN ZIP
    ...    ${{ ["${I2C_BUS_A}", "${I2C_BUS_B}"] }}
    ...    ${{ [$RW_PATTERN_A, $RW_PATTERN_B] }}
        I2C EEPROM Write Bus     ${bus}    ${addrs}    ${all_zero}
        I2C EEPROM Verify Bus    ${bus}    ${addrs}    00
        I2C EEPROM Write Bus     ${bus}    ${addrs}    ${all_one}
        I2C EEPROM Verify Bus    ${bus}    ${addrs}    ff
    END
    