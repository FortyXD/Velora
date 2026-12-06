#!/usr/bin/env python3
"""Run desktop tests with a private process tree, network, devices and runtime directory.

Build the native test binaries first. To run one test module inside the sandbox:
    python3 tests/run_isolated.py -m unittest discover -s tests -p test_agent_pages.py -v
"""
import os
from pathlib import Path
import subprocess
import sys


def sandbox_command(root, *, gpu):
    """Build the bubblewrap command shared by Python tests and explicit test executables."""
    command = [
        "bwrap", "--unshare-all", "--die-with-parent", "--new-session",
        "--ro-bind", "/", "/", "--tmpfs", "/run", "--tmpfs", "/tmp",
        "--proc", "/proc", "--dev", "/dev", "--clearenv",
        "--setenv", "PATH", "/usr/bin:/bin",
        "--setenv", "HOME", "/tmp/velora-test-home",
        "--perms", "0700", "--dir", "/tmp/velora-test-runtime",
        "--setenv", "XDG_RUNTIME_DIR", "/tmp/velora-test-runtime",
        "--setenv", "LANG", "C.UTF-8",
        "--setenv", "VELORA_TEST_PREBUILT", "1",
        "--chdir", str(root),
    ]
    # Test fixtures can reuse build artifacts. Desktop configuration stays read-only.
    for name in ("tools/target", "cache"):
        directory = root / name
        directory.mkdir(parents=True, exist_ok=True)
        command.extend(["--bind", str(directory), str(directory)])
    if gpu:
        for device in Path("/dev").glob("nvidia*"):
            if device.is_char_device():
                command.extend(["--dev-bind", str(device), str(device)])
    for name in ("VELORA_QML_SOURCE", "OLLAMA_MODELS", "VELORA_LIVE_MODEL", "XDG_CONFIG_HOME"):
        if os.environ.get(name):
            command.extend(["--setenv", name, os.environ[name]])
    return command


def main(arguments):
    """Consume launcher flags, passing all remaining arguments verbatim to the child."""
    gpu = arguments[:1] == ["--gpu"]
    if gpu:
        arguments = arguments[1:]
    program = arguments[1:] if arguments[:1] == ["--exec"] else ["/usr/bin/python3", *arguments]
    root = Path(__file__).resolve().parents[1]
    return subprocess.call([*sandbox_command(root, gpu=gpu), "--", *program])


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
