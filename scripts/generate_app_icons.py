#!/usr/bin/env python3
"""Package full-bleed artwork with macOS Dock margins. Requires ImageMagick."""

from pathlib import Path
import shutil
import struct
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
# Keep the entire tile inside the traditional macOS 824px artwork area.
CANVAS = 1024
ARTWORK = 824
# ICNS type, point size, display scale. Include Retina representations explicitly.
# 1x 16/32 PNGs still feed the asset catalog but stay out of the .icns: macOS
# decodes PNG-backed icp4/icp5 as noise (keychain prompts, Finder lists), while
# downscaling ic11/ic12 renders cleanly.
REPRESENTATIONS = (
    (None, 16, 1), (b"ic11", 16, 2),
    (None, 32, 1), (b"ic12", 32, 2),
    (b"ic07", 128, 1), (b"ic13", 128, 2),
    (b"ic08", 256, 1), (b"ic14", 256, 2),
    (b"ic09", 512, 1), (b"ic10", 512, 2),
)


def main():
    if not shutil.which("magick"):
        raise SystemExit("Install ImageMagick before generating app icons.")

    with tempfile.TemporaryDirectory(prefix="sorty-icons-") as directory:
        scratch = Path(directory)
        for variant in ("Debug", "Release"):
            source = ROOT / f"Assets/AppIcon/AppIcon-{variant}.png"
            if variant == "Release":
                developer = Path(subprocess.check_output(
                    ["xcode-select", "-p"], text=True).strip())
                composer = developer.parent / "Applications/Icon Composer.app/Contents/Executables/ictool"
                export = scratch / "composer.png"
                subprocess.run([
                    composer, source.with_suffix(".icon"), "--export-image",
                    "--output-file", export, "--platform", "macOS",
                    "--rendition", "Default", "--width", "1024", "--height", "1024",
                    "--scale", "1",
                ], check=True)
                subprocess.run(["magick", export, "-colorspace", "sRGB", "-strip",
                                "-depth", "8", source], check=True)
                shutil.copyfile(source, ROOT / "Sources/SortyLib/Resources/AppIcons" / source.name)
                shutil.copyfile(source, ROOT / "Resources/Assets.xcassets/AppIcon.imageset/AppIcon.png")

            master = scratch / f"{variant}.png"
            subprocess.run([
                "magick", str(source), "-resize", f"{ARTWORK}x{ARTWORK}",
                "-colorspace", "sRGB", "-strip", "-depth", "8",
                "-background", "none", "-gravity", "center", "-extent",
                f"{CANVAS}x{CANVAS}", str(master),
            ], check=True)

            chunks = []
            for kind, points, scale in REPRESENTATIONS:
                suffix = "@2x" if scale == 2 else ""
                filename = f"icon_{points}x{points}{suffix}.png"
                output = scratch / filename
                pixels = points * scale
                subprocess.run([
                    "magick", str(master), "-resize", f"{pixels}x{pixels}",
                    "-strip", "-depth", "8", str(output),
                ], check=True)
                if kind:
                    data = output.read_bytes()
                    chunks.append(kind + struct.pack(">I", len(data) + 8) + data)
                if variant == "Release":
                    shutil.copyfile(output, ROOT / "Resources/Assets.xcassets"
                                    / "AppIcon.appiconset" / filename)

            payload = b"".join(chunks)
            icon = ROOT / f"Assets/AppIcon/AppIcon-{variant}.icns"
            icon.write_bytes(b"icns" + struct.pack(">I", len(payload) + 8) + payload)
            resource = "AppIcon-Debug.icns" if variant == "Debug" else "AppIcon.icns"
            shutil.copyfile(icon, ROOT / "Resources" / resource)


if __name__ == "__main__":
    main()
