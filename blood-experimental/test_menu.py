"""Test menu integration in isolated temporary directories (never /opt)."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
ORIGINAL = HERE.parent / "kraker_panel_v33" / "menu.sh"


def run(*args, input_text=None):
    return subprocess.run(args, input=input_text, text=True,
                          capture_output=True, timeout=60)


def good(result):
    assert result.returncode == 0, (result.stdout, result.stderr)
    return result.stdout


def main():
    with tempfile.TemporaryDirectory(prefix="kraker-menu-test-") as d:
        root = Path(d)
        source = root / "source"
        source.mkdir()
        target = root / "panel"
        (target / "lib").mkdir(parents=True)
        (target / "modules").mkdir()
        original = ORIGINAL.read_bytes()
        (target / "menu.sh").write_bytes(original)
        # Only for this isolated test: redirect the target/lock and remove root
        # check. Production script has fixed locations and requires root.
        script = (HERE / "install-menu.sh").read_text()
        script = script.replace("target=/opt/kraker", f"target={target}")
        script = script.replace("lock=/etc/kraker/install.lock", f"lock={root}/install.lock")
        script = script.replace("(( EUID == 0 )) || die", "true || die")
        (source / "install-menu.sh").write_text(script)
        for name in ("menu-blood.sh", "kraker-blood"):
            shutil.copy2(HERE / name, source / name)
        (target / "lib" / "common.sh").write_text("""
check_root() { :; }
ensure_dirs() { :; }
get_ip() { echo 127.0.0.1; }
get_os() { echo Test; }
msg_header() { echo "$*"; }
pause_enter() { read -r _; }
err() { echo "$*"; }
warn() { echo "$*"; }
info() { echo "$*"; }
""")
        installer = str(source / "install-menu.sh")
        good(run("bash", installer, "--check"))
        assert (target / "menu.sh").read_bytes() == original
        good(run("bash", installer))
        assert (target / ".menu-before-blood.sh").read_bytes() == original
        assert (target / "menu.sh").read_bytes() == (HERE / "menu-blood.sh").read_bytes()
        good(run("bash", installer))  # repeated install
        menu = str(target / "menu.sh")
        out = good(run("bash", menu, "blood", "status"))
        assert "Congestion TCP:" in out
        # Simulate the native binary's output to test the interactive path
        # without binding any sockets or talking to actual services.
        mock = target / "kraker-blood"
        mock.write_text("#!/bin/sh\ncase \"$1\" in status) echo 'Congestion TCP: bbr';; probe) echo 'TCP 7100: OK 5/5'; exit 1;; esac\n")
        os.chmod(mock, 0o755)
        out = good(run("bash", menu, input_text="19\n\nq\n"))
        assert "Diagnóstico Blood (nativo)" in out
        assert "TCP 7100: OK 5/5" in out
        assert "Hay fallos" in out
        good(run("bash", installer, "--revert"))
        assert (target / "menu.sh").read_bytes() == original
        (target / "menu.sh").write_bytes(b"custom menu")
        assert run("bash", installer).returncode != 0
        assert (target / "menu.sh").read_bytes() == b"custom menu"
    print("OK: check, instalación aislada, repetición, CLI, opción 19, fallo controlado, reversión y rechazo de menú personalizado.")


if __name__ == "__main__":
    main()
