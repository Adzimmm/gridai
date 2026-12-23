#!/bin/zsh
# Build GridAI.app (GridCraft, the AdzimKraf fork, with the Agent panel) and install it, so it shows in Spotlight and
# Launchpad.
#   adzim/make_app.sh [--skip-build] [--dest /Applications]
# Signed ad hoc: for this Mac only. Low parallelism, for an 8 GB Mac.
set -e
ROOT=${0:A:h:h}
SKIP=0; DEST=/Applications
while (( $# )); do
  case $1 in --skip-build) SKIP=1;; --dest) DEST=$2; shift;; *) echo "unknown argument: $1"; exit 2;; esac; shift
done
cd "$ROOT"
export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:$PATH"
(( SKIP )) || CARGO_BUILD_JOBS=2 cargo build --release -p gridcraft -p gridcraft-cli
VERSION=$(sed -n 's/^version *= *"\(.*\)"/\1/p' Cargo.toml | head -1)
SHA=$(git rev-parse HEAD)
NAME=GridAI; BUNDLE_ID=my.adzim.gridkraf
WORK=$ROOT/target/gridai-app; APP="$WORK/$NAME.app"
rm -rf "$WORK"; mkdir -p "$APP"/Contents/{MacOS,Resources/adzim}

# the launcher (sets up the Agent panel's folders) is the bundle's executable; it execs the engine
cp target/release/gridcraft "$APP/Contents/MacOS/gridai-engine"
cp adzim/app-launcher.zsh "$APP/Contents/MacOS/$NAME"
chmod 755 "$APP/Contents/MacOS/$NAME"
cp target/release/gridcraft-cli "$APP/Contents/MacOS/gridcraft-cli"
cp ../adzim-agent/brain/{kraf_otak.py,agent_jobs.py,agent_login.py,agent_pictures.py} adzim/GRIDAI.md "$APP/Contents/Resources/adzim/"   # the brain is shared (adzim-agent, beside this repo)
cp adzim/brand/GridAI.icns "$APP/Contents/Resources/$NAME.icns"
for f in README.md LICENSE-MIT LICENSE-APACHE NOTICE ATTRIBUTION.md; do [[ -f $f ]] && cp $f "$APP/Contents/Resources/"; done
BUILD_JSON="{\"version\": \"$VERSION\", \"commit\": \"$SHA\", \"branch\": \"$(git rev-parse --abbrev-ref HEAD)\", \"repo\": \"$ROOT\", \"built\": \"$(date -u +%Y-%m-%dT%H:%M:%SZ)\""
print -r -- "$BUILD_JSON}" > "$APP/Contents/Resources/adzim-build.json"
print -r -- "$BUILD_JSON, \"app_name\": \"$NAME\", \"engine\": \"gridai-engine\"}" > "$APP/Contents/Resources/adzim/build.json"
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
codesign --force --sign - "$APP/Contents/MacOS/gridcraft-cli"
codesign --force --sign - --entitlements packaging/macos/entitlements.plist "$APP/Contents/MacOS/gridai-engine"
codesign --force --sign - --entitlements packaging/macos/entitlements.plist "$APP"
codesign --verify --strict "$APP"

[[ -d "$DEST/$NAME.app" ]] && rm -rf "$DEST/$NAME.app"
ditto "$APP" "$DEST/$NAME.app"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST/$NAME.app"
echo "Installed $DEST/$NAME.app ($VERSION, ${SHA:0:7})"
