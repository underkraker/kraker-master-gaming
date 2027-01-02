"""Exercise the PRO interface without touching actual services or /opt."""
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
ORIGINAL = HERE.parent / "kraker_panel_v33" / "menu.sh"


def run(*args, input_text=None, env=None):
    return subprocess.run(args, input=input_text, text=True,
                          capture_output=True, timeout=45, env=env)


def good(result):
    assert result.returncode == 0, (result.stdout[-2000:], result.stderr)
    return result.stdout


def main():
    with tempfile.TemporaryDirectory(prefix="kraker-pro-test-") as d:
        root = Path(d)
        source = root / "source"
        source.mkdir()
        target = root / "panel"
        (target / "lib").mkdir(parents=True)
        (target / "modules").mkdir()
        original = ORIGINAL.read_bytes()
        (target / "menu.sh").write_bytes(original)
        (target / "lib" / "common.sh").write_text("""
check_root() { :; }
ensure_dirs() { :; }
get_ip() { echo 127.0.0.1; }
get_os() { echo Ubuntu Test; }
clear() { :; }
pause_enter() { read -r _; }
err() { echo "$*"; }
warn() { echo "$*"; }
""")
        # Isolated installer: only redirect fixed paths and root guard for testing.
        script = (HERE / "install-pro.sh").read_text()
        script = script.replace("target=/opt/kraker", f"target={target}")
        script = script.replace("lock=/etc/kraker/install.lock", f"lock={root}/install.lock")
        script = script.replace("(( EUID == 0 )) || die", "true || die")
        (source / "install-pro.sh").write_text(script)
        for name in ("menu-pro.sh", "kraker-blood"):
            shutil.copy2(HERE / name, source / name)
        installer = str(source / "install-pro.sh")
        good(run("bash", installer, "--check"))
        assert (target / "menu.sh").read_bytes() == original
        good(run("bash", installer))
        assert (target / ".menu-before-blood.sh").read_bytes() == original
        expected = (HERE / "menu-pro.sh").read_bytes()
        assert (target / "menu.sh").read_bytes() == expected
        good(run("bash", installer))
        # Upgrade from the previous, known Blood menu.
        (target / "menu.sh").write_bytes((HERE / "menu-blood.sh").read_bytes())
        good(run("bash", installer))
        assert (target / "menu.sh").read_bytes() == expected
        assert "Congestion TCP:" in good(run("bash", str(target / "menu.sh"), "blood", "status"))
        # Stub every action, including systemctl and Blood, before menu navigation.
        trace = root / "trace"
        env = dict(os.environ, TRACE=str(trace), TERM="dumb", COLUMNS="80")
        fakebin = root / "bin"
        fakebin.mkdir()
        systemctl = fakebin / "systemctl"
        systemctl.write_text("#!/bin/sh\n[ \"$1\" = is-active ] && exit 0\nprintf 'systemctl %s\\n' \"$*\" >> \"$TRACE\"\n")
        systemctl.chmod(0o755)
        env["PATH"] = str(fakebin) + ":" + env["PATH"]
        for name in ("quickstart", "ssl", "badvpn", "dropbear", "ports", "services",
                     "users", "security", "antimulti", "torrentblock", "net_tune",
                     "gaming", "watchdog", "diagnose", "installdist", "uninstall"):
            f = target / "modules" / (name + ".sh")
            f.write_text(f"#!/bin/sh\nprintf '{name} %s\\n' \"$*\" >> \"$TRACE\"\n")
        native = target / "kraker-blood"
        native.write_text("#!/bin/sh\nprintf 'blood %s\\n' \"$*\" >> \"$TRACE\"\n")
        native.chmod(0o755)
        menu = str(target / "menu.sh")
        out = good(run("bash", menu, input_text="q\n", env=env))
        nums = re.findall(r"\[(\d{2})\]", out)
        assert nums == [f"{i:02}" for i in range(1, 20)] + ["00"], nums
        for width in ("40", "80"):
            out = good(run("bash", menu, input_text="q\n", env={**env, "COLUMNS": width}))
            assert re.findall(r"\[(\d{2})\]", out) == nums
            assert "Diagnóstico Blood" in out and "GAMING PRO" in out
        routes = {
            "01\n\nq\n": "quickstart ",
            "02\n02\ns\n\n00\nq\n": "ssl --auto-python --reconfigure",
            "03\n01\n\n00\nq\n": "badvpn --check",
            "04\ns\n\nq\n": "dropbear --yes",
            "05\n\nq\n": "ports ",
            "06\nq\n": "services ",
            "07\nq\n": "users ",
            "08\ns\n\nq\n": "security ",
            "09\n\nq\n": "antimulti ",
            "10\n\nq\n": "torrentblock ",
            "11\ns\n\nq\n": "net_tune ",
            "12\n\nq\n": "net_tune --status",
            "13\n\nq\n": "gaming ",
            "14\n02\n\n00\nq\n": "blood probe",
            "15\n01\n\n00\nq\n": "watchdog --status",
            "16\nq\n": "diagnose ",
            "17\ns\n\nq\n": "net_tune --revert",
            "18\n\nq\n": "installdist ",
            "19\n\nq\n": "uninstall ",
        }
        for keys, expected_action in routes.items():
            trace.write_text("")
            good(run("bash", menu, input_text=keys, env=env))
            assert trace.read_text().splitlines() == [expected_action], (keys, trace.read_text())
        trace.write_text("")
        good(run("bash", menu, input_text="04\nn\n17\nn\nq\n", env=env))
        assert trace.read_text() == ""
        good(run("bash", installer, "--revert"))
        assert (target / "menu.sh").read_bytes() == original
        (target / "menu.sh").write_bytes(b"custom")
        assert run("bash", installer).returncode != 0
        assert (target / "menu.sh").read_bytes() == b"custom"
    print("OK: 19 rutas, numeración, ancho 40/80, submenús, cancelación, instalación, actualización, reversión y rechazo de menú personalizado.")


if __name__ == "__main__":
    main()
