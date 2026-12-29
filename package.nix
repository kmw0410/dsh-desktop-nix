{
  lib,
  stdenv,
  fetchurl,

  # native build inputs
  dpkg,
  autoPatchelfHook,
  makeWrapper,

  # build inputs
  alsa-lib,
  at-spi2-atk,
  at-spi2-core,
  atk,
  cairo,
  cups,
  dbus,
  expat,
  gdk-pixbuf,
  glib,
  gtk3,
  libappindicator-gtk3,
  libdrm,
  libgbm,
  libnotify,
  libpulseaudio,
  libsecret,
  libuuid,
  libxkbcommon,
  libxcrypt-legacy,
  libx11,
  libxcb,
  libxcomposite,
  libxdamage,
  libxext,
  libxfixes,
  libxi,
  libxrandr,
  libxscrnsaver,
  libxshmfence,
  libxtst,
  nspr,
  nss,
  pango,
  systemdLibs,

  # runtime dependencies that are loaded at runtime
  libGL,
  vulkan-loader,
  xdg-utils,
}:

let
  # Single source of truth for the upstream version and the Linux release
  # artifacts (asset name and hash per architecture). Updated by
  # .github/workflows/update.yml.
  sources = lib.importJSON ./sources.json;

  system = stdenv.hostPlatform.system;

  asset = sources.assets.${system} or (throw "dsh-desktop: unsupported system '${system}'");

  # Libraries that the Electron binary and its bundled helpers load at runtime
  # through dlopen(). They are also added to LD_LIBRARY_PATH by the wrapper so
  # that spawned child processes see them.
  runtimeLibs = [
    libGL
    libgbm
    libnotify
    libpulseaudio
    libsecret
    stdenv.cc.cc.lib
    vulkan-loader
  ];
in
stdenv.mkDerivation (finalAttrs: {
  pname = "dsh-desktop";
  version = sources.version;

  src = fetchurl {
    url = "https://github.com/anywhere-labs/dsh-desktop/releases/download/v${finalAttrs.version}/${asset.name}";
    hash = asset.hash;
  };

  sourceRoot = ".";

  nativeBuildInputs = [
    dpkg
    autoPatchelfHook
    makeWrapper
  ];

  buildInputs = [
    alsa-lib
    at-spi2-atk
    at-spi2-core
    atk
    cairo
    cups
    dbus
    expat
    gdk-pixbuf
    glib
    gtk3
    libappindicator-gtk3
    libdrm
    libgbm
    libnotify
    libpulseaudio
    libsecret
    libuuid
    libxkbcommon
    # Provides libcrypt.so.1, needed by the bundled Python's _crypt module.
    libxcrypt-legacy
    nspr
    nss
    pango
    stdenv.cc.cc.lib
    systemdLibs
    libx11
    libxcb
    libxcomposite
    libxdamage
    libxext
    libxfixes
    libxi
    libxrandr
    libxscrnsaver
    libxshmfence
    libxtst
  ];

  runtimeDependencies = runtimeLibs;

  dontBuild = true;
  dontConfigure = true;
  # Stripping the bundled Electron binary breaks it.
  dontStrip = true;
  # Keep the shebangs of the bundled Node/Python runtime scripts untouched.
  # Those scripts are invoked through the bundled interpreters, and
  # patchShebangs would rewrite `#!/usr/bin/env node` (no node in the build
  # PATH) into a broken interpreter line.
  dontPatchShebangs = true;

  # The upstream .deb is the official Linux package. It contains the complete
  # Electron application under /opt/DSH NEXT (including the bundled Node,
  # Python and pnpm runtime) plus the desktop entry and hicolor icons.
  unpackPhase = ''
    runHook preUnpack
    dpkg --extract "$src" .
    runHook postUnpack
  '';

  installPhase = ''
    runHook preInstall

    appdir="$out/lib/dsh-desktop"
    mkdir -p "$appdir"
    cp -a "opt/DSH NEXT/." "$appdir/"

    # Drop the musl builds of the prebuilt native modules. The glibc builds
    # stay in place and are the ones used on NixOS; the musl builds would
    # otherwise make autoPatchelfHook look for musl libc. The package names
    # are architecture-specific (linux-x64/musl_x64 vs linux-arm64/musl_arm64).
    rm -rf "$appdir"/resources/app.asar.unpacked/node_modules/@koromix/koffi-linux-*/musl_*
    rm -rf "$appdir"/resources/app.asar.unpacked/node_modules/@deepseek-ai/node-addon-system-linux-*/bin/musl

    # Desktop integration from the upstream package.
    install -d "$out/share/applications" "$out/share/icons"
    cp -a usr/share/icons/hicolor "$out/share/icons/"
    install -m 444 usr/share/applications/dsh-desktop-next.desktop \
      "$out/share/applications/dsh-desktop-next.desktop"
    substituteInPlace "$out/share/applications/dsh-desktop-next.desktop" \
      --replace-fail 'Exec="/opt/DSH NEXT/dsh-desktop-next"' "Exec=$out/bin/dsh-desktop-next"

    runHook postInstall
  '';

  postFixup = ''
    makeWrapper "$out/lib/dsh-desktop/dsh-desktop-next" "$out/bin/dsh-desktop-next" \
      --prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath runtimeLibs}" \
      --prefix PATH : "${lib.makeBinPath [ xdg-utils ]}"
  '';

  meta = {
    description = "Electron desktop client for the DeepSeek Harness (official Linux release)";
    longDescription = ''
      Nix package for the official Linux release artifacts of DSH Desktop,
      an Electron-based desktop client for the DeepSeek Harness. The package
      bundles the upstream Electron runtime and the bundled Node, Python and
      pnpm runtime instead of rebuilding from source.
    '';
    homepage = "https://github.com/anywhere-labs/dsh-desktop";
    downloadPage = "https://github.com/anywhere-labs/dsh-desktop/releases";
    license = lib.licenses.mit;
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
    platforms = lib.attrNames sources.assets;
    mainProgram = "dsh-desktop-next";
  };
})
