#!/bin/bash
# Pinta 2.1.2 (GTK 3) as an AppImage: Pinta-2.1.2-x86_64.AppImage. An app, not a Gobo package: installed through
# Settings > Software > Installed apps > Install... > AppImage..., nothing in the system image changes.
#   - Pinta 2.1.2 (MIT), the project's own release tarball (github.com/PintaProject/Pinta releases), no source change.
#   - Built with Microsoft's .NET 8 SDK (official tarball; only for building, not shipped) as a self-contained
#     linux-x64 publish: the .NET 8 runtime (MIT) is inside the AppImage. NuGet packages (GtkSharp & co., NGettext,
#     ParagonClipper, SharpZipLib, Tmds.DBus, the linux-x64 runtime pack) come from nuget.org at restore time.
#   - ICU 78.3 (Unicode licence), the official unicode-org binary build (Ubuntu 22.04, glibc 2.35), bundled and loaded
#     as .NET "app-local ICU", so globalization works in the user's language on any system.
#   - GTK 3 and the rest of the desktop libraries come from the system (not bundled), so Pinta follows the system's
#     GTK theme.
#   - AppImage made with appimagetool 1.9.1 and the type2 runtime 20251108 (AppImage project's own releases).
# Runs as root on a GoboLinux system with network access (the lab: GoboBuild-D's live session, see HANDOFF.md
# "2026-12-08: Pinta 2.1 AppImage"). Sources in $SRC, output in $OUT, scratch in $WORK (lib.sh defaults).
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/lib.sh"
V=2.1.2 SDK=8.0.428 ICU=78.3
need pinta-$V.tar.gz 66d34f432fa4b25b2111ac0dd77d766fb543406a1a039e48c218e9c7ff3ac478
need dotnet-sdk-$SDK-linux-x64.tar.gz 6f8b64ef9644b11bcab6748ebfec088d2ae4868df26204bb2354c3ada0f09cbe
need icu4c-$ICU-Ubuntu22.04-x64.tgz 9c8abe58a20cf82ea22341d8125272094f7fca2414173cbc2d8742feb84566a2
need appimagetool-x86_64.AppImage ed4ce84f0d9caff66f50bcca6ff6f35aae54ce8135408b3fa33abfc3cb384eb0
need runtime-x86_64 2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d

# the SDK, private to this build (not installed anywhere)
D=$WORK/dotnet
rm -rf "$D" && mkdir -p "$D" && tar xzf "$SRC/dotnet-sdk-$SDK-linux-x64.tar.gz" -C "$D"
export DOTNET_ROOT=$D PATH=$D:$PATH HOME=$WORK/home NUGET_PACKAGES=$WORK/nuget \
   DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1 DOTNET_SKIP_FIRST_TIME_EXPERIENCE=1 \
   DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1   # the SDK itself needs no ICU
mkdir -p "$HOME"

unpack pinta-$V.tar.gz pinta-$V
A=$WORK/Pinta.AppDir L=$WORK/Pinta.AppDir/usr/lib/pinta
rm -rf "$A" && mkdir -p "$L" "$A/usr/share/applications"
dotnet publish Pinta/Pinta.csproj -c Release -r linux-x64 --self-contained true -p:BuildTranslations=true \
   -p:DebugType=none -p:DebugSymbols=false -o "$L" > "$WORK/pinta-publish.log" 2>&1 ||
   { grep -m 10 -i ' error ' "$WORK/pinta-publish.log"; tail -n 30 "$WORK/pinta-publish.log"; exit 1; }
rm -f "$L"/*.pdb
# Pinta in $prefix/lib/pinta reads translations and its own icons from $prefix/share (SystemManager.cs), as installed
# by upstream's installer/linux/install.proj
for d in locale icons; do [ -d "$L/$d" ] && { cp -a "$L/$d" "$A/usr/share/" && rm -rf "${L:?}/$d"; }; done
[ -d "$A/usr/share/locale/pl/LC_MESSAGES" ] || { echo "no translations were built"; exit 1; }

# ICU 78 next to the program; .NET loads it as app-local ICU (AppRun sets the version)
rm -rf "$WORK/icu" && mkdir -p "$WORK/icu" && tar xzf "$SRC/icu4c-$ICU-Ubuntu22.04-x64.tgz" -C "$WORK/icu"
for n in uc i18n data; do
   cp "$WORK/icu/icu/usr/local/lib/libicu$n.so.$ICU" "$L/"
   ln -sf "libicu$n.so.$ICU" "$L/libicu$n.so.${ICU%%.*}"
done
cp "$WORK/icu/icu/usr/local/share/icu/$ICU/LICENSE" "$A/usr/share/ICU-LICENSE" 2>/dev/null ||
   cp "$(find "$WORK/icu" -name LICENSE | head -n 1)" "$A/usr/share/ICU-LICENSE"
mkdir -p "$A/usr/share/doc/pinta"
cp license-mit.txt license-pdn.txt readme.md "$A/usr/share/doc/pinta/"
mv "$A/usr/share/ICU-LICENSE" "$A/usr/share/doc/pinta/ICU-LICENSE"
cp "$D/LICENSE.txt" "$A/usr/share/doc/pinta/DOTNET-LICENSE.txt"
cp "$D/ThirdPartyNotices.txt" "$A/usr/share/doc/pinta/DOTNET-ThirdPartyNotices.txt" 2>/dev/null || true

# icons: the app icon at every size upstream ships, + the top-level ones appimagetool and Settings read
cp -a Pinta.Resources/icons/hicolor "$A/usr/share/icons/" 2>/dev/null || { mkdir -p "$A/usr/share/icons"; cp -a Pinta.Resources/icons/hicolor "$A/usr/share/icons/"; }
cp Pinta.Resources/icons/hicolor/scalable/apps/pinta.svg "$A/pinta.svg"
cp Pinta.Resources/icons/hicolor/96x96/apps/pinta.png "$A/.DirIcon"

# desktop file: upstream's, English strings (the _ marks are intltool's), started through the AppImage
sed -e 's/^_//' -e '/^TryExec=/d' -e '/^X-GNOME-FullName=/d' xdg/pinta.desktop.in > "$A/usr/share/applications/pinta.desktop"
echo "X-AppImage-Version=$V" >> "$A/usr/share/applications/pinta.desktop"
cp "$A/usr/share/applications/pinta.desktop" "$A/pinta.desktop"
grep -q '^Name=Pinta$' "$A/pinta.desktop" && grep -q '^Exec=pinta %F$' "$A/pinta.desktop" || { echo "desktop file?"; exit 1; }

# AppStream metadata (for software catalogs such as AppImageHub): upstream's file with the intltool marks removed,
# its screenshots replaced by this AppImage's own (apps/pinta/appstream-screenshots.xml) and one paragraph saying
# who made this build
mkdir -p "$A/usr/share/metainfo"
awk -v shots="$here/pinta/appstream-screenshots.xml" '
   /<screenshots>/ { while ((getline l < shots) > 0) print l; skip = 1; next }
   skip { if (/<\/screenshots>/) skip = 0; next }
   { gsub(/<_p>/, "<p>"); gsub(/<\/_p>/, "</p>"); print }
   /<\/p>/ && !noted { noted = 1
      print "    <p>"
      print "      This AppImage is an unofficial build of Pinta 2.1.2 (the GTK 3 version), made by the GoboRefined"
      print "      project, not by the Pinta developers. It contains the .NET 8 runtime and uses the GTK 3 of the system."
      print "    </p>" }
' xdg/pinta.appdata.xml.in |
# so that appstreamcli validate passes (AppImageHub requires it): a reverse-DNS id (the one of Pinta's Flathub package),
# no GNOME kudos, no dead FAQ link, the bug tracker Pinta uses now
sed -e 's#<id>pinta.desktop</id>#<id>com.github.PintaProject.Pinta</id>#' -e '/<kudos>/,/<\/kudos>/d' \
    -e '/type="faq"/d' -e 's#https://bugs.launchpad.net/pinta#https://github.com/PintaProject/Pinta/issues#' \
    > "$A/usr/share/metainfo/com.github.PintaProject.Pinta.appdata.xml"
X=$A/usr/share/metainfo/com.github.PintaProject.Pinta.appdata.xml
grep -q 'files.goborefined.org/apps/screenshots/pinta-2.1.2-ubuntu' "$X" && grep -q 'unofficial build' "$X" &&
   grep -q '<id>com.github.PintaProject.Pinta</id>' "$X" && ! grep -qE '<_|kudo|faq' "$X" || { echo "appdata file?"; exit 1; }
if command -v xmllint > /dev/null; then xmllint --noout "$X" || exit 1; fi

cat > "$A/AppRun" << EOF
#!/bin/sh
# Pinta $V AppImage: .NET runtime and ICU $ICU inside, GTK 3 from the system
HERE=\$(dirname "\$(readlink -f "\$0")")
export LD_LIBRARY_PATH="\$HERE/usr/lib/pinta\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}"
export DOTNET_SYSTEM_GLOBALIZATION_APPLOCALICU=$ICU
export DOTNET_CLI_TELEMETRY_OPTOUT=1
exec "\$HERE/usr/lib/pinta/Pinta" "\$@"
EOF
chmod 755 "$A/AppRun" "$L/Pinta"
chmod -R u+rwX,go+rX,go-w "$A"

# appimagetool runs from its own extracted copy (no FUSE needed here); the runtime is the pinned file (no download)
T=$WORK/appimagetool && rm -rf "$T" && mkdir -p "$T" && cp "$SRC/appimagetool-x86_64.AppImage" "$SRC/runtime-x86_64" "$T/"
chmod 755 "$T/appimagetool-x86_64.AppImage"
f=$OUT/Pinta-$V-x86_64.AppImage
rm -f "$f"
( cd "$T" && ARCH=x86_64 ./appimagetool-x86_64.AppImage --appimage-extract-and-run --no-appstream \
   --runtime-file "$T/runtime-x86_64" "$A" "$f" ) > "$WORK/appimagetool.log" 2>&1 ||
   { tail -n 30 "$WORK/appimagetool.log"; exit 1; }
chmod 755 "$f"
ls -l "$f"
( cd "$OUT" && sha256sum "${f##*/}" | tee "${f##*/}.sha256" )
du -sh "$A" | sed 's/^/unpacked size: /'
