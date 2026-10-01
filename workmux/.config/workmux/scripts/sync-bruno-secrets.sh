#!/usr/bin/env bash
# Copies Bruno secret entries from the main project checkout into a new worktree
# path in ~/Library/Application Support/Bruno/secrets.json.
#
# Called by workmux post_create. Requires: jq
#
# Env vars provided by workmux:
#   WM_PROJECT_ROOT  — absolute path of the main checkout
#   WM_WORKTREE_PATH — absolute path of the new worktree

set -euo pipefail

SECRETS_FILE="$HOME/Library/Application Support/Bruno/secrets.json"

if [[ ! -f "$SECRETS_FILE" ]]; then
  exit 0
fi

if ! command -v jq &>/dev/null; then
  echo "sync-bruno-secrets: jq not found, skipping Bruno secret sync" >&2
  exit 0
fi

if [[ -z "${WM_PROJECT_ROOT:-}" || -z "${WM_WORKTREE_PATH:-}" ]]; then
  exit 0
fi

# Find all Bruno collection subdirs under the main checkout that have secrets
main_collections=$(jq -r --arg root "$WM_PROJECT_ROOT" '
  .collections[] | select(.path | startswith($root)) | .path
' "$SECRETS_FILE")

if [[ -z "$main_collections" ]]; then
  exit 0
fi

tmp=$(mktemp)

# Single-pass transform: for each collection under $WM_PROJECT_ROOT that has
# no non-empty secrets at its worktree path equivalent, remove any stale
# worktree entry and append a fresh copy with the path rewritten.
jq --arg root "$WM_PROJECT_ROOT" --arg wt "$WM_WORKTREE_PATH" '
  # Build a set of worktree paths that already have secrets populated
  (
    [
      .collections[]
      | select(.path | startswith($wt))
      | select(
          any(.environments[]?; any(.secrets[]?; .value != ""))
        )
      | .path
    ] | unique
  ) as $populated |

  # For each main-root collection not already populated in the worktree,
  # compute its worktree counterpart path
  (
    [
      .collections[]
      | select(.path | startswith($root))
      | .path as $main_path
      | ($wt + ($main_path | ltrimstr($root))) as $wt_path
      | select($wt_path | IN($populated[]) | not)
      | { main: $main_path, wt: $wt_path }
    ]
  ) as $to_sync |

  if ($to_sync | length) == 0 then .
  else
    # Remove stale worktree entries for paths we are about to (re)add
    (.collections |= map(
      select(
        .path as $p |
        ($to_sync | any(.wt == $p)) | not
      )
    )) |
    # Append a copy of each main collection with the path rewritten
    .collections += [
      $to_sync[] as $entry |
      (
        .collections[]
        | select(.path == $entry.main)
        | .path = $entry.wt
      )
    ]
  end
' "$SECRETS_FILE" > "$tmp"

mv "$tmp" "$SECRETS_FILE"
echo "sync-bruno-secrets: synced Bruno secrets for $WM_WORKTREE_PATH"
