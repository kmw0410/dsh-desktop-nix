{
  lib,
  stdenv,
  fetchurl,

  # AppImage extraction
  appimageTools,

  # native build inputs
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
  dbus-glib,
  expat,
  gdk-pixbuf,
  glib,
  gtk3,
  libdbusmenu-gtk3,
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
  zlib,

  # runtime dependencies that are loaded at runtime
  libGL,
  util-linux,
  vulkan-loader,
  xdg-utils,
}:

let
  # Single source of truth for the upstream version and release artifact
  # (name, URL and hash). Updated by .github/workflows/update.yml.
  sources = lib.importJSON ./sources.json;

  system = stdenv.hostPlatform.system;

  asset =
    sources.assets.${system}
      or (throw "deepseek-harness: unsupported system '${system}'; the official Linux release is x86_64 only");

  # The official Linux distribution is an AppImage. Extract it at build time so
  # the installed package is a normal binary and does not need the AppImage
  # runtime, FUSE or appimage-run at runtime.
  app = appimageTools.extract {
    pname = "deepseek-harness";
    version = sources.version;
    src = fetchurl {
      url = asset.url;
      hash = asset.hash;
    };
  };

  # Libraries that the Electron binary and its bundled helpers load at runtime
  # through dlopen(). They are also added to LD_LIBRARY_PATH by the wrapper.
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
  pname = "deepseek-harness";
  version = sources.version;

  src = app;
  dontUnpack = true;

  nativeBuildInputs = [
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
    dbus-glib
    expat
    gdk-pixbuf
    glib
    gtk3
    libdbusmenu-gtk3
    libdrm
    libgbm
    libnotify
    libpulseaudio
    libsecret
    libuuid
    libxkbcommon
    # Provides libcrypt.so.1, needed by the bundled Python's _crypt module.
    libxcrypt-legacy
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
    nspr
    nss
    pango
    stdenv.cc.cc.lib
    systemdLibs
    zlib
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

  installPhase = ''
    runHook preInstall

    appdir="$out/lib/deepseek-harness"
    mkdir -p "$appdir"
    cp -a ${app}/. "$appdir/"
    # The extracted AppImage contains read-only files and directories; make
    # the copy writable so the musl removal and autoPatchelfHook can update it.
    chmod -R u+w "$appdir"

    # Drop the musl builds of the prebuilt native modules; Nix is glibc-based.
    rm -rf "$appdir"/resources/app.asar.unpacked/dsh/node_modules/@koromix/koffi-linux-*/musl_*
    rm -rf "$appdir"/resources/app.asar.unpacked/dsh/node_modules/@deepseek-ai/node-addon-system-linux-*/bin/musl

    # Desktop integration from the official AppImage.
    install -d "$out/share/applications" "$out/share/icons" "$out/share/licenses/deepseek-harness"
    cp -a "$appdir/usr/share/icons/hicolor" "$out/share/icons/"
    install -m 444 "$appdir/deepseek-harness.desktop" "$out/share/applications/deepseek-harness.desktop"
    substituteInPlace "$out/share/applications/deepseek-harness.desktop" \
      --replace-fail 'Exec=AppRun %U' "Exec=$out/bin/deepseek-harness %U"

    # The AppImage does not ship the application's own MIT license, so install
    # the upstream license explicitly.
    install -m 444 ${./LICENSE.upstream} "$out/share/licenses/deepseek-harness/LICENSE"

    runHook postInstall
  '';

  postFixup = ''
    makeWrapper "$out/lib/deepseek-harness/deepseek-harness" "$out/bin/deepseek-harness" \
      --prefix LD_LIBRARY_PATH : "$out/lib/deepseek-harness/usr/lib:${lib.makeLibraryPath runtimeLibs}" \
      --prefix PATH : "$out/lib/deepseek-harness:$out/lib/deepseek-harness/usr/sbin:${
        lib.makeBinPath [
          xdg-utils
          util-linux
        ]
      }" \
      --prefix XDG_DATA_DIRS : "$out/lib/deepseek-harness/usr/share" \
      --suffix XDG_DATA_DIRS : "/usr/share/gnome:/usr/local/share/:/usr/share/" \
      --run 'unset APPIMAGE APPDIR APPIMAGE_EXTRACT_AND_RUN TARGET_APPIMAGE; has_no_sandbox=0; for arg in "$@"; do if [ "$arg" = "--no-sandbox" ]; then has_no_sandbox=1; fi; done; if [ "$has_no_sandbox" = 0 ] && [ -z "''${ELECTRON_RUN_AS_NODE:-}" ] && ! unshare -Ur true 2>/dev/null; then set -- --no-sandbox "$@"; fi'
  '';

  meta = {
    description = "Official Electron desktop shell for the DeepSeek Harness";
    longDescription = ''
      Nix package for the official Linux AppImage of the DeepSeek Harness
      desktop application. The AppImage is extracted at build time, its ELF
      dependencies are patched with autoPatchelfHook, and the bundled Electron,
      Node, Python and pnpm runtimes are kept as shipped upstream.
    '';
    homepage = "https://github.com/deepseek-ai/deepseek-harness";
    downloadPage = "https://download.deepseek.com/desktop/dsh-latest-linux-x64.AppImage";
    license = lib.licenses.mit;
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
    platforms = lib.attrNames sources.assets;
    mainProgram = "deepseek-harness";
  };
})
