"""Scan the index or a release snapshot without printing matched values."""
import argparse
from pathlib import Path, PurePosixPath
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
BLOCKED = {
    ".git", ".idea", ".hvigor", ".preview", "node_modules", "oh_modules",
    "build", "data", "certs", "log", "certs.h", "local.properties",
    "secret.md", "secrets.json", "natapp", "registry.json", "devicekeys.json",
    "devicecache.json", "deleteddevices.json", "credentials.json", ".npmrc",
}
PRIVATE_SUFFIX = re.compile(
    r"\.(key|pem|p12|pfx|cer|crt|csr|jks|p7b|der|keystore|log|hap|har|zip|bak|tmp|hex|bin|exe|local\.json5)$", re.I)
RULES = {
    "private key": r"-----BEGIN (?:[A-Z0-9 ]+ )?PRIVATE KEY-----",
    "signing material": r"""["']?(?:storePassword|keyPassword|keyAlias|certpath|storeFile)["']?\s*:\s*["'][^"']+""",
    "local profile": r"(?i)(?:[a-z]:[\\/]+users[\\/]+|/(?:users|home)/)[^\\/\s]+[\\/]",
    "access token": r"\b(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{40,}|AKIA[A-Z0-9]{16})\b",
    "deployment endpoint": r"(?i)\b[\w-]+\.(?:natappfree\.cc|natapp[0-9]*\.cc)|\b[a-z0-9]{8,}\.st\d+\.iotda-",
    "deployment identifier": r"""(?i)["'][0-9a-f]{24}(?:_[^"']*)?["']""",
    "embedded credential": r"""(?im)(?:^|[\s"'-.])(?:IAM_PASSWORD|IAM_USERNAME|IAM_DOMAIN_NAME|IAM_PROJECT_ID|IOTDA_GW_SECRET|IOTDA_PROJECT_ID|IOTDA_GW_DEVICE_ID|NATAPP_AUTHTOKEN|RELAY_TOKEN|AES_KEY_HEX|WIFI_PASSWORD|WIFI_SSID|MQTT_PASSWORD)["']?\s*[:=]\s*(?:["'](?!\$\{)[^"'\r\n]+["']|(?-i:[a-zA-Z0-9_./+!@-]+)\s*$)""",
}


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT)


def index_files():
    if git("rev-parse", "--show-prefix").strip():
        raise SystemExit("Run only in the standalone public repository.")
    blobs = []
    for entry in git("ls-files", "-s", "-z").split(b"\0"):
        if not entry:
            continue
        meta, name = entry.split(b"\t", 1)
        mode, oid, stage = meta.split()
        if mode not in (b"100644", b"100755") or stage != b"0":
            raise SystemExit("Only regular, resolved files are allowed.")
        blobs.append((name.decode(), oid))
    raw = subprocess.check_output(["git", "cat-file", "--batch"], cwd=ROOT,
                                  input=b"".join(oid + b"\n" for _, oid in blobs))
    offset = 0
    for name, oid in blobs:
        end = raw.index(b"\n", offset)
        actual, kind, size = raw[offset:end].split()
        if actual != oid or kind != b"blob":
            raise SystemExit("Unexpected Git object")
        offset = end + 1
        yield name, raw[offset:offset + int(size)]
        offset += int(size) + 1


def release_files():
    manifest = ROOT / "tools/release-files.txt"
    for name in manifest.read_text(encoding="utf8").splitlines():
        path = ROOT / name
        if not path.resolve().is_relative_to(ROOT) or path.resolve() != path.absolute() or not path.is_file():
            raise SystemExit("Missing or unsafe manifest entry: " + name)
        yield name, path.read_bytes()


def issues(name, data):
    path = PurePosixPath(name)
    parts = [item.lower() for item in path.parts]
    if (path.is_absolute() or ".." in parts or "\\" in name or ":" in name
            or set(parts) & BLOCKED or PRIVATE_SUFFIX.search(name)
            or any(p.startswith(".env") and p != ".env.example" for p in parts)):
        yield "private or generated path"
        return
    if name.endswith(".png"):
        if not data.startswith(b"\x89PNG\r\n\x1a\n") or any(
                chunk in data for chunk in (b"eXIf", b"iTXt", b"tEXt", b"zTXt")):
            yield "inspect image metadata"
        return
    try:
        text = data.decode("utf-8-sig")
    except UnicodeDecodeError:
        yield "unreviewed binary"
        return
    if "\0" in text:
        yield "unexpected binary"
    for label, pattern in RULES.items():
        match = re.search(pattern, text)
        if match:
            yield f"{label} at line {text.count(chr(10), 0, match.start()) + 1}"
    if name == "software/SmartHome/build-profile.json5":
        if not re.search(r'"signingConfigs"\s*:\s*\[\s*\]', text) or re.search(r'"signingConfig"\s*:', text):
            yield "remove signing configuration"
    if name.endswith(".ino") and ("setInsecure(" in text or "return aesKey;" in text):
        yield "insecure firmware fallback"
    if name.endswith(".js") and ("rejectUnauthorized: false" in text or "iot-dev-test-key-" in text):
        yield "insecure gateway fallback"
    if name.endswith(".ino") and re.search(r"Serial\.\w+\([^;]*(?:value\.c_str|ssid|token|aesKeyBase64|password\.c_str)", text, re.I):
        yield "sensitive serial output"


def checked(items):
    files = {}
    failures = 0
    for name, data in items:
        if name in files:
            raise SystemExit("Duplicate release entry")
        files[name] = data
        for issue in issues(name, data):
            failures += 1
            print(f"{name}: {issue}", file=sys.stderr)
    if not files or failures:
        raise SystemExit("Public release checks failed.")
    print(f"Checked {len(files)} files.")
    return files


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--staged", action="store_true", help="scan all blobs in the Git index")
    args = parser.parse_args()
    checked(index_files() if args.staged else release_files())
