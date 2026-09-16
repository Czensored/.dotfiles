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
cp "$SECRETS_FILE" "$tmp"

while IFS= read -r main_path; do
  # Derive the equivalent worktree path by replacing the project root prefix
  relative="${main_path#"$WM_PROJECT_ROOT"}"
  worktree_path="${WM_WORKTREE_PATH}${relative}"

  # Skip if worktree entry already has secrets populated
  existing=$(jq -r --arg p "$worktree_path" '
    (.collections[] | select(.path == $p) | .environments[].secrets[] | select(.value != "")) | .name
  ' "$tmp" 2>/dev/null || true)
  if [[ -n "$existing" ]]; then
    continue
  fi

  # Copy environments+secrets from main path, rewriting the path key
  tmp2=$(mktemp)
  jq --arg main "$main_path" --arg wt "$worktree_path" '
    # Get the source environments from the main collection
    ((.collections[] | select(.path == $main)) // null) as $src |
    if $src == null then . else
      # Remove any existing entry for the worktree path
      (.collections |= map(select(.path != $wt))) |
      # Append a copy with the worktree path
      .collections += [($src | .path = $wt)]
    end
  ' "$tmp" > "$tmp2"
  mv "$tmp2" "$tmp"
done <<< "$main_collections"

mv "$tmp" "$SECRETS_FILE"
echo "sync-bruno-secrets: synced Bruno secrets for $WM_WORKTREE_PATH"
