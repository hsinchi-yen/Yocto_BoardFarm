"""Linux USB-driver mode switching for an FT232H.

The FT232H has one USB interface.  GPIO/MPSSE access uses PyFtdi through
libusb, while UART access uses the Linux ``ftdi_sio`` driver.  These drivers
cannot own the interface at the same time, so switching modes means binding or
unbinding that one interface -- not unloading ``ftdi_sio`` system-wide.
"""

from pathlib import Path
import os
import subprocess
import time


class FT232HModeError(RuntimeError):
    """Raised when the requested FT232H mode cannot be established."""


class FT232HModeManager:
    VENDOR_ID = "0403"
    PRODUCT_ID = "6014"
    DEFAULT_PYFTDI_URL = "ftdi://ftdi:232h:1/1"
    UART_SETTLE_DELAY = 0.2

    def __init__(
        self,
        sysfs_devices="/sys/bus/usb/devices",
        driver_root="/sys/bus/usb/drivers/ftdi_sio",
        dev_root="/dev",
    ):
        self.sysfs_devices = Path(sysfs_devices)
        self.driver_root = Path(driver_root)
        self.dev_root = Path(dev_root)

    @staticmethod
    def _read_text(path):
        try:
            return path.read_text(encoding="ascii").strip().lower()
        except (FileNotFoundError, OSError):
            return None

    def find_interfaces(self):
        """Return the sysfs USB interface directories for the FT232H."""
        if not self.sysfs_devices.exists():
            raise FT232HModeError(f"USB sysfs is unavailable: {self.sysfs_devices}")

        devices = []
        for device in self.sysfs_devices.iterdir():
            if self._read_text(device / "idVendor") != self.VENDOR_ID:
                continue
            if self._read_text(device / "idProduct") != self.PRODUCT_ID:
                continue
            devices.append(device)

        if not devices:
            raise FT232HModeError("FT232H USB device 0403:6014 was not found")
        if len(devices) > 1:
            names = ", ".join(sorted(device.name for device in devices))
            raise FT232HModeError(
                f"Multiple FT232H devices were found ({names}); device selection is ambiguous"
            )

        interfaces = sorted(
            path
            for path in self.sysfs_devices.glob(f"{devices[0].name}:*")
            if path.is_dir()
        )
        if not interfaces:
            raise FT232HModeError(
                f"No USB interface was found below FT232H device {devices[0].name}"
            )
        return interfaces

    @staticmethod
    def _driver_name(interface):
        driver_link = interface / "driver"
        if not driver_link.is_symlink():
            return None
        return Path(os.path.realpath(driver_link)).name

    @staticmethod
    def _run_privileged(command, **kwargs):
        """Run one non-interactive privileged command with a useful failure."""
        result = subprocess.run(
            ["sudo", "-n", *command],
            capture_output=True,
            text=True,
            check=False,
            **kwargs,
        )
        if result.returncode:
            detail = result.stderr.strip() or result.stdout.strip()
            raise FT232HModeError(
                f"Command failed: sudo -n {' '.join(command)}: {detail}"
            )
        return result

    def _write_driver_control(self, control_name, interface_name):
        control = self.driver_root / control_name
        if not control.exists():
            raise FT232HModeError(f"Driver control is unavailable: {control}")
        self._run_privileged(
            ["tee", str(control)], input=interface_name, timeout=10
        )

    def release_uart_driver(self):
        """Unbind only the FT232H interface so PyFtdi can enter GPIO mode."""
        interfaces = self.find_interfaces()
        for interface in interfaces:
            driver = self._driver_name(interface)
            if driver is None:
                continue
            if driver != "ftdi_sio":
                raise FT232HModeError(
                    f"FT232H interface {interface.name} is owned by {driver}, not ftdi_sio"
                )
            self._write_driver_control("unbind", interface.name)
        return [interface.name for interface in interfaces]

    def _reset_and_purge_ftdi(self):
        """Reset bit mode and clear stale FTDI RX/TX status through libusb."""
        try:
            from pyftdi.ftdi import Ftdi
            from pyftdi.usbtools import UsbTools

            ftdi = Ftdi()
            try:
                ftdi.open_from_url(
                    os.environ.get("FT232H_URL", self.DEFAULT_PYFTDI_URL)
                )
                ftdi.reset()
                ftdi.set_bitmode(0, Ftdi.BitMode.RESET)
                ftdi.purge_buffers()
            finally:
                ftdi.close()
                UsbTools.flush_cache()
        except Exception as exc:
            raise FT232HModeError(
                f"Failed to reset and purge FT232H state: {exc}"
            ) from exc

    def prepare_gpio_mode(self):
        """Release UART ownership and purge stale state before MPSSE use."""
        self.release_uart_driver()
        # release_uart_driver() returns interface names for its public API;
        # driver operations below require the actual sysfs Path objects.
        interfaces = self.find_interfaces()
        try:
            self._reset_and_purge_ftdi()
        except Exception as prepare_error:
            # A failed libusb reset happens after ftdi_sio was unbound.  Rebind
            # directly (without repeating the failing reset) so an initialization
            # error cannot strand the shared FT232H interface driverless.
            try:
                self._bind_uart_interfaces(interfaces)
            except Exception as restore_error:
                raise FT232HModeError(
                    "FT232H GPIO preparation failed and UART restoration also "
                    f"failed: {restore_error}"
                ) from prepare_error
            raise
        return interfaces

    def _bind_uart_interfaces(self, interfaces=None, timeout=10.0):
        """Bind ftdi_sio without performing a libusb reset/purge."""
        self._run_privileged(["modprobe", "ftdi_sio"], timeout=10)
        interfaces = interfaces or self.find_interfaces()
        for interface in interfaces:
            driver = self._driver_name(interface)
            if driver == "ftdi_sio":
                continue
            if driver is not None:
                raise FT232HModeError(
                    f"FT232H interface {interface.name} is already owned by {driver}"
                )
            self._write_driver_control("bind", interface.name)

        deadline = time.monotonic() + float(timeout)
        while time.monotonic() < deadline:
            tty = self.find_tty(interfaces)
            # The kernel creates the node before udev applies its dialout
            # ownership/mode.  Returning in that gap makes pySerial fail with
            # EACCES even though the permissions become correct milliseconds
            # later.
            if tty and os.access(tty, os.R_OK | os.W_OK):
                # Give driver initialization a short, configurable settle
                # interval before pySerial opens the node.
                time.sleep(
                    float(
                        os.environ.get(
                            "FT232H_UART_SETTLE_DELAY", self.UART_SETTLE_DELAY
                        )
                    )
                )
                return tty
            time.sleep(0.1)
        raise FT232HModeError(
            "ftdi_sio was bound, but no readable/writable FT232H ttyUSB "
            f"device appeared within {timeout}s"
        )

    def bind_uart_driver(self, timeout=10.0):
        """Reset the FT232H, bind ftdi_sio, and return its tty path."""
        # A kernel bind alone is insufficient after MPSSE use: the FT232H may
        # retain its MPSSE bit mode and expose a tty that receives no UART
        # bytes.  Reset through libusb while the interface is unbound, close
        # that handle, then give ownership to ftdi_sio.
        self.release_uart_driver()
        interfaces = self.find_interfaces()
        self._reset_and_purge_ftdi()
        return self._bind_uart_interfaces(interfaces, timeout)

    def find_tty(self, interfaces=None):
        """Return the current /dev/ttyUSB* node owned by the FT232H."""
        interfaces = interfaces or self.find_interfaces()
        for interface in interfaces:
            for candidate in interface.rglob("ttyUSB*"):
                device_node = self.dev_root / candidate.name
                if device_node.exists():
                    return str(device_node)
        return None
