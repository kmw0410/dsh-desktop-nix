# DeepSeek Harness Nix flake (unofficial)

An unofficial Nix flake that packages the official Linux desktop release of
[DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness).

This is a **Nix packaging repository, not a fork** of the upstream project. It does not modify,
rebuild, or re-implement the application from source. At build time it downloads the official
Linux AppImage published by DeepSeek, extracts it, patches its ELF dependencies with
`autoPatchelfHook`, and installs the bundled Electron application together with the upstream
desktop entry and icon. At runtime the application is a normal Nix binary: it does not need the
AppImage runtime, FUSE, or `appimage-run`, and no `.AppImage` file is present in the installed
package (the AppImage is only a build-time source in the Nix store).

## Upstream

- Source: <https://github.com/deepseek-ai/deepseek-harness> (the desktop app lives in `apps/desktop`)
- Latest official Linux installer: <https://download.deepseek.com/desktop/dsh-latest-linux-x64.AppImage>
- Versioned official stable artifact: `https://download.deepseek.com/dsh-desk/bin/linux-x64/stable/deepseek-harness-<version>-linux-x86_64.AppImage`
- Official release metadata used by the updater: <https://download.deepseek.com/dsh-desk/feeds/linux-x64/stable-linux.yml>
- License: MIT (see [License](#license))

The official desktop AppImage is distributed from DeepSeek's download CDN, not from GitHub
Releases (the GitHub releases of `deepseek-ai/deepseek-harness` do not contain the desktop
installers). The official Linux desktop build is published for x86_64 only.

## Supported systems

| Nix system | Official artifact |
| --- | --- |
| `x86_64-linux` | `deepseek-harness-<version>-linux-x86_64.AppImage` |

Only `x86_64-linux` is supported because that is the only official Linux desktop artifact.

## Usage

### Run without installing

```bash
nix run github:kmw0410/dsh-desktop-nix
```

Arguments after `--` are passed to the application:

```bash
nix run github:kmw0410/dsh-desktop-nix -- --no-sandbox
```

### Build

```bash
nix build github:kmw0410/dsh-desktop-nix
./result/bin/deepseek-harness
```

### Install

```bash
nix profile install github:kmw0410/dsh-desktop-nix
```

### Use as a flake input

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    deepseek-harness.url = "github:kmw0410/dsh-desktop-nix";
  };

  outputs = { nixpkgs, deepseek-harness, ... }: {
    nixosConfigurations.my-host = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        ({ pkgs, ... }: {
          environment.systemPackages = [
            deepseek-harness.packages.${pkgs.stdenv.hostPlatform.system}.default
          ];
        })
      ];
    };
  };
}
```

The flake exposes:

- `packages.<system>.default` and `packages.<system>.deepseek-harness` — the package
- `apps.<system>.default` — for `nix run`
- `checks.<system>.default` — the package, built by `nix flake check`

### Desktop integration

The official desktop entry is installed to `$out/share/applications/deepseek-harness.desktop`
(only the `Exec=` line is changed to point at `$out/bin/deepseek-harness`). The icon is installed
to `$out/share/icons/hicolor/1024x1024/apps/deepseek-harness.png` and the entry is displayed as
**DeepSeek Harness**. The `x-scheme-handler/dsh` MIME type is preserved. The executable is
`deepseek-harness`.

### Runtime notes

- The package bundles the official Electron/Chromium runtime and the bundled Node, Python and
  pnpm runtime exactly as shipped upstream. It does not replace them with nixpkgs versions.
- The wrapper reproduces the upstream AppRun environment (bundled `usr/lib` in
  `LD_LIBRARY_PATH`, `XDG_DATA_DIRS`, `PATH`). It clears inherited AppImage variables
  (`APPIMAGE`, `APPDIR`, `APPIMAGE_EXTRACT_AND_RUN`, `TARGET_APPIMAGE`) so the application runs
  as a normal installation instead of managing an AppImage launcher. It uses the same
  user-namespace probe as the upstream AppRun: if `unshare -Ur true` fails, `--no-sandbox` is
  added automatically (unless `ELECTRON_RUN_AS_NODE` is set).
- Native dependencies are resolved from nixpkgs with `autoPatchelfHook`. The musl variants of the
  bundled native modules are removed because Nix is glibc-based.
- The application's built-in updater only applies to AppImage installs and is inactive in this
  package; update the flake input (for example `nix flake update deepseek-harness`) to move to a
  new upstream version.
- `meta.sourceProvenance` is `binaryNativeCode`, because the package uses the official binary
  release instead of building from source.
- The upstream MIT license is installed to `$out/share/licenses/deepseek-harness/LICENSE`. The
  AppImage's own license files (`LICENSE.electron.txt`, `LICENSES.chromium.html`, and the bundled
  runtime licenses) are kept in place.

## Automatic updates

[`sources.json`](sources.json) is the single source of truth for the upstream version and for the
asset name, URL and hash. `package.nix` reads it and
[`.github/workflows/update.yml`](.github/workflows/update.yml) updates it.

The update workflow runs every 6 hours and can be triggered manually:

1. Fetches the official release metadata
   `https://download.deepseek.com/dsh-desk/feeds/linux-x64/stable-linux.yml` (no HTML scraping
   and no dependency on GitHub release assets).
2. Compares the feed version with `sources.json`. If it is unchanged, the workflow exits
   successfully without changing anything.
3. Validates the download URL and downloads the x86_64 AppImage with
   `nix store prefetch-file --hash-type sha512`, which also verifies the hash against the `sha512`
   published in the official feed.
4. Rewrites `sources.json` and runs `nix flake check` and `nix build`.
5. Commits the updated `sources.json` and pushes it directly to `main` (never with `--force`),
   recording the previous/new version, the official feed and artifact URLs, and the hash in the
   commit message. If `main` has moved in the meantime, the workflow rebases onto it and fails on
   conflicts instead of overwriting other changes.

The workflow uses only the automatically provided `GITHUB_TOKEN` with the `contents: write`
permission; no extra secrets or pull-request permissions are required. If `main` is protected,
allow the GitHub Actions bot to push to it.

Pushes made with `GITHUB_TOKEN` do not trigger another workflow run, so `build.yml` does not run
for the updater's push; the update workflow itself runs `nix flake check` and `nix build` before
pushing.

## Continuous integration

[`.github/workflows/build.yml`](.github/workflows/build.yml) runs `nix flake check` and
`nix build` on pushes to `main`, on pull requests, and on demand. It verifies the installed
binary, desktop entry, icon and license, and runs a headless Electron runtime smoke test.

## Development

```bash
nix flake check
nix build
./result/bin/deepseek-harness
```

## Repository layout

| Path | Purpose |
| --- | --- |
| `flake.nix` | Flake outputs (`packages`, `apps`, `checks`) for `x86_64-linux` |
| `package.nix` | Extracts the official AppImage, patches ELF dependencies, installs the app, desktop entry, icon and license |
| `sources.json` | Upstream version and asset name, URL and hash (single source of truth) |
| `LICENSE.upstream` | Upstream MIT license installed with the package |
| `flake.lock` | Pinned nixpkgs revision |
| `.github/workflows/build.yml` | Build and check CI |
| `.github/workflows/update.yml` | Automatic upstream release updater |

## Versioning

The package version is the version published in the official release feed (for example
`0.4.0-rc.1`). The artifact URL and hash are taken from the same feed metadata.

## License

- DeepSeek Harness is published by DeepSeek under the MIT License (`Copyright (c) 2026 DeepSeek`).
  The upstream license text is installed with the package at
  `$out/share/licenses/deepseek-harness/LICENSE`.
- The bundled Electron, Chromium, Node.js, Python and other third-party components keep their own
  licenses, which are shipped inside the AppImage (for example `LICENSE.electron.txt` and
  `LICENSES.chromium.html`) and are preserved by this package.
- The Nix packaging code in this repository is licensed under the MIT License; see [`LICENSE`](LICENSE).

## Relationship with upstream

This repository is an independent, unofficial packaging project. It is not affiliated with,
sponsored by, or endorsed by DeepSeek, and it is not a fork of `deepseek-ai/deepseek-harness`.
The DeepSeek Harness name, application icon and desktop entry are used because they are part of
the official application being packaged. Issues about the Nix packaging belong in this repository;
issues about the application itself belong to the upstream project.
