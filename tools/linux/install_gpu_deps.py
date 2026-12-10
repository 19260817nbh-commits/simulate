#!/usr/bin/env python3
"""Install CUDA 12.8 and TensorRT 10.9 locally, leaving the driver unchanged."""
import concurrent.futures
import gzip
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import threading

import install_local_deps

ROOT = Path(__file__).resolve().parents[3]
DEPS = ROOT / ".deps"
DOWNLOADS = DEPS / "downloads"
STAMPS = DEPS / ".gpu-installed"
NVIDIA = "https://developer.download.nvidia.cn/compute/cuda/repos/ubuntu2204/x86_64/"
EXTRACT_LOCK = threading.Lock()


def download(url, path, checksum=None):
    if not path.exists():
        partial = path.with_name(path.name + ".part")
        subprocess.run(["curl", "-fL", "-C", "-", "--retry", "3", "--retry-delay", "3",
                        "--connect-timeout", "20", "--max-time", "1800", "-sS",
                        "-o", str(partial), url], check=True)
        partial.replace(path)
    if checksum:
        digest = hashlib.sha256()
        with path.open("rb") as stream:
            for block in iter(lambda: stream.read(4 * 1024 * 1024), b""):
                digest.update(block)
        if digest.hexdigest() != checksum:
            raise RuntimeError("SHA256 mismatch: " + str(path))


def install(record):
    name = record["Package"]
    stamp = STAMPS / (name + ".json")
    if stamp.exists() and json.loads(stamp.read_text())["Version"] == record["Version"]:
        return
    filename = record["Filename"].removeprefix("./")
    archive = DOWNLOADS / filename
    print("Downloading", name, record["Version"], flush=True)
    download(NVIDIA + filename, archive, record["SHA256"])
    with EXTRACT_LOCK:
        print("Extracting", name, flush=True)
        subprocess.run(["dpkg-deb", "-x", str(archive), str(DEPS)], check=True)
        if name == "libnvinfer10":
            # This project builds native Linux engines, never Windows engines.
            for unused in (DEPS / "usr/lib/x86_64-linux-gnu").glob("libnvinfer_builder_resource_win.so.*"):
                unused.unlink()
        stamp.write_text(json.dumps(record, indent=2) + "\n")
        archive.unlink()


def main():
    install_local_deps.main()
    STAMPS.mkdir(parents=True, exist_ok=True)
    if not (STAMPS / "libnvinfer10.json").exists() and shutil.disk_usage(DEPS).free < 8 * 1024**3:
        raise SystemExit("At least 8 GiB free is needed for downloading and extracting TensorRT.")
    metadata = DOWNLOADS / "nvidia-Packages.gz"
    download(NVIDIA + "Packages.gz", metadata)
    records = []
    for paragraph in gzip.decompress(metadata.read_bytes()).decode().split("\n\n"):
        record = {}
        for line in paragraph.splitlines():
            if ": " in line and not line.startswith(" "):
                key, value = line.split(": ", 1)
                record[key] = value
        records.append(record)
    names = ["libnvinfer10", "libnvinfer-headers-dev", "libnvinfer-headers-plugin-dev",
             "libnvonnxparsers10", "libnvonnxparsers-dev", "cuda-nvcc-12-8",
             "cuda-nvvm-12-8", "cuda-crt-12-8", "cuda-cudart-12-8",
             "cuda-cudart-dev-12-8", "cuda-cccl-12-8", "cuda-driver-dev-12-8",
             "cuda-nvrtc-12-8"]
    selected = []
    for name in names:
        candidates = [r for r in records if r.get("Package") == name]
        if name.startswith("libnv"):
            candidates = [r for r in candidates if r["Version"] == "10.9.0.34-1+cuda12.8"]
        selected.append(candidates[-1])
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        list(pool.map(install, selected))
    lib = DEPS / "usr/lib/x86_64-linux-gnu"
    for name in ["nvinfer", "nvonnxparser"]:
        link = lib / ("lib" + name + ".so")
        if not link.exists():
            link.symlink_to("lib" + name + ".so.10")
    print("CUDA and TensorRT ready:", DEPS, flush=True)


if __name__ == "__main__":
    main()
