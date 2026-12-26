#!/bin/zsh
# Build GridAI.app (GridCraft, the AdzimKraf fork, with the Agent panel) and install it, so it shows in Spotlight and
# Launchpad.
#   adzim/make_app.sh [--skip-build] [--dest /Applications] [--arch arm64|universal] [--stage DIR]
# --stage only leaves the finished app in DIR, for other Macs (adzim/installer/build-mac.sh): nothing is installed here.
# Signed ad hoc, for this Mac only, unless MACOS_SIGN_IDENTITY is set. Low parallelism, for an 8 GB Mac.
set -e
ROOT=${0:A:h:h}
SKIP=build; DEST=/Applications; ARCH=""; STAGE=""
while (( $# )); do
  case $1 in --skip-build) SKIP=skip;; --dest) DEST=$2; shift;; --arch) ARCH=$2; shift;; --stage) STAGE=$2; shift;; *) echo "unknown argument: $1"; exit 2;; esac; shift
done
cd "$ROOT"
export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:$PATH"
. "$ROOT/adzim/installer/mac-common.sh"
mac_check_brain kraf_otak.py
mac_build_flags "$ROOT"
export CARGO_BUILD_JOBS=${CARGO_BUILD_JOBS:-2}
mac_build "$ARCH" "-p gridcraft -p gridcraft-cli" gridcraft gridcraft-cli $SKIP
VERSION=$(sed -n 's/^version *= *"\(.*\)"/\1/p' Cargo.toml | head -1)
SHA=$(git rev-parse HEAD)
NAME=GridAI; BUNDLE_ID=my.adzim.gridkraf
WORK=$ROOT/target/gridai-app; APP="$WORK/$NAME.app"
rm -rf "$WORK"; mkdir -p "$APP"/Contents/{MacOS,Resources/adzim}

# the launcher (sets up the Agent panel's folders) is the bundle's executable; it execs the engine
cp "$MAC_BIN"/gridcraft "$APP/Contents/MacOS/gridai-engine"
cp adzim/app-launcher.zsh "$APP/Contents/MacOS/$NAME"
chmod 755 "$APP/Contents/MacOS/$NAME"
cp "$MAC_BIN"/gridcraft-cli "$APP/Contents/MacOS/gridcraft-cli"
mac_copy_brain "$APP/Contents/Resources/adzim"   # shared by all the apps (adzim-agent, beside this repo)
cp adzim/GRIDAI.md "$APP/Contents/Resources/adzim/"
cp adzim/brand/GridAI.icns "$APP/Contents/Resources/$NAME.icns"
for f in README.md LICENSE-MIT LICENSE-APACHE NOTICE ATTRIBUTION.md; do [[ -f $f ]] && cp $f "$APP/Contents/Resources/"; done
BUILD_JSON="{\"version\": \"$VERSION\", \"commit\": \"$SHA\", \"branch\": \"$(git rev-parse --abbrev-ref HEAD)\", \"repo\": \"$(mac_repo_field "$ROOT" "$STAGE")\", \"built\": \"$(date -u +%Y-%m-%dT%H:%M:%SZ)\""
print -r -- "$BUILD_JSON}" > "$APP/Contents/Resources/adzim-build.json"
print -r -- "$BUILD_JSON, \"app_name\": \"$NAME\", \"port\": 0, \"engine\": \"gridai-engine\"}" > "$APP/Contents/Resources/adzim/build.json"
python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$APP/Contents/Resources/adzim/build.json"
# GridCraft's Info.plist, as GridAI
sed -e "s/@VERSION@/$VERSION/g" -e "s/@SHORT_VERSION@/${VERSION%%-*}/g" -e "s/@BUILD_SHA@/$SHA/g" \
    -e "s|<string>ai.storyteller.gridcraft</string>|<string>$BUNDLE_ID</string>|" \
    -e "s|<string>GridCraft</string>|<string>$NAME</string>|g" \
    -e 's|Copyright © the GridCraft authors.|GridAI (AdzimKraf), built on GridCraft © the GridCraft authors.|' \
    -e 's|UTExportedTypeDeclarations|UTImportedTypeDeclarations|' \
    packaging/macos/Info.plist.in > "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist" >/dev/null
printf 'APPL????' > "$APP/Contents/PkgInfo"
xattr -cr "$APP"
mac_sign "$APP/Contents/MacOS/gridcraft-cli"
mac_build_menubar "$APP/Contents/MacOS" "$ARCH"
mac_sign "$APP/Contents/MacOS/agent-menubar"
mac_sign --entitlements packaging/macos/entitlements.plist "$APP/Contents/MacOS/gridai-engine"
mac_sign --entitlements packaging/macos/entitlements.plist "$APP"
codesign --verify --strict "$APP"
if [[ -n $STAGE ]]; then
  mkdir -p "$STAGE"; rm -rf "$STAGE/GridAI.app"; ditto "$APP" "$STAGE/GridAI.app"
  echo "Made $STAGE/GridAI.app ($VERSION)"; exit 0
fi

[[ -d "$DEST/$NAME.app" ]] && rm -rf "$DEST/$NAME.app"
ditto "$APP" "$DEST/$NAME.app"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST/$NAME.app"
echo "Installed $DEST/$NAME.app ($VERSION, ${SHA:0:7})"
