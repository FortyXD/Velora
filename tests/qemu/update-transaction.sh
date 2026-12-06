#!/usr/bin/env bash
# Run as the desktop user in the disposable Arch guest with passwordless sudo.
set -euo pipefail
[[ -f /var/lib/velora-qemu-ready && $(systemd-detect-virt --vm) =~ ^(kvm|qemu)$ ]]
worker=$(realpath -- "${1:?path to scripts/update_gui.py}")
scenario=${2:-storage}
[[ $scenario == storage || $scenario == logout || $scenario == reboot || $scenario == terminal ]]
work=$(mktemp -d /var/tmp/velora-transaction.XXXXXXXX)
unit=velora-qemu-update-${work##*.}
name=velora-qemu-transaction-${unit##*-}
name=${name,,}
mkdir -p "$work/pkg" "$work/state" "$work/db"

# The slow post-install hook belongs only to the disposable test package. Its
# second marker proves that pacman finished even if the desktop worker went away.
cat > "$work/pkg/.PKGINFO" <<EOF
pkgname = $name
pkgver = 1-1
pkgdesc = Disposable Velora transaction check
arch = any
size = 0
EOF
cat > "$work/pkg/.INSTALL" <<EOF
post_install() {
    touch '$work/entered'
    sleep 3
    echo 'Finishing the test package hook'
    sleep 1
    touch '$work/finished'
}
EOF
bsdtar -caf "$work/package.pkg.tar.zst" -C "$work/pkg" .PKGINFO .INSTALL
cat > "$work/velora" <<'SH'
#!/usr/bin/env bash
set -eu
cd -- "$(dirname -- "$0")"
sudo pacman --dbpath "$PWD/db" --logfile "$PWD/pacman.log" -U --noconfirm -- "$PWD/package.pkg.tar.zst" &
package_pid=$!
if [[ $SCENARIO == storage ]]; then
    while [[ ! -e entered ]]; do kill -0 "$package_pid" || exit 1; sleep 0.05; done
    # Simulate the user's state directory becoming unwritable mid-transaction.
    chmod 0500 state/velora
    echo "package transaction in progress"
fi
wait "$package_pid"
chmod 0700 state/velora
SH
chmod 0700 "$work/velora"
if [[ $scenario == terminal ]]; then
    cat > "$work/terminal.py" <<'PY'
import os
from pathlib import Path
import pty
import sys

work = Path(__file__).parent
pid, terminal = pty.fork()
if pid == 0:
    sys.path.insert(0, str(Path(sys.argv[1]).parent))
    from velora import run
    run(["sudo", "pacman", "--dbpath", work / "db", "--logfile", work / "pacman.log",
         "-U", "--", work / "package.pkg.tar.zst"], cwd=work)
    sys.exit(0)
output = b""
while True:
    try:
        block = os.read(terminal, 2048)
    except OSError:
        break
    if not block:
        break
    output += block
    if b"Proceed with installation?" in output:
        os.write(terminal, b"y\n")
        output = b""
os.waitpid(pid, 0)
PY
    systemd-run --user --quiet --collect --unit="$unit" /usr/bin/python3 "$work/terminal.py" "$worker"
else
    systemd-run --user --quiet --collect --unit="$unit" --setenv="XDG_STATE_HOME=$work/state" \
        --setenv="SCENARIO=$scenario" /usr/bin/python3 "$worker" --worker "$work/velora"
fi
for _ in {1..150}; do [[ -e $work/entered ]] && break; sleep 0.1; done
[[ -e $work/entered ]] || { journalctl --user -u "$unit" --no-pager; exit 1; }
if [[ $scenario == logout ]]; then sudo systemctl stop "user@$(id -u).service"; fi
if [[ $scenario == terminal ]]; then systemctl --user stop "$unit"; fi
if [[ $scenario == reboot ]]; then
    [[ ! -e /var/lib/pacman/db.lck ]]
    systemd-inhibit --list --no-pager | grep -F 'Installing system packages'
    # Same non-interactive request that the shell, wlogout and the hotkey make.
    if systemctl --check-inhibitors=yes reboot >"$work/reboot.log" 2>&1; then
        echo "Reboot accepted during package installation" >&2
        exit 1
    fi
    cat "$work/reboot.log"
    grep -Ei 'inhibit|Installing system packages' "$work/reboot.log"
fi
for _ in {1..100}; do [[ -e $work/finished ]] && break; sleep 0.1; done
journalctl --user -u "$unit" --no-pager
[[ -e $work/finished ]] || { echo "Package hook interrupted: $work" >&2; exit 1; }
for _ in {1..100}; do [[ ! -e $work/db/db.lck ]] && break; sleep 0.1; done
[[ ! -e $work/db/db.lck ]]
grep -Fq '[ALPM] transaction completed' "$work/pacman.log"
pacman --dbpath "$work/db" -Q "$name"
if [[ $scenario == storage ]]; then
    for _ in {1..100}; do systemctl --user is-active --quiet "$unit" || break; sleep 0.1; done
    python3 -c 'import json, sys; assert json.load(open(sys.argv[1]))["status"] == "succeeded"' "$work/state/velora/gui-update.json"
    if [[ $(systemd-run --help) == *--verbose* ]]; then
        grep -Fq 'Finishing the test package hook' "$work/state/velora/gui-update.log"
    fi
fi
echo "$scenario: completed package transaction"
