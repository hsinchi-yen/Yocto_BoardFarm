"""Recover and verify the Linux host Bluetooth adapter for Robot Framework.

The L2Ping test runs on the DUT and targets the host PC. A host controller can
still be listed as powered while its BR/EDR data path is wedged. This library
therefore performs a management-level power cycle before declaring it ready.
"""

from pathlib import Path
import re
import subprocess
import time


class HostBluetoothError(RuntimeError):
    """Raised when the host Bluetooth adapter cannot be made ready."""


class Host_Bluetooth_Manager:
    ROBOT_LIBRARY_SCOPE = "TEST SUITE"

    def __init__(self, sysfs_root="/sys", runner=None, sleep=None):
        self.sysfs_root = Path(sysfs_root)
        self._runner = runner or subprocess.run
        self._sleep = sleep or time.sleep

    def _run(self, command, timeout=15, check=True, input_text=""):
        # input_text defaults to "" rather than None so stdin is always a pipe.
        # btmgmt is an interactive tool: given a stdin it cannot read from - and
        # a detached run has /dev/null there - it exits before printing anything,
        # successfully, with empty output. _health_error then saw no settings and
        # reported them all missing.
        #
        # That is what made the L2Ping test look like flaky hardware: it passed
        # when a run was started from a terminal and failed when the same suite
        # was started with nohup, which is how CI runs it. A pipe with nothing in
        # it behaves the same either way. (/dev/null is not equivalent here -
        # only a pipe works.)
        result = self._runner(
            command,
            capture_output=True,
            text=True,
            check=False,
            timeout=timeout,
            input=input_text,
        )
        if check and result.returncode:
            detail = result.stderr.strip() or result.stdout.strip()
            raise HostBluetoothError(
                f"Command failed ({result.returncode}): {' '.join(command)}: {detail}"
            )
        return result

    def _sudo(self, *command, timeout=15, check=True, input_text=None):
        return self._run(
            ["sudo", "-n", *command],
            timeout=timeout,
            check=check,
            input_text=input_text,
        )

    @staticmethod
    def _normalize_mac(value):
        return value.strip().upper()

    def _adapter_address(self, adapter):
        address_file = self.sysfs_root / "class" / "bluetooth" / adapter / "address"
        try:
            return self._normalize_mac(address_file.read_text(encoding="ascii"))
        except (FileNotFoundError, OSError):
            show = self._run(["hciconfig", adapter], check=False).stdout
            match = re.search(r"BD Address:\s*([0-9A-Fa-f:]{17})", show)
            return self._normalize_mac(match.group(1)) if match else None

    def find_adapter(self, expected_mac):
        """Return the hci name whose public address matches expected_mac."""
        expected_mac = self._normalize_mac(expected_mac)
        bluetooth_class = self.sysfs_root / "class" / "bluetooth"
        if bluetooth_class.exists():
            for candidate in sorted(bluetooth_class.glob("hci*")):
                if self._adapter_address(candidate.name) == expected_mac:
                    return candidate.name

        controllers = self._run(["bluetoothctl", "list"], check=False).stdout
        for line in controllers.splitlines():
            match = re.search(r"Controller\s+([0-9A-Fa-f:]{17})", line)
            if match and self._normalize_mac(match.group(1)) == expected_mac:
                show = self._run(["hciconfig"], check=False).stdout
                hci_match = re.search(r"^(hci\d+):", show, re.MULTILINE)
                if hci_match:
                    return hci_match.group(1)
        return None

    @staticmethod
    def _adapter_index(adapter):
        match = re.fullmatch(r"hci(\d+)", adapter)
        if not match:
            raise HostBluetoothError(f"Invalid Bluetooth adapter name: {adapter}")
        return match.group(1)

    def _hci_cycle(self, adapter, attempts=2):
        """Take the controller down and back up at the HCI level.

        This has to happen before anything is asked of btmgmt. btmgmt speaks to
        the controller over HCI, so when the controller has stopped answering -
        the kernel logs it as a timed-out HCI_Reset, "hci0: Opcode 0x0c03
        failed: -110", and this adapter does that every few hours - a management
        power cycle has nothing underneath it to act on. It reports no error and
        simply leaves the settings unset, which is what produced the
        "settings missing: powered, connectable, br/edr" failures.

        HCIDEVDOWN/HCIDEVUP make the kernel tear the device down and run the
        driver's init sequence again, which does revive it.

        Returns True if the adapter came back UP RUNNING.
        """
        for attempt in range(attempts):
            self._sudo("hciconfig", adapter, "down", check=False)
            self._sleep(0.5)
            self._sudo("hciconfig", adapter, "up", check=False)
            self._sleep(1.0)
            state = self._run(["hciconfig", adapter], check=False).stdout
            if "UP RUNNING" in state:
                return True
            self._sleep(1.0 * (attempt + 1))
        return False

    def _management_reset(self, adapter):
        index = self._adapter_index(adapter)
        self._sudo("rfkill", "unblock", "bluetooth")

        # Revive the hardware, then restart the daemon on top of a controller
        # that answers, then apply the settings. In that order: restarting
        # bluetoothd against a wedged controller just gives it the same silence.
        hci_ok = self._hci_cycle(adapter)

        self._sudo("btmgmt", "--index", index, "power", "off", check=False)
        self._sudo("systemctl", "restart", "bluetooth")
        self._sleep(1.0)

        if not hci_ok:
            # Let the caller escalate to re-authorizing the USB device; the
            # settings below cannot succeed against a controller in this state.
            raise HostBluetoothError(
                f"{adapter} did not come back UP RUNNING after an HCI down/up cycle"
            )

        self._sudo("btmgmt", "--index", index, "power", "on")
        self._sudo("btmgmt", "--index", index, "bredr", "on")
        self._sudo("btmgmt", "--index", index, "connectable", "on")
        # This is non-fatal: L2CAP requires powered, BR/EDR and connectable.
        self._run(["bluetoothctl", "discoverable", "on"], check=False)
        self._sleep(1.0)

    @staticmethod
    def _read_ascii(path):
        try:
            return path.read_text(encoding="ascii").strip().lower()
        except (FileNotFoundError, OSError):
            return None

    def _find_usb_device(self, usb_id):
        parts = usb_id.split(":", 1)
        if len(parts) != 2:
            raise HostBluetoothError(
                f"Invalid Bluetooth USB ID {usb_id!r}; expected vendor:product"
            )
        vendor, product = (part.lower() for part in parts)
        devices_root = self.sysfs_root / "bus" / "usb" / "devices"
        matches = []
        if devices_root.exists():
            for device in devices_root.iterdir():
                if self._read_ascii(device / "idVendor") != vendor:
                    continue
                if self._read_ascii(device / "idProduct") == product:
                    matches.append(device)
        if len(matches) > 1:
            names = ", ".join(sorted(item.name for item in matches))
            raise HostBluetoothError(
                f"Multiple host Bluetooth USB devices match {usb_id}: {names}"
            )
        return matches[0] if matches else None

    def _usb_reauthorize(self, usb_id):
        device = self._find_usb_device(usb_id)
        if device is None:
            raise HostBluetoothError(f"Host Bluetooth USB device {usb_id} was not found")
        authorized = device / "authorized"
        if not authorized.exists():
            raise HostBluetoothError(f"USB authorization control is missing: {authorized}")
        self._sudo("tee", str(authorized), input_text="0", timeout=10)
        self._sleep(0.5)
        self._sudo("tee", str(authorized), input_text="1", timeout=10)
        self._sleep(2.0)
        self._sudo("systemctl", "restart", "bluetooth")

    def _health_error(self, adapter, expected_mac):
        if not adapter:
            return f"Bluetooth adapter {expected_mac} is not enumerated"
        service = self._run(
            ["systemctl", "is-active", "bluetooth"], check=False
        ).stdout.strip()
        if service != "active":
            return "bluetooth.service is not active"
        rfkill = self._run(
            ["rfkill", "list", "bluetooth"], check=False
        ).stdout.lower()
        if "soft blocked: yes" in rfkill or "hard blocked: yes" in rfkill:
            return "Bluetooth is blocked by rfkill"
        info = self._run(
            ["btmgmt", "--index", self._adapter_index(adapter), "info"],
            check=False,
        ).stdout.lower()
        current_line = next(
            (line for line in info.splitlines() if "current settings:" in line),
            "",
        )
        if not current_line:
            # Report this as its own case. Every setting looks "missing" when
            # btmgmt printed nothing at all, which is what an adapter that has
            # not finished re-enumerating looks like - and reading that as
            # "powered, connectable, br/edr are missing" sent us looking at the
            # settings when the controller simply was not back yet.
            return "btmgmt reported no controller state - the adapter is not back yet"
        missing = [
            setting
            for setting in ("powered", "connectable", "br/edr")
            if setting not in current_line
        ]
        if missing:
            return f"Bluetooth management settings missing: {', '.join(missing)}"
        hci = self._run(["hciconfig", adapter], check=False).stdout
        if "UP RUNNING" not in hci:
            return f"{adapter} is not UP RUNNING"
        if self._adapter_address(adapter) != self._normalize_mac(expected_mac):
            return f"{adapter} MAC does not match {expected_mac}"
        return None

    def ensure_host_bluetooth_ready(
        self, expected_mac, usb_id="13d3:3558", timeout=15.0
    ):
        """Reinitialize host Bluetooth and fail unless it is truly ready.

        The management power cycle is intentional even if the adapter appears
        healthy. The observed Realtek failure leaves shallow checks green while
        incoming L2CAP connections return ``Host is down``.
        """
        timeout = float(timeout)
        adapter = self.find_adapter(expected_mac)
        try:
            if not adapter:
                raise HostBluetoothError(
                    f"Bluetooth adapter {expected_mac} is not enumerated"
                )
            self._management_reset(adapter)
        except HostBluetoothError:
            self._usb_reauthorize(usb_id)
            usb_deadline = time.monotonic() + timeout
            adapter = None
            while time.monotonic() < usb_deadline:
                adapter = self.find_adapter(expected_mac)
                if adapter:
                    break
                self._sleep(0.25)
            if not adapter:
                raise HostBluetoothError(
                    f"Bluetooth adapter {expected_mac} did not return after USB recovery"
                )
            self._management_reset(adapter)

        # Start the verification budget here, not before the recovery. Timing it
        # from the top meant a slow recovery ate the time meant for checking that
        # it worked, so a controller that was coming back could still be reported
        # as failed.
        deadline = time.monotonic() + timeout
        last_error = None
        while time.monotonic() < deadline:
            adapter = self.find_adapter(expected_mac)
            last_error = self._health_error(adapter, expected_mac)
            if last_error is None:
                return adapter
            self._sleep(0.25)

        # Last resort for a missing or wedged btusb/HCI instance.
        self._usb_reauthorize(usb_id)

        # Re-enumeration is not instant: the USB device has to be probed again
        # and this Realtek part downloads its firmware before the controller
        # answers anything. Checking straight afterwards, as this used to, reads
        # an adapter that is merely still coming back as one that failed - and
        # since btmgmt prints nothing at that point, the report blamed the
        # settings. Give it the same budget as the first attempt.
        usb_deadline = time.monotonic() + max(timeout, 20.0)
        adapter = None
        while time.monotonic() < usb_deadline:
            adapter = self.find_adapter(expected_mac)
            if adapter and "UP RUNNING" in self._run(
                ["hciconfig", adapter], check=False
            ).stdout:
                break
            self._sleep(0.5)

        if adapter:
            self._management_reset(adapter)

        deadline = time.monotonic() + timeout
        last_error = self._health_error(adapter, expected_mac)
        while last_error and time.monotonic() < deadline:
            self._sleep(0.5)
            adapter = self.find_adapter(expected_mac)
            last_error = self._health_error(adapter, expected_mac)

        if last_error:
            raise HostBluetoothError(
                f"Host Bluetooth {expected_mac} is not ready after recovery: {last_error}"
            )
        return adapter
