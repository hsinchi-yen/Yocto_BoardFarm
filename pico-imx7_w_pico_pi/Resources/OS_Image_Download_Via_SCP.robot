=========================================================================
 Copyright 2025 Technexion Ltd.
 Robot file name       : OS_Image_Download.robot
 Author            : Lance
 Date created      : 20250702
 Last modified     : 20250915 - Refactored to support dynamic Jenkins path parsing
=========================================================================

*** Settings ***
Library    SSHLibrary
Library    OperatingSystem
Library    Collections
Library    SeleniumLibrary
Library    ../Libraries/ImageDownloadLibrary.py

Resource    ../Resources/Common_Params.robot
*** Variables ***
#Jenkins host and credentials - start
#This variable is used to set the Jenkins host and credentials
${JENKINS_HOST}    10.20.30.18
${USERNAME}    admin    
#The \= escaping is necessary to handle the '=' character in the password
${PASSWORD}    CHANGE_ME_JENKINS_PASSWORD
#Jenkins host and credentials - End

#Remote image path parameters
#Jenkins web path - this can be passed as an external variable
#Example: /view/ubuntu-debian/job/debian-12_v25.06_6.6.y/6/artifact/edm-g-imx8mm/
#The Parse Jenkins Web Path keyword will automatically extract:

#  - OS_VERSION_CLASSIFIER: yocto-scarthgap_6.6.y-nightly/builds
#  - BUILD_ID: 393
#  - ARCHIVE_PATH: archive/build-pico-imx7-pi-lcd/tmp/deploy/images/pico-imx7/
#Kernel 6.6 scarthgap build 393 (image rootfs-20260611164810). Chosen as the
#stable validation image for this platform: it is the most reliable Yocto build
#for PICO-IMX7D. The edm-imx6 rig reached the same conclusion from the other
#direction - 6.18 (whinlatter/139 and wrynose/23) shipped a broken eth0/DHCP
#driver there, sending every wired-ethernet test to "Device is offline".
#
#Machine variant is build-pico-imx7-pi-lcd: PICO-IMX7 on the PI baseboard with
#the parallel-RGB LCD, which is what this DUT is - /proc/cmdline reads
#"video=mxcfb0:dev=lcd,800x480@60,if=RGB24". Do NOT use build-pico-imx6-* or
#build-tep1-imx7-*, both of which also live in this build.
#Path confirmed over SSH on the Jenkins host 2026-09-17; was the edm-imx6
#variant (build-edm-imx6-fairy-hdmi/.../images/edm-imx6/), inherited from the clone.
${JENKINS_WEB_PATH}    view/yocto/job/yocto-scarthgap_6.6.y-nightly/393/artifact/build-pico-imx7-pi-lcd/tmp/deploy/images/pico-imx7/

#These variables will be automatically parsed from JENKINS_WEB_PATH
${REMOTE_MAIN_SOURCE_PATH}    jenkins_home/jobs
${OS_VERSION_CLASSIFIER}    ${EMPTY}
${BUILD_ID}    ${EMPTY}
${ARCHIVE_PATH}    ${EMPTY}

#Local download path
${DOWNLOAD_PATH}   ./Images
#A healthy image is currently about 1.6 GiB and takes roughly one minute on the
#lab network. These are ceilings: a silent/broken socket fails in 90 seconds,
#and an unusually slow but active transfer gets up to 15 minutes. SSHLibrary's
#Get File, which this replaced, had neither - a dropped connection left TS00
#waiting for the rest of the run's wall clock.
${IMAGE_DOWNLOAD_TIMEOUT}          900
${IMAGE_DOWNLOAD_STALL_TIMEOUT}    90


*** Keywords ***

Parse Jenkins Web Path
    [Documentation]    Parse the Jenkins web path to extract OS version, build ID, and archive path
    [Arguments]    ${web_path}
    
    # Example web path: view/yocto/job/yocto-scarthgap_6.6.y-nightly/393/artifact/build-pico-imx7-pi-lcd/tmp/deploy/images/pico-imx7/
    # Remove leading/trailing slashes and split by '/'
    ${clean_path}=    Strip String    ${web_path}    characters=/
    @{path_parts}=    Split String    ${clean_path}    /
    
    # Find indices for 'job' and 'artifact'TS00 Load Image from Jenkins Server via SCP

    ${job_index}=    Set Variable    -1
    ${artifact_index}=    Set Variable    -1
    
    FOR    ${index}    IN RANGE    len(@{path_parts})
        ${part}=    Set Variable    ${path_parts}[${index}]
        # Run Keyword If    '${part}' == 'job'    Set Variable    ${job_index}        ${index}
        # Run Keyword If    '${part}' == 'artifact'    Set Variable    ${artifact_index}    ${index}  

        IF    '${part}' == 'job'
            ${job_index}=    Set Variable    ${index}
        END
        Log    part:${part}    console=${DEBUG_LOG}
        Log    job_index:${job_index}    console=${DEBUG_LOG}

        IF    '${part}' == 'artifact'
            ${artifact_index}=    Set Variable    ${index}
        END
        Log    part:${part}    console=${DEBUG_LOG}
        Log    artifact_index:${artifact_index}    console=${DEBUG_LOG}
        
    END
    
    # Validate that we found both 'job' and 'artifact'
    Should Not Be Equal As Integers    ${job_index}    -1    msg=Could not find 'job' in Jenkins web path
    Should Not Be Equal As Integers    ${artifact_index}    -1    msg=Could not find 'artifact' in Jenkins web path
    
    # Extract OS version classifier (the part after 'job/')
    ${os_version_index}=    Evaluate    ${job_index} + 1
    Should Be True    ${os_version_index} < len(@{path_parts})    msg=Invalid path structure: missing OS version after 'job'
    ${os_version}=    Set Variable    ${path_parts}[${os_version_index}]
    ${os_version_classifier}=    Set Variable    ${os_version}/builds
    
    # Extract build ID (the part after OS version)
    ${build_id_index}=    Evaluate    ${os_version_index} + 1
    Should Be True    ${build_id_index} < len(@{path_parts})    msg=Invalid path structure: missing build ID
    ${build_id}=    Set Variable    ${path_parts}[${build_id_index}]
    
    # Extract archive path (the part after 'artifact/')
    ${archive_index}=    Evaluate    ${artifact_index} + 1
    Should Be True    ${archive_index} < len(@{path_parts})    msg=Invalid path structure: missing archive path after 'artifact'
    ${archive_path}=    Set Variable    archive/${path_parts}[${archive_index}]
    
    # Set suite variables for use in other keywords
    Set Suite Variable    ${OS_VERSION_CLASSIFIER}    ${os_version_classifier}
    Set Suite Variable    ${BUILD_ID}    ${build_id}
    Set Suite Variable    ${ARCHIVE_PATH}    ${archive_path}
    
    Log    Parsed OS Version Classifier: ${os_version_classifier}    console=${DEBUG_LOG}
    Log    Parsed Build ID: ${build_id}    console=${DEBUG_LOG}
    Log    Parsed Archive Path: ${archive_path}    console=${DEBUG_LOG}
    
    RETURN    ${os_version_classifier}    ${build_id}    ${archive_path}

Download Image From Remote Server Using SCP
    [Documentation]    Template test case to download an image from remote server using SCP
    [Arguments]    ${jenkins_web_path}=${JENKINS_WEB_PATH}
    
    # Parse the Jenkins web path to extract necessary variables
    Parse Jenkins Web Path    ${jenkins_web_path}
    
    Purge Existing Images    ${DOWNLOAD_PATH}
    Create Directory If Not Exists    ${DOWNLOAD_PATH}
    Create Filename Log    ${DOWNLOAD_PATH}/download_image.log
    
    # Log the parsed values for debugging
    Append To File    ${DOWNLOAD_PATH}/download_image.log    Jenkins Web Path: ${jenkins_web_path}${\n}
    Append To File    ${DOWNLOAD_PATH}/download_image.log    OS Version Classifier: ${OS_VERSION_CLASSIFIER}${\n}
    Append To File    ${DOWNLOAD_PATH}/download_image.log    Build ID: ${BUILD_ID}${\n}
    Append To File    ${DOWNLOAD_PATH}/download_image.log    Archive Path: ${ARCHIVE_PATH}${\n}
    
    Open Connection    ${JENKINS_HOST}
    Login    ${USERNAME}    ${PASSWORD}

    # ${remote_md5_file_path}    ${image_image_file_name}=    Find The Target Remote Image File    ${BUILD_ID}    md5sum
    # ${local_md5_file_path}=    Set Variable    ${DOWNLOAD_PATH}/${image_image_file_name}
    # #write file name to log
    # Append To File    ${DOWNLOAD_PATH}/download_image.log    md5checksum : ${image_image_file_name}${\n}

    # SSHLibrary.Get File    ${remote_md5_file_path}    ${local_md5_file_path}
    # Log    Successfully downloaded MD5 file to ${local_md5_file_path}

    #Get the remote file path using the Find The Target Remote Image File keyword
    #Locate the image on the build server itself over SFTP rather than trusting
    #the Jenkins artifact path: old builds are rotated off the server, so the
    #requested build number may no longer exist. The requested build is used
    #when it still holds this board's image; otherwise the newest build of the
    #same job that does is taken (with a warning). BUILD_ID may also be 'latest'.
    ${platform_dir}=    Evaluate    $ARCHIVE_PATH.split('/')[1]
    ${remote_bmap_file_path}    ${remote_image_file_path}    ${resolved_build_id}=
    ...    Resolve Remote Image Files
    ...    ${JENKINS_HOST}    ${USERNAME}    ${PASSWORD}
    ...    ${REMOTE_MAIN_SOURCE_PATH}/${OS_VERSION_CLASSIFIER}    ${BUILD_ID}    ${platform_dir}
    Append To File    ${DOWNLOAD_PATH}/download_image.log    Resolved Build ID: ${resolved_build_id}${\n}
    Set Suite Variable    ${BUILD_ID}    ${resolved_build_id}
    ${image_bmap_file_name}=    Evaluate    $remote_bmap_file_path.split('/')[-1]
    #${local_bmap_file_path}=    Set Variable    ${DOWNLOAD_PATH}/${TEST_IMAGE_BMAP} 
    ${local_bmap_file_path}=    Set Variable    ${DOWNLOAD_PATH}/${image_bmap_file_name}

    Append To File    ${DOWNLOAD_PATH}/download_image.log    bmapfile : ${image_bmap_file_name}${\n}

    Download File Over SFTP
    ...    ${JENKINS_HOST}    ${USERNAME}    ${PASSWORD}
    ...    ${remote_bmap_file_path}    ${local_bmap_file_path}
    ...    ${IMAGE_DOWNLOAD_TIMEOUT}    ${IMAGE_DOWNLOAD_STALL_TIMEOUT}
    Log    Successfully downloaded BMAP file to ${local_bmap_file_path}    console=${DEBUG_LOG}

    ${image_image_file_name}=    Evaluate    $remote_image_file_path.split('/')[-1]
    #${local_image_file_path}=    Set Variable    ${DOWNLOAD_PATH}/${TEST_IMAGE}
    ${local_image_file_path}=    Set Variable    ${DOWNLOAD_PATH}/${image_image_file_name}
    Append To File    ${DOWNLOAD_PATH}/download_image.log    imagefile : ${image_image_file_name}${\n}

    Download File Over SFTP
    ...    ${JENKINS_HOST}    ${USERNAME}    ${PASSWORD}
    ...    ${remote_image_file_path}    ${local_image_file_path}
    ...    ${IMAGE_DOWNLOAD_TIMEOUT}    ${IMAGE_DOWNLOAD_STALL_TIMEOUT}
    Log    Successfully downloaded image file to ${local_image_file_path}    console=${DEBUG_LOG}

    #This section is commented out as it is not used in the current implementation
    #Set Suite Variables for the downloaded files is intentional to fix the path for the test cases
    #${TEST_IMAGE_BMAP}    Set Suite Variable    ${TEST_IMAGE_BMAP}    Images/${TEST_IMAGE_BMAP}
    #${TEST_IMAGE}    Set Suite Variable    ${TEST_IMAGE}    Images/${TEST_IMAGE}
    #${TEST_IMAGE_MD5}    Set Suite Variable    ${TEST_IMAGE_MD5}    Images/${local_image_file_path}
    #Close Connection

Create Directory If Not Exists
    [Arguments]    ${directory_path}
    ${dir_exists}=    Run Keyword And Return Status    OperatingSystem.Directory Should Exist    ${directory_path}
    Run Keyword If    not ${dir_exists}    OperatingSystem.Create Directory    ${directory_path}

Create Filename Log
    [Documentation]    This keyword creates a log entry for the specified file name.
    [Arguments]    ${file_name}
    Create File    ${file_name}
    Log    Created file: ${file_name}    console=${DEBUG_LOG}

Find The Target Remote Image File
    #Given a build ID and file format, this keyword finds the target remote image file.
    [Arguments]    ${build_id}    ${file_format}
    [Documentation]    This keyword is used to find the target remote image file.
    #Set the client configuration for expected output prompt
    Set Client Configuration    prompt=admin@tn-jenkins:~$

    ${remote_image_path}=    Set Variable    ${REMOTE_MAIN_SOURCE_PATH}/${OS_VERSION_CLASSIFIER}/${build_id}/${ARCHIVE_PATH}
    Log    Remote image path: ${remote_image_path}    console=${DEBUG_LOG}
    SSHLibrary.Write    find ${remote_image_path} -type f -name "*.${file_format}"
    ${output}=    SSHLibrary.Read Until Prompt
    Log    message:${output}    console=${DEBUG_LOG}
    #fetch the image file name from the output
    ${full_path_image_file_name}=    Set Variable    ${output.splitlines()[0].strip()}
    #Log    Image file name: ${full_path_image_file_name}
    #get the file name without the path
    ${image_file_name}=    Set Variable    ${full_path_image_file_name.split('/')[-1]}
    Log    Image file name without path: ${image_file_name}    console=${DEBUG_LOG}
    #Close Connection
    RETURN    ${full_path_image_file_name}    ${image_file_name}

Purge Existing Images
    [Arguments]    ${directory_path}
    [Documentation]    This keyword is used to purge existing images in the specified directory.
    #Check if the directory exists
    ${dir_exists}=    Run Keyword And Return Status    OperatingSystem.Directory Should Exist    ${directory_path}
    Run Keyword If    ${dir_exists}    OperatingSystem.Remove Files    ${directory_path}/*    recursive=True
    Log    Purged existing images in ${directory_path}    console=${DEBUG_LOG}

Download Image With Custom Jenkins Path
    [Documentation]    Download image using a custom Jenkins web path
    [Arguments]    ${custom_jenkins_web_path}
    
    Log    Using custom Jenkins web path: ${custom_jenkins_web_path}    console=${DEBUG_LOG}
    Download Image From Remote Server Using SCP    ${custom_jenkins_web_path}

Download Image With Default Path
    [Documentation]    Download image using the default Jenkins web path from variables
    
    Log    Using default Jenkins web path: ${JENKINS_WEB_PATH}    console=${DEBUG_LOG}
    Download Image From Remote Server Using SCP

# *** Test Cases ***

# Test Download With Custom Jenkins Path
#     [Documentation]    Example test case showing how to use custom Jenkins web paths
#     [Tags]    download    example
    
#     # Example 1: Download with a different build ID
#     ${custom_path_1}=    Set Variable    /view/ubuntu-debian/job/debian-12_v25.06_6.6.y/7/artifact/edm-g-imx8mm/
#     Download Image With Custom Jenkins Path    ${custom_path_1}
    
#     # Example 2: Download with a different board
#     ${custom_path_2}=    Set Variable    /view/ubuntu-debian/job/debian-12_v25.06_6.6.y/6/artifact/edm-g-imx8mp/
#     Download Image With Custom Jenkins Path    ${custom_path_2}

# Test Parse Jenkins Web Path
#     [Documentation]    Test the Jenkins web path parsing functionality
#     [Tags]    parsing    unit-test
    
#     ${test_path}=    Set Variable    /view/ubuntu-debian/job/debian-12_v25.06_6.6.y/6/artifact/edm-g-imx8mm/
#     ${os_classifier}    ${build_id}    ${archive_path}=    Parse Jenkins Web Path    ${test_path}
    
#     Should Be Equal    ${os_classifier}    debian-12_v25.06_6.6.y/builds
#     Should Be Equal    ${build_id}    6
#     Should Be Equal    ${archive_path}    archive/edm-g-imx8mm

