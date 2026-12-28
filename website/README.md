# Sorty Website

Next.js marketing site for Sorty.

## Dependency security

Keep security overrides and `patchedDependencies` in `pnpm-workspace.yaml` and
`pnpm-lock.yaml` synchronized. Preserve all patch entries when updating
dependencies, then regenerate the lockfile with
`pnpm install --lockfile-only --ignore-scripts`.
The GitHub Pages workflow validates and deploys website dependency updates.

`shadcn` and `tw-animate-css` were removed after dropping their unused imports
from `app/globals.css`. Their removal also dropped the orphaned `deepmerge@4.3.1`
transitive dependency and its `patches/deepmerge@4.3.1.patch` entry. If
`shadcn` is ever re-added while the Zod 4 security override is present, use a
release that supports Zod 4, and restore the `deepmerge@4.3.1` patch for
[GHSA-gcqx-w48m-w2h4](https://github.com/advisories/GHSA-gcqx-w48m-w2h4) if
that version returns without an upstream fix.

`minimatch` 10+ is overridden to 11.0.1. Audit also flags ESLint’s
`minimatch@3.1.5` under the advisory’s broad `<11.0.1` range, but that version
has neither `firstPhasePreProcess` nor `optimizationLevel`, the affected code
described in [GHSA-g3hv-75wg-m249](https://github.com/advisories/GHSA-g3hv-75wg-m249).
Retain its callable API rather than forcing the incompatible v11 export onto ESLint.

## Demo wallpapers

The desktop uses web-sized versions of Apple’s macOS 27 Golden Gate
[light and dark wallpapers from 512 Pixels](https://512pixels.net/2026/06/wwdc26-macos-27-golden-gate-wallpaper/).

## Local Preview

```bash
pnpm install
portless
# -> https://sorty.localhost (portless.json name `sorty`; raw `pnpm dev` still works)
```

## Static Build

```bash
pnpm build
```

To preview the export with the same base path used by GitHub Pages:

```bash
pnpm build:pages
pnpm preview:pages
```

Open `http://localhost:3100/Sorty/`. Serving `out` directly from `/` will not
load its assets because the Pages build intentionally references `/Sorty`.

## Website copy

Use plain, friendly, specific language. Keep action labels consistent: Download
for Mac, Donate, and Copy prompt. Avoid absolute claims about undo or privacy;
describe the relevant feature and its data boundaries.

The homepage's “Ask your AI” section replaces the three standalone guides.
Prompts in `components/ai-prompts.tsx` point assistants to current official
website and GitHub documentation. Keep those source links current. Clipboard
failures reveal a selectable prompt so visitors can still copy it manually.
