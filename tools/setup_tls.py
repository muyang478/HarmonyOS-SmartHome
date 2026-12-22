"""Generate an isolated development CA and issue a local server certificate."""
import ipaddress
from pathlib import Path
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]
ip = ipaddress.IPv4Address(sys.argv[1] if len(sys.argv) > 1 else "127.0.0.1")
certs = root / "gateway/v1_virtual/certs"
header = root / "hardware/common/certs.h"
resource = root / "software/SmartHome/entry/src/main/resources/rawfile/certs/ca.crt"
targets = [certs / name for name in ("server.key", "server.crt", "ca.crt")]
if any(p.exists() for p in targets + [header, resource]):
    sys.exit("Existing TLS files found. Back up and move them before running setup.")

with tempfile.TemporaryDirectory() as folder:
    def openssl(*args):
        subprocess.run(["openssl", *args], cwd=folder, check=True)

    openssl("req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "365",
            "-subj", "/CN=SmartHome Development CA", "-keyout", "ca.key",
            "-out", "ca.crt", "-addext", "basicConstraints=critical,CA:TRUE")
    openssl("req", "-newkey", "rsa:2048", "-nodes", "-subj", "/CN=mosquitto",
            "-keyout", "server.key", "-out", "server.csr")
    Path(folder, "ext").write_text(
        f"subjectAltName=DNS:mosquitto,DNS:localhost,IP:127.0.0.1,IP:{ip}\n"
        "extendedKeyUsage=serverAuth\n", encoding="ascii")
    openssl("x509", "-req", "-in", "server.csr", "-CA", "ca.crt", "-CAkey",
            "ca.key", "-CAcreateserial", "-days", "180", "-extfile", "ext",
            "-out", "server.crt")
    openssl("verify", "-CAfile", "ca.crt", "-verify_ip", str(ip), "server.crt")
    certs.mkdir(parents=True, exist_ok=True)
    for target in targets:
        with target.open("xb") as stream:
            stream.write(Path(folder, target.name).read_bytes())
        if target.suffix == ".key" and sys.platform != "win32":
            import os
            import shutil
            # Mosquitto runs as uid 1883. Grant read access via its group.
            if os.geteuid() == 0:
                shutil.chown(target, group=1883)
                target.chmod(0o640)
            else:
                target.chmod(0o600)
                print("For Docker on Linux, grant uid 1883 read access to server.key.")
    ca = (certs / "ca.crt").read_text(encoding="ascii")
    resource.parent.mkdir(parents=True, exist_ok=True)
    resource.write_text(ca, encoding="ascii")
    header.parent.mkdir(parents=True, exist_ok=True)
    header.write_text('#pragma once\n#include <stdint.h>\n'
                      'static const char* CA_CERT = R"PEM(' + ca + ')PEM";\n', encoding="ascii")
