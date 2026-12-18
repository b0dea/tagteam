#!/bin/bash
# You run this once: it gives your Tailscale profiles short names, so `tn <name>` can switch to them,
# puts shields up on every one but home, and adds the DNS resolver file for a tailnet that has none
# (sudo, for that file only).
#   bash bin/tn-setup.sh home=you@example.com acme=you@acme.example
# One name=profile pair per profile. The profile is its account, its tailnet or its ID, as
# `tailscale switch --list` shows them: use the tailnet or the ID when one login is on two tailnets.
# Your own tailnet must be called home; put the other names in CC_TAILNETS in etc/accounts.zsh.
# It switches through each profile and ends on the one it started on, so anything using the current
# tailnet (a database tunnel, a log tail) drops for about half a minute. Run it at a quiet moment.
# Safe to run again. Undo: `tailscale set --nickname=` on a profile, `sudo rm /etc/resolver/<name>`.
# The resolver files matter only if Tailscale's own DNS is off on this Mac; with it on they do no harm.
set -euo pipefail
usage() { echo "usage: tn-setup.sh home=<profile> [<name>=<profile> ...]   (names: lowercase letters and digits; profile: account, tailnet or ID)" >&2; exit 1; }
[ $# -gt 0 ] || usage
has_home=0
for pair in "$@"; do
  case $pair in *=?*) ;; *) usage ;; esac
  case ${pair%%=*} in ''|*[!a-z0-9]*) usage ;; home) has_home=1 ;; esac
done
[ "$has_home" = 1 ] || { echo "One profile must be called home: your own tailnet." >&2; usage; }
list=$(tailscale switch --list </dev/null | tail -n +2)
start=$(awk '$NF ~ /\*$/ {print $1}' <<<"$list")
[ -n "$start" ] || { echo "Could not tell which Tailscale profile is active." >&2; exit 1; }
# is_it <pair> <id> <tailnet> <account>: does this pair mean this profile? By what was given, or by
# the name itself, which is what the list shows in place of the account once a nickname is set.
is_it() { [ "${1#*=}" = "$2" ] || [ "${1#*=}" = "$3" ] || [ "${1#*=}" = "$4" ] || [ "${1%%=*}" = "$4" ]; }
# Each pair has to mean exactly one profile, before anything is switched or renamed.
for pair in "$@"; do
  hits=0
  while read -r id tailnet account; do
    if is_it "$pair" "$id" "$tailnet" "${account%\*}"; then hits=$((hits + 1)); fi
  done <<<"$list"
  [ "$hits" = 1 ] || { echo "\"${pair#*=}\" matches $hits profiles, not one. Give the tailnet or the ID from: tailscale switch --list" >&2; exit 1; }
done
# Whatever stops this script, the Mac goes back to the profile it started on, never left on a company one.
trap 'tailscale switch "$start" </dev/null >/dev/null' EXIT

while read -r id tailnet account; do
  account=${account%\*}; name=
  for pair in "$@"; do
    if is_it "$pair" "$id" "$tailnet" "$account"; then name=${pair%%=*}; fi
  done
  [ -n "$name" ] || { echo "skipped    $account (no name given for it)"; continue; }
  tailscale switch "$id" </dev/null >/dev/null
  # Shut first: a profile keeps its own shields setting, and it may be down. home is opened again below.
  tailscale set --shields-up=true </dev/null
  suffix=
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do   # a switch takes a few seconds to come up
    suffix=$(tailscale status --json </dev/null 2>/dev/null | jq -r 'select(.BackendState == "Running") | .MagicDNSSuffix // empty' || true)
    [ -n "$suffix" ] && break
    sleep 2
  done
  tailscale set --nickname="$name" </dev/null
  # Company tailnets keep shields up: the Mac reaches out to them and accepts nothing from them.
  if [ "$name" = home ]; then tailscale set --shields-up=false </dev/null; fi
  echo "named      $name = $account${suffix:+ ($suffix)}"
  # With Tailscale's own DNS off, each tailnet's names resolve through a file here.
  case $suffix in
    '') echo "           did not come up in 30 seconds: no resolver file checked" ;;
    *[!a-z0-9.-]*) echo "           odd suffix, left alone" ;;
    *) if [ -e "/etc/resolver/$suffix" ]; then echo "           resolver file already there"
       else printf 'nameserver 100.100.100.100\n' | sudo tee "/etc/resolver/$suffix" >/dev/null; echo "           added /etc/resolver/$suffix"; fi ;;
  esac
done <<<"$list"

echo
echo "Going back to the profile you started on. Try: tn    then: tn <name>, tn home"
