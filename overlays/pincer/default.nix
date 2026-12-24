_:
let
  version = "1.5";
  rev = "8508d0da57daf7703f7a9b499435e25cd3b663dd";
in
{
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        system = prev.stdenv.hostPlatform.system;
        infoPlist = prev.lib.generators.toPlist { escape = true; } {
          CFBundleDevelopmentRegion = "en";
          CFBundleDisplayName = "Pincer";
          CFBundleExecutable = "Pincer";
          CFBundleIconFile = "AppIcon";
          CFBundleIconName = "AppIcon";
          CFBundleIdentifier = "chat.pincer.mac";
          CFBundleInfoDictionaryVersion = "6.0";
          CFBundleName = "Pincer";
          CFBundlePackageType = "APPL";
          CFBundleShortVersionString = version;
          CFBundleVersion = "1";
          CFBundleURLTypes = [
            {
              CFBundleTypeRole = "Viewer";
              CFBundleURLName = "chat.pincer.open";
              CFBundleURLSchemes = [ "pincer" ];
            }
          ];
          LSApplicationCategoryType = "public.app-category.social-networking";
          LSMinimumSystemVersion = "15.0";
          NSAppTransportSecurity.NSAllowsArbitraryLoadsInWebContent = true;
          NSBonjourServices = [ "_openclaw-gw._tcp" ];
          NSCalendarsFullAccessUsageDescription = "Let this Gateway read your upcoming events, only when you turn on device mode for it.";
          NSContactsUsageDescription = "Let this Gateway search your contacts by name, only when you turn on device mode for it.";
          NSHighResolutionCapable = true;
          NSLocalNetworkUsageDescription = "Pincer looks for OpenClaw Gateways on your network.";
          NSLocationUsageDescription = "Share your device location as context for your agent, separate from message text, only when you enable location sharing. If you turn on device mode, also answer location requests from this Gateway's agents while Pincer is open.";
          NSMicrophoneUsageDescription = "Dictate messages to your agents.";
          NSPrincipalClass = "NSApplication";
          NSRemindersFullAccessUsageDescription = "Let this Gateway read your reminders, only when you turn on device mode for it.";
          NSSpeechRecognitionUsageDescription = "Turn what you say into text in the message box. Pincer never sends it on its own.";
          NSUserActivityTypes = [ "chat.pincer.chat" ];
        };
        entitlements = prev.writeText "pincer.entitlements" ''
          <?xml version="1.0" encoding="UTF-8"?>
          <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
          <plist version="1.0">
          <dict>
            <key>com.apple.security.network.client</key><true/>
            <key>com.apple.security.device.audio-input</key><true/>
            <key>com.apple.security.personal-information.location</key><true/>
            <key>com.apple.security.personal-information.calendars</key><true/>
            <key>com.apple.security.personal-information.addressbook</key><true/>
          </dict>
          </plist>
        '';
        sqliteOverlay = prev.writeText "pincer-sqlite-vfs.json" (
          builtins.toJSON {
            version = 0;
            roots = [
              {
                name = "${prev.apple-sdk_27.sdkroot}/usr/include/sqlite3.h";
                type = "file";
                external-contents = "${prev.sqlite.dev}/include/sqlite3.h";
              }
              {
                name = "${prev.apple-sdk_27.sdkroot}/usr/include/sqlite3ext.h";
                type = "file";
                external-contents = "${prev.sqlite.dev}/include/sqlite3ext.h";
              }
            ];
          }
        );
        passthru = rec {
          autoUpdate = false;
          updateGroup = "pincer";
          updateFilename = "overlays/pincer/default.nix";
          updateUrl = "https://github.com/hartra344/pincer";
          updateRegex = ''(?m)^\s*MARKETING_VERSION:\s*"(?P<version>[0-9.]+)"'';
          updateBranch = "main";
          updateVersionFile = "project.yml";
          updateScript = [
            "${prev.python3}/bin/python3"
            "${../../scripts/update-version.py}"
            updateFilename
            system
          ];
        };
      in
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
        pincer = prev.stdenv.mkDerivation {
          pname = "pincer";
          inherit version;
          src = prev.fetchFromGitHub {
            owner = "hartra344";
            repo = "pincer";
            inherit rev;
            hash = "sha256-HfWcXkofJJSERSpDe/tl5P7ovppQ8wO6+aZSem+l/CQ=";
          };
          __structuredAttrs = true;
          strictDeps = true;
          nativeBuildInputs = with prev; [
            swift
            swiftpm
            actool
            open-apple-macros
            rcodesign
          ];
          buildInputs = with prev; [
            (darwinMinVersionHook "15.0")
            sqlite
          ];
          env.MACOSX_DEPLOYMENT_TARGET = "15.0";
          patches = [ ../../patches/pincer/nixpkgs-swift-compat.patch ];
          # SwiftPM's xcstringstool is Xcode-only; the catalog's keys are the English strings.
          # The Nixpkgs SDK omits sqlite3.h; expose the Nix SQLite headers through a VFS overlay.
          postPatch = ''
            rm Sources/PincerUI/Resources/Localizable.xcstrings
          '';
          swiftpmFlags = [
            "--product"
            "PincerMacDev"
            "-Xswiftc"
            "-Xfrontend"
            "-Xswiftc"
            "-enable-cross-import-overlays"
            "-Xcc"
            "-ivfsoverlay"
            "-Xcc"
            "${sqliteOverlay}"
            "-Xswiftc"
            "-external-plugin-path"
            "-Xswiftc"
            "${prev.open-apple-macros}/lib/swift/host/plugins#${prev.open-apple-macros}/libexec/swift/plugins/OpenAppleMacrosServer"
          ];
          doCheck = false;
          installPhase = ''
            runHook preInstall

            app="$out/Applications/Pincer.app"
            mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
            binPath="$(swiftpmBinPath)"
            install -Dm755 "$binPath/PincerMacDev" "$app/Contents/MacOS/Pincer"
            for bundle in "$binPath"/*.bundle; do
              [ -e "$bundle" ] && cp -R "$bundle" "$app/Contents/Resources/"
            done

            printf '%s' ${prev.lib.escapeShellArg infoPlist} > "$app/Contents/Info.plist"
            printf 'APPL????' > "$app/Contents/PkgInfo"
            actool --compile "$app/Contents/Resources" \
              --platform macosx \
              --minimum-deployment-target 15.0 \
              --app-icon AppIcon \
              --output-partial-info-plist "$TMPDIR/icon-partial-info.plist" \
              Apps/Shared/AppIcon.icon

            mkdir -p "$out/bin"
            printf '#!/bin/sh\nexec /usr/bin/open -a "%s/Applications/Pincer.app" --args "$@"\n' "$out" > "$out/bin/pincer"
            chmod +x "$out/bin/pincer"

            runHook postInstall
          '';
          postFixup = ''
            ${prev.lib.getExe prev.rcodesign} sign \
              --code-signature-flags runtime \
              --entitlements-xml-file ${entitlements} \
              "$out/Applications/Pincer.app"
          '';
          passthru = passthru // {
            mainProgram = "pincer";
          };
          meta = {
            description = "Native macOS and iOS client for OpenClaw";
            homepage = "https://www.pincerchat.dev/";
            license = prev.lib.licenses.mit;
            platforms = [ "aarch64-darwin" ];
            mainProgram = "pincer";
            sourceProvenance = [ prev.lib.sourceTypes.fromSource ];
          };
        };
      }
    )
  ];
}
