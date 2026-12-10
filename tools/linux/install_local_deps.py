#!/usr/bin/env python3
"""Install CPU simulation dependencies under .deps, without sudo or CUDA."""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tarfile

ROOT = Path(__file__).resolve().parents[3]
DEPS = ROOT / ".deps"
DOWNLOADS = DEPS / "downloads"


def download(url, path, expected=None):
    if not path.exists():
        partial = path.with_name(path.name + ".part")
        subprocess.run(["curl", "-fL", "--retry", "3", "--connect-timeout", "20",
                        "--max-time", "600", "-sS", "-o", str(partial), url], check=True)
        partial.replace(path)
    if expected:
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        if digest != expected:
            raise RuntimeError("SHA256 mismatch: " + str(path))


def main():
    DOWNLOADS.mkdir(parents=True, exist_ok=True)
    if shutil.disk_usage(DEPS).free < 2 * 1024**3:
        raise SystemExit("At least 2 GiB free space is needed for installation and compilation.")
    import apt
    cache = apt.Cache()
    name = "nlohmann-json3-dev"
    stamp = DEPS / "json-package.json"
    if not cache[name].is_installed and not stamp.exists():
        package = cache[name].candidate
        archive = DOWNLOADS / package.filename.rsplit("/", 1)[-1]
        print("Downloading", name, package.version, flush=True)
        download(package.uri, archive, package.record["SHA256"])
        subprocess.run(["dpkg-deb", "-x", str(archive), str(DEPS)], check=True)
        stamp.write_text(json.dumps({"version": package.version, "sha256": package.record["SHA256"]}) + "\n")
        archive.unlink()
    openvino = DEPS / "openvino"
    if not openvino.exists():
        archive = DOWNLOADS / "openvino-2024.6.tgz"
        url = ("https://storage.openvinotoolkit.org/repositories/openvino/packages/2024.6/linux/"
               "l_openvino_toolkit_ubuntu22_2024.6.0.17404.4c0f47d2335_x86_64.tgz")
        print("Downloading OpenVINO 2024.6", flush=True)
        download(url, archive)
        with tarfile.open(archive) as tar:
            top = tar.getmembers()[0].name.split("/")[0]
            tar.extractall(DEPS, filter="data")
        (DEPS / top).rename(openvino)
        archive.unlink()
    print("CPU dependencies ready:", DEPS, flush=True)


if __name__ == "__main__":
    main()
