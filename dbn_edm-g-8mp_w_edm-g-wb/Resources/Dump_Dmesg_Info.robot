*** Comments ***
=========================================================================
 Copyright 2025 Technexion Ltd.
 Test Case No      : Case TNPT-912
 Category          : Function Test  
 Script name       : Dump_Dmesg_Info.robot
 Author            : Raymond 
 Date created      : 20250801
=========================================================================



*** Settings ***
Library        Collections
Resource       ../Resources/Common_Params.robot

*** Variables ***

@{KEYWORDS}         error    fail    warn    crash    trace    debug    fault     corrupt
@{LABELS}           ERRORS   FAILURES   WARNINGS   CRASHES   TRACES   DEBUG INFO    FAULT    CORRUPT


*** Keywords ***

Dump Dmesg Info
    [Documentation]    Collect the kernel log and file it where it can be read again.
    ...                Written into ${OUTPUTDIR} rather than the working directory, and
    ...                kept rather than deleted. It used to be written beside the tests,
    ...                embedded into log.html as a base64 gzip data: URI, and removed -
    ...                so under Jenkins the file was produced and thrown away on every
    ...                run: the workspace is wiped afterwards, the artifact pattern only
    ...                covers Result/ and Images/, and a data: download is exactly what
    ...                Jenkins' content security policy blocks in a published report.
    ...                In ${OUTPUTDIR} it matches the existing Result/*.log artifact
    ...                pattern with no job change, and being a real file it can be
    ...                diffed between builds - which is the whole point of collecting a
    ...                kernel log when the job is to evaluate one kernel against the
    ...                last. The embedded link is still produced for anyone reading
    ...                log.html directly.
    ${Dummy_log}=    Set Variable    ${OUTPUTDIR}${/}dmesg.log
    ${file_exists}=     Run Keyword And Return Status    OperatingSystem.File Should Exist    ${Dummy_log}
    Run Keyword If    ${file_exists}    OperatingSystem.Remove File    ${Dummy_log}
    Create File    ${Dummy_log}

    SerialLibrary.Write Data    uname -a${\n}
    ${ker_ver_log}=    SerialLibrary.Read Until     ${TERMINATOR}
    Append To File    ${Dummy_log}     ================= Kernel Version =================\n
    Append To File    ${Dummy_log}     ${ker_ver_log}
   

    SerialLibrary.Write Data    cat /etc/os-release${\n}
    ${os_ver_log}=    SerialLibrary.Read Until     ${TERMINATOR}
    Append To File    ${Dummy_log}     \n================= OS Build Version =================\n
    Append To File    ${Dummy_log}     ${os_ver_log}
    Append To File    ${Dummy_log}     \n

    SerialLibrary.Write Data    dmesg -T${\n}
    ${dmesg_log}=    SerialLibrary.Read Until     ${TERMINATOR}
    Log    ${dmesg_log}    console=${DEBUG_LOG}
    Append To File    ${Dummy_log}     \n================= Full Dmesg Dump =================\n
    Append To File    ${Dummy_log}     ${dmesg_log}
    Append To File    ${Dummy_log}     \n
    Append To File    ${Dummy_log}     \n[Categorized dmesg Log]

    # Easily to recognize the label and keywords from report 
    FOR    ${label}    ${keyword}    IN ZIP    ${LABELS}    ${KEYWORDS}
    
        Append To File    ${Dummy_log}    \n================= ${label} =================\n
        SerialLibrary.Write Data    dmesg -T | grep -iE ${keyword}${\n}
        ${filtered_log}=    SerialLibrary.Read Until     ${TERMINATOR}
        Log    ${filtered_log}    console=${DEBUG_LOG}
        
        Append To File    ${Dummy_log}    ${filtered_log}
    END

    #Left in place on purpose - the file is the artifact.
    Compress Log With Python    ${Dummy_log}