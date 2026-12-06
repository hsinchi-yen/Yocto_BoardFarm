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

#Top link speed this board negotiates. PICO-IMX6UL(L)'s FEC is 10/100 only - ethtool
#lists 10baseT and 100baseT and no 1000baseT, confirmed by the rig owner 2026-10-02.
#The auto-negotiation test forces 10 and 100, then hands the link back to
#auto-negotiation and requires it to settle here.
${ETH_MAX_SPEED}    100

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

Auto-Negotiate Ethernet To Top Speed
    [Documentation]    Hand the speed back to auto-negotiation (all modes the PHY supports)
    ...                and require the link to come back at ${ETH_MAX_SPEED}Mb/s. Replaces the
    ...                forced-1000 step on this 10/100 board: forcing a speed the PHY cannot
    ...                do left eth0 with no link, and the next tests failed their setup with
    ...                "Device is offline".
    Reset Input Buffer    ${SERIAL_PORT}
    SerialLibrary.Write Data    ethtool -s ${ETH_INF} autoneg on${\n}
    ${link_log}=    Read Serial Until Regexp    ${LINK_UP_EVENT}    ${LINK_UP_TIMEOUT}
    Log    ${link_log}    console=${DEBUG_LOG}
    Should Contain    ${link_log}    ${LINK_UP_EVENT}
    ...    msg=${ETH_INF} never reported the link coming up within ${LINK_UP_TIMEOUT}s after auto-negotiation was re-enabled
    ${speed_log}    ${rc}=    Run Serial Command And Wait
    ...    ethtool ${ETH_INF} | grep Speed    ETHAN_RC    30
    Log    ${speed_log}    console=${DEBUG_LOG}
    Should Contain    ${speed_log}    ${ETH_MAX_SPEED}Mb/s
    ...    msg=auto-negotiation brought ${ETH_INF} up at something other than ${ETH_MAX_SPEED}Mb/s

Restore Ethernet Auto-Negotiation
    [Documentation]    Teardown for the speed test: whatever happened, put the link back under
    ...                auto-negotiation, so a failure never leaves ${ETH_INF} forced to a speed or
    ...                without a link for the tests that follow.
    Run Keyword And Ignore Error    Run Serial Command And Wait
    ...    ethtool -s ${ETH_INF} autoneg on    ETHRESTORE    20

