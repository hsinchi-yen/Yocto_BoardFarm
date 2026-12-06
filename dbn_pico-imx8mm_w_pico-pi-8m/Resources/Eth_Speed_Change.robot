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

Ethernet Host Must Be Reachable
    [Documentation]    One ping attempt at ${IPERF_SERV} over ${ETH_INF}, for
    ...                Wait For Ethernet Reachable to retry.
    ${log}    ${rc}=    Run Serial Command And Wait
    ...    ping -I ${ETH_INF} -c 1 -W 2 ${IPERF_SERV}    ETHPING_RC    15
    Should Be Equal    ${rc}    0
    ...    ${IPERF_SERV} not yet reachable over ${ETH_INF}: ${log}

Wait For Ethernet Reachable
    [Documentation]    Wait until the iperf server is actually reachable over
    ...                ${ETH_INF}, so a DHCP/route that has not finished coming
    ...                back is not misread as a throughput failure.
    Wait Until Keyword Succeeds    15x    2s    Ethernet Host Must Be Reachable

Restore Ethernet Autoneg
    [Documentation]    Teardown for the Auto-Negotiation test. Ported from
    ...                edm-g-8mm (commit a56de96), where this cascade was found
    ...                first.
    ...
    ...                The test forces 10, then 100, then 1000 Mb/s in sequence. If
    ...                it stops partway - and on this rig the 10 Mb/s iperf step
    ...                does fail - the link is left FORCED at that low speed. Every
    ...                later throughput test then measures the low-speed link and
    ...                fails the gigabit spec: on pico build #10 that produced
    ...                ~95 Mbit/s against an 820 floor across TS07 TX, RX and
    ...                Bi-Direction, three failures from one cause. The 1.7 GB
    ...                VPU-encode clip download is slow enough to time out too.
    ...
    ...                Wiring this as a [Teardown] makes the restore unconditional,
    ...                so the link is renegotiated gigabit again regardless of how
    ...                the test exited, and waits for the route to actually work
    ...                before handing on to the next test.
    Run Serial Command And Wait    ethtool -s ${ETH_INF} autoneg on    ETHAUTONEG    30
    Read Serial Until Regexp    ${LINK_UP_EVENT}    ${LINK_UP_TIMEOUT}
    Wait For Ethernet Reachable

Set 10Mb Test
    Set Ethernet Link Speed    10

Set 100Mb Test
    Set Ethernet Link Speed    100

Set 1000Mb Test
    Set Ethernet Link Speed    1000    autoneg on

