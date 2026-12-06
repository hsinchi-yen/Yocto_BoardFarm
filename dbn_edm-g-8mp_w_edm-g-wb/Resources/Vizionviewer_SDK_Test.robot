=========================================================================
 Copyright 2025 Technexion Ltd.
 Test Case No      : TNPT-689 Vizionviewer SDK Test
 Category          : Software fuction - preinstall packages  
 Script name       : Vizionviewer_SDK_Test.robot
 Author            : Lance
 Date created      : 20250320
=========================================================================

*** Settings ***
Library           String
Library           Collections
Resource          ../Resources/Common_Params.robot


*** Variables ***
#Most variable are referred from Common_Params.robot
${VV_SDK_CMD}        vizionviewer
${VV_CTRL}           vizion-ctl
#The Debian 13 image ships vizionsdk + vizionviewer but NOT a separate pyvizionsdk
#package (confirmed live 2026-09-08: `dpkg -l | grep vizio` lists only vizionsdk
#26.5.1 and vizionviewer 26.05.1). The Yocto image's pyvizionsdk python binding is
#not packaged here - the CSI tests use the vizion-ctl C tool, not the python
#binding - so check for what this image actually provides.
@{VV_FILES}    vizionsdk    vizionviewer

*** Keywords *** 
Check VizionViewer SDK packages
    SerialLibrary.Write Data    dpkg -l | grep vizio${\n}
    Sleep    1
    ${vv_sdk_log}=    SerialLibrary.Read All Data    UTF-8
    Log    ${vv_sdk_log}    console=${DEBUG_LOG}
    FOR    ${element}    IN    @{VV_FILES}
            Run Keyword And Continue On Failure    Should Contain    ${vv_sdk_log}    ${element}
    END

    #VizionViewer Launch Test
    #VizionCtl Test

#VizionViewer Launch Test
#    SerialLibrary.Write Data    ${VV_SDK_CMD}${\n}
#    Sleep    5
#    SerialLibrary.Write Data    ${CTRL_C}
#    ${vv_run_log}=    SerialLibrary.Read All Data    UTF-8
#    Log    ${vv_run_log}    console=${DEBUG_LOG}
#    Should Contain    ${vv_run_log}    \[VzLog\]
#    Sleep    3

#VizionCtl Test
#    SerialLibrary.Write Data    ${VV_CTRL}${\n}
#    Sleep    3
#    ${vzc_run_log}=    SerialLibrary.Read All Data    UTF-8
#    Log    ${vzc_run_log}    console=${DEBUG_LOG}
#    Should Contain    ${vzc_run_log}    display logs.