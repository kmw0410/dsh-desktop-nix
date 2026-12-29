# DSH Desktop Nix flake

A Nix flake that packages the official Linux release artifacts of
[DSH Desktop](https://github.com/anywhere-labs/dsh-desktop)
([`anywhere-labs/dsh-desktop`](https://github.com/anywhere-labs/dsh-desktop)).

This is a **Nix packaging repository, not a fork** of the upstream project. It does not modify,
rebuild, or re-implement upstream source code. Every build downloads the official upstream Linux
release package for the target architecture, patches its ELF dependencies with
`autoPatchelfHook`, and installs the bundled Electron application together with the upstream
desktop entry and icons. The upstream release version is the package version.

## Upstream

- Repository: <https://github.com/anywhere-labs/dsh-desktop>
- Releases: <https://github.com/anywhere-labs/dsh-desktop/releases>
- License: MIT (see [Relationship with upstream](#relationship-with-upstream))

DSH Desktop is an Electron-based desktop client for the DeepSeek Harness. Upstream publishes
releases from multiple channels (`-next` and `-beta`); the `-beta` releases are marked as
pre-releases on GitHub. This flake tracks GitHub's latest stable release
(`GET /repos/anywhere-labs/dsh-desktop/releases/latest`, which excludes pre-releases and drafts),
so it currently packages the `-next` channel.

## Supported systems

| Nix system | Upstream Linux artifact |
| --- | --- |
| `x86_64-linux` | `DSH-NEXT-<version>-amd64.deb` |
| `aarch64-linux` | `DSH-NEXT-<version>-arm64.deb` |

The asset file names are not hard-coded; they are recorded per architecture in
[`sources.json`](sources.json) by the update workflow, which accepts any upstream channel prefix
as long as the Linux `.deb` assets keep their `-amd64`/`-arm64` suffixes.

## Usage

### Run without installing

```bash
nix run github:kmw0410/dsh-desktop-nix
```

Arguments after `--` are passed to the application, for example:

```bash
nix run github:kmw0410/dsh-desktop-nix -- --no-sandbox
```

### Build

```bash
nix build github:kmw0410/dsh-desktop-nix
./result/bin/dsh-desktop-next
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
    dsh-desktop.url = "github:kmw0410/dsh-desktop-nix";
  };

  outputs = { nixpkgs, dsh-desktop, ... }: {
    nixosConfigurations.my-host = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        ({ pkgs, ... }: {
          environment.systemPackages = [
            dsh-desktop.packages.${pkgs.stdenv.hostPlatform.system}.default
          ];
        })
      ];
    };
  };
}
```

The flake exposes:

- `packages.<system>.default` and `packages.<system>.dsh-desktop` — the package
- `apps.<system>.default` — for `nix run`
- `checks.<system>.default` — the package, built by `nix flake check`

### Desktop integration

The upstream desktop entry is installed to
`$out/share/applications/dsh-desktop-next.desktop` and the upstream hicolor icons to
`$out/share/icons/hicolor/`. The entry is registered as **DSH NEXT** and launches
`$out/bin/dsh-desktop-next`. The `x-scheme-handler/dsh` MIME type from the upstream entry is
preserved.

The executable name is `dsh-desktop-next` (the upstream `executableName`), while the Nix package
attribute is `dsh-desktop`.

### Runtime notes

- The upstream artifact already contains the Electron runtime, Chromium, and a bundled
  Node/Python/pnpm runtime. This package keeps them as-is; it does not replace Electron with
  nixpkgs' Electron, and it does not rebuild the application from source.
- Native dependencies are resolved from nixpkgs with `autoPatchelfHook`. The musl variants of the
  bundled native modules are removed because Nix (and NixOS) is glibc-based.
- `chrome-sandbox` cannot be setuid in the Nix store. On NixOS, Electron uses the
  user-namespace sandbox. If unprivileged user namespaces are restricted on your system
  (for example by AppArmor on Ubuntu 24.04), pass `--no-sandbox` to the application.
- `meta.sourceProvenance` is `binaryNativeCode`, because the package uses the upstream binary
  release instead of building from source.

## Automatic updates

[`sources.json`](sources.json) is the single source of truth for the upstream version and for the
per-architecture asset name and Nix hash. `package.nix` reads it, and
[`.github/workflows/update.yml`](.github/workflows/update.yml) updates it.

The update workflow runs on a schedule (every 6 hours) and can be triggered manually:

1. Queries `GET /repos/anywhere-labs/dsh-desktop/releases/latest` through the GitHub API
   (no HTML scraping).
2. Derives the version from the release tag (leading `v` removed) and compares it with
   `sources.json`. If the version is unchanged, the workflow exits successfully without
   changing anything.
3. Selects the Linux `.deb` assets for `amd64`/`x86_64` and `arm64`/`aarch64`.
4. Downloads the artifacts with `nix store prefetch-file` to obtain the SRI hashes and seeds the
   Nix store, then rewrites `sources.json`.
5. Runs `nix build` and `nix flake check` to validate the updated package.
6. Opens a pull request (never a direct push to `main`) containing the previous version, the new
   version, the upstream release link, the changed artifacts, and the build/check result.

The workflow uses only the automatically provided `GITHUB_TOKEN` with the `contents: write` and
`pull-requests: write` permissions; no extra secrets are required.

For the workflow to be allowed to open pull requests with that token, enable **Settings → Actions →
General → Workflow permissions → Allow GitHub Actions to create and approve pull requests** in the
repository settings (and keep read/write permissions enabled, or rely on the per-workflow
`permissions` block).

## Continuous integration

[`.github/workflows/build.yml`](.github/workflows/build.yml) runs `nix flake check` and
`nix build` on pushes to `main`, on pull requests, and on demand, with a matrix of
`x86_64-linux` and `aarch64-linux` on native GitHub-hosted runners.

After building, the workflow verifies the installed desktop entry and icons and runs a headless
`--version` probe. The probe passes `--no-sandbox` because GitHub-hosted Ubuntu runners restrict
unprivileged user namespaces, which prevents the Chromium sandbox from starting.

## Development

```bash
nix flake check
nix build
./result/bin/dsh-desktop-next --version
```

## Repository layout

| Path | Purpose |
| --- | --- |
| `flake.nix` | Flake outputs (`packages`, `apps`, `checks`) for `x86_64-linux` and `aarch64-linux` |
| `package.nix` | Nix package that unpacks the upstream `.deb`, patches ELF dependencies, and installs the app, desktop entry and icons |
| `sources.json` | Upstream version and per-architecture asset name and hash (single source of truth) |
| `flake.lock` | Pinned nixpkgs revision |
| `.github/workflows/build.yml` | Build and check CI |
| `.github/workflows/update.yml` | Automatic upstream release updater |

## Versioning

The package version is the upstream release version without the leading `v` (for example, tag
`v2.0.29-next` becomes version `2.0.29-next`). The release tag is reconstructed as
`v${version}` when building the asset URL.

## License

- The packaging code in this repository is licensed under the MIT License; see [`LICENSE`](LICENSE).
- DSH Desktop is published by Anywhere Labs under the MIT License. The bundled Electron, Chromium,
  Node.js, Python and other third-party components keep their own licenses, which are shipped
  inside the upstream artifact (for example `LICENSE.electron.txt` and `LICENSES.chromium.html`).

## Relationship with upstream

This repository is an independent packaging project. It is not affiliated with, sponsored by, or
endorsed by Anywhere Labs, and it is not a fork of `anywhere-labs/dsh-desktop`. Issues about the
Nix packaging belong in this repository; issues about the application itself belong to the
upstream project.
