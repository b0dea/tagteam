#!/bin/bash
# Owner-run, at the Mac, never over SSH: logs in again every account whose stored sign-in is about
# to end. A sign-in ends about a month after the login and nothing renews it; cl-doctor says when.
#   bash bin/renew-logins.sh
# With no name: every account that has its folder and is signed out, on another login, or within
# ten days of the end, one browser login after the other. With names: those accounts, from three
# days before the end.
# Safe to repeat: an account on the right login with more time left than that is kept. It stops at
# the first account that ends up on another login, so the browser can be put right; run it again then.
set -euo pipefail
R=$(cd "$(dirname "$0")/.." && pwd)
# Over SSH the Keychain is locked, the login lands in a file, and the two stores drift apart.
[ -z "${SSH_CONNECTION:-}" ] || { echo "stop: log in at the Mac, never over SSH" >&2; exit 1; }
days=3; [ $# -gt 0 ] || days=10
# One line per account: its name, its login ("-" for none set), and the name of the main account.
# The list is the installed one (~/.config/claude/accounts.zsh), which shell/tagteam.zsh reads.
all=$(zsh -c 'source "$1/shell/tagteam.zsh"; for a in $CC_ACCOUNTS; do print -r -- "$a ${CC_EMAILS[$a]:--} $CC_MAIN_IS"; done' _ "$R")
names=("$@"); [ $# -gt 0 ] || names=($(cut -d' ' -f1 <<<"$all"))
as() { env -u CLAUDE_SECURESTORAGE_CONFIG_DIR "${cfg[@]}" claude auth "$@"; }
# Sets got (the login) and ends (the day its sign-in ends), both empty when there is no login.
read_login() { local s; s=$(as status 2>/dev/null || true); got=$(jq -r '.email // empty' <<<"$s" 2>/dev/null || true); ends=$(jq -r '(.loginExpiresAt // "")[0:10]' <<<"$s" 2>/dev/null || true); }
# The right login: the one set for the account, or any login when none is set.
right() { [ -n "$got" ] && { [ "$want" = - ] || [ "$got" = "$want" ]; }; }

for name in ${names[@]+"${names[@]}"}; do
  case $name in ''|*[!a-z0-9]*) echo "usage: renew-logins.sh [account ...]" >&2; exit 1 ;; esac
  read -r _ want main <<<"$(awk -v a="$name" '$1 == a' <<<"$all")"
  [ -n "${want:-}" ] || { echo "stop: $name is not in CC_ACCOUNTS in etc/accounts.zsh" >&2; exit 1; }
  # The main account is ~/.claude itself, and CLAUDE_CONFIG_DIR stays unset for it.
  if [ "$name" = "$main" ]; then d=$HOME/.claude; cfg=(-u CLAUDE_CONFIG_DIR); else d=$HOME/.claude-$name; cfg=(CLAUDE_CONFIG_DIR="$d"); fi
  if [ ! -d "$d" ]; then
    [ $# -eq 0 ] && continue   # in the list, not set up on this Mac
    echo "stop: $d is missing" >&2; exit 1
  fi
  read_login
  if right && { [ -z "$ends" ] || [[ "$ends" > "$(date -v+${days}d +%F)" ]]; }; then
    echo "kept       $name ($got${ends:+, until $ends})"; continue
  fi
  # --email only fills in the form: a browser signed in to another account wins.
  echo; echo "Opening the browser for $name."
  if [ "$want" = - ]; then as login; else echo "Check that the page shows $want before you approve."; as login --email "$want"; fi
  read_login
  right || { echo "stop: $d is on '${got:-no login}', not $want. Sign in to $want in the browser, then run this again." >&2; exit 1; }
  echo "logged in  $name ($got${ends:+, until $ends})"
done
