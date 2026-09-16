#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT=""
CSHARP_PROJECT=""
GENERATOR_PROJECT=""
CONFIGURATION="Debug"
RELEASE="false"
GODOT_EXECUTABLE=""
GODOT_IMPORT_TIMEOUT_SECONDS=180
GEN_COMMANDS=()
RELEASE_GEN_COMMANDS=(${FW_RELEASE_GEN_COMMANDS:-config_pack})

get_fw_toml_value() {
  local project_root="$1"
  local section="$2"
  local key="$3"
  local file="${project_root}/fw.toml"
  [[ -f "${file}" ]] || return 1
  awk -v section="${section}" -v key="${key}" '
    function trim(value) {
      gsub(/^[[:space:]]+/, "", value)
      gsub(/[[:space:]]+$/, "", value)
      return value
    }
    /^\s*\[/ {
      current=$0
      gsub(/^\s*\[/, "", current)
      gsub(/\]\s*$/, "", current)
      next
    }
    current == section {
      line=$0
      sub(/#.*/, "", line)
      eq=index(line, "=")
      if (eq == 0) {
        next
      }
      field=trim(substr(line, 1, eq - 1))
      if (field != key) {
        next
      }
      value=trim(substr(line, eq + 1))
      if (value ~ /^".*"$/) {
        sub(/^"/, "", value)
        sub(/"$/, "", value)
        print value
        exit
      }
    }
  ' "${file}"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --release)
      CONFIGURATION="Release"
      RELEASE="true"
      shift
      ;;
    --project-root|--root)
      PROJECT_ROOT="$2"
      shift 2
      ;;
    --csharp-project|--project)
      CSHARP_PROJECT="$2"
      shift 2
      ;;
    --generator-project)
      GENERATOR_PROJECT="$2"
      shift 2
      ;;
    --godot)
      GODOT_EXECUTABLE="${2:?--godot requires an executable}"
      shift 2
      ;;
    --godot-import-timeout-seconds)
      GODOT_IMPORT_TIMEOUT_SECONDS="${2:?missing import timeout}"
      shift 2
      ;;
    --manifest-path|--generator-manifest|--generator-package|--package|--lib-name|--bin-dir)
      shift 2
      ;;
    *)
      shift
      ;;
  esac
done

if [[ ! "$GODOT_IMPORT_TIMEOUT_SECONDS" =~ ^[1-9][0-9]*$ ]] || (( GODOT_IMPORT_TIMEOUT_SECONDS > 1800 )); then
  echo "Godot import timeout must be an integer from 1 to 1800 seconds" >&2
  exit 1
fi

source "$SCRIPT_DIR/project.sh"
PROJECT_ROOT="$(fw_project_root "$PROJECT_ROOT" "$(cd "$SCRIPT_DIR/.." && pwd)")"
EXPLICIT_CSHARP_PROJECT="$CSHARP_PROJECT"
if [[ -z "${CSHARP_PROJECT}" ]]; then
  CONFIGURED_CSHARP_PROJECT="$(get_fw_toml_value "${PROJECT_ROOT}" "dotnet" "game" || true)"
  if [[ -n "${CONFIGURED_CSHARP_PROJECT}" ]]; then
    CSHARP_PROJECT="${PROJECT_ROOT}/${CONFIGURED_CSHARP_PROJECT}"
  else
    CONFIGURED_PROJECT_NAME="$(get_fw_toml_value "${PROJECT_ROOT}" "project" "name" || true)"
    CSHARP_PROJECT="${PROJECT_ROOT}/${CONFIGURED_PROJECT_NAME:-Game}.csproj"
  fi
fi
if [[ -z "${GENERATOR_PROJECT}" ]]; then
  CONFIGURED_GENERATOR_PROJECT="$(get_fw_toml_value "${PROJECT_ROOT}" "dotnet" "fwgen" || true)"
  if [[ -n "${CONFIGURED_GENERATOR_PROJECT}" ]]; then
    GENERATOR_PROJECT="${PROJECT_ROOT}/${CONFIGURED_GENERATOR_PROJECT}"
  else
    GENERATOR_PROJECT="${PROJECT_ROOT}/fw/fwc/csharp/FwGen/FwGen.csproj"
  fi
fi

pushd "${PROJECT_ROOT}" >/dev/null
dotnet build "${GENERATOR_PROJECT}" --nologo --verbosity quiet
GAME_RUNTIME="$(dotnet run --no-build --project "${GENERATOR_PROJECT}" -- --root "${PROJECT_ROOT}" runtime --field game)"
if [[ "$GAME_RUNTIME" != csharp && "$GAME_RUNTIME" != gdscript ]]; then
  echo "FWC returned an invalid game runtime: $GAME_RUNTIME" >&2
  exit 1
fi
if [[ "$GAME_RUNTIME" == gdscript && -n "$EXPLICIT_CSHARP_PROJECT" ]]; then
  echo "--csharp-project is incompatible with the gdscript game runtime" >&2
  exit 1
fi
if [[ -v FW_GEN_COMMANDS ]]; then
  read -r -a GEN_COMMANDS <<<"$FW_GEN_COMMANDS"
else
  GENERATION_COMMANDS="$(dotnet run --no-build --project "${GENERATOR_PROJECT}" -- --root "${PROJECT_ROOT}" runtime --field generationCommands)"
  read -r -a GEN_COMMANDS <<<"${GENERATION_COMMANDS//$'\n'/ }"
fi
for command in "${GEN_COMMANDS[@]}"; do
  bash "${SCRIPT_DIR}/gen.sh" "${command}" \
    --project-root "${PROJECT_ROOT}" \
    --generator-project "${GENERATOR_PROJECT}"
done
if [[ "${RELEASE}" == "true" ]]; then
  for command in "${RELEASE_GEN_COMMANDS[@]}"; do
    bash "${SCRIPT_DIR}/gen.sh" "${command}" \
      --project-root "${PROJECT_ROOT}" \
      --generator-project "${GENERATOR_PROJECT}"
  done
fi
if [[ "$GAME_RUNTIME" == csharp ]]; then
  dotnet build "${CSHARP_PROJECT}" -c "${CONFIGURATION}"
else
  godot_candidates=()
  if [[ -n "$GODOT_EXECUTABLE" ]]; then
    godot_candidates+=("$GODOT_EXECUTABLE")
  else
    for variable in GODOT_BIN GODOT GODOT4; do
      if [[ -n "${!variable:-}" ]]; then godot_candidates+=("${!variable}"); fi
    done
    for candidate in godot godot4 godot_console godot_mono godot4_mono; do
      if command -v "$candidate" >/dev/null 2>&1; then godot_candidates+=("$(command -v "$candidate")"); fi
    done
  fi
  selected_godot=""
  for candidate in "${godot_candidates[@]}"; do
    if [[ -x "$candidate" ]] && "$candidate" --version; then selected_godot="$candidate"; break; fi
  done
  if [[ -z "$selected_godot" ]]; then echo "Godot was not found. Set GODOT_BIN or pass --godot." >&2; exit 1; fi
  if ! command -v timeout >/dev/null 2>&1; then echo "Godot import requires the timeout utility." >&2; exit 1; fi
  mkdir -p "$PROJECT_ROOT/.local/reports"
  import_log="$(mktemp "$PROJECT_ROOT/.local/reports/godot_import_XXXXXX.log")"
  if timeout "${GODOT_IMPORT_TIMEOUT_SECONDS}s" "$selected_godot" --headless --path "$PROJECT_ROOT" --log-file "$import_log" --import; then
    :
  else
    import_exit=$?
    echo "Godot import failed or timed out (exit $import_exit). Log: $import_log" >&2
    exit "$import_exit"
  fi
  if [[ ! -s "$import_log" ]] || grep -Eiq 'SCRIPT ERROR|Parse Error|Compile Error|Can.t run project|^ERROR:' "$import_log"; then
    echo "Godot import produced no log or reported errors. Log: $import_log" >&2
    exit 1
  fi
  if [[ ! -f "$PROJECT_ROOT/.godot/global_script_class_cache.cfg" ]]; then
    echo "Godot import produced no script class cache. Log: $import_log" >&2
    exit 1
  fi
  echo "FW_GDSCRIPT_BUILD_OK: imported project; log: $import_log"
fi
popd >/dev/null
