#!/bin/bash

# Atomically permutes Hyprland workspace IDs via two-phase change_id transitions
# while syncing Omarchy per-workspace layout modes and minimized-window tags.
#
# Usage: reorder-workspaces.sh [--dry-run] <oldId>:<newId> [<oldId>:<newId> ...]

set -euo pipefail

DRY_RUN=0
if [[ ${1:-} == "--dry-run" ]]; then
  DRY_RUN=1
  shift
fi

if [[ $# -lt 1 ]]; then
  echo "Usage: reorder-workspaces.sh [--dry-run] <oldId>:<newId> ..." >&2
  exit 2
fi

declare -a OLD_IDS=()
declare -a NEW_IDS=()
declare -A SEEN_OLD=()
declare -A SEEN_NEW=()
declare -A TARGET_OF=()
declare -A SOURCE_OF=()

for pair in "$@"; do
  if [[ ! $pair =~ ^([1-9][0-9]*):([1-9][0-9]*)$ ]]; then
    echo "reorder-workspaces.sh: invalid mapping '$pair' (expected oldId:newId)" >&2
    exit 2
  fi
  old_id="${BASH_REMATCH[1]}"
  new_id="${BASH_REMATCH[2]}"
  if [[ -n ${SEEN_OLD[$old_id]:-} ]]; then
    echo "reorder-workspaces.sh: duplicate source workspace '$old_id'" >&2
    exit 2
  fi
  if [[ -n ${SEEN_NEW[$new_id]:-} ]]; then
    echo "reorder-workspaces.sh: duplicate target workspace '$new_id'" >&2
    exit 2
  fi
  SEEN_OLD[$old_id]=1
  SEEN_NEW[$new_id]=1
  OLD_IDS+=("$old_id")
  NEW_IDS+=("$new_id")
  TARGET_OF[$old_id]="$new_id"
  SOURCE_OF[$new_id]="$old_id"
done

MODES_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/omarchy/workspace-layouts"
DEFAULT_MODE="dwindle"
if command -v omarchy-hyprland-workspace-layout-default >/dev/null 2>&1; then
  raw_def=$(omarchy-hyprland-workspace-layout-default 2>/dev/null || true)
  case "$raw_def" in
    dwindle|scrolling|floating) DEFAULT_MODE="$raw_def" ;;
  esac
fi

declare -A ALL_IDS=()
for id in "${OLD_IDS[@]}" "${NEW_IDS[@]}"; do
  ALL_IDS[$id]=1
done

declare -A OLD_MODE=()
declare -A OLD_HAS_FILE=()

for id in "${!ALL_IDS[@]}"; do
  mode_file="$MODES_DIR/$id.lua"
  if [[ -r $mode_file ]]; then
    parsed=$(sed -n 's/.*mode = "\([a-z]*\)".*/\1/p' "$mode_file" 2>/dev/null | head -n 1 || true)
    case "$parsed" in
      dwindle|scrolling|floating)
        OLD_MODE[$id]="$parsed"
        OLD_HAS_FILE[$id]=1
        ;;
      *)
        OLD_MODE[$id]="$DEFAULT_MODE"
        OLD_HAS_FILE[$id]=0
        ;;
    esac
  else
    OLD_MODE[$id]="$DEFAULT_MODE"
    OLD_HAS_FILE[$id]=0
  fi
done

# Build deterministic, strictly numeric/whitelisted Lua code for `hyprctl eval`.
LUA_CODE="local used = {}
local phase2 = {}
local tag_moves = {}
for _, win in ipairs(hl.get_windows()) do
  for _, tag in ipairs(win.tags or {}) do
"

for i in "${!OLD_IDS[@]}"; do
  old_id="${OLD_IDS[$i]}"
  new_id="${NEW_IDS[$i]}"
  if [[ $old_id != "$new_id" ]]; then
    LUA_CODE+="    if tag == 'omarchy-minimized-from-${old_id}' then
      tag_moves[#tag_moves + 1] = { window = win, old_tag = 'omarchy-minimized-from-${old_id}', new_tag = 'omarchy-minimized-from-${new_id}' }
    end
"
  fi
done

LUA_CODE+="  end
end
"

# Allocate temporary IDs and run Phase 1 (old -> tmp)
for i in "${!OLD_IDS[@]}"; do
  old_id="${OLD_IDS[$i]}"
  new_id="${NEW_IDS[$i]}"
  if [[ $old_id == "$new_id" ]]; then
    continue
  fi
  LUA_CODE+="local ws_${i} = hl.get_workspace(${old_id})
if ws_${i} then
  local tmp = 900001
  while hl.get_workspace(tmp) or used[tmp] do
    tmp = tmp + 1
  end
  used[tmp] = true
  hl.dispatch(hl.dsp.workspace.change_id({ workspace = '${old_id}', id = tmp }))
  phase2[#phase2 + 1] = { tmp = tmp, target = ${new_id} }
end
"
done

# Phase 2 (tmp -> target)
LUA_CODE+="for _, step in ipairs(phase2) do
  hl.dispatch(hl.dsp.workspace.change_id({ workspace = tostring(step.tmp), id = step.target }))
end
"

# Phase 3 (minimized-from tags)
LUA_CODE+="for _, move in ipairs(tag_moves) do
  local target_spec = 'address:' .. move.window.address
  hl.dispatch(hl.dsp.window.tag({ tag = '-' .. move.old_tag, window = target_spec }))
  hl.dispatch(hl.dsp.window.tag({ tag = '+' .. move.new_tag, window = target_spec }))
end
"

# Phase 4 (sync live Omarchy workspace modes only where incoming != previous effective mode)
for i in "${!NEW_IDS[@]}"; do
  new_id="${NEW_IDS[$i]}"
  old_id="${SOURCE_OF[$new_id]}"
  incoming_mode="${OLD_MODE[$old_id]}"
  previous_mode="${OLD_MODE[$new_id]}"
  if [[ $incoming_mode != "$previous_mode" ]]; then
    LUA_CODE+="if o and o.workspace_mode then
  o.workspace_mode({ workspace = '${new_id}', mode = '${incoming_mode}' })
end
"
  fi
done

LUA_CODE+="return 'ok'"

if (( DRY_RUN )); then
  echo "--- LUA ---"
  printf '%s\n' "$LUA_CODE"
  echo "--- DISK ---"
  for new_id in "${NEW_IDS[@]}"; do
    old_id="${SOURCE_OF[$new_id]}"
    incoming_mode="${OLD_MODE[$old_id]}"
    incoming_file="${OLD_HAS_FILE[$old_id]}"
    if [[ $incoming_file == "1" && $incoming_mode != "$DEFAULT_MODE" ]]; then
      echo "SET $MODES_DIR/${new_id}.lua -> ${incoming_mode}"
    elif [[ $incoming_file == "1" ]]; then
      echo "SET $MODES_DIR/${new_id}.lua -> ${incoming_mode}"
    else
      echo "REMOVE $MODES_DIR/${new_id}.lua (default=${DEFAULT_MODE})"
    fi
  done
  exit 0
fi

hyprctl eval "$LUA_CODE" >/dev/null

# Stage and atomically update Omarchy per-workspace mode files
mkdir -p "$MODES_DIR"
declare -a STAGED_FILES=()
cleanup_staging() {
  for f in "${STAGED_FILES[@]:-}"; do
    rm -f "$f" 2>/dev/null || true
  done
}
trap cleanup_staging EXIT

for new_id in "${NEW_IDS[@]}"; do
  old_id="${SOURCE_OF[$new_id]}"
  incoming_mode="${OLD_MODE[$old_id]}"
  incoming_file="${OLD_HAS_FILE[$old_id]}"
  target_file="$MODES_DIR/$new_id.lua"
  if [[ $incoming_file == "1" || $incoming_mode != "$DEFAULT_MODE" ]]; then
    staged="$MODES_DIR/.reorder.$$.$new_id.lua"
    STAGED_FILES+=("$staged")
    printf 'o.workspace_mode({ workspace = "%s", mode = "%s" })\n' "$new_id" "$incoming_mode" >"$staged"
    mv -f "$staged" "$target_file"
  else
    rm -f "$target_file"
  fi
done

if command -v omarchy-shell >/dev/null 2>&1; then
  omarchy-shell -q omarchy.workspaces refresh >/dev/null 2>&1 || true
fi
