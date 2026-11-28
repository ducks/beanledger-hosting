#!/usr/bin/env python3
"""Resolve a published BeanLedger release and atomically pin its unpacked Nix hash."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]

def run(*args):
    return subprocess.check_output(args, text=True).strip()

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--version", default="")
    args = parser.parse_args()
    version = args.version
    if version and not version.startswith("v"):
        version = "v" + version
    if version and not re.fullmatch(r"v\d{4}\.\d{2}\.\d{2}\.\d+", version):
        parser.error("Expected a version such as v2026.11.28.0")
    command = ["gh", "release", "view"]
    if version:
        command.append(version)
    release = json.loads(run(*command, "--repo", "ducks/beanledger", "--json",
                             "tagName,isDraft,isPrerelease,assets"))
    tag = release["tagName"]
    if release["isDraft"] or release["isPrerelease"] or not re.fullmatch(r"v\d{4}\.\d{2}\.\d{2}\.\d+", tag):
        raise ValueError("Expected a published stable date-versioned release")
    url = f"https://github.com/ducks/beanledger/releases/download/{tag}/beanledger.tar.gz"
    assets = [a for a in release["assets"] if a["name"] == "beanledger.tar.gz" and a["url"] == url]
    if len(assets) != 1:
        raise ValueError("Release must contain exactly one beanledger.tar.gz artifact")
    print(f"Prefetching {tag}...", flush=True)
    base32 = run("nix-prefetch-url", "--unpack", url)
    if not re.fullmatch(r"[0-9a-z]{52}", base32):
        raise ValueError("Unexpected prefetch hash")
    sri = run("nix", "--extra-experimental-features", "nix-command",
              "hash", "convert", "--hash-algo", "sha256", "--to", "sri", base32)
    data = {"version": tag, "url": url, "hash": sri}
    # No source file is touched unless all discovery and prefetch steps succeed.
    with tempfile.NamedTemporaryFile(mode="w", dir=ROOT, prefix=".release-", delete=False) as out:
        json.dump(data, out, indent=2)
        out.write("\n")
        temporary = Path(out.name)
    temporary.replace(ROOT / "release.json")
    print(f"Pinned {tag} in release.json. Run make check before make deploy.")

if __name__ == "__main__":
    main()
