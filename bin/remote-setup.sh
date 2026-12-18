#!/bin/bash
# You run this, not an agent: it prepares the Mac for a shell from the phone, before Remote Login
# is switched on.
#   bash bin/remote-setup.sh         set up, or change the phone
#   bash bin/remote-setup.sh undo    close it again
# It asks for two things from the phone: its Tailscale address and the public half of its SSH key.
# Then, with sudo: sshd accepts only you, only with that key, only from that address, with no
# forwarding; and the key sits in a root-owned file, so nothing running as you can add another.
# It also installs the tmux settings if you have none. It does not switch Remote Login on: you do,
# in System Settings, once this has passed.
set -euo pipefail
R=$(cd "$(dirname "$0")/.." && pwd)
me=$(whoami); conf=/etc/ssh/sshd_config.d/010-remote-hardening.conf; keys=/etc/ssh/authorized_keys/$me

case $#:${1:-} in 0:|1:undo) ;; *) echo "usage: remote-setup.sh [undo]" >&2; exit 1 ;; esac

if [ "${1:-}" = undo ]; then
  # Without these rules sshd goes back to macOS's defaults: passwords, and keys in ~/.ssh. So the
  # door has to be shut before they are taken away.
  if nc -z -G 1 127.0.0.1 22 >/dev/null 2>&1; then
    echo "Remote Login is still on. Switch it off first (System Settings > General > Sharing > Remote Login), then run this again. Nothing was changed." >&2
    exit 1
  fi
  sudo rm -f "$conf" "$keys"
  echo "Removed the sshd rules and the phone's key. Remote Login is off: leave it off."
  exit 0
fi

# A second run can keep what the first one installed: Enter at either question.
old_ip=$(sed -n "s/^AllowUsers $me@//p" "$conf" 2>/dev/null || true)
old_key=$(cat "$keys" 2>/dev/null || true)

echo "On the phone, open the Tailscale app and read this phone's address (100.x.y.z)."
read -r -p "Phone's Tailscale address${old_ip:+ (Enter keeps $old_ip)}: " ip
ip=${ip:-$old_ip}
octet='(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])'
if ! [[ $ip =~ ^100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.$octet\.$octet$ ]]; then
  echo "That is not a Tailscale address (they run from 100.64.0.0 to 100.127.255.255)." >&2; exit 1
fi
echo
echo "In the SSH app on the phone, copy the PUBLIC key of the key you made there, and paste it here."
read -r -p "Public key (one line${old_key:+, or Enter keeps the one installed}): " key
key=${key:-$old_key}
case $key in
  ssh-ed25519\ *|ecdsa-sha2-nistp256\ *|sk-ssh-ed25519@openssh.com\ *|sk-ecdsa-sha2-nistp256@openssh.com\ *) ;;
  *) echo "That does not look like a public key line (ssh-ed25519 ..., ecdsa-sha2-nistp256 ...)." >&2; exit 1 ;;
esac
print_of=$(ssh-keygen -lf - <<<"$key") || { echo "ssh-keygen can't read that key." >&2; exit 1; }
echo "Key fingerprint: $print_of"
echo

# Each file is written whole under another name and then moved into place, so a connection arriving
# meanwhile never meets half-written rules. The other names sit in /etc/ssh itself, not in
# sshd_config.d: sshd loads every file in that folder, whatever it is called.
# The key goes from this script straight into a root-owned file. It never rests in a file of yours,
# where something running as you could swap it while sudo waits for the password.
stage=/etc/ssh/.remote-setup.$$
sudo mkdir -p /etc/ssh/authorized_keys
trap 'sudo rm -f "$stage.conf" "$stage.key"' EXIT
sed "s/YOUR_MAC_USER/$me/; s/PHONE_TAILSCALE_IP/$ip/" "$R/etc/010-remote-hardening.conf" | sudo tee "$stage.conf" >/dev/null
sudo chmod 644 "$stage.conf"
printf '%s\n' "$key" | sudo tee "$stage.key" >/dev/null
sudo chown root:wheel "$stage.key"; sudo chmod 644 "$stage.key"
# A Mac that never had Remote Login on has no host keys yet, and sshd won't even check its config
# without them. This makes the missing ones, as macOS would on the first connection.
sudo ssh-keygen -A
sudo mv "$stage.key" "$keys"
sudo mv "$stage.conf" "$conf"
trap - EXIT
sudo sshd -t
echo "installed  $conf"
echo "installed  $keys (root-owned). The key in it now, which should match the fingerprint above:"
echo "  $(ssh-keygen -lf "$keys")"

# The rules come from a file in this repo, which agents can edit. This is what root just installed:
# stop and run 'undo' if a line is not one you expect.
echo
echo "The rules now in $conf:"
grep -vE '^(#|$)' "$conf" | sed 's/^/  /'
# The file is not the last word: sshd adds up every file in sshd_config.d and macOS's own. This asks
# sshd what it will really apply, and stops if another file overrides or adds to a rule.
stop() {   # the rules are installed and did not pass: say how urgent that is
  echo "! $1" >&2
  if nc -z -G 1 127.0.0.1 22 >/dev/null 2>&1; then
    echo "! Remote Login is ON with rules that did not pass this check. Switch it off now (System Settings > General > Sharing)." >&2
  else echo "! Keep Remote Login off until that is sorted out." >&2; fi
  exit 1
}
# That question has a blind spot: sshd's check mode skips a Match block it is given no value for (a
# local address, say), so a rule inside one would not show. And a file pulled in from outside
# /etc/ssh is not root's alone. A stock Mac has neither, so both are refused rather than guessed at.
odd=$(sudo grep -rnEi --exclude=ssh_config --exclude-dir=ssh_config.d '^[[:space:]]*(match|include)[[:space:]]' /etc/ssh \
        | grep -Evi '^[^:]*:[0-9]+:[[:space:]]*include[[:space:]]+/etc/ssh/[^[:space:]]+[[:space:]]*$' || true)
[ -z "$odd" ] || stop "sshd's files hold rules this check cannot see through (a Match block, or a file from outside /etc/ssh):"$'\n'"$odd"
effective=$(sudo sshd -T -C "user=$me,host=$ip,addr=$ip")
wrong=0; shown=
want() {   # want <setting, lower case> <value>
  local got
  got=$(awk -v k="$1" 'tolower($1) == k {$1 = ""; sub(/^ /, ""); print}' <<<"$effective" | paste -sd'|' -)
  if [ "$got" = "$2" ]; then shown+="  $1 $got"$'\n'
  else echo "! sshd applies $1 = '$got', not '$2'" >&2; wrong=1; fi
}
want passwordauthentication no
want kbdinteractiveauthentication no
want authenticationmethods publickey
want pubkeyauthentication yes
want hostbasedauthentication no
want permitrootlogin no
want disableforwarding yes
want allowusers "$me@$ip"
want authorizedkeysfile "/etc/ssh/authorized_keys/%u"
want authorizedkeyscommand none
want trustedusercakeys none
want kexalgorithms mlkem768x25519-sha256,sntrup761x25519-sha512
[ "$wrong" = 0 ] || stop "Another file in /etc/ssh/sshd_config.d changes these rules (ls -l /etc/ssh/sshd_config.d)."
echo
echo "What sshd will apply to you from $ip (checked, all as intended):"
printf '%s' "$shown"

if [ -e "$HOME/.tmux.conf" ]; then echo; echo "kept       ~/.tmux.conf (you have one; compare it with $R/etc/tmux.conf)"
else cp "$R/etc/tmux.conf" "$HOME/.tmux.conf"; echo; echo "installed  ~/.tmux.conf"; fi

cat <<EOF

Next, by hand:
  1. If you run a firewall that asks about incoming connections (Little Snitch, say), switch that
     alert on, so the first connection asks you.
  2. System Settings > General > Sharing > Remote Login: on. "Allow access for": only you.
     "Allow full disk access for remote users": off.
  3. Set CC_PHONE_SHELL=on in etc/accounts.zsh and run bin/install.sh again. Then open a terminal
     at the Mac (on your own tailnet: tn home): it starts the tmux session the phone lands in.
  4. The Mac's address for the phone, while it is on home:  tailscale ip -4
EOF
