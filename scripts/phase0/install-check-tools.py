#!/usr/bin/env python3
"""Download pinned official validation binaries; verify each release checksum."""

import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import io
from pathlib import Path, PurePosixPath
import platform
import subprocess
import tarfile
import zipfile


def install(spec, destination):
    repo, version, asset, checksum, binary = spec
    base = f"https://github.com/{repo}/releases/download/{version}/"

    def fetch(name):
        return subprocess.run(
            ["curl", "-q", "--fail", "--silent", "--show-error", "--location",
             "--max-time", "120", base + name], check=True, capture_output=True,
        ).stdout

    archive = fetch(asset)
    checksums = fetch(checksum).decode().splitlines()
    digest = hashlib.sha256(archive).hexdigest()
    if not any(line.split() == [digest, asset] or line.split() == [digest, "*" + asset]
               for line in checksums):
        raise ValueError(f"checksum mismatch: {asset}")
    if asset.endswith(".zip"):
        with zipfile.ZipFile(io.BytesIO(archive)) as zipped:
            content = zipped.read(binary)
    else:
        with tarfile.open(fileobj=io.BytesIO(archive)) as tar:
            member = next(item for item in tar.getmembers()
                          if item.isfile() and PurePosixPath(item.name).name == binary)
            content = tar.extractfile(member).read()
    # Extract only the named executable, never paths from the archive.
    path = destination / binary
    path.write_bytes(content)
    path.chmod(0o755)
    return f"{binary} {version} sha256:{digest}"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--directory", type=Path, required=True)
    args = parser.parse_args()
    system = platform.system().lower()
    machine = platform.machine().lower()
    if system not in ("linux", "darwin") or machine not in ("x86_64", "amd64", "arm64", "aarch64"):
        parser.error("supported platforms: Linux/macOS, amd64/arm64")
    arch = "arm64" if machine in ("arm64", "aarch64") else "amd64"
    leaks_arch = "arm64" if arch == "arm64" else "x64"
    specs = [
        ("terraform-linters/tflint", "v0.60.0", f"tflint_{system}_{arch}.zip", "checksums.txt", "tflint"),
        ("kubernetes-sigs/kustomize", "kustomize/v5.7.1",
         f"kustomize_v5.7.1_{system}_{arch}.tar.gz", "checksums.txt", "kustomize"),
        ("yannh/kubeconform", "v0.7.0", f"kubeconform-{system}-{arch}.tar.gz", "CHECKSUMS", "kubeconform"),
        ("gitleaks/gitleaks", "v8.24.3", f"gitleaks_8.24.3_{system}_{leaks_arch}.tar.gz",
         "gitleaks_8.24.3_checksums.txt", "gitleaks"),
    ]
    args.directory.mkdir(parents=True, exist_ok=True)
    with ThreadPoolExecutor(max_workers=4) as pool:
        for result in pool.map(lambda spec: install(spec, args.directory), specs):
            print(result, flush=True)


if __name__ == "__main__":
    main()
