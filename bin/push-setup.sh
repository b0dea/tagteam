#!/bin/bash
# Owner-run: sets up the phone push for usage limits and sign-outs through Pushover.
#   bash bin/push-setup.sh        set the keys (again), then test
#   bash bin/push-setup.sh off    remove the keys; the hook then only logs
# It asks for two values from pushover.net and keeps them in the login Keychain (service
# claude-pushover), where the limit hook reads them. Nothing is written to a file.
#   Your User Key:  pushover.net, signed in, top right of the first page.
#   An API Token:   same page, "Create an Application/API Token"; name it Claude, no other field needed.
# Whoever has both can send you notifications, nothing more. What you type is not shown.
set -euo pipefail
svc=claude-pushover

if [ "${1:-}" = off ]; then
  for a in user token; do
    security delete-generic-password -s "$svc" -a "$a" >/dev/null 2>&1 || true
    # Gone is the one good answer: security exits 44 for an entry that is not there.
    rc=0; security find-generic-password -s "$svc" -a "$a" >/dev/null 2>&1 || rc=$?
    [ "$rc" -eq 44 ] || { echo "Could not remove the Pushover $a entry from the Keychain (looking it up exited $rc; 0 means it is still there)." >&2; exit 1; }
  done
  echo "Removed the Pushover keys from the Keychain. The limit hook now only logs."
  exit 0
fi

ask() {   # ask <prompt>: a Pushover key is 30 letters and digits
  local v; read -rs -p "$1: " v; echo >&2
  [[ $v =~ ^[A-Za-z0-9]{30}$ ]] || { echo "That is not a Pushover key (30 letters and digits). Nothing was changed." >&2; exit 1; }
  printf %s "$v"
}
usr=$(ask "Your User Key")
tok=$(ask "The API Token of the application you made")

# Test before storing, so a wrong key never replaces a working one. The keys go to curl on stdin.
if ! printf 'form-string = "token=%s"\nform-string = "user=%s"\n' "$tok" "$usr" |
     curl -sf -m 8 -K - --form-string "title=Claude push test" \
       --form-string "message=If you can read this, limit and sign-out alerts will reach this phone." \
       https://api.pushover.net/1/messages.json >/dev/null; then
  echo "Pushover refused the test: one of the two keys is wrong, or the network is down. Nothing was stored." >&2; exit 1
fi
# Given to security on stdin, so the keys never show in the process list.
printf 'add-generic-password -U -s %s -a user -w %s\nadd-generic-password -U -s %s -a token -w %s\n' $svc "$usr" $svc "$tok" | security -i >/dev/null
for a in user token; do
  security find-generic-password -s "$svc" -a "$a" >/dev/null 2>&1 || {
    echo "The Keychain did not take both keys (the $a entry is missing; is it locked?)." >&2
    exit 1
  }
done
echo "Stored both keys in the Keychain and sent a test. The phone should show it within a few seconds."
