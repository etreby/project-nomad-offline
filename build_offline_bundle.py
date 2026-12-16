#!/usr/bin/env python3
"""
Project NOMAD - Full Offline Installer Bundle Builder
Builds a self-contained, novice-friendly offline installer directory
ready to be placed on an external hard drive for Windows, macOS, and Linux.
"""

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
TEMPLATES_DIR = SCRIPT_DIR / "templates"
DEFAULT_ZIM_SRC = Path("/home/etreby/work/project-nomad/install/wikipedia_en_100_mini_2026-01.zim")

CORE_IMAGES = [
    "ghcr.io/crosstalk-solutions/project-nomad:latest",
    "ghcr.io/crosstalk-solutions/project-nomad-sidecar-updater:latest",
    "ghcr.io/crosstalk-solutions/project-nomad-disk-collector:latest",
    "amir20/dozzle:v10.0",
    "mysql:8.0",
    "redis:7-alpine",
]

ESSENTIAL_APP_IMAGES = [
    "ghcr.io/kiwix/kiwix-serve:3.8.1",
    "qdrant/qdrant:v1.16",
    "ollama/ollama:0.33.3",
    "ghcr.io/gchq/cyberchef:10.24.0",
    "dullage/flatnotes:v5.5.4",
    "learningequality/kolibri:0.19.4",
]

EXTRA_APP_IMAGES = [
    "ghcr.io/stirling-tools/s-pdf:2.13.1",
    "filebrowser/filebrowser:v2",
    "linuxserver/calibre-web:0.6.26-ls386",
    "ghcr.io/corentinth/it-tools:2024.10.22-7ca5933",
    "excalidraw/excalidraw:sha-4bfc5bb",
    "ghcr.io/meshtastic/web:2.7.1",
    "ghcr.io/axistem-dev/meshcore-web:v1.45.0",
    "ghcr.io/sysadminsmedia/homebox:0.26.2",
    "vaultwarden/server:1.36.0",
    "jellyfin/jellyfin:10.11.11",
    "ghcr.io/crosstalk-solutions/project-nomad-translate:0.1.2",
]

DOCKER_INSTALLERS = {
    "windows": [
        (
            "https://desktop.docker.com/win/main/amd64/Docker%20Desktop%20Installer.exe",
            "DockerDesktopInstaller.exe",
        )
    ],
    "macos": [
        ("https://desktop.docker.com/mac/main/arm64/Docker.dmg", "Docker-arm64.dmg"),
        ("https://desktop.docker.com/mac/main/amd64/Docker.dmg", "Docker-amd64.dmg"),
    ],
}

LINUX_DEB_BASE = "https://download.docker.com/linux/ubuntu/dists/noble/pool/stable"
LINUX_DEB_PREFIXES = [
    "containerd.io_",
    "docker-ce-cli_",
    "docker-ce_",
    "docker-buildx-plugin_",
    "docker-compose-plugin_",
]


def detect_container_cli() -> str | None:
    for tool in ("docker", "podman"):
        if shutil.which(tool):
            return tool
    return None


def safe_filename(image: str) -> str:
    return re.sub(r"[^a-zA-Z0-9._-]+", "_", image) + ".tar.gz"


def download_file(url: str, dest: Path, skip_existing: bool = True) -> None:
    dest.parent.mkdir(parents=True, exist_ok=True)
    if skip_existing and dest.exists() and dest.stat().st_size > 0:
        print(f"  [skip] {dest.name} already exists")
        return
    print(f"  [download] {url} -> {dest}")
    tmp = dest.with_suffix(dest.suffix + ".part")
    req = urllib.request.Request(url, headers={"User-Agent": "Project-NOMAD-Offline-Builder/1.0"})
    with urllib.request.urlopen(req, timeout=120) as resp, open(tmp, "wb") as f:
        shutil.copyfileobj(resp, f, length=1024 * 1024)
    tmp.replace(dest)


def download_linux_debs(arch: str, dest_dir: Path, skip_existing: bool = True) -> list[str]:
    pool_url = f"{LINUX_DEB_BASE}/{arch}/"
    print(f"  [fetch index] {pool_url}")
    req = urllib.request.Request(pool_url, headers={"User-Agent": "Project-NOMAD-Offline-Builder/1.0"})
    with urllib.request.urlopen(req, timeout=60) as resp:
        html = resp.read().decode("utf-8", errors="replace")

    hrefs = re.findall(r'href="([^"]+\.deb)"', html)
    downloaded = []
    for prefix in LINUX_DEB_PREFIXES:
        matches = sorted([h for h in hrefs if h.startswith(prefix)])
        if not matches:
            print(f"  [warn] No .deb found for prefix {prefix} ({arch})")
            continue
        latest = matches[-1]
        download_file(pool_url + latest, dest_dir / latest, skip_existing=skip_existing)
        downloaded.append(latest)
    return downloaded


def pull_and_save_image(cli: str, image: str, arch: str, dest: Path, skip_existing: bool = True) -> bool:
    dest.parent.mkdir(parents=True, exist_ok=True)
    if skip_existing and dest.exists() and dest.stat().st_size > 0:
        print(f"  [skip] {dest.name} ({arch}) already exists")
        return True

    print(f"  [pull {arch}] {image}")
    pull_cmd = [cli, "pull", "--platform", f"linux/{arch}", image]
    res = subprocess.run(pull_cmd, capture_output=True, text=True)
    if res.returncode != 0:
        print(f"  [warn] Failed to pull {image} ({arch}): {res.stderr.strip()}")
        return False

    tmp_tar = dest.with_suffix("")  # .tar
    if cli == "podman":
        save_cmd = [cli, "save", "--format", "docker-archive", "-o", str(tmp_tar), image]
    else:
        save_cmd = [cli, "save", "-o", str(tmp_tar), image]

    print(f"  [save] {dest.name}")
    res_save = subprocess.run(save_cmd, capture_output=True, text=True)
    if res_save.returncode != 0:
        print(f"  [warn] Failed to save {image} ({arch}): {res_save.stderr.strip()}")
        tmp_tar.unlink(missing_ok=True)
        return False

    gz_res = subprocess.run(["gzip", "-f", str(tmp_tar)], capture_output=True, text=True)
    if gz_res.returncode != 0:
        print(f"  [warn] gzip failed for {tmp_tar}: {gz_res.stderr.strip()}")
        return False
    return True


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while chunk := f.read(1024 * 1024):
            h.update(chunk)
    return h.hexdigest()


def copy_templates(output_dir: Path) -> None:
    print("[1/4] Copying novice installer scripts & guides...")
    for item in TEMPLATES_DIR.rglob("*"):
        rel = item.relative_to(TEMPLATES_DIR)
        target = output_dir / rel
        if item.is_dir():
            target.mkdir(parents=True, exist_ok=True)
        else:
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(item, target)
            if target.suffix in (".sh", ".command"):
                os.chmod(target, 0o755)


def copy_starter_content(output_dir: Path) -> None:
    print("[2/4] Copying starter offline content...")
    zim_dest = output_dir / "content" / "zim"
    zim_dest.mkdir(parents=True, exist_ok=True)
    if DEFAULT_ZIM_SRC.exists():
        shutil.copy2(DEFAULT_ZIM_SRC, zim_dest / DEFAULT_ZIM_SRC.name)
        print(f"  [copied] {DEFAULT_ZIM_SRC.name}")
    else:
        print(f"  [info] Starter ZIM not found at {DEFAULT_ZIM_SRC}; skipping.")


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Build a full cross-platform offline installer bundle for Project NOMAD."
    )
    parser.add_argument(
        "output_dir",
        type=Path,
        help="Destination directory (e.g., /media/user/MyExternalDrive/NOMAD-OFFLINE)",
    )
    parser.add_argument(
        "--profile",
        choices=["core", "essential", "full"],
        default="essential",
        help="core = management UI only; essential = +Kiwix/Ollama/Qdrant/Kolibri/CyberChef/FlatNotes (default); full = all 17 Supply Depot apps",
    )
    parser.add_argument(
        "--arch",
        default="amd64,arm64",
        help="Comma-separated container architectures to bundle (default: amd64,arm64)",
    )
    parser.add_argument(
        "--skip-installers",
        action="store_true",
        help="Skip downloading Docker Desktop / .deb offline installers",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Create directory layout, scripts, and manifest without downloading installers or images",
    )
    args = parser.parse_args()

    output_dir: Path = args.output_dir.resolve()
    arches = [a.strip() for a in args.arch.split(",") if a.strip()]

    app_images: list[str] = []
    if args.profile in ("essential", "full"):
        app_images.extend(ESSENTIAL_APP_IMAGES)
    if args.profile == "full":
        app_images.extend(EXTRA_APP_IMAGES)

    output_dir.mkdir(parents=True, exist_ok=True)
    copy_templates(output_dir)
    copy_starter_content(output_dir)

    manifest = {
        "project": "Project NOMAD",
        "website": "https://www.projectnomad.us",
        "built_at": datetime.now(timezone.utc).isoformat(),
        "profile": args.profile,
        "architectures": arches,
        "dry_run": args.dry_run,
        "installers": {},
        "images": {},
    }

    if not args.dry_run and not args.skip_installers:
        print("[3/4] Downloading offline Docker installers (Windows, macOS, Linux)...")
        for os_name, items in DOCKER_INSTALLERS.items():
            manifest["installers"][os_name] = []
            for url, fname in items:
                dest = output_dir / "installers" / os_name / fname
                download_file(url, dest)
                manifest["installers"][os_name].append(fname)

        manifest["installers"]["linux"] = {}
        for arch in arches:
            deb_dir = output_dir / "installers" / "linux" / "debs" / arch
            manifest["installers"]["linux"][arch] = download_linux_debs(arch, deb_dir)
    else:
        print("[3/4] Skipping offline Docker installer downloads.")

    if not args.dry_run:
        cli = detect_container_cli()
        if not cli:
            print("[ERROR] Neither 'docker' nor 'podman' was found on this machine.", file=sys.stderr)
            return 1
        print(f"[4/4] Pulling & saving Docker images using '{cli}'...")
        for arch in arches:
            manifest["images"][arch] = {"core": [], "apps": []}
            for img in CORE_IMAGES:
                dest = output_dir / "images" / arch / "core" / safe_filename(img)
                if pull_and_save_image(cli, img, arch, dest):
                    manifest["images"][arch]["core"].append(
                        {"image": img, "file": dest.name, "sha256": sha256_file(dest)}
                    )
            for img in app_images:
                dest = output_dir / "images" / arch / "apps" / safe_filename(img)
                if pull_and_save_image(cli, img, arch, dest):
                    manifest["images"][arch]["apps"].append(
                        {"image": img, "file": dest.name, "sha256": sha256_file(dest)}
                    )
    else:
        print("[4/4] Dry-run: skipping Docker image pulls.")

    manifest_path = output_dir / "manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"\nDone! Offline installer bundle ready at: {output_dir}")
    print(f"Tell the novice to open: {output_dir / 'START-HERE.html'}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
