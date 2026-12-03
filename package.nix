# Ardia for Linux, repackaged from the upstream release tarball (building
# Chromium from source takes hours). Same knobs as nixpkgs' google-chrome:
#
#   ardia.override { commandLineArgs = "--enable-features=VaapiVideoDecoder"; }
#
# NIXOS_OZONE_WL=1 in a Wayland session turns on native Wayland, as for
# every Chromium in nixpkgs.
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  bash,
  coreutils,
  gnugrep,
  xdg-utils,
  alsa-lib,
  at-spi2-atk,
  at-spi2-core,
  cairo,
  cups,
  dbus,
  expat,
  glib,
  gtk3,
  gtk4,
  libdrm,
  libGL,
  libgbm,
  libnotify,
  libpulseaudio,
  libsecret,
  libva,
  libx11,
  libxcb,
  libxcomposite,
  libxdamage,
  libxext,
  libxfixes,
  libxkbcommon,
  libxrandr,
  nspr,
  nss,
  pango,
  pipewire,
  systemd,
  vulkan-loader,
  commandLineArgs ? "",
}:

let
  sources = lib.importJSON ./sources.json;
  inherit (sources) version;
  release =
    sources.${stdenv.hostPlatform.system}
      or (throw "ardia: no upstream build for ${stdenv.hostPlatform.system}");

  # Opened with dlopen at run time, so autoPatchelf can't see them.
  runtimeLibs = [
    gtk3
    gtk4
    libGL
    libnotify
    libpulseaudio
    libsecret
    libva
    pipewire
    systemd
    vulkan-loader
  ];
in
stdenv.mkDerivation {
  pname = "ardia";
  inherit version;

  src = fetchurl { inherit (release) url hash; };
  sourceRoot = "ardia";

  nativeBuildInputs = [ autoPatchelfHook ];
  buildInputs = [
    alsa-lib
    at-spi2-atk
    at-spi2-core
    cairo
    cups
    dbus
    expat
    glib
    libdrm
    libgbm
    libx11
    libxcb
    libxcomposite
    libxdamage
    libxext
    libxfixes
    libxkbcommon
    libxrandr
    nspr
    nss
    pango
    stdenv.cc.cc.lib
    systemd
  ];

  # The Qt shims are only loaded on a Qt desktop, which brings Qt.
  autoPatchelfIgnoreMissingDeps = [
    "libQt5*"
    "libQt6*"
  ];
  # The `ardia` command is a Bun single-file executable: stripping cuts its payload.
  dontStrip = true;

  installPhase = ''
    runHook preInstall

    mkdir -p $out/bin $out/lib $out/share
    cp -r lib/ardia $out/lib/ardia
    cp -r share/applications share/icons $out/share/

    # Nix owns updates and the store is read-only. The setuid sandbox helper
    # can't be setuid in the store: Chromium uses user namespaces instead.
    rm $out/lib/ardia/{ardia-update,ardia-update-verify,linux-update.pem,chrome-sandbox}

    # The `ardia` command, ready to run rather than installed into $HOME.
    mkdir -p $out/lib/ardia-cli
    tar xzf lib/ardia/cli/ardia-cli-*-linux-x64.tar.gz -C $out/lib/ardia-cli --strip-components=1
    rm -r $out/lib/ardia/cli

    patchShebangs $out/lib/ardia/ardia-launch

    # Upstream's bin/ardia dispatch: a first argument that is a command word
    # (`ardia windows`) goes to the CLI, anything else (flags, URLs, files)
    # to the browser through ardia-launch, which checks the sandbox.
    cat > $out/bin/ardia <<EOF
    #!${bash}/bin/bash
    export PATH=${
      lib.makeBinPath [
        coreutils
        gnugrep
        xdg-utils
      ]
    }\''${PATH:+:\$PATH}
    export LD_LIBRARY_PATH=${lib.makeLibraryPath runtimeLibs}\''${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}
    if [[ \$# -gt 0 && "\$1" =~ ^[a-z][a-z0-9-]*\$ && ! -e "\$1" ]]; then
      exec $out/lib/ardia-cli/bin/ardia "\$@"
    fi
    exec $out/lib/ardia/ardia-launch \
      \''${NIXOS_OZONE_WL:+\''${WAYLAND_DISPLAY:+--ozone-platform-hint=auto --enable-features=WaylandWindowDecorations --enable-wayland-ime=true}} \
      ${commandLineArgs} "\$@"
    EOF
    chmod +x $out/bin/ardia

    substituteInPlace $out/share/applications/*.desktop \
      --replace-fail "Exec=ardia" "Exec=$out/bin/ardia"

    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    export HOME=$TMPDIR
    $out/lib/ardia/chrome --version
    $out/lib/ardia-cli/bin/ardia --version
    runHook postInstallCheck
  '';

  meta = {
    description = "Chromium browser with Arc's sidebar, Dia's polish and uBlock Origin";
    homepage = "https://ardia.dev";
    changelog = "https://github.com/ardia-browser/ardia/releases/tag/v${version}";
    license = lib.licenses.gpl3Only;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "ardia";
  };
}
