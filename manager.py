#!/usr/bin/env python3

import csv
import io
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
from contextlib import contextmanager
from pathlib import Path


IMAGE_NAME = "container-environment:1.2"
PROJECT_ROOT = Path(__file__).resolve().parent
DEV_HOME = "/root"
CODE_DIR = f"{DEV_HOME}/code"
VNC_DISPLAY = ":1"
VNC_PORT = "5901"
VNC_GEOMETRY = "2560x1440"
XAUTHORITY_FILE = f"{DEV_HOME}/.Xauthority"
VNC_PASSWORD_FILE = f"{DEV_HOME}/.config/tigervnc/passwd"
CONTAINER_NAME_PATTERN = re.compile(r"[a-zA-Z0-9][a-zA-Z0-9_.-]+")


def run_docker(*args, input_text=None, check=True, capture_output=False):
    return subprocess.run(
        ["docker", *args],
        input=input_text.encode("utf-8") if input_text is not None else None,
        text=input_text is None,
        check=check,
        capture_output=capture_output,
    )


@contextmanager
def secret_keystrokes():
    if not sys.stdin.isatty():
        raise EOFError

    if os.name == "nt":
        import msvcrt

        yield msvcrt.getwch
        return

    import termios
    import tty

    fd = sys.stdin.fileno()
    settings = termios.tcgetattr(fd)
    try:
        tty.setcbreak(fd)
        yield lambda: sys.stdin.read(1)
    finally:
        termios.tcsetattr(fd, termios.TCSADRAIN, settings)


def prompt_secret(prompt):
    characters = []
    escape = ""
    with secret_keystrokes() as read_key:
        print(prompt, end="", file=sys.stderr, flush=True)
        try:
            while True:
                key = read_key()
                if key == "\x03":
                    raise KeyboardInterrupt
                if key in {"", "\x04", "\x1a"}:
                    raise EOFError
                if key in {"\r", "\n"}:
                    return "".join(characters)
                if os.name == "nt" and key in {"\x00", "\xe0"}:
                    read_key()  # Windows sends an extra code for extended keys.
                    continue
                if key == "\x1b":
                    escape = key
                    continue
                if escape:
                    if escape == "\x1b" and key in {"[", "O"}:
                        escape += key
                    elif escape == "\x1b" or "@" <= key <= "~":
                        escape = ""
                    continue
                if key in {"\b", "\x7f"} and characters:
                    characters.pop()
                    print("\b \b", end="", file=sys.stderr, flush=True)
                elif key.isprintable():
                    characters.append(key)
                    print("*", end="", file=sys.stderr, flush=True)
        finally:
            print(file=sys.stderr)


def prompt_project_directory():
    while True:
        value = input("Mount host project directory [Enter to skip]: ").strip()
        if not value:
            return None

        try:
            directory = Path(value).expanduser().resolve()
            if not directory.name:
                print(f"Choose a project folder inside {directory}.", file=sys.stderr)
                continue
            if not directory.exists():
                print(f"Directory does not exist: {directory}")
                confirmation = input(
                    f"Create it and mount it to ~/code/{directory.name}? [y/N]: "
                ).strip().lower()
                if confirmation not in {"y", "yes"}:
                    continue
                directory.mkdir(parents=True, exist_ok=True)

            if directory.is_dir():
                return directory
            print(f"Not a directory: {directory}", file=sys.stderr)
        except (OSError, RuntimeError, ValueError) as error:
            print(f"Could not use directory {value}: {error}", file=sys.stderr)


def project_mount_options(directory):
    if directory is None:
        return []

    # Docker parses --mount as CSV, including paths containing commas or quotes.
    mount = io.StringIO()
    target = f"{CODE_DIR}/{directory.name}"
    csv.writer(mount).writerow(("type=bind", f"source={directory}", f"target={target}"))
    return ["--mount", mount.getvalue().rstrip("\r\n")]


def add_container():
    container_name = input("Container name: ").strip()
    if CONTAINER_NAME_PATTERN.fullmatch(container_name) is None:
        print(
            "Invalid container name. Use at least two characters, start with a letter "
            "or digit, and use only letters, digits, periods, underscores, or hyphens.",
            file=sys.stderr,
        )
        return 1

    names = run_docker("ps", "-a", "--format", "{{.Names}}", capture_output=True)
    if container_name in names.stdout.splitlines():
        print(f"Container {container_name} already exists. Choose a different name.", file=sys.stderr)
        return 1

    project_directory = prompt_project_directory()
    root_password = prompt_secret("Root/VNC password: ")
    if not root_password:
        print("Password cannot be empty.", file=sys.stderr)
        return 1
    if root_password != prompt_secret("Confirm password: "):
        print("Passwords do not match.", file=sys.stderr)
        return 1
    api_key = prompt_secret("API key [Enter to skip]: ").strip()

    if image_id() is None:
        print(f"Image {IMAGE_NAME} does not exist. Building it...")
        rebuild_image()

    container_id = run_docker(
        "create",
        "--name",
        container_name,
        *project_mount_options(project_directory),
        "--publish",
        f"127.0.0.1::{VNC_PORT}",
        IMAGE_NAME,
        "sleep",
        "infinity",
        capture_output=True,
    ).stdout.strip()

    initialized = False
    try:
        with container_session(container_id, container_name, needs_start=True):
            configure_root_password(container_id, root_password)
            configure_vnc_password(container_id, root_password)
            if api_key:
                configure_agents(container_id, api_key)
            start_vnc(container_id)
            initialized = True
            del root_password, api_key
            return open_shell(container_id, container_name)
    except BaseException:
        if not initialized:
            print(f"Removing incomplete container {container_name}...", file=sys.stderr)
            cleanup = run_docker("rm", "-f", container_id, check=False, capture_output=True)
            if cleanup.returncode != 0 and cleanup.stderr:
                print(cleanup.stderr.strip(), file=sys.stderr)
        raise


def configure_agents(container_id, api_key):
    export_line = f"export API_KEY={shlex.quote(api_key)}"
    script = (
        "umask 077\n"
        f"printf '%s\\n' {shlex.quote(export_line)} > \"$HOME/.llmoxy.env\"\n"
        'chmod 600 "$HOME/.llmoxy.env"\n'
        'templates=/usr/local/share/agent-config\n'
        'install -D -m 600 "$templates/codex/config.toml" "$HOME/.codex/config.toml"\n'
        'install -D -m 600 "$templates/opencode/opencode.json" "$HOME/.config/opencode/opencode.json"\n'
    )
    run_docker("exec", "-i", "--user", "root", container_id, "bash", "-es", input_text=script)
    print("Copied Codex config.")
    print("Copied OpenCode config.")


def configure_root_password(container_id, password):
    run_docker(
        "exec", "-i", "--user", "root", container_id, "chpasswd",
        input_text=f"root:{password}\n",
    )


def configure_vnc_password(container_id, password):
    run_docker(
        "exec", "-i", "--user", "root", container_id, "sh", "-ec",
        'file=$1; umask 077; mkdir -p "$(dirname "$file")"; '
        'temp=$(mktemp "${file}.XXXXXX"); trap \'rm -f "$temp"\' EXIT; '
        'tigervncpasswd -f > "$temp"; test -s "$temp"; mv -f "$temp" "$file"',
        "sh", VNC_PASSWORD_FILE, input_text=f"{password}\n",
    )


def detect_host_geometry():
    try:
        if sys.platform == "darwin":
            result = subprocess.run(
                ["system_profiler", "SPDisplaysDataType", "-json"],
                capture_output=True, text=True, check=False, timeout=5,
            )
            displays = [
                display
                for controller in json.loads(result.stdout).get("SPDisplaysDataType", [])
                for display in controller.get("spdisplays_ndrvs", [])
            ]
            displays.sort(key=lambda display: display.get("spdisplays_main") != "spdisplays_yes")
            resolutions = [
                display.get("spdisplays_ui_resolution") or display.get("spdisplays_resolution", "")
                for display in displays
            ]
        elif sys.platform.startswith("linux"):
            result = subprocess.run(
                ["xrandr", "--current"], capture_output=True, text=True, check=False, timeout=5,
            )
            resolutions = [line for line in result.stdout.splitlines() if "*" in line]
        elif os.name == "nt":
            command = (
                "Add-Type -AssemblyName System.Windows.Forms; "
                "$screen = [System.Windows.Forms.Screen]::PrimaryScreen; "
                "Write-Output ($screen.Bounds.Width.ToString() + 'x' + $screen.Bounds.Height.ToString())"
            )
            result = subprocess.run(
                ["powershell.exe", "-NoProfile", "-NonInteractive", "-Command", command],
                capture_output=True, text=True, check=False, timeout=5,
            )
            resolutions = [result.stdout]
        else:
            return VNC_GEOMETRY

        for resolution in resolutions:
            match = re.search(r"(\d{3,5})\s*x\s*(\d{3,5})", resolution)
            if match and int(match.group(1)) >= 640 and int(match.group(2)) >= 480:
                return f"{match.group(1)}x{match.group(2)}"
    except (OSError, subprocess.SubprocessError, json.JSONDecodeError):
        pass

    return VNC_GEOMETRY


def start_vnc(container_id):
    port = run_docker(
        "port", container_id, f"{VNC_PORT}/tcp", check=False, capture_output=True,
    )
    address = next((line for line in port.stdout.splitlines() if line.startswith("127.0.0.1:")), None)
    if address is None:
        return

    geometry = detect_host_geometry()
    run_docker(
        "exec", "--user", "root", container_id, "sh", "-ec",
        'file=$1; if [ ! -e "$file" ]; then install -m 600 /dev/null "$file"; fi',
        "sh", XAUTHORITY_FILE,
    )
    run_docker(
        "exec", "--user", "root", "--workdir", "/tmp", container_id,
        "tigervncserver", VNC_DISPLAY, "-useold",
        "-geometry", geometry,
        "-PasswordFile", VNC_PASSWORD_FILE,
        "-localhost", "no", "-SecurityTypes", "VncAuth", "-nolisten", "tcp",
        "--", "xfce",
        capture_output=True,
    )
    print(f"VNC ready at vnc://{address} (DISPLAY={VNC_DISPLAY}, geometry={geometry}).")


def rebuild_image():
    print(f"Building image {IMAGE_NAME}...")
    run_docker("build", "-t", IMAGE_NAME, str(PROJECT_ROOT))


def image_id():
    result = run_docker(
        "image",
        "ls",
        "--no-trunc",
        "--format",
        "{{.ID}}",
        IMAGE_NAME,
        capture_output=True,
    )
    return result.stdout.strip() or None


def containers_for_image(image):
    result = run_docker(
        "ps",
        "-a",
        "--filter",
        f"ancestor={image}",
        "--format",
        "{{.ID}}\t{{.Names}}",
        capture_output=True,
    )
    containers = []
    for line in result.stdout.splitlines():
        container_id, name = line.split("\t", 1)
        containers.append((container_id, name))
    return containers


def rebuild_image_option():
    confirmation = input(
        f"Rebuild image {IMAGE_NAME} now? This may replace the current image. [y/N]: "
    ).strip().lower()
    if confirmation not in {"y", "yes"}:
        print("Rebuild cancelled.")
        return 0

    old_image = image_id()
    old_containers = containers_for_image(old_image) if old_image else []

    if old_containers:
        print(f"Rebuilding {IMAGE_NAME} will delete these containers based on the old image:")
        for _, name in old_containers:
            print(f"  - {name}")
        confirmation = input("Continue and delete them after a successful rebuild? [y/N]: ").strip().lower()
        if confirmation not in {"y", "yes"}:
            print("Rebuild cancelled. Existing containers were not changed.")
            return 0

    rebuild_image()
    for container_id, name in old_containers:
        print(f"Removing old container {name}...")
        run_docker("rm", "-f", container_id)
    print(f"Image {IMAGE_NAME} built successfully.")
    return 0


def list_containers():
    result = run_docker(
        "ps",
        "-a",
        "--no-trunc",
        "--filter",
        f"ancestor={IMAGE_NAME}",
        "--format",
        "{{.ID}}\t{{.Names}}\t{{.Status}}",
        capture_output=True,
    )
    containers = []
    for line in result.stdout.splitlines():
        container_id, name, status = line.split("\t", 2)
        containers.append((container_id, name, status))
    return containers


@contextmanager
def container_session(container_id, container_name, *, needs_start):
    try:
        if needs_start:
            print(f"Starting container {container_name}...")
            run_docker("start", container_id, capture_output=True)
        yield
    finally:
        if needs_start:
            print(f"Stopping container {container_name}...")
            already_failing = sys.exc_info()[0] is not None
            result = run_docker("stop", container_id, check=False, capture_output=True)
            if result.returncode == 0:
                print(f"Container {container_name} stopped and preserved.")
            elif already_failing:
                print(f"Failed to stop {container_name}: {result.stderr.strip()}", file=sys.stderr)
            else:
                result.check_returncode()


def enter_container(container_id, container_name):
    status = run_docker(
        "inspect",
        "--format",
        "{{.State.Running}}",
        container_id,
        capture_output=True,
    ).stdout.strip()

    with container_session(container_id, container_name, needs_start=status != "true"):
        start_vnc(container_id)
        return open_shell(container_id, container_name)


def open_shell(container_id, container_name):
    print(f"Entering {container_name} as root.")
    return run_docker(
        "exec",
        "-it",
        "--user",
        "root",
        container_id,
        "bash",
        check=False,
    ).returncode


def choose_container(action):
    containers = list_containers()
    if not containers:
        print(f"No containers were found for image {IMAGE_NAME}.")
        return None

    print(f"Containers built from {IMAGE_NAME}:")
    for index, (_, name, status) in enumerate(containers, start=1):
        print(f"  {index}. {name} ({status})")
    selection = input(f"Container number to {action}: ").strip()
    if not selection.isascii() or not selection.isdecimal() or not 1 <= int(selection) <= len(containers):
        print("Invalid container selection.", file=sys.stderr)
        return None

    container_id, name, _ = containers[int(selection) - 1]
    return container_id, name


def delete_container(container_id, name):
    print(f"Deleting {name} will also stop it if running and erase files stored only in it.")
    if input(f"Type {name} to confirm deletion: ").strip() != name:
        print("Deletion cancelled.")
        return 0

    run_docker("rm", "-f", container_id, capture_output=True)
    print(f"Container {name} deleted.")
    return 0


def main():
    if shutil.which("docker") is None:
        print("Docker was not found in PATH.", file=sys.stderr)
        return 1
    try:
        run_docker("info", capture_output=True)
    except subprocess.CalledProcessError as error:
        print("Docker is not available. Start Docker Desktop or the Docker daemon.", file=sys.stderr)
        if error.stderr:
            print(error.stderr.strip(), file=sys.stderr)
        return 1

    print("1. Enter a container")
    print("2. Create a container")
    print("3. Delete a container")
    print("4. Rebuild image")
    print("5. Quit")
    choice = input("Select an option: ").strip()
    if choice == "1":
        selected = choose_container("enter")
        return enter_container(*selected) if selected else 1
    if choice == "2":
        return add_container()
    if choice == "3":
        selected = choose_container("delete")
        return delete_container(*selected) if selected else 1
    if choice == "4":
        return rebuild_image_option()
    if choice == "5":
        return 0
    print("Invalid option.", file=sys.stderr)
    return 1


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except KeyboardInterrupt:
        print("\nInterrupted.", file=sys.stderr)
        raise SystemExit(130)
    except EOFError:
        print("\nInput closed.", file=sys.stderr)
        raise SystemExit(1)
    except subprocess.CalledProcessError as error:
        print(f"Docker {error.cmd[1]} failed (exit {error.returncode}).", file=sys.stderr)
        if error.stderr:
            print(error.stderr.strip(), file=sys.stderr)
        raise SystemExit(1)
