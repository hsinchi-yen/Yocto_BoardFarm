import glob
import os
import re
import select
import serial
import shutil
import signal
import subprocess
import time

from robot.api import logger

# Keyword names and signatures are unchanged - Flash_Image.robot calls this
# library through Connect Serial, Wait For Boot Message, Send UMS Command,
# Check USB Device Connected, Find UMS Device, Bmaptool Flash Image To Device
# and Dd Flash Image To Device, and none of those call sites needed editing.

# How the gadget names itself in lsusb depends on which USB gadget driver the
# board's U-Boot uses: edm-g-imx8mp reports the NXP one. Callers should pass
# @{NXP_DEV_NAME} so the strings live in one place - Common_Params.robot - and
# these are only the fallback for a caller that passes nothing.
UMS_LSUSB_MARKERS = (
    "File-backed Storage Gadget",
    "USB download gadget",
)
UMS_SYSFS_HINTS = ("file-stor", "file-backed", "ums")
UMS_SYSFS_VENDORS = ("linux",)

# How long the DUT is given to expose its eMMC after `ums 0 2`. Measured at 9.0s
# on 2026-08-15; the budget is wide because the cost of waiting is zero once the
# device shows up - the poll returns the moment it does.
UMS_READY_TIMEOUT = 45

# Ceiling for the console device node to reappear after a spontaneous adapter
# drop mid-read (see SerialCom._reconnect_after_drop). 15s comfortably covers
# USB re-enumeration; if the node is still missing after that, the adapter is
# genuinely gone rather than just bouncing, and the failure should surface.
RECONNECT_WAIT_TIMEOUT = 15

# Ceilings for the copy itself. 6.0 GiB over a USB 2.0 link takes ~219s, so this
# is roughly 4x headroom: long enough that a slow-but-working flash is never
# killed, short enough that a wedged one does not hang the suite forever.
FLASH_TIMEOUT = 1800

# bmaptool only draws its progress bar when stdout is a TTY. Here its output is
# captured through a pipe, so it prints the opening info lines and then writes
# the whole image silently, emitting nothing again until it exits. That means
# this "silence" budget has to cover the ENTIRE copy, not just a quiet tail -
# the real stuck-detector is FLASH_TIMEOUT above. Debian 12 (Bumped 2026-09-06):
# the Debian rootfs is ~7.5 GiB mapped and writes at ~13 MB/s over this USB 2.0
# UMS link (~590s), which sailed past the old 420s and got a healthy flash
# killed mid-write. 1500s gives ~2.5x headroom over the observed time while
# still sitting under FLASH_TIMEOUT (1800s), so a genuinely wedged flash is
# still caught by the overall ceiling.
FLASH_SILENCE_TIMEOUT = 1500


class FlashImageError(RuntimeError):
    """Raised when flashing fails, so the failure reaches the Robot report.

    The previous version returned the error as a string. Nothing read it - the
    only Log of the return value in Flash_Image.robot is commented out - so a
    bmaptool that exited non-zero left the test green and the failure was only
    noticed later, indirectly, when the resize message never arrived.
    """


class SerialCom:
    def __init__(self, comport="/dev/ttyUSB0"):
        self.comport = comport
        self.ser = serial.Serial()
        self.ser.port = self.comport

        # 115200,N,8,1
        self.ser.baudrate = 115200
        self.ser.bytesize = serial.EIGHTBITS  # number of bits per bytes
        self.ser.parity = serial.PARITY_NONE  # set parity check
        self.ser.stopbits = serial.STOPBITS_ONE  # number of stop bits
        self.ser.timeout = 0.5
        self.ser.writeTimeout = 0.5
        self.ser.xonxoff = False  # disable software flow control
        self.ser.rtscts = False  # disable hardware (RTS/CTS) flow control
        self.ser.dsrdtr = False  # disable hardware (DSR/DTR) flow control

    def cmdsend(self, command):
        self.command = command
        self.ser.write(self.command.encode('UTF-8', errors='ignore'))

    def cmdsenddly(self, command, secs=0.5):
        self.command = command
        self.secs = secs
        self.ser.write(self.command.encode('UTF-8', errors='ignore'))
        time.sleep(self.secs)

    def cmdread(self, waitstring="\r\n"):
        self.waitstring = waitstring
        try:
            response = self.ser.read_until(self.waitstring).decode('UTF-8', errors='ignore')
        except serial.SerialException as error:
            print(f"Serial read failed ({error}); waiting for the adapter to "
                  f"reappear and reconnecting...")
            self._reconnect_after_drop()
            return ""
        lastline = waitstring
        fmtresponse = response.strip(lastline)
        return fmtresponse

    def read_until_regexp(self, pattern, timeout=30):
        """Accumulate console output until it matches, or the budget runs out.

        cmdread stops at the first newline, which is fine for one-line replies
        but cannot see a prompt like "u-boot=> " that never ends in one. Reading
        into a buffer and matching against the whole thing handles both.

        Returns (text_seen, matched).
        """
        rx = re.compile(pattern)
        buf = ""
        deadline = time.time() + timeout
        while time.time() < deadline:
            try:
                waiting = self.ser.in_waiting
                if waiting:
                    buf += self.ser.read(waiting).decode('UTF-8', errors='ignore')
                    if rx.search(buf):
                        return buf, True
                else:
                    time.sleep(0.05)
            except serial.SerialException as error:
                print(f"Serial read failed ({error}); waiting for the adapter to "
                      f"reappear and reconnecting...")
                self._reconnect_after_drop()
        return buf, False

    def _reconnect_after_drop(self):
        """Recover from a spontaneous adapter disconnect mid-read.

        This rig's console USB-serial adapter has been observed disconnecting
        and reconnecting on its own, separate from the deliberate relay power
        cycle (which the flash keyword already waits out before ever calling
        Connect Serial). A read into one of these spontaneous drops raises
        SerialException ("device reports readiness to read but returned no
        data") from pyserial - confirmed 2026-09-07 killing TS01 1.6s after
        Connect Serial, before bmaptool ever ran, cascading into a dozen
        unrelated test failures downstream until something else reset the
        port. Mirrors the wait-for-node-then-reconnect pattern already used
        for the deliberate power cycle: the old device node is gone, so close
        it out, wait for the (possibly re-enumerated) node to exist, then
        reopen fresh rather than retrying against a stale file handle.
        """
        try:
            if self.ser.is_open:
                self.ser.close()
        except Exception:
            pass
        deadline = time.time() + RECONNECT_WAIT_TIMEOUT
        while not os.path.exists(self.comport):
            if time.time() > deadline:
                raise serial.SerialException(
                    f"{self.comport} did not reappear within "
                    f"{RECONNECT_WAIT_TIMEOUT}s after a spontaneous disconnect"
                )
            time.sleep(0.2)
        self.ser.open()
        self.ser.reset_input_buffer()
        self.ser.reset_output_buffer()
        print(f"Reconnected to {self.comport} after a spontaneous adapter drop")

    def ums_break_key(self, stopkey=b'\x03'):
        # Was b'\0x03', which Python reads as NUL followed by the literal
        # characters 'x', '0', '3' - four bytes, none of them Ctrl-C. Nothing in
        # the suite calls this, so it never broke a run, but it would have.
        self.stopkey = stopkey
        self.ser.write(self.stopkey)


def msg_readuntil(serctrl, desiremsg, secs=0.5, reboot_keyword="Normal Boot", timeout=120):
    """Read console lines until desiremsg shows up.

    The timeout is new. Without one this loop had no exit other than the message
    it was waiting for or a reboot, so a DUT that went quiet hung the run rather
    than failing it.
    """
    deadline = time.time() + timeout
    testmsg = serctrl.cmdread()
    while desiremsg not in testmsg:
        if time.time() > deadline:
            print(f"Timeout: '{desiremsg}' not received within {timeout} seconds")
            return False
        if reboot_keyword in testmsg:
            print(testmsg)
            return False
        testmsg = serctrl.cmdread()
        time.sleep(secs)
    print(testmsg)
    return True


def bootmsg_readuntil(serctrl, desiremsg, secs=0.1, reboot_keyword="Normal Boot", timeout=60):
    start_time = time.time()
    testmsg = serctrl.cmdread()
    while desiremsg not in testmsg:
        if time.time() - start_time > timeout:
            print(f"Timeout: '{desiremsg}' not received within {timeout} seconds")
            return False
        print(testmsg)
        testmsg = serctrl.cmdread()
        time.sleep(secs)
    print(testmsg)
    return True


def check_usb_device(markers=None, timeout=UMS_READY_TIMEOUT):
    """Return lsusb output, once the UMS gadget is in it.

    Polls instead of trusting a fixed sleep to have been long enough. The caller
    asserts on the gadget's name, so returning early with output that does not
    contain it yet turns a slow enumeration into a test failure. On timeout the
    last output is returned unchanged, and the caller's assertion reports it.
    """
    markers = [m.strip().lstrip("\\") for m in (markers or UMS_LSUSB_MARKERS) if m.strip()]
    deadline = time.time() + timeout
    output = ""
    while True:
        try:
            result = subprocess.run(['lsusb'], stdout=subprocess.PIPE,
                                    stderr=subprocess.PIPE, text=True, timeout=20)
            output = result.stdout
        except Exception as e:
            print(f"Error executing lsusb: {e}")
            output = ""
        if any(m in output for m in markers):
            print("Output of lsusb:")
            print(output)
            return output
        if time.time() > deadline:
            print(f"UMS gadget not seen in lsusb within {timeout}s. Looked for "
                  f"{markers}. Last output:")
            print(output)
            return output
        time.sleep(0.5)


def _ums_device_from_sysfs():
    """Find the gadget's block device by asking the kernel what each disk is.

    Matching on identity matters here: the storage tests leave USB sticks
    plugged in, and picking one of those would mean flashing the wrong device.
    """
    for path in sorted(glob.glob("/sys/block/sd*")):
        try:
            with open(os.path.join(path, "device", "model")) as fh:
                model = fh.read().strip().lower()
            with open(os.path.join(path, "device", "vendor")) as fh:
                vendor = fh.read().strip().lower()
        except OSError:
            continue
        if any(h in model for h in UMS_SYSFS_HINTS) or vendor in UMS_SYSFS_VENDORS:
            return "/dev/" + os.path.basename(path)
    return ""


def _ums_device_from_hwinfo():
    command = "hwinfo --disk | grep 'Linux UMS disk 0' -A 7 | grep 'Device File' | awk -F ' ' '{print $3}'"
    try:
        result = subprocess.run(command, shell=True, check=True, text=True,
                                capture_output=True, timeout=120)
        return result.stdout.strip()
    except subprocess.CalledProcessError:
        return ""
    except subprocess.TimeoutExpired:
        return ""


def UMS_finder(timeout=UMS_READY_TIMEOUT):
    """Wait for the UMS block device and return its path.

    Two changes over the previous version. It polls, so it no longer depends on
    an earlier fixed sleep having guessed long enough - the device took 9.0s to
    appear when measured, against a 7s sleep, and the run only worked because
    other delays covered the gap. And it asks sysfs first, which names the
    device, falling back to the original hwinfo scan.
    """
    deadline = time.time() + timeout
    while True:
        device = _ums_device_from_sysfs()
        if device:
            return device
        if time.time() > deadline:
            break
        time.sleep(0.3)

    device = _ums_device_from_hwinfo()
    if device:
        return device
    return f"UMS device did not appear within {timeout} seconds"


def _run_flash(command, label):
    """Run a flashing command, stream its progress, and fail loudly if it fails."""
    display_command = " ".join(command)
    output_lines = [f"Starting flash process: {display_command}"]
    logger.console(output_lines[0])

    process = subprocess.Popen(
        command,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        start_new_session=True,
    )
    output_fd = process.stdout.fileno()
    os.set_blocking(output_fd, False)

    deadline = time.time() + FLASH_TIMEOUT
    stalled_at = time.time() + FLASH_SILENCE_TIMEOUT
    pending = ""

    def stop_process():
        if process.poll() is not None:
            return
        try:
            os.killpg(process.pid, signal.SIGTERM)
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            os.killpg(process.pid, signal.SIGKILL)
            process.wait(timeout=5)
        except ProcessLookupError:
            pass

    # Never call readline here. sudo's password prompt and bmaptool's progress
    # updates need not end in a newline; readline would block inside the read and
    # prevent both deadlines below from ever being checked.
    while True:
        ready, _, _ = select.select([output_fd], [], [], 1.0)
        now = time.time()
        if ready:
            try:
                chunk = os.read(output_fd, 65536)
            except BlockingIOError:
                chunk = None
            if chunk:
                text = chunk.decode("UTF-8", errors="replace")
                pending += text
                stalled_at = now + FLASH_SILENCE_TIMEOUT
                # bmaptool commonly redraws progress with carriage returns.
                records = re.split(r"[\r\n]+", pending)
                pending = records.pop()
                for record in records:
                    record = record.strip()
                    if record:
                        output_lines.append(record)
                        logger.console(record)
            elif chunk == b"":
                # End of output. Not conditional on the process having exited:
                # a child that closes stdout a moment before it exits would
                # otherwise leave this loop spinning, because select reports a
                # fd at EOF as ready every time and nothing here sleeps. The
                # loop would then burn a core until FLASH_SILENCE_TIMEOUT and
                # report "produced no output", blaming a flash that had in fact
                # just finished. process.wait() below is what establishes how
                # it exited.
                break
        elif process.poll() is not None:
            break

        if now > deadline:
            stop_process()
            raise FlashImageError(f"{label} exceeded {FLASH_TIMEOUT}s and was killed")
        if now > stalled_at:
            stop_process()
            raise FlashImageError(
                f"{label} produced no output for {FLASH_SILENCE_TIMEOUT}s and was killed"
            )

    if pending.strip():
        output_lines.append(pending.strip())
        logger.console(pending.strip())

    try:
        rc = process.wait(timeout=60)
    except subprocess.TimeoutExpired:
        stop_process()
        raise FlashImageError(f"{label} did not exit after closing its output")

    if rc != 0:
        tail = "\n".join(output_lines[-15:])
        raise FlashImageError(f"{label} failed with return code {rc}:\n{tail}")

    output_lines.append("Flash completed successfully")
    logger.console(output_lines[-1])
    return "\n".join(output_lines)


def flash_image_dd(image, device):
    """Flash image to device using dd, with real-time output logging."""
    # Kept as a shell pipeline because dd consumes bunzip2's output. sudo is
    # deliberately non-interactive so it can fail, but never prompt Jenkins.
    command = [
        "/bin/sh", "-c",
        f"bunzip2 -c -d {image} | sudo -n dd of={device} bs=1M oflag=dsync status=progress",
    ]
    return _run_flash(command, "dd flash")


def flash_image_bmaptool(imgmap, image, device):
    command = ["sudo", "-n", "bmaptool", "copy", "--bmap", imgmap, image, device]
    return _run_flash(command, "bmaptool flash")


class FlashImageLibrary:
    def __init__(self):
        self.serctrl = None

    def connect_serial(self, port="/dev/ttyS0"):
        self.serctrl = SerialCom(port)
        self.serctrl.ser.open()
        self.serctrl.ser.reset_input_buffer()
        self.serctrl.ser.reset_output_buffer()
        time.sleep(1)
        print("Com port is connected ...")

    def verify_flash_host_prerequisites(self):
        """Fail before touching the DUT if bmaptool or passwordless sudo is absent."""
        if shutil.which("bmaptool") is None:
            raise FlashImageError("bmaptool is not installed on the test host")
        if shutil.which("sudo") is None:
            raise FlashImageError("sudo is not installed on the test host")
        try:
            result = subprocess.run(
                ["sudo", "-n", "true"],
                stdin=subprocess.DEVNULL,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                timeout=10,
            )
        except subprocess.TimeoutExpired as error:
            raise FlashImageError("sudo preflight did not finish within 10s") from error
        if result.returncode:
            detail = result.stdout.strip() or "sudo returned a non-zero status"
            raise FlashImageError(
                "Passwordless sudo is required for flashing; "
                f"'sudo -n true' failed: {detail}"
            )

    def disconnect_serial(self):
        if self.serctrl and self.serctrl.ser.is_open:
            self.serctrl.ser.close()
        print("Com port is disconnected ...")

    def send_reboot_command(self):
        self.serctrl.cmdsend("reboot\n")
        time.sleep(1)

    def wait_for_boot_message(self, reboot_keyword="Normal Boot", timeout=60):
        return bootmsg_readuntil(self.serctrl, reboot_keyword, secs=0.1, timeout=timeout)

    def send_ums_command(self, timeout=UMS_READY_TIMEOUT):
        """Interrupt autoboot, enter U-Boot, and expose the eMMC over USB.

        Both waits here used to be fixed sleeps - 2s to reach the prompt and 7s
        for the gadget to enumerate. Each now waits for the thing it was really
        waiting for, so a slow boot no longer sends `ums 0 2` into a console
        that has not reached the prompt, and a fast one is not made to wait.
        """
        for _ in range(3):
            self.serctrl.cmdsenddly("\n", secs=0.3)
        # Deliberately unanchored: U-Boot keeps printing after the prompt, so
        # requiring it at the end of the buffer would miss a prompt that did
        # arrive.
        seen, at_prompt = self.serctrl.read_until_regexp(r"u-boot=>", timeout=20)
        if not at_prompt:
            # Say what the console actually showed - a bare "failed to enter
            # U-Boot" leaves no way to tell a missed keypress from a dead board.
            raise FlashImageError(
                "Did not reach the U-Boot prompt before sending ums. "
                f"Last console output: {seen[-300:]!r}"
            )
        print("Enter U-Boot mode")

        self.serctrl.cmdsend("ums 0 2\n")
        print("Send UMS command line")

        device = UMS_finder(timeout=timeout)
        if device.startswith("/dev/"):
            print(f"UMS device ready at {device}")
        else:
            print(f"Warning: {device}")

    def check_usb_device_connected(self, *expected_names):
        """Wait for the gadget to show up in lsusb, then return the output.

        Takes the names to look for so Common_Params.robot's @{NXP_DEV_NAME}
        stays the only place they are written down. Called with no arguments it
        falls back to the built-in list, which keeps the old call site working.
        """
        return check_usb_device(list(expected_names))

    def find_ums_device(self):
        return UMS_finder()

    def dd_flash_image_to_device(self, image, device):
        return flash_image_dd(image, device)

    def bmaptool_flash_image_to_device(self, imgmap, image, device):
        return flash_image_bmaptool(imgmap, image, device)

    def send_ums_break_key(self):
        return self.serctrl.ums_break_key()
