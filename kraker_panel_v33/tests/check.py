#!/usr/bin/env python3
"""Validación estática: no importa módulos ni inicia servicios."""
import ast
import pathlib
import subprocess
import sys

root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1])
required = ["install.sh", "menu.sh", "lib/common.sh", "lib/gateway.py", "lib/udpgw_check.py",
            "README.md", "AUDITORIA.md", "tests/check.py"] + [
    "modules/" + name + ".sh" for name in
    "antimulti badvpn diagnose gaming dropbear installdist net_tune ports quickstart security services ssl torrentblock uninstall users watchdog".split()
]
for name in required:
    p = root / name
    assert p.is_file() and not p.is_symlink(), f"Ausente o enlace: {name}"
for p in sorted(root.rglob("*.sh")):
    subprocess.run(["bash", "-n", str(p)], check=True)
    print("BASH OK", p.relative_to(root))
for p in sorted(root.rglob("*.py")):
    compile(p.read_text(), str(p), "exec", ast.PyCF_ONLY_AST)
    compile(p.read_text(), str(p), "exec")
    print("PYTHON OK", p.relative_to(root))
checks = {
    "install.sh": ["--panel-only", "kraker-backup", "--check"],
    "modules/badvpn.sh": ["127.0.0.1:7100", "DynamicUser=yes"],
    "modules/users.sh": ["managed()", "flock -n", 'printf \'%s|-|'],
    "modules/dropbear.sh": ['unit_port dropbear', 'DROPBEAR_EXTRA_ARGS="-w'],
    "modules/ssl.sh": ["sslVersionMin = TLSv1.2"],
    "lib/gateway.py": ["TLSv1_2", "asyncio.wait_for"],
    "modules/installdist.sh": ["sha256sum"],
}
for path, patterns in checks.items():
    content = (root / path).read_text()
    for pattern in patterns:
        assert pattern in content, f"Control estático ausente: {path}: {pattern}"
# Comprobaciones negativas específicas de regresiones; no sustituyen la auditoría.
for path, patterns in {
    "modules/badvpn.sh": ["--listen-addr 0.0.0.0:"],
    "modules/antimulti.sh": ["pkill ", "kill -"],
    "modules/ssl.sh": ["pkill ", 'kill "$pid"'],
    "modules/dropbear.sh": ["systemctl stop apache2", 'kill "$pid"'],
    "install.sh": ["curl -fsSL", "crontab -"],
    "modules/installdist.sh": ["systemctl stop nginx", "bash <(curl"],
}.items():
    for pattern in patterns:
        assert pattern not in (root / path).read_text(), f"Regresión: {path}: {pattern}"
print("OK: inventario, sintaxis y controles estáticos específicos.")
