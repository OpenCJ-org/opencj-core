"""Install and start the Docker prerequisites for interactive development setup."""

import getpass
import json
import os
from pathlib import Path
import platform
import shlex
import shutil
import subprocess
import sys
import time

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "setup"))
from assets import download_archive
from assets import sha256_file

START_TIMEOUT_SECONDS = 180


def require_terminal():
    if not sys.stdin.isatty():
        raise ValueError("Dependency installation needs an interactive terminal; rerun setup there.")


def windows_docker_paths():
    return [
        Path(os.environ.get("LOCALAPPDATA", "")) / "Programs/DockerDesktop",
        Path(os.environ.get("ProgramFiles", "C:/Program Files")) / "Docker/Docker",
    ]


def add_windows_docker_to_path():
    for directory in windows_docker_paths():
        binaries = directory / "resources/bin"
        if (binaries / "docker.exe").is_file():
            os.environ["PATH"] = str(binaries) + os.pathsep + os.environ.get("PATH", "")
            return directory
    return None


def docker_ready():
    if not shutil.which("docker"):
        return False
    try:
        result = subprocess.run(
            ["docker", "info", "--format", "{{.OSType}}"], capture_output=True, text=True, timeout=30
        )
    except subprocess.TimeoutExpired:
        return False
    if result.returncode == 0 and result.stdout.strip() != "linux":
        raise ValueError("Select Linux containers in Docker Desktop, then rerun setup.")
    return result.returncode == 0


def wait_for_docker():
    deadline = time.monotonic() + START_TIMEOUT_SECONDS
    while time.monotonic() < deadline:
        if docker_ready():
            return
        time.sleep(2)
    raise RuntimeError("Docker did not become ready. Finish its startup prompts, then rerun setup.")


def install_windows_docker(cache):
    """Use the published installer checksum and preserve the user's reboot decision."""
    require_terminal()
    if platform.machine().lower() not in ("amd64", "x86_64"):
        raise ValueError("Automatic Docker Desktop installation requires x86_64 Windows.")
    wsl = subprocess.run(["wsl.exe", "--version"], capture_output=True, timeout=30)
    if wsl.returncode:
        # Only this fixed prerequisite command is elevated; never run the Python setup as admin.
        powershell = (
            "$process = Start-Process wsl.exe -Verb RunAs -WindowStyle Hidden -Wait "
            "-PassThru -ArgumentList '--install','--no-distribution'; exit $process.ExitCode"
        )
        result = subprocess.run(["powershell.exe", "-NoProfile", "-Command", powershell])
        if result.returncode not in (0, 3010):
            raise RuntimeError("WSL installation was not completed.")
        raise RuntimeError("WSL was installed. Restart Windows, then rerun the same setup command.")

    update = subprocess.run(["wsl.exe", "--update"])
    if update.returncode:
        raise RuntimeError("WSL update was not completed. Finish it and rerun setup.")
    dependencies = json.loads((HERE.parent / "setup/development-sources.json").read_text())
    dependency = dependencies["docker-desktop"]
    cache.mkdir(parents=True, exist_ok=True)
    installer = cache / "Docker Desktop Installer.exe"
    if not installer.exists() or sha256_file(installer) != dependency["sha256"]:
        partial = cache / "Docker Desktop Installer.partial"
        partial.unlink(missing_ok=True)
        download_archive(dependency["url"], partial, dependency["sha256"])
        os.replace(partial, installer)
    print("Installing Docker Desktop with its WSL 2 backend. Complete its installer prompts.")
    result = subprocess.run([str(installer), "install", "--user", "--backend=wsl-2"])
    if result.returncode == 3010:
        raise RuntimeError("Docker installation needs a Windows restart. Rerun setup afterward.")
    if result.returncode:
        raise RuntimeError("Docker Desktop installation was not completed.")


def start_windows_docker():
    desktop = add_windows_docker_to_path()
    if desktop is None:
        raise RuntimeError("Docker Desktop was not found after installation.")
    subprocess.Popen(
        [str(desktop / "Docker Desktop.exe")],
        creationflags=subprocess.CREATE_NO_WINDOW,
    )
    print("Complete Docker Desktop's first-launch agreement/startup prompts, then return here.")
    input("Press Enter when Docker Desktop is ready: ")
    wait_for_docker()


def install_linux_docker():
    """Install only Docker; grant the invoking account access and resume in the new group."""
    require_terminal()
    distribution = platform.freedesktop_os_release()
    if distribution.get("ID") != "ubuntu" or distribution.get("VERSION_ID") != "24.04":
        raise ValueError("Automatic installation supports Ubuntu 24.04; other Linux hosts need Docker installed.")
    privilege = [] if os.geteuid() == 0 else ["sudo"]
    subprocess.run([*privilege, "bash", str(HERE / "install-development-docker.sh")], check=True)
    if docker_ready():
        return
    username = getpass.getuser()
    print("Granting this account Docker access so development commands do not need sudo.")
    subprocess.run([*privilege, "usermod", "-aG", "docker", username], check=True)
    # Group changes do not affect this process. Re-enter setup with the updated group now.
    command = shlex.join([sys.executable, *sys.argv])
    result = subprocess.run(["sg", "docker", "-c", command])
    raise SystemExit(result.returncode)


def ensure_docker(cache):
    if sys.platform == "win32":
        add_windows_docker_to_path()
    if docker_ready():
        return
    if sys.platform == "win32":
        if add_windows_docker_to_path() is None:
            install_windows_docker(cache)
        require_terminal()
        start_windows_docker()
    elif sys.platform == "linux":
        install_linux_docker()
    else:
        raise ValueError("Development setup supports Windows and Linux.")
