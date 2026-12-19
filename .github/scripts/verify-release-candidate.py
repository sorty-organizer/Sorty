#!/usr/bin/env python3
"""Verify promoted Sparkle appcast, Ed25519 signatures, and release metadata on Linux or macOS."""

import base64
import os
import plistlib
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

SPARKLE_NS = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ED25519_SPKI_PREFIX = bytes.fromhex("302a300506032b6570032100")


def verify_ed25519(public_key_b64: str, signature_b64: str, file_path: Path) -> None:
    raw_key = base64.b64decode(public_key_b64, validate=True)
    raw_sig = base64.b64decode(signature_b64, validate=True)
    if len(raw_key) != 32 or len(raw_sig) != 64:
        raise SystemExit(f"Invalid Ed25519 key or signature length for {file_path.name}.")
    with tempfile.TemporaryDirectory() as tmp:
        pub_der = Path(tmp) / "pub.der"
        sig_bin = Path(tmp) / "sig.bin"
        pub_der.write_bytes(ED25519_SPKI_PREFIX + raw_key)
        sig_bin.write_bytes(raw_sig)
        result = subprocess.run(
            [
                "openssl",
                "pkeyutl",
                "-verify",
                "-pubin",
                "-keyform",
                "DER",
                "-inkey",
                str(pub_der),
                "-rawin",
                "-in",
                str(file_path),
                "-sigfile",
                str(sig_bin),
            ],
            capture_output=True,
            text=True,
        )
        if result.returncode != 0:
            raise SystemExit(f"Ed25519 verification failed for {file_path.name}: {result.stderr.strip()}")


def main() -> None:
    if len(sys.argv) != 5:
        raise SystemExit("Usage: verify-release-candidate.py <releases_dir> <info_plist> <expected_version> <minimum_build>")

    releases_dir = Path(sys.argv[1])
    info_plist = Path(sys.argv[2])
    expected_version = sys.argv[3]
    minimum_build = int(sys.argv[4])

    with info_plist.open("rb") as handle:
        plist = plistlib.load(handle)
    public_key = plist.get("SUPublicEDKey", "")
    if len(public_key) != 44:
        raise SystemExit("SUPublicEDKey missing or invalid in Info.plist.")

    appcast_path = releases_dir / "appcast-v2.xml"
    tree = ET.parse(appcast_path)
    items = tree.findall(".//item")
    if not items:
        raise SystemExit("appcast-v2.xml has no <item> entries.")
    item = items[0]

    channel = item.find(f"{{{SPARKLE_NS}}}channel")
    if channel is not None and (channel.text or "").strip():
        raise SystemExit(f"Unexpected appcast channel: {channel.text}")

    enclosure = item.find("enclosure")
    if enclosure is None:
        raise SystemExit("Missing main enclosure in appcast-v2.xml.")

    enc_url = enclosure.attrib.get("url", "")
    enc_type = enclosure.attrib.get("type", "")
    enc_sig = enclosure.attrib.get(f"{{{SPARKLE_NS}}}edSignature", "")
    enc_short = enclosure.attrib.get(f"{{{SPARKLE_NS}}}shortVersionString", "")
    enc_build = enclosure.attrib.get(f"{{{SPARKLE_NS}}}version", "")
    enc_length = enclosure.attrib.get("length", "")

    expected_tag = f"v{expected_version}"
    if not enc_url.startswith("https://") or f"/releases/download/{expected_tag}/" not in enc_url or not enc_url.endswith(".zip"):
        raise SystemExit(f"Unexpected enclosure URL: {enc_url}")
    if enc_type != "application/octet-stream":
        raise SystemExit(f"Unexpected enclosure type: {enc_type}")
    if enc_short != expected_version:
        raise SystemExit(f"Appcast version {enc_short} != expected {expected_version}")
    if not enc_build.isdigit() or int(enc_build) <= minimum_build:
        raise SystemExit(f"Appcast build {enc_build} must exceed {minimum_build}")

    zip_file = releases_dir / os.path.basename(enc_url)
    if not zip_file.is_file() or str(zip_file.stat().st_size) != enc_length:
        raise SystemExit(f"Enclosure file {zip_file.name} missing or size mismatch.")
    verify_ed25519(public_key, enc_sig, zip_file)

    base_url = enc_url.rsplit("/", 1)[0]
    seen_from: set[str] = set()
    delta_assets: list[str] = []
    deltas_elem = item.find(f"{{{SPARKLE_NS}}}deltas")
    if deltas_elem is not None:
        for delta in deltas_elem.findall("enclosure"):
            d_url = delta.attrib.get("url", "")
            d_from = delta.attrib.get(f"{{{SPARKLE_NS}}}deltaFrom", "")
            d_build = delta.attrib.get(f"{{{SPARKLE_NS}}}version", "")
            d_sig = delta.attrib.get(f"{{{SPARKLE_NS}}}edSignature", "")
            d_len = delta.attrib.get("length", "")
            d_name = f"Sorty-{enc_build}-from-{d_from}.delta"
            if (
                not d_from.isdigit()
                or int(d_from) >= int(enc_build)
                or d_build != enc_build
                or d_url != f"{base_url}/{d_name}"
                or d_from in seen_from
            ):
                raise SystemExit(f"Invalid delta enclosure metadata for {d_name}")
            seen_from.add(d_from)
            delta_file = releases_dir / d_name
            if not delta_file.is_file() or str(delta_file.stat().st_size) != d_len:
                raise SystemExit(f"Delta file {d_name} missing or size mismatch.")
            verify_ed25519(public_key, d_sig, delta_file)
            delta_assets.append(f"releases/{d_name}")

    github_output = os.environ.get("GITHUB_OUTPUT")
    if github_output:
        with open(github_output, "a", encoding="utf-8") as out:
            out.write(f"build_num={enc_build}\n")
            out.write("delta_assets<<EOF\n")
            for asset in delta_assets:
                out.write(f"{asset}\n")
            out.write("EOF\n")

    print(f"Verified appcast and {len(delta_assets)} Ed25519-signed delta(s) for {expected_version} ({enc_build}).")


if __name__ == "__main__":
    main()
