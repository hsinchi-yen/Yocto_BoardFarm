import sys
import time
import subprocess

def find_ipv4_addr(loc_inf):
    command = f"ifconfig {loc_inf} | grep 'inet\ ' | awk -F ' ' '{{print $2}}'"
    try:
        result = subprocess.run(command, shell=True, check=True, text=True, capture_output=True)
        output = result.stdout
        print(f"Console INF:{loc_inf} Found IPv4 IP:{output}")
        return result.stdout.strip()        
       
    except Exception as e:
        print(f"Error executing ifconfig: {e}")
        return f"Command failed with error: {e.stderr}"
    

def find_ipv6_addr(loc_inf):
    command = f"ifconfig {loc_inf} | grep 'inet6\ ' | awk -F ' ' '{{print $2}}'"
    try:
        result = subprocess.run(command, shell=True, check=True, text=True, capture_output=True)
        output = result.stdout
        print(f"Console INF:{loc_inf} Found IPv6 IP:{output}")
        return result.stdout.strip()     
        
    except Exception as e:
        print(f"Error executing ifconfig: {e}")
        return f"Command failed with error: {e.stderr}"

def send_magic_packet(loc_inf, dut_mac):
    """Send a Wake-on-LAN magic packet, raising if it could not be sent.

    This used to catch every exception and return the error as a STRING. The
    Robot caller discards the return value, so a missing etherwake binary, a
    sudo password prompt or a wrong interface all reported success, and the
    test only failed about 100s later while waiting for a wake nobody had
    asked for - with a message pointing at the DUT instead of at the host.
    That is exactly how a missing etherwake stayed hidden on 2026-09-22.

    sudo -n so a password prompt fails at once rather than hanging a headless
    run, and an argument list rather than shell=True so a MAC or interface name
    is never re-parsed by a shell.
    """
    result = subprocess.run(
        ["sudo", "-n", "etherwake", "-i", loc_inf, dut_mac],
        check=False, text=True, capture_output=True,
    )
    if result.returncode != 0:
        detail = (result.stderr or result.stdout or "").strip()
        raise RuntimeError(
            f"etherwake could not send a magic packet to {dut_mac} on "
            f"{loc_inf} (rc={result.returncode}): {detail}"
        )
    print(f"Console INF:{loc_inf} Send Magic Packet:{result.stdout}")
    return result.stdout.strip()

class EnvVariablesReturnLib:
    def __init__(self):
        None

    def ip4_addr_finder(self, desired_ethinf):
        return find_ipv4_addr(desired_ethinf)

    def ip6_addr_finder(self, desired_ethinf):
        return find_ipv6_addr(desired_ethinf)

    def send_magic_packet(self, desired_ethinf, dut_mac):
        return send_magic_packet(desired_ethinf, dut_mac)
