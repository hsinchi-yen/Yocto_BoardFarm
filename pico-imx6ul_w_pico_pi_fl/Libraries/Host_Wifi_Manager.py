"""Control the Ubuntu host Wi-Fi client for Robot Framework tests."""

import glob
import hashlib
import ipaddress
import os
import shutil
import subprocess
import tempfile
import time
import uuid


class HostWifiError(RuntimeError):
    """Raised when the host Wi-Fi client cannot be controlled or verified."""


class Host_Wifi_Manager:
    ROBOT_LIBRARY_SCOPE = "TEST SUITE"

    # NetworkManager's wording when activation cannot find the stored PSK.
    _SECRETS_RACE = "secrets were required"
    _ACTIVATION_ATTEMPTS = 3
    _ACTIVATION_RETRY_SETTLE = 3.0

    # Working directory of the private wpa_supplicant used by wpa2_only. Its
    # "interface" file records which interface was taken away from NM, so a run
    # that was killed half way can still be undone by the next one.
    _PRIVATE_DIR_PREFIX = "robot-host-wifi-"
    # NM can still have a scan running in the driver when it lets go of the
    # interface. Until that scan ends, the private wpa_supplicant's own scans fail
    # with EBUSY (CTRL-EVENT-SCAN-FAILED ret=-16): 2-4 times in almost every
    # attempt on 2026-11-01, and in one attempt it never scanned again for the
    # whole window. Hence the settle before starting it, and the restarts.
    _NM_RELEASE_SETTLE = 5.0
    _WPA2_JOIN_ATTEMPTS = 3
    _WPA2_RETRY_SETTLE = 3.0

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

    def _activate_profile(self, interface, timeout):
        """Bring the test profile up, riding out NetworkManager's secrets race.

        `connection modify` commits psk-flags=0 (system-owned) and `connection
        show` reads it back correctly straight away, but NM's activation path
        can still be working from the previous agent-owned secret for a short
        window. `connection up` then fails with "Secrets were required, but not
        provided" even though the PSK is stored and correct.

        A fixed settle sleep was tried first and is NOT sufficient: 2.0s held in
        every local repeat test, then lost Jenkins build #7 on 2026-09-21 - the
        window is not a constant, so no single sleep closes it. Re-running the
        activation costs nothing when NM is ready and rides the window out when
        it is not. Verified against build #7's own failure text.

        Only the secrets race is retried. Any other activation failure - a wrong
        PSK, a missing AP, a radio that is down - is a real fault and is raised
        on the first attempt, so a genuinely broken AP still fails fast.
        """
        wait_seconds = max(1, int(timeout))
        detail = ""
        attempt = 0
        for attempt in range(1, self._ACTIVATION_ATTEMPTS + 1):
            result = self._nmcli(
                "--wait",
                str(wait_seconds),
                "connection",
                "up",
                "uuid",
                self._profile_uuid,
                "ifname",
                interface,
                timeout=timeout + 5,
                check=False,
            )
            if not result.returncode:
                return
            detail = (result.stderr.strip() or result.stdout.strip() or "").strip()
            if self._SECRETS_RACE not in detail.lower():
                break
            if attempt < self._ACTIVATION_ATTEMPTS:
                self._sleep(self._ACTIVATION_RETRY_SETTLE)
        plural = "attempt" if attempt == 1 else "attempts"
        raise HostWifiError(
            f"Could not activate the host Wi-Fi profile on {interface} after "
            f"{attempt} {plural}: {detail}"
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

    def _gateway_answers(self, interface, gateway):
        ping = self._run(
            ["ping", "-I", interface, "-c", "1", "-W", "2", gateway],
            timeout=5,
            check=False,
        )
        return ping.returncode == 0

    def _sudo(self, *arguments, timeout=20, check=True):
        return self._run(["sudo", "-n", *arguments], timeout=timeout, check=check)

    def _device_state(self, interface):
        result = self._nmcli("-t", "-f", "DEVICE,STATE", "device", "status", check=False)
        for line in result.stdout.splitlines():
            device, _, state = line.partition(":")
            if device == interface:
                return state
        return ""

    def _wait_for_nm_ownership(self, interface, managed, timeout=15.0):
        """Wait until NM has released the interface, or taken it back and made it usable."""
        deadline = self._monotonic() + timeout
        while True:
            state = self._device_state(interface)
            if managed and state not in ("", "unmanaged", "unavailable"):
                return state
            if not managed and state == "unmanaged":
                return state
            if self._monotonic() >= deadline:
                return state
            self._sleep(0.5)

    def _private_supplicant_pids(self, private_dir):
        marker = os.path.join(private_dir, "wpa.conf")
        result = self._run(["ps", "-eo", "pid=,args="], check=False)
        return [
            line.split(None, 1)[0] for line in result.stdout.splitlines()
            if "wpa_supplicant" in line and marker in line
        ]

    def _stop_private_supplicant(self, private_dir, interface):
        if interface:
            self._sudo(
                "wpa_cli", "-p", os.path.join(private_dir, "ctrl"), "-i", interface,
                "terminate", timeout=10, check=False,
            )
        deadline = self._monotonic() + 5.0
        pids = self._private_supplicant_pids(private_dir)
        while pids and self._monotonic() < deadline:
            self._sleep(0.5)
            pids = self._private_supplicant_pids(private_dir)
        for pid in pids:
            self._sudo("kill", pid, check=False)

    def _release_private_supplicants(self):
        """Stop every private wpa_supplicant started for wpa2_only and give the
        interface back to NetworkManager - this run's, or one left behind by a
        run that was killed before its cleanup (the interface would otherwise
        stay unmanaged and fail every later connect)."""
        pattern = os.path.join(tempfile.gettempdir(), f"{self._PRIVATE_DIR_PREFIX}*")
        for private_dir in glob.glob(pattern):
            interface = ""
            try:
                with open(os.path.join(private_dir, "interface")) as handle:
                    interface = handle.read().strip()
            except OSError:
                pass
            self._stop_private_supplicant(private_dir, interface)
            if interface:
                self._sudo("ip", "addr", "flush", "dev", interface, check=False)
                self._nmcli("device", "set", interface, "managed", "yes", check=False)
                self._wait_for_nm_ownership(interface, managed=True)
            shutil.rmtree(private_dir, ignore_errors=True)
            if os.path.exists(private_dir):
                self._sudo("rm", "-rf", "--", private_dir, check=False)

    def _supplicant_status(self, ctrl, interface):
        result = self._sudo(
            "wpa_cli", "-p", ctrl, "-i", interface, "status", timeout=10, check=False
        )
        return dict(
            line.split("=", 1) for line in result.stdout.splitlines() if "=" in line
        )

    def _join_attempt_summary(self, log, start, ctrl, interface, ssid):
        """What a failed join attempt did, from its part of the log, and whether
        the AP was in the supplicant's last scan. Call it while that supplicant
        is still running."""
        try:
            with open(log, errors="replace") as handle:
                handle.seek(start)
                text = handle.read()
        except OSError:
            text = ""
        scan = self._sudo(
            "wpa_cli", "-p", ctrl, "-i", interface, "scan_results", timeout=10, check=False
        )
        seen = [
            line.split("\t") for line in scan.stdout.splitlines()
            if line.endswith(f"\t{ssid}")
        ]
        if seen:
            aps = ", ".join(f"{row[0]} {row[1]} MHz {row[2]} dBm" for row in seen)
            visibility = f"AP in the host's last scan: {aps}"
        else:
            visibility = "AP not in the host's last scan"
        return (
            f"{text.count('CTRL-EVENT-SCAN-FAILED')} scan failures, "
            f"{text.count('SME: Trying to authenticate')} authentication and "
            f"{text.count('Trying to associate')} association attempts, "
            f"{text.count('ASSOC-REJECT')} rejections, {text.count('WRONG_KEY')} wrong-key; "
            f"{visibility}"
        )

    def _join_wpa2_psk_only(self, ssid, password, interface, expected_gateway, timeout, static_ip):
        """Join with key_mgmt=WPA-PSK only, through a private wpa_supplicant.

        NetworkManager 1.36.6 cannot be told to do this. It turns every wpa-psk
        profile into key_mgmt "WPA-PSK WPA-PSK-SHA256 FT-PSK SAE FT-SAE", and
        802-11-wireless-security.pmf disable only adds ieee80211w=0 - SAE stays
        (NM's own "Config: added 'key_mgmt'" log line, 2026-10-30). Against an AP
        that offers WPA2/WPA3 transition mode wpa_supplicant then always picks
        SAE. NM is told to leave the interface alone for the duration;
        purge_host_wifi_connection gives it back.

        A join that has not completed within timeout is retried with a fresh
        supplicant, up to _WPA2_JOIN_ATTEMPTS times. A pass that needed a retry
        is logged as a warning, so an AP that answers only some of the time does
        not look healthy.
        """
        if not static_ip:
            raise HostWifiError("wpa2_only needs static_ip: this path runs no DHCP client")
        try:
            address = ipaddress.ip_interface(str(static_ip))
        except ValueError as exc:
            raise HostWifiError(f"static_ip {static_ip!r} is not an address/prefix") from exc

        private_dir = tempfile.mkdtemp(prefix=self._PRIVATE_DIR_PREFIX)
        ctrl = os.path.join(private_dir, "ctrl")
        conf = os.path.join(private_dir, "wpa.conf")
        log = os.path.join(private_dir, "wpa.log")
        # Written before NM lets go, so _release_private_supplicants can always
        # find the interface to hand back.
        with open(os.path.join(private_dir, "interface"), "w") as handle:
            handle.write(interface)
        # The derived PSK keeps the passphrase itself out of the file; a hex SSID
        # needs no quoting.
        psk = hashlib.pbkdf2_hmac("sha1", password.encode(), ssid.encode(), 4096, 32).hex()
        descriptor = os.open(conf, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(descriptor, "w") as handle:
            handle.write(
                f"ctrl_interface={ctrl}\n"
                "network={\n"
                f"    ssid={ssid.encode().hex()}\n"
                "    scan_ssid=1\n"
                "    proto=RSN\n"
                "    key_mgmt=WPA-PSK\n"
                "    pairwise=CCMP\n"
                "    ieee80211w=0\n"
                f"    psk={psk}\n"
                "}\n"
            )
        # Created as this user so the log stays readable without sudo.
        open(log, "w").close()

        self._nmcli("device", "set", interface, "managed", "no")
        state = self._wait_for_nm_ownership(interface, managed=False)
        if state != "unmanaged":
            raise HostWifiError(
                f"NetworkManager did not release {interface} (state {state!r})"
            )
        self._sleep(self._NM_RELEASE_SETTLE)
        self._sudo("ip", "addr", "flush", "dev", interface)

        status = {}
        failed_attempts = []
        for attempt in range(1, self._WPA2_JOIN_ATTEMPTS + 1):
            if attempt > 1:
                self._stop_private_supplicant(private_dir, interface)
                self._sleep(self._WPA2_RETRY_SETTLE)
            log_start = os.path.getsize(log)
            self._sudo(
                "wpa_supplicant", "-B", "-i", interface, "-D", "nl80211", "-c", conf,
                "-f", log, "-t",
            )
            deadline = self._monotonic() + timeout
            while self._monotonic() < deadline:
                status = self._supplicant_status(ctrl, interface)
                if status.get("wpa_state") == "COMPLETED":
                    break
                self._sleep(1.0)
            if status.get("wpa_state") == "COMPLETED":
                break
            failed_attempts.append(
                f"attempt {attempt} (wpa_state={status.get('wpa_state')!r} after "
                f"{timeout:g}s): "
                f"{self._join_attempt_summary(log, log_start, ctrl, interface, ssid)}"
            )
        if status.get("wpa_state") != "COMPLETED":
            raise HostWifiError(
                f"Host Wi-Fi did not join {ssid!r} with WPA2-PSK in "
                f"{self._WPA2_JOIN_ATTEMPTS} attempts: " + "; ".join(failed_attempts)
            )
        if failed_attempts:
            print(
                f"*WARN* Host joined {ssid!r} only on attempt {len(failed_attempts) + 1} "
                "of the WPA2-PSK join: " + "; ".join(failed_attempts)
            )
        if status.get("key_mgmt") != "WPA2-PSK":
            raise HostWifiError(
                f"Host Wi-Fi joined {ssid!r} with key_mgmt={status.get('key_mgmt')!r}, "
                "not WPA2-PSK"
            )

        self._sudo("ip", "addr", "add", str(address), "dev", interface)
        print(
            f"Host joined {ssid!r} on {interface} through a private wpa_supplicant: "
            f"key_mgmt={status.get('key_mgmt')}, pairwise={status.get('pairwise_cipher')}, "
            f"bssid={status.get('bssid')}, freq={status.get('freq')}, ipv4={address}"
        )
        host_ip = str(address.ip)
        if not expected_gateway:
            return host_ip
        deadline = self._monotonic() + timeout
        while self._monotonic() < deadline:
            if self._gateway_answers(interface, expected_gateway):
                return host_ip
            self._sleep(1.0)
        raise HostWifiError(
            f"Host Wi-Fi joined {ssid!r} with WPA2-PSK, but {expected_gateway} did not "
            f"answer ping within {timeout:g}s"
        )

    def connect_host_wifi_client(
        self,
        ssid,
        password,
        interface=None,
        expected_gateway="192.168.0.1",
        timeout=45.0,
        static_ip=None,
        wpa2_only=False,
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

        wpa2_only: join with WPA2-PSK only, never WPA3-SAE. Needs static_ip.
        NetworkManager on this host always tries SAE first when the AP also
        offers it (see _join_wpa2_psk_only), so this path bypasses NM with a
        private wpa_supplicant. Meant for an AP that advertises WPA3 without
        being able to complete it.
        """
        if not str(ssid).strip():
            raise HostWifiError("Wi-Fi SSID must not be empty")
        if not str(password):
            raise HostWifiError("Wi-Fi password must not be empty")

        timeout = float(timeout)
        self._release_private_supplicants()
        interface = self._resolve_interface(str(interface).strip() if interface else None)
        self.purge_host_wifi_connection()
        self._interface = interface
        self._remember_previous_profile(interface)
        self._profile_name = f"robot-host-wifi-{uuid.uuid4().hex[:12]}"

        try:
            radio = self._nmcli("radio", "wifi").stdout.strip()
            if radio != "enabled":
                self._nmcli("radio", "wifi", "on")
            if wpa2_only:
                # No NM scan first: each one still running when NM lets go of
                # the interface costs the private supplicant its own scans (see
                # _NM_RELEASE_SETTLE), and that supplicant reports visibility.
                return self._join_wpa2_psk_only(
                    str(ssid), str(password), interface,
                    str(expected_gateway).strip(), timeout, static_ip,
                )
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
            # A short sleep here is cheap next to the ~45s connection timeout.
            # It is no longer relied on alone - see _activate_profile.
            self._sleep(2.0)

            self._activate_profile(interface, timeout)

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
                    if self._gateway_answers(interface, str(expected_gateway)):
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
        """Remove only the temporary profile created by this library, and stop
        the private wpa_supplicant of a wpa2_only connection."""
        profile_uuid = self._profile_uuid
        profile_name = self._profile_name
        interface = self._interface
        previous_uuid = self._previous_profile_uuid
        self._profile_uuid = None
        self._profile_name = None
        self._interface = None
        self._previous_profile_uuid = None

        self._release_private_supplicants()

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
