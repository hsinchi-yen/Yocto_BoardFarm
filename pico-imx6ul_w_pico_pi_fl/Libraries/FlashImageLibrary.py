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

# Ceilings for the copy itself. 6.0 GiB over a USB 2.0 link takes ~219s, so this
# is roughly 4x headroom: long enough that a slow-but-working flash is never
# killed, short enough that a wedged one does not hang the suite forever.
FLASH_TIMEOUT = 1800

# bmaptool only draws its progress bar on a real terminal, so piped here it is
# silent for the whole copy - console silence alone is not proof of a stall.
# _run_flash also checks /sys/block/<dev>/stat directly for that reason; this
# timeout is what fires if BOTH signals go quiet. Generous enough to sit
# through the quiet stretch while the last writes are flushed to the eMMC.
FLASH_SILENCE_TIMEOUT = 420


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
        response = self.ser.read_until(self.waitstring).decode('UTF-8', errors='ignore')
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
            waiting = self.ser.in_waiting
            if waiting:
                buf += self.ser.read(waiting).decode('UTF-8', errors='ignore')
                if rx.search(buf):
                    return buf, True
            else:
                time.sleep(0.05)
        return buf, False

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


def _block_write_sectors(device):
    """Read the kernel's own write-sector counter for `device`, or None if it
    cannot be read (e.g. `device` is not a plain /dev/<name> block device).

    Field 7 of /sys/block/<name>/stat per Documentation/ABI/stable/sysfs-block.
    """
    name = os.path.basename(device)
    try:
        with open(f"/sys/block/{name}/stat", "r", encoding="ascii") as f:
            return int(f.read().split()[6])
    except (OSError, IndexError, ValueError):
        return None


def _run_flash(command, label, device=None):
    """Run a flashing command, stream its progress, and fail loudly if it fails.

    device, when given, is polled via /sys/block/<name>/stat as a second
    liveness signal alongside console output. bmaptool only draws its
    progress bar when stdout is a real terminal - piped here, it prints
    nothing until it exits, so a multi-minute silent-but-healthy transfer
    (observed: ~4 MB/s over this rig's USB link, ~9-10 min for a 2.2 GiB
    image) was being misread as a stall and killed. Real disk writes
    advancing is proof of life independent of whether the tool talks.
    """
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
    last_write_sectors = _block_write_sectors(device) if device else None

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

        if device:
            current = _block_write_sectors(device)
            if current is not None and current != last_write_sectors:
                last_write_sectors = current
                stalled_at = now + FLASH_SILENCE_TIMEOUT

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
    return _run_flash(command, "dd flash", device=device)


def flash_image_bmaptool(imgmap, image, device):
    command = ["sudo", "-n", "bmaptool", "copy", "--bmap", imgmap, image, device]
    return _run_flash(command, "bmaptool flash", device=device)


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
        waiting for, so a slow boot no longer sends `ums 0 mmc 0` into a console
        that has not reached the prompt, and a fast one is not made to wait.
        """
        for _ in range(3):
            self.serctrl.cmdsenddly("\n", secs=0.3)
        # Deliberately unanchored: U-Boot keeps printing after the prompt, so
        # requiring it at the end of the buffer would miss a prompt that did
        # arrive.
        seen, at_prompt = self.serctrl.read_until_regexp(r"=>", timeout=20)
        if not at_prompt:
            # Say what the console actually showed - a bare "failed to enter
            # U-Boot" leaves no way to tell a missed keypress from a dead board.
            raise FlashImageError(
                "Did not reach the U-Boot prompt before sending ums. "
                f"Last console output: {seen[-300:]!r}"
            )
        print("Enter U-Boot mode")

        # The eMMC is mmc device 0 on PICO-IMX6UL(L): U-Boot `mmc list` reads
        # "FSL_SDHC: 0 (eMMC)" and "FSL_SDHC: 1" (the Wi-Fi SDIO bus), with
        # mmcdev=0. There is no mmc 2 - the pico-imx7/edm-imx6 value this was
        # cloned with, which U-Boot rejected ("** Bad device specification mmc
        # 2 **"), so no gadget ever reached the host (checked 2026-10-01).
        # Explicit `mmc` devtype, as in the sibling i.MX6/i.MX7 repos.
        self.serctrl.cmdsend("ums 0 mmc 0\n")
        print("Send UMS command line")
        # Read U-Boot's own reply. `ums` blocks serving the gadget and never
        # returns to the prompt, so read a short window for the success line
        # ("UMS: LUN 0, dev 0, ...") or an error ("MMC device ... not found",
        # "Unknown command", usage text). Without this, a gadget that never
        # enumerates gave no way to tell a failed command on the DUT from a host
        # USB port that did not see it - the exact ambiguity behind the TS01
        # "never presented its eMMC as a USB mass storage gadget" failures.
        ums_reply, _ = self.serctrl.read_until_regexp(
            r"UMS:|MMC device|not found|Unknown command|error|Bad", timeout=6)
        print(f"U-Boot ums response: {ums_reply[-400:]!r}")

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
