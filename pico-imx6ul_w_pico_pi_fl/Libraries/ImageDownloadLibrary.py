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

    def resolve_remote_image_files(
        self,
        host,
        username,
        password,
        builds_dir,
        build_id,
        platform_dir,
        connect_timeout=30,
    ):
        """Find this platform's ``.bmap`` and ``.wic.bz2`` on the build server.

        The search runs over SFTP on the build server itself, so the image is
        located from what really exists there instead of trusting a Jenkins
        artifact URL. ``builds_dir`` is the job's builds folder (e.g.
        ``jenkins_home/jobs/yocto-scarthgap_6.6.y-nightly/builds``) and
        ``platform_dir`` the per-board archive folder (e.g.
        ``build-edm-g-imx8mp-wb-hdmi``). The whole tree under
        ``archive/<platform_dir>`` is walked, so the extra ``<machine>/``
        level some branches add does not matter.

        ``build_id`` is a build number or ``latest``. A requested number is
        tried first; when that build has been rotated off the server (or
        holds no image for this board), the newest build of the same job
        that does is used, with a warning. Returns
        ``[bmap_path, image_path, resolved_build_id]``.
        """
        import stat as stat_mod

        client = paramiko.SSHClient()
        client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
        t = float(connect_timeout)
        try:
            client.connect(
                hostname=str(host), username=str(username), password=str(password),
                timeout=t, banner_timeout=t, auth_timeout=t,
                look_for_keys=False, allow_agent=False,
            )
            with client.open_sftp() as sftp:
                sftp.get_channel().settimeout(90)
                builds_dir = str(builds_dir).rstrip("/")
                try:
                    numbers = sorted(
                        (int(n) for n in sftp.listdir(builds_dir) if n.isdigit()),
                        reverse=True,
                    )
                except IOError as error:
                    raise ImageDownloadError(
                        f"Build folder {builds_dir} not readable on {host}: {error}"
                    ) from error

                requested = str(build_id).strip()
                order = list(numbers)
                if requested.isdigit():
                    order = [int(requested)] + [n for n in numbers if n != int(requested)]
                elif requested.lower() != "latest":
                    raise ImageDownloadError(
                        f"Build ID must be a number or 'latest', got '{requested}'"
                    )

                def walk(path):
                    try:
                        entries = sftp.listdir_attr(path)
                    except IOError:
                        return
                    for e in entries:
                        full = f"{path}/{e.filename}"
                        if stat_mod.S_ISDIR(e.st_mode):
                            yield from walk(full)
                        elif stat_mod.S_ISREG(e.st_mode):
                            # Regular files only, like the former `find -type f`:
                            # the deploy folder also holds unversioned symlinks
                            # (<name>.rootfs.wic.bz2 -> <name>.rootfs-<stamp>.wic.bz2)
                            # that must not be picked over the real image.
                            yield full, e.st_mtime or 0

                tried = []
                for n in order:
                    root = f"{builds_dir}/{n}/archive/{platform_dir}"
                    files = dict(walk(root))
                    # An image counts only together with its own bmap
                    # (<name>.wic.bz2 + <name>.wic.bmap); with several such
                    # pairs the newest one is taken.
                    pairs = [
                        (files[f], f, f[: -len(".bz2")] + ".bmap")
                        for f in files
                        if f.endswith(".wic.bz2") and f[: -len(".bz2")] + ".bmap" in files
                    ]
                    if pairs:
                        _, image, bmap = max(pairs)
                        if len(pairs) > 1:
                            logger.info(
                                f"Build #{n} holds {len(pairs)} images for {platform_dir}; "
                                f"taking the newest: {image}"
                            )
                        if requested.isdigit() and n != int(requested):
                            logger.warn(
                                f"Image build #{requested} has no {platform_dir} image on "
                                f"{host} (rotated off or never built); using newest "
                                f"available build #{n} of the same job instead."
                            )
                        logger.console(f"Image resolved on build server: build #{n} -> {image}")
                        return [bmap, image, str(n)]
                    if files or (requested.isdigit() and n == int(requested)):
                        tried.append(f"#{n}: {len(files)} files, no .wic.bz2 with matching .wic.bmap")
                raise ImageDownloadError(
                    f"No build under {builds_dir} has a .wic.bz2 with its matching "
                    f".wic.bmap in archive/{platform_dir}. Checked: "
                    + ("; ".join(tried) if tried else "no numbered builds")
                )
        except ImageDownloadError:
            raise
        except Exception as error:
            raise ImageDownloadError(f"Image lookup on {host} failed: {error}") from error
        finally:
            client.close()
