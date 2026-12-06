import os
import socket
import time

import paramiko
from robot.api import logger


class ImageDownloadError(RuntimeError):
    """Raised when an image transfer cannot complete inside its budget."""


class ImageDownloadLibrary:
    ROBOT_LIBRARY_SCOPE = "SUITE"

    def download_file_over_sftp(
        self,
        host,
        username,
        password,
        remote_path,
        local_path,
        timeout=900,
        stall_timeout=90,
    ):
        """Download one file atomically, with bounded waits and live progress.

        SSHLibrary's ``Get File`` has no transfer timeout or progress callback.
        A lost SFTP connection can consequently make Robot wait forever, and a
        healthy multi-gigabyte transfer looks the same from the console.  This
        keyword puts both a total budget and an idle-I/O budget around the copy.
        """
        timeout = float(timeout)
        stall_timeout = float(stall_timeout)
        destination = os.path.abspath(str(local_path))
        partial = destination + ".part"
        os.makedirs(os.path.dirname(destination), exist_ok=True)

        started = time.monotonic()
        last_reported_at = 0.0
        last_percent = -1

        def progress(transferred, total):
            nonlocal last_reported_at, last_percent
            now = time.monotonic()
            if now - started > timeout:
                raise ImageDownloadError(
                    f"Download exceeded {timeout:g}s after {transferred} of {total} bytes"
                )
            percent = int(transferred * 100 / total) if total else 0
            if percent >= last_percent + 5 or now - last_reported_at >= 10:
                logger.console(
                    f"Downloading {os.path.basename(destination)}: "
                    f"{transferred / (1024 * 1024):.1f}/"
                    f"{total / (1024 * 1024):.1f} MiB ({percent}%)"
                )
                last_percent = percent
                last_reported_at = now

        client = paramiko.SSHClient()
        # Match SSHLibrary's existing behavior for this trusted internal host.
        client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
        try:
            client.connect(
                hostname=str(host),
                username=str(username),
                password=str(password),
                timeout=min(stall_timeout, 30),
                banner_timeout=min(stall_timeout, 30),
                auth_timeout=min(stall_timeout, 30),
                look_for_keys=False,
                allow_agent=False,
            )
            transport = client.get_transport()
            if transport is None or not transport.is_active():
                raise ImageDownloadError("SSH transport did not become active")
            transport.set_keepalive(15)

            with client.open_sftp() as sftp:
                # Paramiko otherwise permits an individual SFTP read to wait
                # forever. A SocketTimeout is converted into a concise Robot
                # failure below.
                sftp.get_channel().settimeout(stall_timeout)
                size = sftp.stat(str(remote_path)).st_size
                logger.console(
                    f"Downloading {os.path.basename(destination)} "
                    f"({size / (1024 * 1024):.1f} MiB)"
                )
                sftp.get(str(remote_path), partial, callback=progress)

            elapsed = time.monotonic() - started
            if elapsed > timeout:
                raise ImageDownloadError(
                    f"Download completed after its {timeout:g}s budget ({elapsed:.1f}s)"
                )
            actual_size = os.path.getsize(partial)
            if actual_size != size:
                raise ImageDownloadError(
                    f"Downloaded size mismatch: expected {size}, got {actual_size} bytes"
                )
            os.replace(partial, destination)
            logger.console(
                f"Downloaded {os.path.basename(destination)} in {elapsed:.1f}s"
            )
            return destination
        except socket.timeout as error:
            raise ImageDownloadError(
                f"SFTP transfer produced no network data for {stall_timeout:g}s"
            ) from error
        except ImageDownloadError:
            raise
        except Exception as error:
            raise ImageDownloadError(f"SFTP download failed: {error}") from error
        finally:
            client.close()
            if os.path.exists(partial):
                os.remove(partial)
