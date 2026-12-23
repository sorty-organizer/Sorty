# Sorty app icons

Edit AppIcon-Release.icon in Icon Composer. The layers are ordered front to
back. Keep the background in the document so macOS can render the robot and
folder independently in light, dark and tinted appearances.

Run `python3 scripts/generate_app_icons.py` with Xcode 26 or later selected
and ImageMagick installed. It exports the default macOS appearance using Icon
Composer and refreshes the in-app PNGs, legacy asset catalog and ICNS copies.
Debug keeps its separate red hammer artwork in AppIcon-Debug.png.

Both the Xcode release target and scripted release builds compile the document
into Assets.car. Scripted releases use a build-specific ICNS filename for
Launch Services cache invalidation. For the ICNS fallback only, the generator
centers the full tile at 824 × 824 on a transparent 1024 × 1024 canvas.
Do not add this padding to the Composer layers or the full-bleed PNGs.
