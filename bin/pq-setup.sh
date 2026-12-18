#!/bin/bash
# Owner-run: makes this Mac's outgoing SSH prefer a post-quantum key exchange, then shows what each
# host in ~/.ssh/config really negotiates and whether Tailscale is behind.
#   bash bin/pq-setup.sh         set up, or just re-check
#   bash bin/pq-setup.sh undo    take the line out again
# Why it is needed: macOS's own config (/etc/ssh/crypto/apple.conf) puts a classical exchange first,
# so a server that offers a post-quantum one never gets it. ~/.ssh/config is read before that file
# and the first value wins. Servers without these two fall back to the rest of the default list.
# Safe to run again. No sudo. It adds three lines at the end of ~/.ssh/config and changes no other.
set -euo pipefail
cfg=$HOME/.ssh/config
mark='# post-quantum key exchange first (tagteam bin/pq-setup.sh)'
kex='mlkem768x25519-sha256,sntrup761x25519-sha512'

if [ "${1:-}" = undo ]; then
  [ -f "$cfg" ] && grep -qxF "$mark" "$cfg" || { echo "Nothing to undo: $cfg has no line from this script."; exit 0; }
  tmp=$(mktemp); awk -v m="$mark" '$0 == m {skip = 2; next} skip > 0 {skip--; next} {print}' "$cfg" > "$tmp"
  cat "$tmp" > "$cfg"; rm -f "$tmp"
  echo "Removed the post-quantum line from $cfg."
  exit 0
fi

if [ -f "$cfg" ] && grep -qxF "$mark" "$cfg"; then echo "kept       $cfg (the line is already there)"
elif [ -f "$cfg" ] && grep -qiE '^[[:space:]]*KexAlgorithms' "$cfg"; then
  echo "$cfg already sets KexAlgorithms itself; not touching it. Check that line by hand." >&2; exit 1
else
  mkdir -p "$HOME/.ssh"; chmod 700 "$HOME/.ssh"
  # A file whose last line has no line ending would swallow the first added line into it.
  if [ -s "$cfg" ] && [ -n "$(tail -c1 "$cfg")" ]; then echo >> "$cfg"; fi
  printf '%s\nHost *\n  KexAlgorithms ^%s\n' "$mark" "$kex" >> "$cfg"; chmod 600 "$cfg"
  echo "added      three lines at the end of $cfg"
fi

# The proof is what ssh says it will use, not the file.
first=$(ssh -G github.com 2>/dev/null | awk '$1 == "kexalgorithms" {split($2, a, ","); print a[1]}')
if [ "$first" != mlkem768x25519-sha256 ]; then
  echo "ssh still prefers '$first'. Something earlier in $cfg overrides the new line." >&2; exit 1
fi
echo "ssh now prefers $first"

echo
echo "What each host negotiates (handshake only, no login):"
hosts=(github.com)
while IFS= read -r h; do
  case $h in github.com|-*|*[!A-Za-z0-9._-]*) continue ;; esac
  hosts+=("$h")
done < <(awk '{sub(/[[:space:]]*#.*/, "")} tolower($1) == "host" {
  for (i = 2; i <= NF; i++) if ($i !~ /[*?!]/) print $i
}' "$cfg" | sort -u)
for h in "${hosts[@]}"; do
  # ssh ends its debug lines with a carriage return, which would wipe the start of our line.
  log=$(ssh -o ControlMaster=no -o ControlPath=none -o BatchMode=yes -o PreferredAuthentications=none -o ConnectTimeout=5 -vv "$h" true 2>&1 </dev/null | tr -d '\r' || true)
  got=$(awk -F': ' '/^debug1: kex: algorithm:/ {print $NF; exit}' <<<"$log")
  runs=$(awk '/^debug1: .*remote software version/ {print $NF; exit}' <<<"$log")
  case $got in *[!A-Za-z0-9@._+-]*) got='' ;; esac
  case $runs in ''|*[!A-Za-z0-9._+-]*) runs=unknown ;; esac
  case $got in
    mlkem*|sntrup*) printf '  %-16s %s\n' "$h" "$got" ;;
    '')             printf '  %-16s %s\n' "$h" "no answer (off, or on another tailnet: switch with tn and run this again)" ;;
    *)              printf '  %-16s %s\n' "$h" "$got   <- classical exchange; server reports $runs" ;;
  esac
done

echo
have=$(tailscale version 2>/dev/null | head -1 || true)
new=$(tailscale version --upstream 2>/dev/null | awk '$1 == "upstream:" {print $2}' || true)
if [ -z "$have" ]; then echo "Tailscale: not found"
elif [ -z "$new" ]; then echo "Tailscale: $have installed; upstream version unavailable"
elif [ "$new" != "$have" ]; then
  echo "Tailscale: $have here, $new is out. Update it in the Tailscale app, then on the phone and your servers:"
  echo "           https://tailscale.com/s/client-updates"
else echo "Tailscale: $have, up to date"; fi
