=========================================================================
 Copyright 2024 Technexion Ltd.
 Test Case No      : Case TNPT-167
 Category          : Stress 
 Script name       : CPU_MEM_GPU_WIFI_Stresss.robot
 Author            : Raymond 
 Date created      : 20240924
=========================================================================
*** Settings ***
Library           Collections
Library           SeleniumLibrary
Library           Process
Library           OperatingSystem
  

Resource       ../Resources/Common_Params.robot
Library        ../Libraries/EnvVariablesReturnLib.py

*** Variables ***

${BROWSER}        Chrome
${DELAY}          0
${PORT_REGEX}      (?<=Starting server on port )(\\d+)
${Script_PATH}    /opt/thermal-imx-test/thermal_basic_func.sh
${OLD_String}    3M 
${NEW_String}    400K
#netstat -tuln | grep :5000  , to check port is using or not 
*** Keywords ***

Initial Check and Setup server  
      
    Wifi Connection test       #Force system to connect wifi at beginning
    Get Wifi Ip Address
    Sleep    1


WIFI Connection Check 
     ${wifi_ip_string}=    Attempt To Get Wifi Ip
        IF    "${wifi_ip_string}" != "${EMPTY}"
            Log    \nExisted WIFI IP is : ${wifi_ip_string}    console=${DEBUG_LOG}

        ELSE  
            Log    \nWiFi is setting up.....    console=${DEBUG_LOG}
            Wifi_Connection_test
            Get Wifi Ip Address
            Log    \nConnected WIFI IP is : ${wifi_ip_string}    console=${DEBUG_LOG}
        END  
Find TCP port 
    #${check_port}=    Run process    sudo netstat -tulnp | grep python    shell=${True}
    ${output}=    OperatingSystem.Get File    stdout.txt
    Log    \n${output}    console=${DEBUG_LOG}
    Log    ${output}    console=${DEBUG_LOG}
    ${Find_tcp_port}=    Get Regexp Matches    ${output}    ${PORT_REGEX}
    Log    Found tcp port: ${Find_tcp_port[0]}    console=${DEBUG_LOG}

    ${URL1}=    Set Variable    http://127.0.0.1:${Find_tcp_port[0]}
    RETURN    ${URL1} 
Execute System Monitor
    
    ${Process}=    Start Process    python3    -u   system_monitor_rev0.4.py    stdout=stdout.txt        
    #The stdout should be set otherwise the graph will stop at run 18 until close the robot process
    #-u means pythonunbuffered=x , if not set sdtout will be updated every 15 minutes later
    Sleep    5
    #Find TCP port     
   
    
Open Browser to System Monitor
    ${URL1}=    Find TCP port
    Open Browser    ${URL1}    ${BROWSER}
    Set Window Size    1400    960
    #Maximize Browser Window
    Set Selenium Speed    ${DELAY}
    Title Should Be    System Monitoring Chart
    Reload Page
    

Input Test Parameter
  
    Input Text    client_ip       ${wifi_ip_string}
    Input Text    filename     thermal_cpu_mem_gpu_wifi.log   
    

Submit monitor button
    Click Button    startMonitoring
  
   
    
Close Process 
    ${Find_tcp_port[0]}=    Find TCP port
    Close Browser
    ${result}=    Run Process    fuser -k ${Find_tcp_port[0]}/tcp    shell=True
    Log    ${result.stdout}    console=${DEBUG_LOG}
    Log    stderr: ${result.stderr}    console=${DEBUG_LOG}
    SerialLibrary.Write Data    \x03${\n}
    Sleep    1
    ${log}=    SerialLibrary.Read All Data    UTF-8
    Log    ${log}    console=${DEBUG_LOG}


Execute command 

    Log    Running Stress Test....    console=${DEBUG_LOG}
    SerialLibrary.Write Data    /opt/thermal-imx-test/thermal_cpu_mem_gpu_wifi.sh${\n}
    Sleep    1
    ${log}=    SerialLibrary.Read All Data    UTF-8
    Log    ${log}    console=${DEBUG_LOG}
    Sleep    2
    SerialLibrary.Write Data    ${IPERF_SERV}${\n}
    Sleep    1
    ${log}=    SerialLibrary.Read All Data    UTF-8
    Log    ${log}    console=${DEBUG_LOG}
Check script file 
    SerialLibrary.Write Data    cat ${Script_PATH}${\n}
    Sleep    1
    ${content}=    SerialLibrary.Read All Data
    Reset Input Buffer
    Reset Output Buffer
    IF    $NEW_String in $content  # Robot framework 4.0 expression for string compare
        Log    \niperf window size is 400K already    console=${DEBUG_LOG}
        Execute command 
    ELSE
        Log    \nwrong windows size detect , start to change    console=${DEBUG_LOG}
        SerialLibrary.Write Data    sed -i "s\/${OLD_String}\/${NEW_String}\/g" ${Script_PATH}${\n}
        #Take place the wrong iperf window size from 3M to 400K, otherwise iperf fail.
        Sleep    1
        ${content}=    SerialLibrary.Read All Data     
        Execute command 
    END
Start CPU MEM GPU WIFI stress 
    Eth Ip Address Checker
    WIFI Connection Check
    Check script file 
    Execute System Monitor
    Open Browser to System Monitor
    Input Test Parameter
    Sleep    10
    Submit monitor button
    Log    Start Monitoring....    console=${DEBUG_LOG}
    Sleep    43200
    Log    Test Done and take screenshot\n    console=${DEBUG_LOG}
    Capture Page Screenshot    Sysmonitor_ScreenShot.png
    Close Process 
    Eth Ip Address Resume
    Sleep    10