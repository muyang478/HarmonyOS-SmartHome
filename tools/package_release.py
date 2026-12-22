"""Package only reviewed files. Git mode reads the index, never unstaged files."""
import argparse
import hashlib
import os
from pathlib import Path
import tempfile
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED
from check_secrets import ROOT, checked, index_files, release_files


def build(staged, output):
    files = checked(index_files() if staged else release_files())
    manifest = files["tools/release-files.txt"].decode("utf8").splitlines()
    if sorted(files) != sorted(manifest):
        raise SystemExit("Review git ls-files and update tools/release-files.txt first.")
    if not {"LICENSE", "README.md", "tools/check_secrets.py", ".gitignore"} <= files.keys():
        raise SystemExit("Incomplete publication manifest")
    if output.suffix.lower() != ".zip" or output.is_symlink():
        raise SystemExit("Expected a ZIP output path")
    prefix = "SmartHome-public/"
    with tempfile.TemporaryDirectory(dir=output.parent) as temp:
        archive = Path(temp) / "release.zip"
        with ZipFile(archive, "w") as z:
            for name, data in sorted(files.items()):
                entry = ZipInfo(prefix + name)
                entry.external_attr = (0o100755 if name == ".githooks/pre-commit" else 0o100644) << 16
                z.writestr(entry, data, compress_type=ZIP_DEFLATED)
        with ZipFile(archive) as z:
            if z.testzip() or any(z.read(prefix + n) != b for n, b in files.items()):
                raise SystemExit("Archive verification failed")
        print("SHA256", hashlib.sha256(archive.read_bytes()).hexdigest())
        os.replace(archive, output)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--staged", action="store_true")
    parser.add_argument("--output", type=Path, default=ROOT.parent / "SmartHome-MIT.zip")
    args = parser.parse_args()
    build(args.staged, args.output.absolute())
