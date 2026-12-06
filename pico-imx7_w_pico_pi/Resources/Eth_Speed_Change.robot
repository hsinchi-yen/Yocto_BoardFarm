*** Settings ***
Library        Collections
Resource       ../Resources/Common_Params.robot
Library        ../Libraries/EnvVariablesReturnLib.py


*** Variables ***
#event refer to Eth_Inf_Down_Up.robot
#${LINK_UP_EVENT}    Link is Up

#Ceiling for renegotiation, not the time it takes. The link partner decides how
#long that is; on this bench it is a couple of seconds.
${LINK_UP_TIMEOUT}    30

*** Keywords ***
Set Ethernet Link Speed
    [Documentation]    Force ${speed}Mb/s and prove the link came back up at it.
    ...                Both waits used to be fixed - 7s for renegotiation, 2s for
    ...                ethtool to answer - and both were guesses about a link
    ...                partner whose timing is not ours to know. Too long on a
    ...                switch that renegotiates at once; too short on one that
    ...                does not, and then the "Link is Up" line arrived after the
    ...                read had given up and sat in the buffer for the next test.
    [Arguments]    ${speed}    ${extra}=${EMPTY}
    Reset Input Buffer    ${SERIAL_PORT}
    SerialLibrary.Write Data    ethtool -s ${ETH_INF} speed ${speed} duplex full ${extra}${\n}
    ${link_log}=    Read Serial Until Regexp    ${LINK_UP_EVENT}    ${LINK_UP_TIMEOUT}
    Log    ${link_log}    console=${DEBUG_LOG}
    Should Contain    ${link_log}    ${LINK_UP_EVENT}
    ...    msg=${ETH_INF} never reported the link coming up within ${LINK_UP_TIMEOUT}s at ${speed}Mb/s

    ${speed_log}    ${rc}=    Run Serial Command And Wait
    ...    ethtool ${ETH_INF} | grep Speed    ETHSPD_RC    30
    Log    ${speed_log}    console=${DEBUG_LOG}
    Should Contain    ${speed_log}    ${speed}Mb/s
    ...    msg=${ETH_INF} came up at something other than ${speed}Mb/s

Set 10Mb Test
    Set Ethernet Link Speed    10

Set 100Mb Test
    Set Ethernet Link Speed    100

Set 1000Mb Test
    Set Ethernet Link Speed    1000    autoneg on

