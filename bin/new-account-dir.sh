#!/bin/bash
# Create one extra Claude config dir that reuses main's (~/.claude) setup through links.
# usage: bin/new-account-dir.sh <name> [--share]      e.g.  bin/new-account-dir.sh solo --share
#   always linked : CLAUDE.md settings.json skills agents commands hooks rules output-styles keybindings.json
#                   (whichever of them ~/.claude has; run again after main gains one)
#   --share adds  : projects (sessions and auto memory), plugins, history.jsonl (prompt history),
#                   file-history and session-env (rewind checkpoints and per-session state, keyed by session)
# ~/.claude is never modified. Safe to run twice: it never replaces an existing file, dir or link,
# and it warns about a real file where a link belongs.
# One hop only: Claude Code still mishandles a settings.json that is a link to a link (claude-code#78162).
#
# Next, at the Mac in a GUI terminal, never over SSH:
#   CLAUDE_CONFIG_DIR=~/.claude-<name> claude auth login --email <that account's email>
# Rollback: CLAUDE_CONFIG_DIR=~/.claude-<name> claude auth logout; rm -rf ~/.claude-<name>
#           (removes only the links, never their targets in ~/.claude)
set -u
name=${1:-}; share=${2:-}
case $name in ''|*[!a-z0-9]*) echo "usage: new-account-dir.sh <lowercase-name> [--share]" >&2; exit 1 ;; esac
case $share in ''|--share) ;; *) echo "unknown option: $share" >&2; exit 1 ;; esac
d="$HOME/.claude-$name"; mkdir -p "$d"; chmod 700 "$d"
links=(CLAUDE.md settings.json skills agents commands hooks rules output-styles keybindings.json)   # mirrored in shell/tagteam.zsh
[ "$share" = --share ] && links+=(projects plugins history.jsonl file-history session-env)
for f in "${links[@]}"; do
  src="$HOME/.claude/$f"
  if [ "$f" = settings.json ] && [ -L "$src" ]; then
    echo "stop: ~/.claude/settings.json is itself a link; a second hop is unsafe" >&2; exit 1
  fi
  if [ -L "$d/$f" ]; then
    target=$(readlink "$d/$f")
    if [ "$target" != "$src" ]; then
      echo "stop: $d/$f is a link to the wrong target ($target); expected $src" >&2
      exit 1
    fi
    echo "keep $d/$f (already linked)"
    continue
  fi
  if [ ! -e "$src" ]; then echo "skip $f (not in ~/.claude)"; continue; fi
  if [ -e "$d/$f" ]; then echo "WARNING: $d/$f is a real file, not a link; kept. Check who made it." >&2; continue; fi
  ln -s "$src" "$d/$f" && echo "link $d/$f -> $src"
done
