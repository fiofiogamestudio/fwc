#!/usr/bin/env bash
fw_project_root() {
  local requested="$1" framework="$2" route="${3:-fw/fwc}" candidate part
  local -a route_parts
  if [[ -n "$requested" ]]; then (cd "$requested" && pwd); return; fi
  candidate="$(dirname "$framework")"
  while [[ "$candidate" != / ]]; do
    if [[ -f "$candidate/fw.toml" || -f "$candidate/project.godot" ]]; then printf '%s\n' "$candidate"; return; fi
    candidate="$(dirname "$candidate")"
  done
  candidate="$framework"
  IFS='/' read -r -a route_parts <<<"$route"
  for part in "${route_parts[@]}"; do candidate="$(dirname "$candidate")"; done
  printf '%s\n' "$candidate"
}
