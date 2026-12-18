#!/bin/bash
# Copy main's MCP servers out of ~/.claude.json for the extra accounts (main reads them directly).
#   mcp-shared.json                  user-scope servers, loaded in every repo
#   mcp-repo-<Company>__<repo>.json  local-scope servers, only for the repos that have them today
# The files can hold tokens: mode 600, never commit or sync. Only server names are printed.
# You run this, not an agent: a server entry is a command that starts with every session. Re-run after you change these servers in main. Safe to run twice.
# usage: bin/mcp-files.sh [source.json]     (default: main's own file)
# Rollback: delete mcp-shared.json and mcp-repo-*.json in the output folder.
set -eu
out_dir="$HOME/.config/claude"; src="${1:-$HOME/.claude.json}"
# Your checkouts folder: CC_REPOS from the environment, or from the accounts file bin/install.sh installed.
repos=${CC_REPOS:-$(zsh -c 'source "$1" && print -r -- "$CC_REPOS"' _ "$out_dir/accounts.zsh" 2>/dev/null || true)}
[ -n "$repos" ] || { echo "CC_REPOS is not known yet: run bin/install.sh first." >&2; exit 1; }
mkdir -p "$out_dir" && chmod 700 "$out_dir"; umask 077

jq '{mcpServers: (.mcpServers // {})}' "$src" > "$out_dir/mcp-shared.json"

# One file per project under $repos that has local-scope servers; the repo list comes from the data.
rm -f "$out_dir"/mcp-repo-*.json
jq -r --arg r "$repos/" '.projects // {} | to_entries[]
      | select((.value.mcpServers // {}) | length > 0) | select(.key | startswith($r)) | .key' "$src" |
while IFS= read -r path; do
  rel=${path#"$repos/"}
  case $rel in */*/*|*..*) echo "skip $rel (not Company/repo)" >&2; continue ;; */*) ;; *) continue ;; esac
  out="$out_dir/mcp-repo-${rel%%/*}__${rel#*/}.json"
  jq --arg p "$path" '{mcpServers: .projects[$p].mcpServers}' "$src" > "$out"
done

for f in "$out_dir"/mcp-shared.json "$out_dir"/mcp-repo-*.json; do
  if [ -e "$f" ]; then printf '%s ' "${f##*/}"; jq -c '.mcpServers | keys' "$f"; fi
done
