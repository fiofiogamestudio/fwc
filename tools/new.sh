#!/usr/bin/env bash
set -euo pipefail

NAME=""
PROJECT_ROOT=""
GENERATOR_PROJECT=""
FRAMEWORK_PATH="fw/fwc"
FRAMEWORK_PATH_SET=0
RUNTIME=""
FORCE=0

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --name)
      NAME="$2"
      shift 2
      ;;
    --project-root|--root)
      PROJECT_ROOT="$2"
      shift 2
      ;;
    --generator-project)
      GENERATOR_PROJECT="$2"
      shift 2
      ;;
    --framework-path)
      FRAMEWORK_PATH="$2"
      FRAMEWORK_PATH_SET=1
      shift 2
      ;;
    --runtime)
      RUNTIME="${2:?--runtime requires csharp or gdscript}"
      if [[ "$RUNTIME" != csharp && "$RUNTIME" != gdscript ]]; then
        echo "--runtime must be csharp or gdscript" >&2
        exit 1
      fi
      shift 2
      ;;
    --force)
      FORCE=1
      shift
      ;;
    *)
      echo "unknown argument: $1" >&2
      exit 1
      ;;
  esac
done

FRAMEWORK_PATH="${FRAMEWORK_PATH//\\//}"
IFS='/' read -r -a path_parts <<<"$FRAMEWORK_PATH"
if [[ -z "$FRAMEWORK_PATH" || "$FRAMEWORK_PATH" == */ ]]; then
  echo "framework path must be project-relative without traversal" >&2
  exit 1
fi
for part in "${path_parts[@]}"; do
  if [[ ! "$part" =~ ^[A-Za-z0-9_.\ -]+$ || "$part" == . || "$part" == .. || "$part" == *' ' || "$part" == *. ]]; then
    echo "framework path must be project-relative without traversal or shell metacharacters" >&2
    exit 1
  fi
done

source "$SCRIPT_DIR/project.sh"
PROJECT_ROOT="$(fw_project_root "$PROJECT_ROOT" "$(cd "$SCRIPT_DIR/.." && pwd)" "$FRAMEWORK_PATH")"

if [[ -z "$GENERATOR_PROJECT" ]]; then
  GENERATOR_PROJECT="$SCRIPT_DIR/../csharp/FwGen/FwGen.csproj"
fi

pushd "$PROJECT_ROOT" >/dev/null
ARGS=(
  run
  --project "$GENERATOR_PROJECT"
  --
  --root "$PROJECT_ROOT"
  craft
  fw-new
)
if [[ "$FRAMEWORK_PATH_SET" -eq 1 ]]; then ARGS+=(--framework-path "$FRAMEWORK_PATH"); fi
if [[ -n "$NAME" ]]; then
  ARGS+=(--name "$NAME")
fi
if [[ -n "$RUNTIME" ]]; then
  ARGS+=(--runtime "$RUNTIME")
fi
if [[ "$FORCE" -eq 1 ]]; then
  ARGS+=(--force)
fi
dotnet "${ARGS[@]}"
popd >/dev/null
