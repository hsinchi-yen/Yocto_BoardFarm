"""Control the Ubuntu host Wi-Fi client for Robot Framework tests."""

import ipaddress
import os
import subprocess
import time
import uuid


class HostWifiError(RuntimeError):
    """Raised when the host Wi-Fi client cannot be controlled or verified."""


class Host_Wifi_Manager:
    ROBOT_LIBRARY_SCOPE = "TEST SUITE"

    def __init__(self, runner=None, sleep=None, monotonic=None):
        self._runner = runner or subprocess.run
        self._sleep = sleep or time.sleep
        self._monotonic = monotonic or time.monotonic
        self._profile_uuid = None
        self._profile_name = None
        self._interface = None
        self._previous_profile_uuid = None
        self._nmcli_command = None

    @staticmethod
    def _redact(value, secrets):
        text = value or ""
        for secret in secrets:
            if secret:
                text = text.replace(str(secret), "<redacted>")
        return text

    def _run(self, command, timeout=20, check=True, secrets=()):
        env = os.environ.copy()
        env["LC_ALL"] = "C"
        try:
            result = self._runner(
                command,
                capture_output=True,
                text=True,
                check=False,
                timeout=timeout,
                env=env,
            )
        except FileNotFoundError as exc:
            raise HostWifiError(f"Required command was not found: {command[0]}") from exc
        except subprocess.TimeoutExpired as exc:
            safe_command = self._redact(" ".join(command), secrets)
            raise HostWifiError(f"Command timed out: {safe_command}") from exc

        if check and result.returncode:
            safe_command = self._redact(" ".join(command), secrets)
            detail = self._redact(result.stderr.strip() or result.stdout.strip(), secrets)
            raise HostWifiError(
                f"Command failed ({result.returncode}): {safe_command}: {detail}"
            )
        return result

    def _nmcli(self, *arguments, timeout=20, check=True, secrets=()):
        if self._nmcli_command is None:
            permissions = self._run(
                ["nmcli", "-t", "-f", "PERMISSION,VALUE", "general", "permissions"],
                check=False,
            )
            network_control = None
            for line in permissions.stdout.splitlines():
                permission, separator, value = line.rpartition(":")
                if separator and permission.endswith(".network-control"):
                    network_control = value
                    break
            if permissions.returncode == 0 and network_control == "yes":
                self._nmcli_command = ["nmcli"]
            else:
                sudo = self._run(["sudo", "-n", "true"], check=False)
                if sudo.returncode:
                    raise HostWifiError(
                        "The Robot user is not authorized for NetworkManager. "
                        "Grant PolicyKit network-control permission or passwordless "
                        "sudo for nmcli."
                    )
                self._nmcli_command = ["sudo", "-n", "nmcli"]
        return self._run(
            [*self._nmcli_command, *arguments],
            timeout=timeout,
            check=check,
            secrets=secrets,
        )

    def _wifi_interfaces(self):
        result = self._nmcli(
            "-t",
            "--escape",
            "no",
            "-f",
            "DEVICE,TYPE,STATE,CONNECTION",
            "device",
            "status",
        )
        interfaces = []
        for line in result.stdout.splitlines():
            fields = line.split(":", 3)
            if len(fields) < 3 or fields[1] != "wifi":
                continue
            if fields[2] not in ("unavailable", "unmanaged"):
                interfaces.append(fields[0])
        return interfaces

    def _resolve_interface(self, requested):
        interfaces = self._wifi_interfaces()
        if requested:
            if requested not in interfaces:
                available = ", ".join(interfaces) or "none"
                raise HostWifiError(
                    f"Host Wi-Fi interface {requested!r} is not managed and available; "
                    f"candidates: {available}"
                )
            return requested
        if len(interfaces) != 1:
            available = ", ".join(interfaces) or "none"
            raise HostWifiError(
                "Exactly one managed host Wi-Fi interface is required when no "
                f"interface is specified; candidates: {available}"
            )
        return interfaces[0]

    def _device_value(self, field, interface, check=True):
        result = self._nmcli(
            "-g", field, "device", "show", interface, check=check
        )
        return result.stdout.strip()

    def _connection_uuid(self, profile_name, check=True):
        result = self._nmcli(
            "-g",
            "connection.uuid",
            "connection",
            "show",
            profile_name,
            check=check,
        )
        return result.stdout.strip()

    def _active_ssid(self, interface):
        result = self._nmcli(
            "-t",
            "--escape",
            "no",
            "-f",
            "ACTIVE,SSID,DEVICE",
            "device",
            "wifi",
            "list",
            "ifname",
            interface,
            check=False,
        )
        for line in result.stdout.splitlines():
            active, separator, remainder = line.partition(":")
            if active != "yes" or not separator or ":" not in remainder:
                continue
            ssid, device = remainder.rsplit(":", 1)
            if device == interface:
                return ssid
        return None

    def _wait_for_visible_ssid(self, ssid, interface, timeout):
        """Require two consecutive scans before trusting an AP is available.

        A one-off scan result can be stale or represent an AP that disappears
        before NetworkManager begins association.  Keeping the latest matching
        row makes failures actionable in the Jenkins console.
        """
        deadline = self._monotonic() + timeout
        last_scan_error = ""
        last_matching_ap = ""
        consecutive_matches = 0
        while self._monotonic() < deadline:
            scan = self._nmcli(
                "device",
                "wifi",
                "rescan",
                "ifname",
                interface,
                "ssid",
                ssid,
                check=False,
            )
            if scan.returncode:
                last_scan_error = scan.stderr.strip() or scan.stdout.strip()
            visible = self._nmcli(
                "-t",
                "--escape",
                "no",
                "-f",
                "SSID,BSSID,CHAN,FREQ,SIGNAL,SECURITY",
                "device",
                "wifi",
                "list",
                "ifname",
                interface,
                check=False,
            )
            matches = [
                row for row in visible.stdout.splitlines()
                if row == ssid or row.startswith(f"{ssid}:")
            ]
            if matches:
                last_matching_ap = matches[0]
                consecutive_matches += 1
                if consecutive_matches >= 2:
                    return
            else:
                consecutive_matches = 0
            self._sleep(2.0)
        scan_detail = f" Last scan error: {last_scan_error}" if last_scan_error else ""
        ap_detail = (
            f" Last observed matching AP: {last_matching_ap}."
            if last_matching_ap else ""
        )
        raise HostWifiError(
            f"Wi-Fi SSID {ssid!r} was not stably visible on {interface} within "
            f"{timeout:g}s (need two consecutive scans).{ap_detail}{scan_detail}"
        )

    def _current_ipv4(self, interface):
        for value in self._device_value("IP4.ADDRESS", interface).splitlines():
            try:
                return str(ipaddress.ip_interface(value.strip()).ip)
            except ValueError:
                continue
        return None

    def _remember_previous_profile(self, interface):
        profile = self._device_value("GENERAL.CONNECTION", interface, check=False)
        if not profile or profile == "--":
            return
        profile_uuid = self._connection_uuid(profile, check=False)
        if profile_uuid:
            self._previous_profile_uuid = profile_uuid

    def _connection_is_ready(self, ssid, interface, expected_gateway):
        state = self._device_value("GENERAL.STATE", interface, check=False)
        profile = self._device_value("GENERAL.CONNECTION", interface, check=False)
        host_ip = self._current_ipv4(interface)
        gateway = self._device_value("IP4.GATEWAY", interface, check=False)
        active_ssid = self._active_ssid(interface)
        ready = (
            state.startswith("100")
            and profile == self._profile_name
            and active_ssid == ssid
            and host_ip is not None
        )
        return ready, host_ip, state, profile, active_ssid, gateway

    def connect_host_wifi_client(
        self,
        ssid,
        password,
        interface=None,
        expected_gateway="192.168.0.1",
        timeout=45.0,
        static_ip=None,
    ):
        """Connect and verify the Ubuntu host as a Wi-Fi client.

        A unique, non-autoconnecting NetworkManager profile is used so cleanup
        never removes a user's existing profile for the same SSID.

        static_ip: optional "address/prefix" (e.g. "192.168.0.50/24"). When
        given, the interface is configured with this fixed address instead of
        DHCP. Some DUT AP implementations (confirmed: connman's built-in DHCP
        server on this board) complete the 802.11 association fine, and the
        DISCOVER/OFFER/REQUEST exchange starts normally, but the server's final
        DHCPACK never reaches the client - packet capture on both sides showed
        the OFFER arriving correctly (and connman logging "Sending ACK") while
        every REQUEST goes effectively unanswered, so the client re-sends
        REQUEST until NetworkManager's ip-config step times out, even though the
        AP itself is reachable. Since the AP's subnet/gateway are fixed anyway,
        skipping DHCP avoids depending on that server.
        """
        if not str(ssid).strip():
            raise HostWifiError("Wi-Fi SSID must not be empty")
        if not str(password):
            raise HostWifiError("Wi-Fi password must not be empty")

        timeout = float(timeout)
        interface = self._resolve_interface(str(interface).strip() if interface else None)
        self.purge_host_wifi_connection()
        self._interface = interface
        self._remember_previous_profile(interface)
        self._profile_name = f"robot-host-wifi-{uuid.uuid4().hex[:12]}"

        try:
            radio = self._nmcli("radio", "wifi").stdout.strip()
            if radio != "enabled":
                self._nmcli("radio", "wifi", "on")
            self._wait_for_visible_ssid(str(ssid), interface, timeout)

            self._nmcli(
                "connection",
                "add",
                "type",
                "wifi",
                "ifname",
                interface,
                "con-name",
                self._profile_name,
                "ssid",
                str(ssid),
            )
            self._profile_uuid = self._connection_uuid(self._profile_name)
            if not self._profile_uuid:
                raise HostWifiError("NetworkManager did not return the test profile UUID")

            if static_ip:
                ipv4_args = ["ipv4.method", "manual", "ipv4.addresses", str(static_ip)]
            else:
                ipv4_args = ["ipv4.method", "auto"]

            self._nmcli(
                "connection",
                "modify",
                "uuid",
                self._profile_uuid,
                "connection.autoconnect",
                "no",
                "802-11-wireless-security.key-mgmt",
                "wpa-psk",
                "802-11-wireless-security.psk",
                str(password),
                # Store the PSK in the connection itself (system-owned) rather than
                # leaving it agent-owned. Without this, `connection up` run as
                # `sudo -n nmcli` (no interactive secret agent) fails with
                # "Secrets were required, but not provided".
                "802-11-wireless-security.psk-flags",
                "0",
                *ipv4_args,
                "ipv4.never-default",
                "yes",
                "ipv6.method",
                "auto",
                "ipv6.never-default",
                "yes",
                secrets=(str(password),),
            )

            if static_ip:
                # Confirmed on nmcli 1.36.6: setting ipv4.gateway in the same
                # modify command as everything above is silently dropped (reads
                # back empty) - it only takes as its own modify call once
                # ipv4.addresses is already committed.
                self._nmcli(
                    "connection",
                    "modify",
                    "uuid",
                    self._profile_uuid,
                    "ipv4.gateway",
                    str(expected_gateway),
                )

            # Settle before activating. `nmcli connection show` reads the modify
            # above back correctly (psk-flags=0) immediately, but `connection up`
            # run right after it can still fail with "Secrets were required, but
            # not provided" - confirmed live and reproducibly on this host: NM's
            # activation path lags its own settings object by roughly a second.
            # A short sleep here is cheap next to the ~45s connection timeout and
            # was sufficient in every repeat test.
            self._sleep(2.0)

            wait_seconds = max(1, int(timeout))
            self._nmcli(
                "--wait",
                str(wait_seconds),
                "connection",
                "up",
                "uuid",
                self._profile_uuid,
                "ifname",
                interface,
                timeout=timeout + 5,
            )

            deadline = self._monotonic() + timeout
            last_state = None
            while self._monotonic() < deadline:
                values = self._connection_is_ready(
                    str(ssid), interface, str(expected_gateway).strip()
                )
                ready, host_ip, state, profile, active_ssid, gateway = values
                last_state = (
                    f"state={state!r}, profile={profile!r}, ssid={active_ssid!r}, "
                    f"ipv4={host_ip!r}, gateway={gateway!r}"
                )
                if ready:
                    if not str(expected_gateway).strip():
                        return host_ip
                    ping = self._run(
                        [
                            "ping",
                            "-I",
                            interface,
                            "-c",
                            "1",
                            "-W",
                            "2",
                            str(expected_gateway),
                        ],
                        timeout=5,
                        check=False,
                    )
                    if ping.returncode == 0:
                        return host_ip
                self._sleep(1.0)

            raise HostWifiError(
                f"Host Wi-Fi did not become ready within {timeout:g}s: {last_state}"
            )
        except Exception:
            try:
                self.purge_host_wifi_connection()
            except HostWifiError:
                pass
            raise

    def purge_host_wifi_connection(self):
        """Remove only the temporary profile created by this library."""
        profile_uuid = self._profile_uuid
        profile_name = self._profile_name
        interface = self._interface
        previous_uuid = self._previous_profile_uuid
        self._profile_uuid = None
        self._profile_name = None
        self._interface = None
        self._previous_profile_uuid = None

        if profile_uuid:
            existing = self._nmcli(
                "-g",
                "connection.uuid",
                "connection",
                "show",
                "uuid",
                profile_uuid,
                check=False,
            )
            if existing.returncode == 0:
                self._nmcli(
                    "--wait",
                    "10",
                    "connection",
                    "down",
                    "uuid",
                    profile_uuid,
                    check=False,
                )
                self._nmcli("connection", "delete", "uuid", profile_uuid)
        elif profile_name:
            self._nmcli("connection", "delete", "id", profile_name, check=False)
        if previous_uuid and interface:
            self._nmcli(
                "--wait",
                "20",
                "connection",
                "up",
                "uuid",
                previous_uuid,
                "ifname",
                interface,
            )
