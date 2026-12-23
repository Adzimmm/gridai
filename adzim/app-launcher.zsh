#!/bin/zsh
# GridAI.app's main executable: sets up the Agent panel's folder and GridCraft's own settings folder, then becomes the
# app (exec, so the Dock, the menu bar and Quit belong to it). The Agent panel starts the brain itself and it inherits
# this environment: `gridcraft-cli mcp` finds the open window by the connection file in GRIDCRAFT_PROFILE_DIR, and
# ADZIM_DIR is the panel's consent (the ArtCraft Launcher's switch is not asked). Installed by adzim/make_app.sh as
# Contents/MacOS/GridAI.
CONTENTS=${0:A:h:h}
export GRIDCRAFT_PROFILE_DIR="$HOME/Library/Application Support/GridAI"
DIR="$GRIDCRAFT_PROFILE_DIR/adzim"
OUTDIR="$HOME/Adzim/GridAI"
export ADZIM_DIR="$DIR"

# Apps opened from Finder or Spotlight get a bare PATH: add the places claude, codex and python3 live
path=($HOME/.local/bin /opt/homebrew/bin /usr/local/bin $HOME/.npm-global/bin $HOME/.bun/bin $path)
export PATH

mkdir -p "$DIR" "$OUTDIR"; chmod 700 "$DIR"
# The Agent's file folders, once (the editor may change them in File › Options › Agents): it opens workbooks from
# anywhere in the home folder and saves to ~/Adzim/GridAI
if [[ ! -f "$GRIDCRAFT_PROFILE_DIR/agents.json" ]]; then
  python3 -c 'import json,sys; print(json.dumps({"readRoot": sys.argv[1], "writeRoot": sys.argv[2]}))' "$HOME" "$OUTDIR" \
    > "$GRIDCRAFT_PROFILE_DIR/agents.json"
fi
# GridAI is open already: hand the files over to it
if pgrep -f "$CONTENTS/MacOS/gridai-engine" >/dev/null 2>&1; then
  exec "$CONTENTS/MacOS/gridai-engine" "$@"
fi
# this app's own brain left from a crash (its pid file, written by the panel)
if [[ -s "$DIR/brain.pid" ]]; then
  BPID=$(<"$DIR/brain.pid")
  [[ $BPID == <-> ]] && ps -p $BPID -o command= 2>/dev/null | grep -qE '(agent_boot|kraf_otak)\.py' && kill $BPID 2>/dev/null
  rm -f "$DIR/brain.pid"
fi
# A fresh start begins with an empty chat (the brain clears it when the app quits, too)
print -r -- '{"lines": [], "busy": false, "status": ""}' > "$DIR/state.json"; print -r -- '{}' > "$DIR/sessions.json"
rm -f "$DIR"/inbox/*.json(N) "$DIR"/{clear,stop,login,login_cancel,logout,login.json}
exec "$CONTENTS/MacOS/gridai-engine" "$@" 2>> "$DIR/app.log"
