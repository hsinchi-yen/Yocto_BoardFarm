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
    #Link Up 只代表 PHY 完成協商；Debian/NetworkManager 仍可能正在重建
    #DHCP route。若此時立刻啟動 iperf，會誤報 No route to host。
    Wait For Ethernet Reachable

Wait For Ethernet Reachable
    [Documentation]    等待 iperf server 確實可由 ${ETH_INF} 到達，避免把
    ...                DHCP/route 尚未恢復誤判成吞吐量失敗。
    Wait Until Keyword Succeeds    15x    2s    Ethernet Host Must Be Reachable

Ethernet Host Must Be Reachable
    ${log}    ${rc}=    Run Serial Command And Wait
    ...    ping -I ${ETH_INF} -c 1 -W 2 ${IPERF_SERV}    ETHPING_RC    15
    Should Be Equal    ${rc}    0
    ...    ${IPERF_SERV} not yet reachable over ${ETH_INF}: ${log}

Restore Ethernet Autoneg
    [Documentation]    Auto-Negotiation 測試的 teardown：不論 10/100/1000Mb
    ...                流程在哪一步失敗，都恢復完整 Auto-Negotiation 並等待
    ...                link 與 route 可用，避免後續 1Gbps 測試沿用低速 link。
    Run Serial Command And Wait    ethtool -s ${ETH_INF} autoneg on    ETHAUTONEG    30
    Read Serial Until Regexp    ${LINK_UP_EVENT}    ${LINK_UP_TIMEOUT}
    Wait For Ethernet Reachable

Set 10Mb Test
    Set Ethernet Link Speed    10

Set 100Mb Test
    Set Ethernet Link Speed    100

Set 1000Mb Test
    Set Ethernet Link Speed    1000    autoneg on

