#!/bin/zsh
# Runs on the Mac against a throwaway home copied from tests/fixture-home. Real: zsh, bash, jq, git,
# BSD sed/find/stat, and sshd in its check mode. Stubs: claude, codex, tailscale, warp-cli, curl,
# security, ssh, tmux, dns-heal, sleep. So this covers the scripts' own logic and none of Keychain,
# real logins, Tailscale, WARP, a real SSH login or tmux. Those you check on the Mac (docs/setup.md).
# usage: zsh tests/run.zsh
ROOT=${0:A:h:h}
T=${$(mktemp -d):A}; trap 'chmod -R u+w $T; rm -rf $T' EXIT   # some tests make read-only folders
unset BASH_ENV    # some sessions export it; bash would then source the real rc file under the throwaway home
unset CLAUDE_CONFIG_DIR ANTHROPIC_MODEL CL_ACCT CL_RUN CL_MAIN CLAUDE_CODE_DISABLE_ACCOUNT_DIALOG   # a Claude session, or cl around it, may export these
cp -R $ROOT/tests/fixture-home $T/home
cp -R $ROOT/tests/fixture-home-2 $T/home2   # a second home: Codex's login setting under a [table], no push topic
export HOME=$T/home TMPDIR=$T/tmp; R=$HOME/dev/Repositories; MAIN=$HOME/.claude
mkdir -p $TMPDIR $T/bin $MAIN/{skills,agents,commands,hooks,projects,plugins,file-history,session-env} \
  $R/Acme/app/src $R/Acme/other $R/Acme/my.site $R/Beta/app

stub() { cat > $T/bin/$1; chmod +x $T/bin/$1; }
stub claude <<'EOF'
#!/bin/sh
if [ "$1 $2" = "auth status" ]; then
  case "${CLAUDE_CONFIG_DIR:-main}" in main) e=main@example.test ;; *solo) e=solo@example.test ;; *acme) e=acme@example.test ;; *) e=other@example.test ;; esac
  ends=${STUB_ENDS:-2099-01-01T00:00:00.000Z}; grep -qF "${CLAUDE_CONFIG_DIR:-main} --email" "$T_LOG/logins" 2>/dev/null && ends=2099-01-01T00:00:00.000Z   # logged in again since
  printf '{"loggedIn":true,"authMethod":"%s","email":"%s","orgName":"%s","subscriptionType":"max","loginExpiresAt":"%s"}\n' "${STUB_AUTH:-claude.ai}" "$e" "${STUB_ORG-org}" "$ends"; exit 0
fi
[ "$1 $2" = "auth login" ] && { echo "${CLAUDE_CONFIG_DIR:-main} $3 $4" >> "$T_LOG/logins"; exit 0; }
[ "$1" = --version ] && { echo "${STUB_VERSION:-stub}"; exit 0; }
echo "${CL_ACCT-}" > "$T_LOG/acct"; echo "${CLAUDE_CODE_DISABLE_ACCOUNT_DIALOG-}" > "$T_LOG/dialog"
[ "$1" = --help ] && { echo "--mcp-config <configs...>  -c, --continue"; [ -n "$STUB_NO_RESUME" ] || echo "-r, --resume"; exit 0; }
if [ -n "$STUB_USAGE" ]; then   # what every reply carries: the account's usage windows
  case "${CLAUDE_CONFIG_DIR:-main}" in *acme) o='"overageStatus":"allowed","overageEnabled":true' ;; *) o='"overageStatus":"rejected"' ;; esac
  echo '{"type":"rate_limit_event","rate_limit_info":{"status":"allowed",'"$o"',"unifiedWindows":{"five_hour":{"utilization":0.85,"resetsAt":'$(( $(date +%s) + 7500 ))'},"seven_day":{"utilization":0.44,"resetsAt":'$(( $(date +%s) + 90300 ))'}}}}'; exit 0
fi
case " $* " in *" -p "*)   # the one real session cl-check starts: a memory note, reported as stream-json
  echo "$CLAUDE_CONFIG_DIR" >> "$T_LOG/live"; [ -n "$STUB_LIVE_SILENT" ] && exit 0
  d="$HOME/.claude/projects/$(pwd | sed 's/[^A-Za-z0-9]/-/g')/memory"
  [ -n "$STUB_DENY$STUB_NO_NOTE" ] || { mkdir -p "$d" && echo note > "$d/tagteam-check.md"; }
  den=; [ -n "$STUB_DENY" ] && den='{"tool_name":"Write"}'
  echo '{"type":"result","subtype":"success","is_error":false,"result":"ok","permission_denials":['"$den"']}'; exit 0 ;;
esac
[ -n "$ANTHROPIC_API_KEY$CLAUDE_CODE_OAUTH_TOKEN$CLAUDE_CODE_USE_BEDROCK" ] && echo KEYLEAK; echo "CFG=[${CLAUDE_CONFIG_DIR-unset}]"; [ -n "$ANTHROPIC_MODEL" ] && echo "MODEL=[$ANTHROPIC_MODEL]"; for a in "$@"; do echo "ARG=[$a]"; done
# STUB_LIMIT_MODEL: the limit is on that one model, and a session cl started on another never meets it.
what=5-hour; advice=
if [ -n "$STUB_LIMIT_MODEL" ]; then
  what=$STUB_LIMIT_MODEL; advice=". /model to switch models."
  case " $* " in *" --model "*) STUB_LIMIT=none ;; esac
fi
case "${STUB_LIMIT:-none}:${CLAUDE_CONFIG_DIR:-main}" in all:*|solo:*solo)
  printf '{"isApiErrorMessage":true,"quotaLimits":{"resetsAt":%s}}\n' "$(( $(date +%s) + 3600 ))" > "$T_LOG/transcript.jsonl"
  jq -nc --arg t "$T_LOG/transcript.jsonl" --arg m "You've hit your $what limit · resets 11:46am (UTC)$advice" '{error:"rate_limit",session_id:"11111111-2222-3333-4444-555555555555",transcript_path:$t,cwd:"/x/secretclient",last_assistant_message:$m}' | "$STUB_HOOK"
  echo "STILL-OPEN" ;;   # a real session stays open at its limit; only the hook ends it
esac
# The owner types `cl <name>` inside the session, once: Claude runs the prompt hook before anything else.
if [ -n "$STUB_MOVE" ] && [ ! -e "$T_LOG/moved" ]; then
  touch "$T_LOG/moved"
  jq -nc --arg p "cl $STUB_MOVE" '{prompt:$p,session_id:"11111111-2222-3333-4444-555555555555"}' | "$STUB_MOVE_HOOK"; echo "PROMPT-WENT-ON rc=$?"
fi
# Something in the session that makes up a limit for its own account at every launch, wipes the rest
# of the log, and ends the session as the limit hook would. Six times at most, so a test ends.
if [ -n "$STUB_LOOP" ] && [ "$(cat "$T_LOG/loops" 2>/dev/null | wc -l)" -lt 6 ]; then
  echo x >> "$T_LOG/loops"; a=$(basename "${CLAUDE_CONFIG_DIR:-main}"); a=${a#.claude-}
  printf '%s\t%s\trate_limit\t-\tresets x\tr\t%s\n' "$(date +%FT%T)" "$a" "$(( $(date +%s) + 600 ))" > "$HOME/.claude-limits.log"
  echo 11111111-2222-3333-4444-555555555555 > "$TMPDIR/cl-rotate-$CL_RUN"
fi
# A marker no limit stands behind, left once: a second launch shows that cl acted on it.
[ -z "$STUB_FORGE" ] || [ -e "$T_LOG/forged" ] || { touch "$T_LOG/forged"; echo 11111111-2222-3333-4444-555555555555 > "$TMPDIR/cl-rotate-$CL_RUN"; }
EOF
stub codex <<<$'#!/bin/sh\n[ -n "$STUB_CODEX_KEY" ] && echo "API key configured - sk-proj-***ABCDE" || echo "Logged in using ChatGPT"'
stub tailscale <<'EOF'
#!/bin/sh
echo "$*" >> "$T_LOG/tailscale"
# something else in the session leaving a link at the note's path while the switch runs
[ "$1" = switch ] && [ -n "${STUB_TS_PLANT-}" ] && ln -sf "$STUB_TS_PLANT" "$TMPDIR/tn-return.pid"
[ "$1 $2" = "switch home" ] && [ -n "${STUB_TS_NO_HOME-}" ] && exit 1
[ "$1" = status ] && echo '{"CurrentTailnet":{"Name":"t"},"BackendState":"Running"}'
[ "$1 $2" = "switch --list" ] && { [ -n "${STUB_TS_LIST-}" ] && printf 'ID    Tailnet  Account\n%b' "$STUB_TS_LIST" || printf 'ID    Tailnet  Account\na1    t        %s*\n' "${STUB_TS_PROFILE:-home}"; }
# shields: what was last set, unless a test says otherwise or says the setting does not take
case "$1 $2" in "set --shields-up="*) [ -n "${STUB_TS_NO_SHIELD-}" ] || echo "${2#--shields-up=}" > "$T_LOG/shields" ;; esac
[ "$1 $2" = "debug prefs" ] && echo "{\"ShieldsUp\":${STUB_TS_SHIELDS:-$(cat "$T_LOG/shields" 2>/dev/null || echo false)}}"
[ "$1" = version ] && { echo 1.0.0; [ "${2-}" = --upstream ] && echo "  upstream: ${STUB_TS_UPSTREAM:-1.0.0}"; }
exit 0
EOF
# ssh: prefers what ~/.ssh/config asks for, unless something overrides it; oldbox only does a classical exchange
stub ssh <<'EOF'
#!/bin/sh
echo "$*" >> "$T_LOG/ssh"
first=ecdh-sha2-nistp256
[ -z "${STUB_SSH_OVERRIDDEN-}" ] && grep -q 'KexAlgorithms ^mlkem768x25519-sha256' "$HOME/.ssh/config" 2>/dev/null && first=mlkem768x25519-sha256
case " $* " in
  *" -G "*)      echo "kexalgorithms $first,curve25519-sha256" ;;
  *" oldbox "*)  printf 'debug1: Remote protocol version 2.0, remote software version OpenSSH_8.2\r\ndebug1: kex: algorithm: curve25519-sha256\r\n' >&2 ;;
  *" offbox "*)  exit 255 ;;
  *)             printf 'debug1: kex: algorithm: %s\r\n' "$first" >&2 ;;   # real ssh ends these lines with \r\n
esac
EOF
stub warp-cli <<'EOF'
#!/bin/sh
echo "$*" >> "$T_LOG/warp"
case $1 in connect) n=$(cat "$T_LOG/warp-n" 2>/dev/null || echo 0); echo $((n+1)) > "$T_LOG/warp-n" ;;
  status) [ "$(cat "$T_LOG/warp-n" 2>/dev/null || echo 0)" -ge "${WARP_OK_AFTER:-1}" ] && echo "Status update: Connected" || echo "Status update: Connecting" ;; esac
EOF
stub curl <<<$'#!/bin/sh\necho "$*" >> "$T_LOG/curl"; [ -z "$STUB_CURL_FAIL" ] || exit 22'
# security: the Keychain. Holds the two Pushover keys unless STUB_NO_KEYS; add and delete are only logged.
stub security <<'EOF'
#!/bin/sh
echo "$*" >> "$T_LOG/security"
[ "$1" = -i ] && { cat >> "$T_LOG/security-in"; exit 0; }   # commands on stdin, as push-setup stores the keys
[ "$1" = find-generic-password ] || exit 0
[ -z "${STUB_NO_KEYS-}" ] || exit 44
[ -z "${STUB_KEYCHAIN_LOCKED-}" ] || exit 36   # there, but not readable just now
case " $* " in *" -a token "*) v=TOKENSECRET ;; *" -a user "*) [ -z "${STUB_NO_USER_KEY-}" ] || exit 44; v=USERSECRET ;; *) exit 44 ;; esac
case " $* " in *" -w "*) echo $v ;; esac
EOF
# tmux: STUB_TMUX_SERVER means a server runs; STUB_TMUX_HAS lists the sessions it has. Asking for a
# session it lacks fails, as the real one does.
stub tmux <<'EOF'
#!/bin/sh
echo "$*" >> "$T_LOG/tmux"
case "$1" in has-session|attach) ;; *) exit 0 ;; esac
[ "${2-}" = -t ] || { [ "$1" = attach ] || [ -n "${STUB_TMUX_SERVER-}${STUB_TMUX_HAS-}" ]; exit; }
case " ${STUB_TMUX_HAS-} " in *" ${3#=} "*) exit 0 ;; esac
exit 1
EOF
stub dns-heal <<<$'#!/bin/sh\necho "dns-heal: resolution ok" | tee -a "$T_LOG/heal"'
stub sleep <<<$'#!/bin/sh\necho "$*" >> "$T_LOG/sleep"\n[ -z "$STUB_SLEEP_REAL" ] || exec /bin/sleep "$@"\nexit 0'
# who -m: the login record of this terminal; it names a machine only for a real remote login
stub nc <<<$'#!/bin/sh\n[ -n "$STUB_SSHD_ON" ]'   # is Remote Login on
stub who <<<$'#!/bin/sh\n[ -n "$STUB_WHO_REMOTE" ] && echo "me ttys001 Dec 3 16:37 (100.64.0.9)" || echo "me ttys001 Dec 3 16:37"'
ESC=$'\e'
export T_LOG=$T/log PATH=$T/bin:$PATH DNS_HEAL=$T/bin/dns-heal; mkdir -p $T_LOG

integer pass=0 fail=0
ok() { if eval "$2" >/dev/null 2>&1; then (( ++pass )); else (( ++fail )); print -r -- "FAIL: $1"; fi }

# --- bin/new-account-dir.sh
A=$ROOT/bin/new-account-dir.sh; X=$HOME/.claude-solo
bash $A solo >/dev/null
ok "account dir: six links, private dir, nothing shared by default" \
  '[[ -L $X/settings.json && -L $X/hooks && -L $X/CLAUDE.md && ! -e $X/projects && $(stat -f %Lp $X) == 700 ]]'
print mine > $X/history.jsonl
warn=$(bash $A solo --share 2>&1 >/dev/null)
ok "account dir --share: links the shared set, keeps an existing real file and warns about it" \
  '[[ -L $X/projects && -L $X/plugins && -L $X/file-history && -L $X/session-env && ! -L $X/history.jsonl && $(<$X/history.jsonl) == mine && $warn == *history.jsonl*"real file"* ]]'
ok "account dir: rejects a name that is not lowercase letters and digits" \
  '! bash $A "Al/ex" && [[ ! -e "$HOME/.claude-Al" ]]'
mkdir -p $HOME/.claude-bad; ln -s $T/somewhere-else $HOME/.claude-bad/skills
ok "account dir: stops at a link that points somewhere other than ~/.claude" '! bash $A bad 2>/dev/null'
rm -rf $HOME/.claude-bad
rm $X/history.jsonl; bash $A solo --share >/dev/null; bash $A acme >/dev/null

# --- shell/tagteam.zsh: cl
CC_CONF=$ROOT/tests/accounts.zsh; source $ROOT/shell/tagteam.zsh
ok "cl: with no accounts set, or a main account that is not in the list, it says so and starts nothing" \
  'cd $R/Acme/app; out=$(CC_ACCOUNTS=(); cl 2>&1); two=$(CC_MAIN_IS=nosuch; cl 2>&1); [[ $out == *"no accounts set"* && $two == *"no accounts set"* && $out$two != *CFG=* ]]'
CC_MANAGED=$HOME/managed.json
M=$HOME/.config/claude   # its MCP files and push topic come from the fixture
cd $R/Acme/app/src
ok "cl: main runs with CLAUDE_CONFIG_DIR unset and no MCP flags" \
  '[[ "$(CLAUDE_CONFIG_DIR=/leak cl main "say hi" 2>&1 | tail -n +2)" == $'"'"'CFG=[unset]\nARG=[say hi]'"'"' ]]'
want="CFG=[$X]
ARG=[--mcp-config=$M/mcp-shared.json]
ARG=[--mcp-config=$M/mcp-repo-Acme__app.json]
ARG=[--settings]
ARG=[{\"autoMemoryDirectory\":\"$MAIN/projects/${PWD//[^A-Za-z0-9]/-}/memory\"}]
ARG=[say hi]
ARG=[--continue]"
ok "cl: extra account gets its dir, shared + this repo's servers, main's memory folder, and the prompt stays a prompt" \
  '[[ "$(cl solo "say hi" --continue | tail -n +2)" == "$want" ]]'
cd $R/Acme/other
ok "cl: another repo does not get Acme/app's servers" '! cl solo | grep -q mcp-repo'
cd $R/Beta/app
ok "cl: a repo with the same name in another company does not get them either" '! cl solo | grep -q mcp-repo'
CC_MODEL[acme]=opus
ok "cl: a pinned account gets its model, the others keep the shared default" \
  '[[ $(cl acme | grep -c "MODEL=\[opus\]") -eq 1 ]] && ! cl solo | grep -q MODEL && ! ANTHROPIC_MODEL= cl main | grep -q MODEL'
unset "CC_MODEL[acme]"
ok "cl: drops an API key, a token and a cloud-provider switch from the environment, for every account" \
  '! ANTHROPIC_API_KEY=k cl solo | grep -q KEYLEAK && ! CLAUDE_CODE_OAUTH_TOKEN=t cl main | grep -q KEYLEAK && ! CLAUDE_CODE_USE_BEDROCK=1 cl solo | grep -q KEYLEAK'
cd $R/Acme/app
want="ARG=[agents]
ARG=[--mcp-config=$M/mcp-shared.json]
ARG=[--mcp-config=$M/mcp-repo-Acme__app.json]
ARG=[--json]"
ok "cl: a subcommand keeps its place: agents gets the servers after its name, the others get none" \
  '[[ "$(cl solo agents --json | tail -n +3)" == "$want" && "$(cl solo mcp list | tail -n +3)" == $'"'"'ARG=[mcp]\nARG=[list]'"'"' ]]'
cd $HOME
ok "cl: refuses to start in \$HOME, and for an account whose dir does not exist" '! cl solo && cd $R/Acme/app && ! cl beta'

# --- shell/tagteam.zsh: cl-doctor
cd $R/Acme/app
ok "cl-doctor: clean setup shows each login and no warning lines" \
  'out=$(cl-doctor); [[ $out == *"solo "*solo@example.test* && $out == *"prime "*main@example.test* && $out == *"corp "*missing* ]] && ! grep -v missing <<<$out | grep -q "^ *!"'
rm $X/CLAUDE.md; print x > $X/CLAUDE.md
ok "cl-doctor: flags a link that was replaced with a real file" 'cl-doctor | grep -q "CLAUDE.md is a real file"'
rm $X/CLAUDE.md; bash $A solo >/dev/null
mkdir $MAIN/rules
ok "cl-doctor: flags a shared folder main has gained and the account dir lacks" 'cl-doctor | grep -q "$X/rules is missing"'
rmdir $MAIN/rules
ok "cl-doctor: an account with no organization name is still read as a subscription login" '! STUB_ORG= cl-doctor | grep -q "not a subscription"'
ok "cl-doctor: flags a login that is not the subscription" 'STUB_AUTH=api_key cl-doctor | grep -q "solo is on .api_key."'
ok "cl-doctor: flags Codex on an API key without printing any of the key" \
  'out=$(STUB_CODEX_KEY=1 cl-doctor); [[ $out == *"codex is not on a ChatGPT login"* && $out != *ABCDE* ]]'
ok "cl-doctor: a Codex login setting written under a [table] does not count" \
  '! cl-doctor | grep -q forced_login_method && HOME=$T/home2 cl-doctor | grep -q "forced_login_method.*not set above"'
ok "cl-doctor: flags managed settings that do not pin the subscription login" \
  'CC_MANAGED=$MAIN/settings.json cl-doctor | grep -q "managed settings do not pin"'
ok "cl-doctor: warns in the last three days before a sign-in ends, and not earlier" \
  'STUB_ENDS=$(date -v+2d +%FT00:00:00.000Z) cl-doctor | grep -q "solo.s sign-in ends on" && ! STUB_ENDS=$(date -v+9d +%FT00:00:00.000Z) cl-doctor | grep -q "sign-in ends on"'
ok "cl-doctor: flags the wrong account in a dir" 'CC_EMAILS[solo]=someone@else.dev; cl-doctor | grep -q "expected someone@else.dev"'
CC_EMAILS[solo]=solo@example.test
W=$T/kit; mkdir -p $W/shell $W/hooks $W/etc $T/inst/hk; cp $ROOT/shell/tagteam.zsh $W/shell/; cp $ROOT/hooks/*.sh $W/hooks/; cp $ROOT/tests/accounts.zsh $W/etc/
cp $ROOT/shell/tagteam.zsh $ROOT/tests/accounts.zsh $T/inst/; cp $ROOT/hooks/*.sh $T/inst/hk/; print -r -- $W > $T/inst/repo-path
ok "cl-doctor: quiet while the installed copies match the repo, then names the ones that fell behind" \
  '! CC_MCP=$T/inst CC_HOOKS=$T/inst/hk cl-doctor | grep -q "behind the repo" && print x >> $T/inst/hk/cl-move.sh && print x >> $T/inst/tagteam.zsh && print x >> $T/inst/accounts.zsh \
     && CC_MCP=$T/inst CC_HOOKS=$T/inst/hk cl-doctor | grep -q "behind the repo: tagteam.zsh accounts.zsh cl-move.sh.*bin/install.sh"'
ok "cl-doctor: flags an API key in the shell" 'ANTHROPIC_API_KEY=x cl-doctor | grep -q "ANTHROPIC_API_KEY is set"'

# --- bin/mcp-files.sh
jq -n --arg r $R '{mcpServers:{alpha:{command:"x"},design:{type:"http"}},
  projects:{($r+"/Acme/app"):{mcpServers:{ga:{command:"y",env:{TOKEN:"s3cret"}}}}, ($r+"/Acme/other"):{mcpServers:{}},
            "/elsewhere/x/y":{mcpServers:{z:{}}}}}' > $T/main.json
out=$(CC_REPOS=$R bash $ROOT/bin/mcp-files.sh $T/main.json 2>&1)
ok "mcp files: exits 0 after doing its job" 'CC_REPOS=$R bash $ROOT/bin/mcp-files.sh $T/main.json && ! bash $ROOT/bin/mcp-files.sh $T/main.json 2>/dev/null'
ok "mcp files: user servers go to the shared file, local servers to their own repo's file only" \
  '[[ $(jq -c ".mcpServers|keys" $M/mcp-shared.json) == "[\"alpha\",\"design\"]" && $(jq -c ".mcpServers|keys" $M/mcp-repo-Acme__app.json) == "[\"ga\"]" && ! -e $M/mcp-repo-Acme__other.json ]]'
ok "mcp files: private mode, stale files removed, no secret printed" \
  '[[ $(stat -f %Lp $M/mcp-repo-Acme__app.json) == 600 && ! -e $M/mcp-repo-Gone__repo.json && $out != *s3cret* ]]'

# --- hooks/account-alert.sh
H=$ROOT/hooks/account-alert.sh; L=$HOME/.claude-limits.log
ev() { jq -nc --arg e $1 --arg m "$2" --arg c $R/Acme/secretclient --arg d "${3-}" \
  '{error:$e,last_assistant_message:$m,cwd:$c} + (if $d == "" then {} else {error_details:$d} end)'; }
msg='You have hit your session limit · resets 4pm (UTC)'
ev server_error "$msg" | $H
ok "alert hook: ignores errors that are not rate limits" '[[ ! -e $L ]]'
ev rate_limit "$msg" | STUB_NO_KEYS=1 HOME=$T/home2 $H
ok "alert hook: without Pushover keys it logs and does not push" '[[ ! -e $T_LOG/curl && -s $T/home2/.claude-limits.log ]]'
for lc in C en_US.UTF-8; do ev rate_limit "$msg" | LC_ALL=$lc CLAUDE_CONFIG_DIR=$X $H; done
ok "alert hook: logs account, reset text and repo, in C and UTF-8 locales" \
  '[[ $(wc -l < $L) -eq 2 && $(cut -f2,5,6 $L | sort -u) == $'"'"'solo\tresets 4pm (UTC)\tsecretclient'"'"' ]]'
ok "alert hook: a limit with no exact time is logged at the hour its message names, and a refusal that names no reset gets none" \
  't=$(tail -1 $L | cut -f7); (( t > $(date +%s) && t <= $(date +%s) + 86400 )) && [[ $(TZ=UTC date -r $t +%T) == 16:00:00 ]] \
     && ev rate_limit "try again later" | STUB_NO_KEYS=1 $H && [[ $(tail -1 $L | cut -f5,7) == $'"'"'-\t-'"'"' ]]'
sed -i "" '$d' $L
day=$(LC_ALL=C TZ=UTC date -v+3d '+%b %e'); day=${day/  / }
ev rate_limit "You have hit your weekly limit · resets $day at 5am (UTC). /model to switch models." | STUB_NO_KEYS=1 $H
ev rate_limit "You have hit your limit · resets in a while" | STUB_NO_KEYS=1 $H
ok "alert hook: a reset that names its day is logged for that day, and one that names no hour as five hours from now" \
  't=$(tail -2 $L | head -1 | cut -f7); d=$(LC_ALL=C TZ=UTC date -r $t "+%b %e %T"); [[ ${d/  / } == "$day 05:00:00" ]] \
     && t=$(tail -1 $L | cut -f7) && (( t > $(date +%s) + 17900 && t <= $(date +%s) + 18000 ))'
sed -i "" '$d' $L; sed -i "" '$d' $L
rm $T_LOG/curl
for i in 1 2 3; do ev rate_limit "$msg" | $H; done
ok "alert hook: a burst pushes once, naming the account and never the repo, with the keys kept off the command line" \
  '[[ $(wc -l < $T_LOG/curl) -eq 1 && $(<$T_LOG/curl) == *"Claude main hit its limit"*api.pushover.net* && $(<$T_LOG/curl) != *secretclient* && $(<$T_LOG/curl) != *SECRET* ]]'
rm $T_LOG/curl $TMPDIR/cl-alert-*
ev rate_limit "x" '429 {"type":"error","error":{"type":"rate_limit_error","message":"Usage credits are required for this model.","details":{"error_code":"credits_required"}}}' | $H
ok "alert hook: the credits-required kind is logged but not pushed" '[[ ! -e $T_LOG/curl && $(tail -1 $L | cut -f4) == credits_required ]]'
ok "cl-doctor: lists the last real limit per account, not the credits kind" \
  'out=$(cl-doctor | sed -n "/last real limit/,\$p"); [[ $(grep "^  solo " <<<$out) == *"resets 4pm"* && $(grep "^  main " <<<$out) == *"resets 4pm"* ]]'
ev rate_limit "$msg" "429 Too Many Requests" | $H
ok "alert hook: an ordinary limit that carries error details is still pushed" '[[ $(wc -l < $T_LOG/curl) -eq 1 ]]'
rm $T_LOG/curl; jq -nc '{error:"authentication_failed",cwd:"/x/secretclient"}' | CLAUDE_CONFIG_DIR=$X $H
ok "alert hook: a dropped login is logged and pushed, naming the account" \
  '[[ $(tail -1 $L | cut -f2,3) == $'"'"'solo\tauthentication_failed'"'"' && $(<$T_LOG/curl) == *"Claude solo was signed out"* && $(<$T_LOG/curl) != *secretclient* ]]'
rm $T_LOG/curl; jq -nc '{error:"account_on_hold",cwd:"/x/secretclient"}' | CLAUDE_CONFIG_DIR=$X $H
ok "alert hook: a blocked account is logged and pushed" \
  '[[ $(tail -1 $L | cut -f2,3) == $'"'"'solo\taccount_on_hold'"'"' && $(<$T_LOG/curl) == *"Claude solo is blocked"* ]]'

rm -f $T_LOG/curl $TMPDIR/cl-alert-*(N)
for i in 1 2 3 4 5 6; do ev rate_limit "$msg" | $H & done; wait
ok "alert hook: limits that arrive at the same moment send one push" '[[ $(wc -l < $T_LOG/curl) -eq 1 ]]'
rm -f $T_LOG/curl $TMPDIR/cl-alert-*(N); sed -i "" /push_failed/d $L
ev rate_limit "$msg" | STUB_KEYCHAIN_LOCKED=1 $H
ok "alert hook: a Keychain that cannot be read counts as a failed push, and frees the next event to try again" \
  '[[ ! -e $T_LOG/curl && $(grep -c push_failed $L) -eq 1 && -z $(print -l $TMPDIR/cl-alert-*(N)) ]]'
sed -i "" /push_failed/d $L; ev rate_limit "$msg" | STUB_NO_KEYS=1 $H
ok "alert hook: no keys at all is the push switched off, not a failed one" '[[ ! -e $T_LOG/curl ]] && ! grep -q push_failed $L'
rm -f $TMPDIR/cl-alert-*(N)

n=$(wc -l < $L)
jq -nc --arg m $'x · resets 4pm\t9\t9999999999\e[31m · y' --arg c $'/x/re\npo\e[2J' '{error:"rate_limit",last_assistant_message:$m,cwd:$c}' | $H
ok "alert hook: tabs, line breaks and escape codes sent by a session cannot forge columns or lines in the log" \
  '[[ $(( $(wc -l < $L) - n )) -eq 1 && $(tail -1 $L | awk -F"\t" "{print NF}") -eq 7 ]] && (( $(tail -1 $L | cut -f7) <= $(date +%s) + 18000 )) && ! grep -q "$ESC" $L'
sed -i "" '$d' $L
mv $L $L.keep; ln -s $T/victim-log $L; ev rate_limit "$msg" | $H 2>/dev/null
ok "alert hook: does not write through a link left where its log goes" '[[ ! -e $T/victim-log ]]'
rm $L; mv $L.keep $L

rm -f $T_LOG/curl $TMPDIR/cl-alert-*
ok "alert hook: a push that fails is logged, and tried again on the next event" \
  'ev rate_limit "$msg" | STUB_CURL_FAIL=1 $H; ev rate_limit "$msg" | $H; [[ $(grep -c push_failed $L) -eq 1 && $(wc -l < $T_LOG/curl) -eq 2 ]]'
D=$T/sshd; mkdir -p $D/sshd_config.d $D/authorized_keys; CC_SSHD=$D
sed "s/YOUR_MAC_USER/$USER/; s/PHONE_TAILSCALE_IP/100.64.0.9/" $ROOT/etc/010-remote-hardening.conf > $D/sshd_config.d/010-remote-hardening.conf
print "ssh-ed25519 AAAA phone" > $D/authorized_keys/$USER; chmod 444 $D/authorized_keys/$USER $D/sshd_config.d/010-remote-hardening.conf; chmod 555 $D/authorized_keys
ok "cl-doctor: the phone door is quiet when off, and fine with its rules and one protected key" \
  '[[ $(cl-doctor) == *"phone shell: off"* ]] && out=$(STUB_SSHD_ON=1 cl-doctor) && [[ $out == *"phone shell: on"* ]] && ! grep -qE "^! (the phone|Remote Login)" <<<$out'
keyflag() { STUB_SSHD_ON=1 cl-doctor | grep -q "^! the phone.s key file"; }
chmod 644 $D/authorized_keys/$USER
ok "cl-doctor: flags a key file you can write" keyflag
print "ssh-ed25519 AAAA other" >> $D/authorized_keys/$USER; chmod 444 $D/authorized_keys/$USER
ok "cl-doctor: flags a key file that holds a second key" keyflag
chmod 644 $D/sshd_config.d/010-remote-hardening.conf; sed -i "" /PasswordAuthentication/d $D/sshd_config.d/010-remote-hardening.conf
ok "cl-doctor: flags Remote Login left on with a rule gone, which cl-check passes on" \
  'STUB_SSHD_ON=1 cl-doctor | grep -q "^! Remote Login is on but its rules" && STUB_SSHD_ON=1 cl-check | grep -q "Remote Login is on but its rules"'
CC_SSHD=/etc/ssh
ok "cl-doctor: says the push is on, and flags a push that failed in the last day" \
  'out=$(cl-doctor); [[ $out == *"phone push: on"* && $out == *"! a phone push failed"* ]]'
sed -i "" /push_failed/d $L
print -r -- "2026-01-01T00:00:00"$'\t'"zz"$'\t'"rate_limit"$'\t'"-"$'\t'"resets ${ESC}[2J4pm"$'\t'"r"$'\t'"-" >> $L
ok "cl-doctor: never prints escape codes that got into the log" 'out=$(cl-doctor); [[ $out == *"  zz "* && $out != *$ESC* ]]'
sed -i "" '$d' $L
ok "cl-doctor: no flag once that line is gone, and says off when the Keychain has no Pushover keys" \
  '! cl-doctor | grep -q "push failed" && STUB_NO_KEYS=1 cl-doctor | grep -q "phone push: off"'
ok "cl-doctor: flags one Pushover key without the other" 'STUB_NO_USER_KEY=1 cl-doctor | grep -q "^! phone push: one of the two"'
mkdir -p $HOME/.claude-odd $T/another-store; ln -s $T/another-store $HOME/.claude-odd/projects
ok "cl: a projects link that points somewhere else is not sharing, and the doctor says so" \
  '(CC_ACCOUNTS=(odd solo); _cl_pick share; [[ $REPLY == solo ]]) && (CC_ACCOUNTS+=(odd); cl-doctor) | grep -q "claude-odd/projects is a link, but not to"'
rm -rf $HOME/.claude-odd
ok "alert hook: logs the exact reset time the transcript holds" \
  'print -r -- "{\"isApiErrorMessage\":true,\"quotaLimits\":{\"resetsAt\":1900000000}}" > $T_LOG/tr.jsonl; rm $TMPDIR/cl-alert-*
   jq -nc --arg t $T_LOG/tr.jsonl "{error:\"rate_limit\",transcript_path:\$t,last_assistant_message:\"x · resets 4pm\"}" | $H; [[ $(tail -1 $L | cut -f7) == 1900000000 ]]'

rm -f $L
ev rate_limit "You've hit your Fable limit · resets Dec 17 at 5am (UTC). /model to switch models." "manage usage credits" | STUB_NO_KEYS=1 CLAUDE_CONFIG_DIR=$X $H
ok "alert hook: a limit on one model is logged for that model, so the account stays free for its other models" \
  '[[ $(cut -f2,4,5 $L) == $'"'"'solo\tmodel:fable\tresets Dec 17 at 5am (UTC)'"'"' && -z $(_cl_until solo) && -n $(_cl_until solo fable) && -z $(_cl_until solo opus) ]]'

# --- cl picks the account, and moves on at a limit
export STUB_HOOK=$H; rm -f $L $T_LOG/curl $TMPDIR/cl-alert-*; cd $R/Acme/app
lim() { printf '%s\t%s\trate_limit\t%s\tresets x\trepo\t%s\n' "$(date -r ${4:-$(date +%s)} +%FT%T)" $1 ${3:--} $2 >> $L; }
ok "cl: with no name it starts the first account in the list" 'cl | grep -qF "CFG=[$X]"'
# The usage figures an account's sessions save: account, percent of its session and of its week, seconds to the session's reset.
U=$HOME/.local/var/tagteam; mkdir -p $U
used() { print "$(date +%s) $2 $(( $(date +%s) + ${4:-3000} )) $3 $(( $(date +%s) + 90000 ))" > $U/usage-$1; }
used solo 80 20
ok "cl: with no name it starts the account with the most room, one without figures counting as half used, and says which it passed over" \
  'out=$(cl 2>&1); [[ $out == *"solo is 80% used; prime has more room"*"CFG=[unset]"* ]]'
used solo 30 45; used main 26 5
ok "cl: accounts in the same quarter count as equal, so the listed order decides" 'cl | grep -qF "CFG=[$X]"'
used solo 95 10 -60; used main 30 5
ok "cl: a window whose reset has passed counts as unused" 'cl | grep -qF "CFG=[$X]"'
rm $U/usage-*
lim solo $(( $(date +%s) + 600 ))
ok "cl: skips an account that is at its limit, and says until when" \
  'out=$(cl 2>&1); [[ $out == *"CFG=[unset]"* && $(grep -c "solo is at its limit until" <<<$out) -eq 1 ]]'
ok "cl: a named account is used even at its limit" 'cl solo | grep -qF "CFG=[$X]"'
rm $L; lim main $(( $(date +%s) + 600 ))
ok "cl: says nothing about an account at its limit that comes after the one it starts" 'out=$(cl 2>&1); [[ $out == *"CFG=[$X]"* && $out != *"at its limit"* ]]'
rm $L; lim solo $(( $(date +%s) - 60 )); lim solo $(( $(date +%s) + 600 )) credits_required
ok "cl: a limit that has reset, or one about usage credits, does not count" 'cl | grep -qF "CFG=[$X]"'
rm $L; lim solo $(( $(date +%s) + 600 )); lim main $(( $(date +%s) + 300 ))
ok "cl: when every account is at its limit it starts the one that resets first, and says so" \
  'out=$(CC_ACCOUNTS=(solo prime) cl 2>&1); [[ $out == *"CFG=[unset]"* && $out == *"every account is at its limit"* && $(grep -c "solo is at its limit until" <<<$out) -eq 1 ]]'
rm $L; lim solo $(( $(date +%s) + 600 )) model:fable
ok "cl: an account with none of the model left is passed over while another has some; named, it starts on the next model" \
  'out=$(cl --model=fable 2>&1); [[ $out == *"solo has no fable left until"*"CFG=[unset]"*"ARG=[--model=fable]"* && $out != *"ARG=[opus]"* ]] \
   && out=$(cl solo --model=fable 2>&1) && [[ $out == *"solo has no fable left; starting on opus"*"CFG=[$X]"*"ARG=[--model]"*"ARG=[opus]"* && $out != *"--model=fable"* ]]'
lim main $(( $(date +%s) + 900 )) model:fable
ok "cl: when no account has the model left it starts on the next one" \
  'out=$(CC_ACCOUNTS=(solo prime) cl --model=fable 2>&1); [[ $out == *"no account has fable left; starting on opus"*"CFG=[$X]"*"ARG=[--model]"*"ARG=[opus]"* && $out != *"--model=fable"* ]]'
rm $L
# Claude files a conversation under the folder it was started in; cl only reopens one of this folder.
conv=$MAIN/projects/${${:-$R/Acme/app}//[^A-Za-z0-9]/-}/11111111-2222-3333-4444-555555555555.jsonl; mkdir -p ${conv:h}; print '{}' > $conv
ok "cl: at a limit it reopens the same conversation on the next account, once, with the same flags" \
  'out=$(STUB_LIMIT=solo cl --permission-mode=plan --continue 2>&1); [[ $(grep -c "^CFG=" <<<$out) -eq 2 && $out != *STILL-OPEN* \
     && ${out##*CFG=\[unset\]} == *"ARG=[--permission-mode=plan]"*"ARG=[--resume]"*"ARG=[11111111-2222-3333-4444-555555555555]"*"ARG=[Continue"* \
     && ${out##*CFG=\[unset\]} != *"--continue"* && $(cut -f2 $L) == solo ]]'
rm -f $L $T_LOG/loops
ok "cl: limits made up inside the session cannot send the conversation round the accounts without end" \
  'out=$(STUB_LOOP=1 CC_ACCOUNTS=(solo prime) cl 2>&1); [[ $(grep -c "^CFG=" <<<$out) -eq 2 && $out == *"Not moving again"* ]]'
rm -f $L $T_LOG/loops $TMPDIR/cl-rotate-*(N)
ok "cl: when every account that shares has hit its limit it stops and says so" \
  'out=$(STUB_LIMIT=all CC_ACCOUNTS=(solo prime acme) cl 2>&1); [[ $(grep -c "^CFG=" <<<$out) -eq 2 && $out == *"no other account"* && $out != *".claude-acme"* ]]'
rm $L
ok "cl: at a limit on one model it moves to an account that has it left, and when none has, goes on with the next model where it is" \
  'out=$(STUB_LIMIT=all STUB_LIMIT_MODEL=Fable CC_ACCOUNTS=(solo prime) cl 2>&1); [[ $(grep -c "^CFG=" <<<$out) -eq 3 && $(grep -c "ARG=\[--model\]" <<<$out) -eq 1 \
     && $out == *"solo has no fable left; continuing on prime"$'"'"'\n'"'"'*"prime has no fable left; continuing on prime with opus"* \
     && ${out##*CFG=} == "[unset]"*"ARG=[--model]"*"ARG=[opus]"*"ARG=[--resume]"* && $(cut -f4 $L | sort -u) == model:fable ]]'
rm -f $L; lim solo $(( $(date +%s) + 600 )) model:zzz
ok "cl: a limit on a model it has no fallback for counts for the whole account, so a made-up name is never passed on as a model" \
  '[[ -n $(_cl_until solo) ]] && _cl_last solo && [[ -z $reply[2] ]]'
rm -f $L $TMPDIR/cl-rotate-*(N)
ok "cl: it does not move a headless run, a run with a prompt, a subcommand, or anything with CC_ROTATE=off" \
  'bad=; for c in "cl solo --print" "cl solo --bg" "cl solo hi" "cl solo --permission-mode plan" "cl solo agents" "CC_ROTATE=off cl solo"; do out=$(export STUB_LIMIT=solo; eval $c 2>&1); [[ $(grep -c "^CFG=" <<<$out) -eq 1 && $out == *STILL-OPEN* ]] || bad+=" [$c]"; done; [[ -z $bad ]]'
rm $L
ok "cl: an account that does not share the store is not moved" \
  'out=$(STUB_LIMIT=all cl acme 2>&1); [[ $(grep -c "^CFG=" <<<$out) -eq 1 && $out == *STILL-OPEN* ]]'
rm -f $L
ok "alert hook: leaves a session alone that cl is not waiting on" \
  'out=$(CL_RUN=1 CLAUDE_CONFIG_DIR=$X STUB_LIMIT=solo claude 2>&1); [[ $out == *STILL-OPEN* && -z $(print -l $TMPDIR/cl-rotate-*(N)) ]]'
zmodload zsh/system   # the pid is read in its own statement: in a prefix assignment zsh reads it after the fork
ok "alert hook: a Claude run started inside the session does not end it, or anything above it" \
  'out=$(me=$sysparams[pid]; CL_RUN=$me CLAUDE_CONFIG_DIR=$X STUB_LIMIT=solo sh -c "claude; echo AFTER" 2>&1; :); [[ $out == *STILL-OPEN*AFTER* && -z $(print -l $TMPDIR/cl-rotate-*(N)) ]]'
print keep > $HOME/victim.txt
ok "alert hook: a link planted where it leaves the session id is replaced, not followed" \
  'out=$(me=$sysparams[pid]; m=$TMPDIR/cl-rotate-$me; ln -s $HOME/victim.txt $m; CL_RUN=$me CLAUDE_CONFIG_DIR=$X STUB_LIMIT=solo claude 2>&1; [[ ! -L $m && $(<$m) == 1111* ]] && print MARKER-OK)
   [[ $out == *MARKER-OK* && $out != *STILL-OPEN* && $(<$HOME/victim.txt) == keep ]]'
rm -f $L $TMPDIR/cl-rotate-*(N)
ok "cl: a session id left behind with no limit logged is not acted on" \
  'out=$(STUB_FORGE=1 cl 2>&1); [[ $(grep -c "^CFG=" <<<$out) -eq 1 ]]'
mv $conv $T/conv.keep; mkdir -p $MAIN/projects/-x; cp $T/conv.keep $MAIN/projects/-x/${conv:t}
ok "cl: at a limit, a session id that is no conversation of this folder is not reopened" \
  'out=$(STUB_LIMIT=solo cl 2>&1); [[ $(grep -c "^CFG=" <<<$out) -eq 1 ]]'
mv $T/conv.keep $conv; rm -rf $MAIN/projects/-x $L $TMPDIR/cl-alert-*(N) $TMPDIR/cl-rotate-*(N)
printf '%s\tsolo\trate_limit\t429 Too Many Requests\t-\trepo\t-\n' "$(date +%FT%T)" > $L
ok "cl: a refusal that names no reset is not a usage limit" 'cl | grep -qF "CFG=[$X]"'
rm -f $L $T_LOG/curl $TMPDIR/cl-alert-*(N) $TMPDIR/cl-rotate-*(N); unset STUB_HOOK

# --- etc/statusline.sh: the account segment
SL=$ROOT/etc/statusline.sh; plain() { sed -E $'s/\x1b\\[[0-9;]*m//g'; }
sl() { print -r -- '{"model":{"display_name":"Opus"}}' | "$@" $SL | plain; }
ok "cl: turns off the question Claude asks before going on under another account" 'cl solo >/dev/null; [[ $(<$T_LOG/dialog) == 1 ]]'
ok "cl: tells the session which account it runs on" 'cl solo >/dev/null; [[ $(<$T_LOG/acct) == solo ]] && cl main >/dev/null && [[ $(<$T_LOG/acct) == prime ]]'
ok "status line: starts with the account, marked when cl can move the session" \
  '[[ $(sl env CL_ACCT=acme CL_RUN=123) == "acme ⇄ │ Opus"* && $(sl env CL_ACCT=acme) == "acme │ Opus"* ]]'
ok "status line: without cl it reads the account from the config folder, or says main" \
  '[[ $(sl env CLAUDE_CONFIG_DIR=$HOME/.claude-beta) == "beta │"* && $(sl env -u CLAUDE_CONFIG_DIR -u CL_ACCT) == "main │"* ]]'
rm -f $L; lim acme $(( $(date +%s) + 2*3600 + 600 )); lim main $(( $(date +%s) - 60 )); lim solo $(( $(date +%s) + 3*86400 + 3700 )) credits_required
ok "status line: lists the accounts at their limit with the time left, and only those" \
  'out=$(sl env CL_ACCT=solo); [[ $out == *"out: acme ⟳2h"* && $out != *main* && $out != *"solo ⟳"* ]]'
lim beta $(( $(date +%s) + 2*3600 + 600 )) model:fable
ok "status line: an account that is out of one model is shown with that model" '[[ $(sl env CL_ACCT=solo) == *"beta:fable ⟳2h"* ]]'
printf 'x\t\033[31mevil\trate_limit\t-\tresets x\tr\t9999999999\n' >> $L
ok "status line: prints nothing from the log or the environment that is not a plain account name" \
  'out=$(print -r -- "{}" | env CL_ACCT=$'"'"'a\e[31mb;c'"'"' $SL); [[ $out != *"[31m"* && $out != *evil* ]]'
rm -f $L; unfunction sl plain
# A session's status line run: percent and reset of its session window (none when empty), percent of its week, then the environment.
now=$(date +%s)
rl() { jq -nc --arg h "$1" --arg hr "$2" --arg d $3 --arg dr $(( now + 90000 )) \
  '{rate_limits: ({seven_day: {used_percentage: ($d | tonumber), resets_at: ($dr | tonumber)}} + (if $h == "" then {} else {five_hour: {used_percentage: ($h | tonumber), resets_at: ($hr | tonumber)}} end))}' | env ${@:4} $SL > /dev/null; }
rl 41.2 $(( now + 3000 )) 12 CLAUDE_CONFIG_DIR=$X CL_ACCT=acme; rl 7 $(( now + 3000 )) 3 CL_ACCT=prime
ok "status line: saves the account's usage figures under the name of its config folder, for cl and cl-usage" \
  '[[ $(cut -d" " -f2- $U/usage-solo) == "41 $(( now + 3000 )) 12 $(( now + 90000 ))" && $(cut -d" " -f2- $U/usage-main) == "7 $(( now + 3000 )) 3 $(( now + 90000 ))" && ! -e $U/usage-acme ]]'
rl 30 $(( now + 3000 )) 12 CLAUDE_CONFIG_DIR=$X; a=$(cut -d" " -f2,4 $U/usage-solo); rl "" "" 14 CLAUDE_CONFIG_DIR=$X; b=$(cut -d" " -f2,4 $U/usage-solo)
rl 5 $(( now + 9000 )) 14 CLAUDE_CONFIG_DIR=$X
ok "status line: a session with older figures does not replace newer ones, and a new window does" \
  '[[ $a == "41 12" && $b == "41 14" && $(cut -d" " -f2,3 $U/usage-solo) == "5 $(( now + 9000 ))" ]]'
ln -s $T/planted $U/usage-acme; rl 50 $(( now + 3000 )) 50 CLAUDE_CONFIG_DIR=$HOME/.claude-acme
ok "status line: does not write the figures through a link left at their path" '[[ ! -e $T/planted ]]'
rm -f $U/usage-*; unfunction rl

# --- hooks/cl-move.sh: `cl <name>` typed inside a session
export STUB_MOVE_HOOK=$ROOT/hooks/cl-move.sh; CC_ACCOUNTS=(solo prime acme)   # acme has its own store
second() { print -r -- "${1##*claude: }"; }   # what the last launch printed
saved=$conv; print '{}' > $saved   # the conversation, once it has a turn
ok "move: typed inside a session, cl <name> reopens the conversation on that account, with the flags and no new prompt" \
  'out=$(STUB_MOVE=main cl solo --permission-mode=plan 2>&1); two=$(second "$out"); [[ $(grep -c "^CFG=" <<<$out) -eq 2 && $out != *PROMPT-WENT-ON* \
     && $two == *"CFG=[unset]"*"ARG=[--permission-mode=plan]"*"ARG=[--resume]"*"ARG=[11111111-2222-3333-4444-555555555555]"* && $two != *Continue* ]]'
rm $T_LOG/moved
ok "move: cl next goes to the account after this one that shares the store, wrapping round" \
  'out=$(STUB_MOVE=next cl solo 2>&1); rm $T_LOG/moved; back=$(STUB_MOVE=next cl main 2>&1)
   [[ $(grep -c "^CFG=" <<<$out) -eq 2 && $(second "$out") == *"CFG=[unset]"*"ARG=[--resume]"* && $(second "$back") == *"CFG=[$X]"*"ARG=[--resume]"* ]]'
rm $T_LOG/moved
ok "move: an account that cannot take the conversation leaves it open where it was, and says why" \
  'out=$(STUB_MOVE=acme cl solo 2>&1); [[ $(grep -c "^CFG=" <<<$out) -eq 2 && $out == *"acme does not share"* && $(second "$out") == *"CFG=[$X]"*"ARG=[--resume]"* ]]'
rm $T_LOG/moved $saved
ok "move: a session with nothing said yet starts fresh on the other account" \
  'out=$(STUB_MOVE=main cl solo --permission-mode=plan 2>&1); two=$(second "$out"); [[ $two == *"CFG=[unset]"*"ARG=[--permission-mode=plan]"* && $two != *--resume* ]]'
rm $T_LOG/moved
ok "move: a session cl cannot move keeps running, and the hook says what to type instead" \
  'out=$(STUB_MOVE=main cl solo "a prompt" 2>&1); rm $T_LOG/moved; nxt=$(STUB_MOVE=next cl solo "a prompt" 2>&1)
   [[ $(grep -c "^CFG=" <<<$out) -eq 1 && $out == *"cl main --continue"*"PROMPT-WENT-ON rc=2"* && $nxt == *"cl <account> --continue"*"rc=2"* ]]'
rm $T_LOG/moved
ok "move: the main account answers to its own name too" \
  'out=$(STUB_MOVE=prime cl solo 2>&1); [[ $(grep -c "^CFG=" <<<$out) -eq 2 && $(second "$out") == *"CFG=[unset]"* ]]'
rm $T_LOG/moved; mkdir -p $MAIN/projects/-x; print '{}' > $MAIN/projects/-x/${saved:t}
ok "move: a conversation of another folder is not reopened here; the move starts fresh" \
  'out=$(STUB_MOVE=main cl solo 2>&1); [[ $(grep -c "^CFG=" <<<$out) -eq 2 && $(second "$out") == *"CFG=[unset]"* && $(second "$out") != *--resume* ]]'
rm -rf $T_LOG/moved $MAIN/projects/-x; print '{}' > $saved; CC_MANUAL=(prime)
ok "move: nothing inside a session can move it onto an account kept for use by name" \
  'out=$(STUB_MOVE=main cl solo 2>&1); [[ $out == *"used by name only"* && $(grep -c "^CFG=" <<<$out) -eq 2 && $(second "$out") == *"CFG=[$X]"*"ARG=[--resume]"* ]]'
CC_MANUAL=(); rm -f $T_LOG/moved $saved
typed() { jq -nc --arg p "$1" '{prompt:$p,session_id:"11111111-2222-3333-4444-555555555555"}' | $STUB_MOVE_HOOK 2>&1; print "rc=$?"; }
ok "move: any other prompt goes to Claude untouched" \
  '[[ $(typed "cl solo is a nice wrapper") == rc=0 && $(typed "cl banana") == rc=0 && $(typed "please cl next") == rc=0 && $(typed "fix the bug") == rc=0 ]]'
rm -f $T_LOG/moved $TMPDIR/cl-rotate-*(N); unset STUB_MOVE_HOOK; unfunction typed second

# --- hooks/shared-projects-allow.sh
P=$ROOT/hooks/shared-projects-allow.sh; S=$MAIN/projects; SOLO=$HOME/.claude-alone/projects
mkdir -p $S/-proj/memory $S/-proj/sess1/tool-results $S/-proj/sess2/tool-results $S/-other/memory $SOLO/-proj/memory
print x > $S/-proj/memory/old.md; print secret > $HOME/outside.txt; ln -s $HOME/outside.txt $S/-proj/memory/evil.md
ask() { jq -nc --arg t $1 --arg f "$2" --arg tp "${3:-$X/projects/-proj/sess1.jsonl}" \
  '{tool_name:$t,tool_input:{file_path:$f},transcript_path:$tp,session_id:"sess1"}' | $P; }
via=$X/projects
ok "memory hook: allows a new and an existing memory note of this project, reached through the link" \
  '[[ $(ask Write $via/-proj/memory/new.md) == *\"behavior\":\"allow\"* && $(ask Edit $via/-proj/memory/old.md) == *allow* ]]'
ok "memory hook: silent for another project's memory" '[[ -z $(ask Write $via/-other/memory/a.md) ]]'
ok "memory hook: silent for a non-markdown file and for a subfolder" \
  '[[ -z $(ask Write $via/-proj/memory/run.sh) && -z $(ask Write $via/-proj/memory/sub/a.md) ]]'
ok "memory hook: silent for a link planted in the memory folder" '[[ -z $(ask Edit $via/-proj/memory/evil.md) ]]'
mkdir -p $HOME/elsewhere/sub; ln -s $HOME/elsewhere/sub $S/-proj/memory/lnk; ln -s $HOME/not-there-yet $S/-proj/memory/dangling.md; ln $HOME/outside.txt $S/-proj/memory/hard.md
ok "memory hook: silent for a path that climbs out through a linked folder" '[[ -z $(ask Write $via/-proj/memory/lnk/../x.md) ]]'
ok "memory hook: silent for a link whose target does not exist yet, and for a hard link" \
  '[[ -z $(ask Write $via/-proj/memory/dangling.md) && -z $(ask Edit $via/-proj/memory/hard.md) ]]'
ok "memory hook: silent when the session's projects folder is not the shared store" \
  '[[ -z $(ask Write $SOLO/-proj/memory/a.md $SOLO/-proj/sess1.jsonl) ]]'
ok "memory hook: allows reading this session's tool results, not another session's" \
  '[[ $(ask Read $via/-proj/sess1/tool-results/a.txt) == *allow* && -z $(ask Read $via/-proj/sess2/tool-results/a.txt) ]]'
ok "memory hook: allows reading this project's memory notes, and still not a planted link or another project's" \
  '[[ $(ask Read $via/-proj/memory/old.md) == *allow* && -z $(ask Read $via/-proj/memory/evil.md) && -z $(ask Read $via/-other/memory/a.md) ]]'
ok "memory hook: silent for other tools" '[[ -z $(ask Bash $via/-proj/memory/new.md) ]]'

# A worktree on a branch with no commit yet: the tests need the worktree, not a commit, and the guard
# refuses agents a commit made under a throwaway home.
git init -q $R/Acme/wtmain && git -C $R/Acme/wtmain worktree add -q --orphan $R/Acme/wtmain/.claude/worktrees/w1
wt=$R/Acme/wtmain/.claude/worktrees/w1; common=$(git -C $wt rev-parse --path-format=absolute --git-common-dir)
mainkey=${${common:h}//[^A-Za-z0-9]/-}; mkdir -p $S/$mainkey/memory $S/-wtproj
askwt() { jq -nc --arg f "$1" --arg tp $X/projects/-wtproj/sess1.jsonl --arg c $wt '{tool_name:"Write",tool_input:{file_path:$f},transcript_path:$tp,session_id:"sess1",cwd:$c}' | $P; }
ok "cl: in a worktree, a sharing account is given the main checkout's memory folder" \
  '(cd $wt && cl solo) | grep -qF "\"$MAIN/projects/$mainkey/memory\""'
ok "cl: no memory folder for an account that does not share, for a subcommand, or for agents" \
  '(cd $wt && ! cl acme | grep -q autoMemory && ! cl solo mcp list | grep -q autoMemory && ! cl solo agents | grep -q autoMemory)'
ok "memory hook: a worktree session may write the main checkout's memory, and still no other project's" \
  '[[ $(askwt $via/$mainkey/memory/a.md) == *allow* && -z $(askwt $via/-other/memory/a.md) ]]'

# --- shell/tagteam.zsh: tn, dev
tn acme >/dev/null
ok "tn: switches to a known profile" 'grep -qx "switch acme" $T_LOG/tailscale'
ok "tn: on a company tailnet nothing may connect in, and on home it may again" \
  'grep -qx "set --shields-up=true" $T_LOG/tailscale && ! grep -q "shields-up=false" $T_LOG/tailscale && tn home >/dev/null && grep -qx "set --shields-up=false" $T_LOG/tailscale'
: > $T_LOG/tailscale; tn acme 2h >/dev/null; /bin/sleep 1.5
ok "tn: with a time, it goes back to home by itself and lets connections in again" \
  '[[ $(grep -n "switch" $T_LOG/tailscale | tr "\n" " ") == "1:switch acme "*":switch home "* && $(tail -1 $T_LOG/tailscale) == "set --shields-up=false" ]]'
: > $T_LOG/tailscale; STUB_SLEEP_REAL=1 tn globex 1h >/dev/null; read -r pid _ < $TMPDIR/tn-return.pid
ok "tn: says when it will go back, and a later switch calls the timer off" \
  'kill -0 $pid && [[ $(tn) == *"back to home at "* ]] && tn acme >/dev/null && /bin/sleep 0.3 && ! kill -0 $pid 2>/dev/null && ! pgrep -P $pid >/dev/null && [[ ! -e $TMPDIR/tn-return.pid && $(grep -c "switch home" $T_LOG/tailscale) -eq 0 ]]'
ok "tn: refuses a time it cannot read, before switching" '! tn globex soon 2>/dev/null && [[ $(grep -c "switch globex" $T_LOG/tailscale) -eq 1 ]]'
: > $T_LOG/sleep; tn acme 90m >/dev/null; tn globex 30 >/dev/null; tn acme 2h >/dev/null; /bin/sleep 0.5
ok "tn: 90m is ninety minutes, a bare number is minutes, 2h is two hours, and zero is refused" \
  '[[ $(grep -cx 5400 $T_LOG/sleep) == 1 && $(grep -cx 1800 $T_LOG/sleep) == 1 && $(grep -cx 7200 $T_LOG/sleep) == 1 ]] && ! tn globex 0 2>/dev/null'
/bin/sleep 30 & other=$!; print -r -- "$other 12:00 Mon Jan 1 00:00:00 2001" > $TMPDIR/tn-return.pid
ok "tn: a note left by an older timer gets no other process killed, and is not shown as pending" \
  '[[ $(tn) != *"back to home at"* ]] && tn acme >/dev/null && kill -0 $other && [[ ! -e $TMPDIR/tn-return.pid ]]'
kill $other 2>/dev/null
STUB_TS_PLANT=$T/victim-note STUB_SLEEP_REAL=1 tn globex 1h >/dev/null
ok "tn: writes its note fresh, never through a link put at that path while it switches" '[[ ! -e $T/victim-note && ! -L $TMPDIR/tn-return.pid && -s $TMPDIR/tn-return.pid ]]'
tn home >/dev/null
ok "cl-doctor: flags a company tailnet that accepts connections, and not home or a shielded one" \
  'STUB_TS_SHIELDS=false STUB_TS_PROFILE=globex cl-doctor | grep -q "! Tailscale is on globex and accepts incoming" && ! cl-doctor | grep -q "accepts incoming" && ! STUB_TS_PROFILE=globex STUB_TS_SHIELDS=true cl-doctor | grep -q "accepts incoming"'
out=$(: > $T_LOG/tailscale; STUB_TS_NO_SHIELD=1 tn globex 2>&1); rc=$?
ok "tn: a company tailnet whose shields do not go up is left again for home" \
  '(( rc )) && [[ $out == *"could not confirm shields"* && $(tr "\n" " " < $T_LOG/tailscale) == *"switch globex "*"switch home set --shields-up=false "* ]]'
out=$(: > $T_LOG/tailscale; STUB_TS_NO_SHIELD=1 STUB_TS_NO_HOME=1 tn globex 2>&1); rc=$?
ok "tn: and when it cannot get back to home either, Tailscale is switched off rather than left open" \
  '(( rc )) && [[ $out == *"Tailscale is off"* && $(tail -1 $T_LOG/tailscale) == down ]]'
tn home >/dev/null
ok "tn: rejects an unknown profile without calling tailscale switch" '! tn initech && ! grep -q "switch initech" $T_LOG/tailscale'
# --- bin/tn-setup.sh
TS=$ROOT/bin/tn-setup.sh; two='a1 mine.ts.net me@x.test*\nb2 acme.ts.net me@x.test\n'; : > $T_LOG/tailscale
ok "tn-setup: one login on two tailnets is refused by account, before anything is switched" \
  'out=$(STUB_TS_LIST=$two bash $TS home=me@x.test acme=me@x.test 2>&1); (( $? )) && [[ $out == *"matches 2 profiles"* ]] && ! grep -q "^switch [ab]" $T_LOG/tailscale'
ok "tn-setup: named by tailnet, each profile gets its name, only home is left open, and it ends where it started" \
  'STUB_TS_LIST=$two bash $TS home=mine.ts.net acme=b2 >/dev/null 2>&1 && [[ $(grep -E "^(switch [ab]|set --(nick|shields-up=false))" $T_LOG/tailscale | tr "\n" " ") == "switch a1 set --nickname=home set --shields-up=false switch b2 set --nickname=acme switch a1 " ]]'
ok "tn-setup: wants a profile called home, and a pair that matches no profile is an error" \
  '! STUB_TS_LIST=$two bash $TS acme=b2 2>/dev/null && ! STUB_TS_LIST=$two bash $TS home=a1 acme=nosuch 2>/dev/null'
out=$(WARP_OK_AFTER=2 tn warp on)
ok "tn warp on: retries once when the first connect does not take, then checks DNS and reports" \
  '[[ $(grep -c "^connect" $T_LOG/warp) -eq 2 && $(wc -l < $T_LOG/heal) -eq 1 && $out == *"WARP: Status update: Connected"* ]]'
cd $R/Acme/app/src; dev -d
ok "dev: makes one session for the repo you are in, with shell and codex windows" \
  'grep -q "new-session -d -s Acme-app -c $R/Acme/app -n shell" $T_LOG/tmux && grep -q "new-window -t =Acme-app: -c $R/Acme/app -n codex" $T_LOG/tmux'
dev -d my.site
ok "dev: a repo name with a dot gets a name tmux will keep" 'grep -q -- "-s Acme-my_site " $T_LOG/tmux'
cd $wt; dev -d
ok "dev: in a git worktree the session opens in the worktree, under its own name" \
  'grep -q "new-session -d -s Acme-wtmain-w1 -c $wt -n shell" $T_LOG/tmux'
ok "dev: refuses an ambiguous name and a path that climbs out" '! dev -d app && ! dev -d Acme/../../x'
bad="$R/Acme/wtmain/.claude/worktrees/w#(touch $T/pwned)"; git -C $R/Acme/wtmain worktree add -q -b wbad "$bad"; : > $T_LOG/tmux; cd "$bad"
ok "dev: refuses a folder whose name tmux would run as a command" '[[ $PWD == $bad ]] && ! dev -d >/dev/null && ! grep -q new-session $T_LOG/tmux'
: > $T_LOG/tmux; STUB_TMUX_HAS=Acme-app _dev_tmux; STUB_TMUX_HAS="Acme-app home" _dev_tmux
ok "tmux: a terminal at the Mac makes the general session when it is missing, other sessions or not, and only then" \
  '[[ $(grep -c "new-session" $T_LOG/tmux) == 1 ]] && grep -q "new-session -d -s home -c $R " $T_LOG/tmux && ! grep -q "^attach" $T_LOG/tmux'
: > $T_LOG/tmux; out=$(STUB_WHO_REMOTE=1 SSH_CONNECTION=x _dev_tmux); STUB_WHO_REMOTE=1 STUB_TMUX_HAS="Acme-app home" SSH_CONNECTION=x _dev_tmux
ok "tmux: a shell from the phone goes into the general session, and never starts a server" \
  '[[ $out == *"No tmux server"* ]] && [[ $(grep "^attach" $T_LOG/tmux) == "attach -t =home" ]] && ! grep -q "new-session" $T_LOG/tmux'
: > $T_LOG/tmux; STUB_WHO_REMOTE=1 STUB_TMUX_HAS=Acme-app SSH_CONNECTION=x _dev_tmux
ok "tmux: with no general session, the phone goes into whatever session there is" 'grep -qx attach $T_LOG/tmux'
: > $T_LOG/tmux; cd $R; dev -d; cd $R/Acme/app; dev -d home
ok "dev: outside a repo, or asked for home, it makes the general session in the repositories folder, with no codex window" \
  '[[ $(grep -c "new-session -d -s home -c $R -n shell" $T_LOG/tmux) == 2 ]] && ! grep -q "new-window" $T_LOG/tmux'
ok "dev: still refuses a name that matches no repo" '! dev -d nosuchrepo >/dev/null'
: > $T_LOG/tmux
ok "dev: an option it does not know, or a second name, gets the usage line and opens nothing" \
  '[[ $(dev -x 2>&1) == usage:* && $(dev -d other my.site 2>&1) == usage:* && ! -s $T_LOG/tmux ]]'
mkdir -p $R/_archive/Old/app-site; : > $T_LOG/tmux
ok "dev: part of a name is enough when one repo has it, the archive never counts, and an exact name wins" \
  'dev -d y.sit && grep -q -- "-s Acme-my_site " $T_LOG/tmux && dev -d other && grep -q -- "-s Acme-other " $T_LOG/tmux'
: > $T_LOG/tmux
ok "dev: when several repos have that part it opens none and lists them" \
  'out=$(dev -d a); (( $? == 1 )) && [[ ! -s $T_LOG/tmux && $out == *"  Acme/app"* && $out == *"  Beta/app"* && $out == *"  Acme/wtmain"* && $out != *app-site* ]]'
: > $T_LOG/tmux; STUB_TMUX_SERVER=1 SSH_CONNECTION=x _dev_tmux
ok "tmux: a shell that only claims to be a remote login is not put into the windows of the owner" '[[ ! -s $T_LOG/tmux ]]'
: > $T_LOG/tmux; cd $R/Acme/app
ok "dev: from the phone with no server it refuses, and with one it works" \
  '! SSH_CONNECTION=x dev -d && ! grep -q "new-session" $T_LOG/tmux && STUB_TMUX_SERVER=1 SSH_CONNECTION=x dev -d && grep -q "new-session -d -s Acme-app " $T_LOG/tmux'

# --- shell/tagteam.zsh: cl-check
CC_ACCOUNTS=(solo prime acme); mkdir -p $HOME/dev/_scratch; V=$HOME/.local/var/tagteam/claude-version
ok "cl-check: a healthy setup is quiet, runs one real session on the sharing account and notes the version" \
  'out=$(cl-check) && [[ -z $out && $(<$T_LOG/live) == $X && $(<$V) == stub ]]'
ok "cl-check: the same Claude version does not start another session" 'cl-check && [[ $(wc -l < $T_LOG/live) -eq 1 ]]'
ok "cl-check: a new version that refuses the memory write is reported, and tried again next time" \
  'out=$(STUB_VERSION=2 STUB_DENY=1 cl-check); rc=$?; [[ $rc -eq 1 && $out == *"refused permission for Write"* && $(<$V) == stub ]]'
ok "cl-check: a new version whose session prints no result is reported" \
  'out=$(STUB_VERSION=2 STUB_LIVE_SILENT=1 cl-check); [[ $out == *"printed no result"* && $(<$V) == stub ]]'
ok "cl-check: a note that did not land in main's store is reported" \
  'out=$(STUB_VERSION=2 STUB_NO_NOTE=1 cl-check); [[ $out == *"no memory file"* && $out != *refused* ]]'
ok "cl-check: its test session never runs on an account kept for use by name" \
  'rm -f $T_LOG/live; out=$(CC_MANUAL=(solo); STUB_VERSION=3 cl-check); [[ ! -e $T_LOG/live && $out == *"be tested"* ]]'
lim solo $(( $(date +%s) + 600 ))
ok "cl-check: its test session is not spent on an account that is at its limit" \
  'rm -f $T_LOG/live; out=$(STUB_VERSION=5 cl-check); [[ ! -e $T_LOG/live && $out == *"be tested"* ]]'
rm -f $L
ok "cl-check: reports a doctor warning" 'out=$(STUB_AUTH=api_key cl-check); [[ $? -eq 1 && $out == *"solo is on "*api_key* ]]'
ok "cl-check: reports an account whose dir is gone" '(CC_ACCOUNTS+=(corp); cl-check) | grep -q "claude-corp missing"'
ok "cl-check: reports a flag Claude no longer lists" 'STUB_NO_RESUME=1 cl-check | grep -q "no longer lists --resume"'

# --- cl-usage, and accounts cl only uses by name
ok "cl-usage: one line per account with its windows and the time left, and a warning where usage credits are on" \
  'out=$(STUB_USAGE=1 cl-usage 2>&1); [[ $(grep -c . <<<$out) -eq 3 && $(grep "^solo " <<<$out) == *"5h 85% ⟳2h"*"7d 44% ⟳1d1h"* \
     && $(grep "^solo " <<<$out) != *credits* && $(grep "^acme " <<<$out) == *"usage credits ON"* ]]'
ok "cl-usage: an account whose figures changed within the hour is not asked again: they are printed as saved" \
  'out=$(STUB_LIVE_SILENT=1 cl-usage 2>&1); [[ $(grep "^solo " <<<$out) == *"5h 85% ⟳2h"*"7d 44% ⟳1d1h"*"(as of 0h0m ago)"* ]]'
print "$(( $(date +%s) - 4000 )) 10 $(( $(date +%s) + 900 )) 20 $(( $(date +%s) + 9000 ))" > $U/usage-solo
ok "cl-usage: figures older than that are asked for, and what the account says is saved" \
  'out=$(STUB_USAGE=1 cl-usage 2>&1); [[ $(grep "^solo " <<<$out) == *"5h 85%"* && $(cut -d" " -f2,4 $U/usage-solo) == "85 44" ]]'
rm $U/usage-*
ok "cl-usage: says so when an account gives no figures" 'out=$(STUB_LIVE_SILENT=1 cl-usage 2>&1); [[ $(grep "^solo " <<<$out) == *"no figures"* ]]'
cd $R/Acme/app; CC_MANUAL=(solo)
ok "cl-usage: an account kept for use by name is asked only when it is named" \
  'out=$(STUB_USAGE=1 cl-usage 2>&1); ! grep -q "^solo " <<<$out && [[ $(STUB_USAGE=1 cl-usage solo 2>&1) == solo*"(by name only)"* ]] && ! cl-usage nosuch 2>/dev/null'
print "$(( $(date +%s) - 90000 )) -1 0 30 $(( $(date +%s) + 200000 ))" > $U/usage-solo
ok "cl-usage: unnamed, it prints what that account's own sessions saved, however old, and still does not ask it" \
  'out=$(STUB_USAGE=1 cl-usage 2>&1); [[ $(grep "^solo " <<<$out) == "solo "*"7d 30% ⟳2d7h  (as of 1d1h ago)  (by name only)" ]]'
rm $U/usage-*
ok "cl: an account kept for use by name is never picked, and still answers to its name" \
  '[[ $(cl 2>&1) == *"CFG=[unset]"* ]] && cl solo | grep -qF "CFG=[$X]"'
ok "cl: nor is a conversation moved onto it at a limit or by cl next" \
  'export STUB_HOOK=$ROOT/hooks/account-alert.sh STUB_MOVE_HOOK=$ROOT/hooks/cl-move.sh; rm -f $T_LOG/moved
   out=$(STUB_MOVE=next cl main 2>&1); [[ $out == *"no other account is free"* && $out != *"CFG=[$X]"* ]]'
CC_MANUAL=()

# --- cl-ls: every running session across the accounts, from the notes Claude keeps per session
mkdir -p $MAIN/sessions $X/sessions $HOME/.claude-acme/sessions; /bin/sleep 120 & other=$!
started() { print -r -- ${(j: :)${=$(LC_ALL=C TZ=UTC ps -o lstart= -p $1)}}; }
note() {   # note <account dir> <pid> <status> <waiting for> <process start> <name>
  jq -nc --argjson pid $2 --arg st $3 --arg w "$4" --arg b "$5" --arg n "$6" --arg c $R/Acme/app \
    '{pid: $pid, sessionId: "11111111-2222-3333-4444-555555555555", cwd: $c, status: $st, statusUpdatedAt: ((now - 150) * 1000 | floor), name: $n, procStart: $b}
     + (if $w == "" then {} else {waitingFor: $w} end)' > $1/sessions/$2.json; }
note $MAIN $$ idle "" "$(started $$)" "tidy up"
note $X $other waiting "permission prompt" "$(started $other)" "ship it"
note $X 999999 busy "" "Mon Jan 1 00:00:00 2001" $'evil\e[31m name'                 # no such process
note $HOME/.claude-acme $$ busy "" "Mon Jan 1 00:00:00 2001" "another process has this number now"
ok "cl-ls: lists each account's sessions with state, age, folder and name, the waiting one first" \
  'out=$(CC_ACCOUNTS=(solo prime acme) cl-ls); [[ ${out%%$'"'"'\n'"'"'*} == "solo "*"waiting: permission prompt"*"2m"*"Acme/app"*"ship it" \
     && $(grep "^prime " <<<$out) == *idle*"Acme/app"*"tidy up" && $(grep -c . <<<$out) -eq 4 ]]'
ok "cl-ls: a session whose process is gone, or whose number another process took, is stopped, with the line that reopens it and no escape codes" \
  'out=$(CC_ACCOUNTS=(solo prime acme) cl-ls); [[ $(grep -c "stopped" <<<$out) -eq 2 && $out == *"cl solo --resume 11111111-2222-3333-4444-555555555555"* \
     && $(grep "^acme " <<<$out) == *stopped* && $out != *$ESC* ]]'
kill $other 2>/dev/null; rm -f $MAIN/sessions/*.json(N) $X/sessions/*.json(N) $HOME/.claude-acme/sessions/*.json(N)
ok "cl-ls: says so when nothing is running" '[[ $(CC_ACCOUNTS=(solo prime) cl-ls) == "no Claude session is running" ]]'

# --- hooks/codex-usage-alert.sh, and Codex in cl-usage: both read the usage Codex writes into its session record
CX=$ROOT/hooks/codex-usage-alert.sh; roll=$T/rollout.jsonl; rm -f $L $T_LOG/curl
tc() { jq -nc --argjson p $1 --argjson u $(( $(date +%s) + 3*86400 + 36000 )) '{timestamp: "2026-12-17T10:00:00.000Z", type: "event_msg", payload: {type: "token_count",
  rate_limits: {primary: {used_percent: $p, window_minutes: 10080, resets_at: $u}, secondary: null, credits: {has_credits: true, balance: "512.40"}}}}' >> $roll; }
cxrun() { jq -nc --arg t $roll --arg c $R/Acme/app '{hook_event_name: "Stop", transcript_path: $t, cwd: $c}' | $CX; }
tc 67; out=$(cxrun 2>&1)
ok "codex alert: quiet below 90%, and it never prints" '[[ -z $out && ! -e $T_LOG/curl && ! -e $L ]]'
tc 93; cxrun; cxrun
ok "codex alert: one push when a window passes 90%, naming the credits it would go on to draw" \
  '[[ $(grep -c "Codex is at 93% of its week" $T_LOG/curl) -eq 1 && $(<$T_LOG/curl) == *"512 credits"* && ! -e $L ]]'
tc 100; out=$(cxrun 2>&1; cxrun 2>&1)
ok "codex alert: a used-up window is pushed once, and logged where the status line shows what is out" \
  '[[ -z $out && $(grep -c "Codex used up its week" $T_LOG/curl) -eq 1 && $(cut -f2,3 $L) == $'"'"'codex\trate_limit'"'"' && $(print -r -- "{}" | env CL_ACCT=solo $SL) == *"out:"*" codex "*"⟳3d"* ]]'
print keep > $T/victim; rm -f $L; ln $T/victim $L; : > $T_LOG/curl; rm -f $HOME/.local/var/tagteam/codex-alert-*(N); cxrun
ok "codex alert: does not write through a hard link left at the log" '[[ $(<$T/victim) == keep ]] && grep -q "Codex used up" $T_LOG/curl'
rm -f $L
mkdir -p $T/cx/sessions/2026/12/17; cp $roll $T/cx/sessions/2026/12/17/rollout-x.jsonl
ok "cl-usage: adds Codex's windows and credits from its own session record, and only when no account is named" \
  'out=$(CODEX_HOME=$T/cx STUB_USAGE=1 cl-usage 2>&1); [[ $(grep "^codex " <<<$out) == *"7d 100% ⟳3d"*"AT ITS LIMIT"*"credits 512"* ]] \
     && ! CODEX_HOME=$T/cx STUB_USAGE=1 cl-usage solo 2>&1 | grep -q "^codex"'
rm -f $L

# --- bin/pq-setup.sh: each case's ~/.ssh/config is a fixture in a home of its own (tests/fixture-ssh),
# since the guard refuses agents a script that writes a file by that name, in a throwaway home too.
PQ=$ROOT/bin/pq-setup.sh; CR=$'\r'; cp -R $ROOT/tests/fixture-ssh $T/ssh
pq() { HOME=$T/ssh/$1 bash $PQ ${@:2}; }
c=$T/ssh/hosts/.ssh/config; cp $c $T/sshcfg.orig
ok "pq-setup: adds its line once, leaves the rest alone, and undo puts the file back exactly" \
  'pq hosts && pq hosts && [[ $(grep -c KexAlgorithms $c) == 1 ]] && [[ "$(head -6 $c)" == "$(<$T/sshcfg.orig)" ]] \
   && pq hosts undo && cmp -s $c $T/sshcfg.orig'
ok "pq-setup: fails when ssh still prefers a classical exchange after the change" \
  'out=$(STUB_SSH_OVERRIDDEN=1 pq hosts 2>&1); rc=$?; pq hosts undo; (( rc != 0 )) && [[ $out == *"still prefers"*ecdh-sha2-nistp256* ]]'
ok "pq-setup: names the server that is still classical, the one that gave no answer, and a Tailscale that is behind" \
  'out=$(STUB_TS_UPSTREAM=1.2.0 pq hosts 2>&1); pq hosts undo
   [[ $out != *$CR* && $(grep "^  oldbox " <<<$out) == *curve25519-sha256*classical*OpenSSH_8.2* && $(grep "^  offbox " <<<$out) == *"no answer"* \
   && $(grep "^  github.com " <<<$out) == *mlkem768x25519-sha256 && $out == *"1.0.0 here, 1.2.0 is out"* ]]'
: > $T_LOG/ssh
ok "pq-setup: asks each host on a connection of its own, and never treats a comment as a host" \
  'pq comment >/dev/null; pq comment undo >/dev/null; grep -q -- "-o ControlMaster=no .*-vv oldbox " $T_LOG/ssh && ! grep -qE -- "-vv (#|the|office|machine) " $T_LOG/ssh'
c=$T/ssh/no-newline/.ssh/config
ok "pq-setup: a config whose last line has no line ending keeps that line whole, and undo still finds its own lines" \
  '[[ -n $(tail -c1 $c) ]] && pq no-newline >/dev/null && grep -qx "  User b" $c && pq no-newline undo >/dev/null && ! grep -q KexAlgorithms $c'
c=$T/ssh/own-kex/.ssh/config
ok "pq-setup: leaves a config alone that already sets its own key exchange" \
  'cp $c $T/sshcfg.own; ! pq own-kex && cmp -s $c $T/sshcfg.own'

# --- bin/push-setup.sh
PS=$ROOT/bin/push-setup.sh; U30=uuuuuuuuuuuuuuuuuuuuuuuuuuuuu1; A30=aaaaaaaaaaaaaaaaaaaaaaaaaaaaa1; rm -f $T_LOG/curl $T_LOG/security $T_LOG/security-in
ok "push-setup: refuses a key of the wrong shape, and stores and sends nothing" \
  '! print "short\n$A30" | bash $PS >/dev/null 2>&1 && [[ ! -e $T_LOG/security-in && ! -e $T_LOG/curl ]]'
ok "push-setup: stores both keys in the Keychain and sends a test, the keys on no command line" \
  'print "$U30\n$A30" | bash $PS >/dev/null 2>&1 && grep -q "add-generic-password .*-a user .*$U30" $T_LOG/security-in && grep -q "add-generic-password .*-a token .*$A30" $T_LOG/security-in \
   && ! grep -q -e $U30 -e $A30 $T_LOG/security && [[ $(<$T_LOG/curl) == *api.pushover.net* && $(<$T_LOG/curl) != *$A30* ]]'
ok "push-setup off: reports a key that is still there, and success only when both are gone" \
  '! bash $PS off >/dev/null 2>&1 && STUB_NO_KEYS=1 bash $PS off | grep -q "^Removed"'
ok "push-setup: says so and fails when Pushover refuses the keys" \
  'out=$(print "$U30\n$A30" | STUB_CURL_FAIL=1 bash $PS 2>&1); (( $? != 0 )) && [[ $out == *"Pushover refused"* ]]'

# --- etc/codex-login-pin.py: what bin/install.sh writes to Codex's config
pin() { print -rn -- "$1" | python3 -I $ROOT/etc/codex-login-pin.py 2>/dev/null; }
NL=$'\n'; PINL='forced_login_method = "chatgpt"'; tbl="model = \"x\"${NL}[profiles.a]${NL}$PINL"
ok "codex pin: goes at the top when missing or set only under a table, and a pinned config is left as it is" \
  '[[ $(pin "") == "$PINL" && $(pin "$tbl") == "$PINL$NL$tbl" && $(pin "$PINL$NL$tbl") == "$PINL$NL$tbl" ]]'
ok "codex pin: refuses a config that names another login method, and one that is not TOML" \
  '! pin "forced_login_method = \"api\"" && ! pin "not = = toml"'

# --- bin/remote-setup.sh: the real sshd reads a copy of the rules in a throwaway folder, so what it
# reports and how it adds files up are the real thing. Only sudo and the port check are stand-ins.
RS=$T/remote; export T_SSH=$T/ssh; mkdir -p $RS/bin $RS/etc $T_SSH/sshd_config.d
sed "s#/etc/ssh#$T_SSH#g" $ROOT/bin/remote-setup.sh > $RS/bin/remote-setup.sh
sed "s#/etc/ssh#$T_SSH#g" $ROOT/etc/010-remote-hardening.conf > $RS/etc/010-remote-hardening.conf; cp $ROOT/etc/tmux.conf $RS/etc/
print -r -- "Include $T_SSH/sshd_config.d/*" > $T_SSH/sshd_config; /usr/bin/ssh-keygen -q -t ed25519 -N '' -f $T_SSH/hk
stub sudo <<<$'#!/bin/sh\n[ "$1" = chown ] && exit 0\nexec "$@"'
stub sshd <<<$'#!/bin/sh\nexec /usr/sbin/sshd -f "$T_SSH/sshd_config" -h "$T_SSH/hk" "$@"'
stub ssh-keygen <<<$'#!/bin/sh\n[ "$1" = -A ] && exit 0\nexec /usr/bin/ssh-keygen "$@"'
rs() { bash $RS/bin/remote-setup.sh "$@" 2>&1; }
out=$(print -r -- "100.64.0.9"$'\n'"$(<$T_SSH/hk.pub)" | rs); rc=$?
ok "remote-setup: a first install passes its own check of what sshd will apply, and leaves one key and no stray file" \
  '(( rc == 0 )) && [[ $out == *"all as intended"* && $(grep -c . $T_SSH/authorized_keys/$USER) == 1 && -z $(print -l $T_SSH/.remote-setup.*(N)) \
     && $(print -l $T_SSH/sshd_config.d/*) == $T_SSH/sshd_config.d/010-remote-hardening.conf ]]'
ok "remote-setup: a second run that keeps both answers passes too" 'print "\n" | rs | grep -q "all as intended"'
print "AllowUsers someone-else" > $T_SSH/sshd_config.d/050-other.conf
ok "remote-setup: stops when another rules file lets someone else in, and says to shut the door if it is open" \
  'out=$(print "\n" | rs); (( $? )) && [[ $out == *"sshd applies allowusers"*"someone-else"*"Another file"*"Keep Remote Login off"* ]] \
     && [[ $(print "\n" | STUB_SSHD_ON=1 rs) == *"Switch it off now"* ]]'
print "Match LocalAddress *\n  AuthorizedKeysFile .ssh/authorized_keys" > $T_SSH/sshd_config.d/050-other.conf
ok "remote-setup: stops at a Match block, whose rules sshd's own check does not show" \
  'out=$(print "\n" | rs); (( $? )) && [[ $out == *"cannot see through"*"050-other.conf"* && $out != *"all as intended"* ]]'
rm $T_SSH/sshd_config.d/050-other.conf
ok "remote-setup undo: refuses while Remote Login is on, and removes the rules and the key once it is off" \
  '! STUB_SSHD_ON=1 rs undo >/dev/null && [[ -e $T_SSH/sshd_config.d/010-remote-hardening.conf ]] && rs undo >/dev/null \
     && [[ ! -e $T_SSH/sshd_config.d/010-remote-hardening.conf && ! -e $T_SSH/authorized_keys/$USER ]]'

# --- bin/renew-logins.sh, against a made-up list of accounts
print -r -- 'CC_ACCOUNTS=(solo prime acme odd); CC_MAIN_IS=prime
typeset -gA CC_EMAILS=(solo solo@example.test prime main@example.test odd odd@example.test)' > $T/rn.zsh
rn() { env -u SSH_CONNECTION CC_CONF=$T/rn.zsh bash $ROOT/bin/renew-logins.sh "$@" 2>&1; }
day() { date -v+${1}d +%FT00:00:00.000Z; }   # a sign-in's end, that many days from now
ok "renew-logins: logs in again every account within ten days of its sign-in's end, one after the other, and keeps the rest" \
  'out=$(STUB_ENDS=$(day 5) rn) && [[ $(<$T_LOG/logins) == "$X --email solo@example.test"$'"'"'\n'"'"'"main --email main@example.test"$'"'"'\n'"'"'"$HOME/.claude-acme  " \
     && $(grep -c "^logged in " <<<$out) -eq 3 ]] && rm $T_LOG/logins && out=$(STUB_ENDS=$(day 20) rn) && [[ $(grep -c "^kept " <<<$out) -eq 3 && ! -e $T_LOG/logins ]]'
ok "renew-logins: a named account is logged in again only from three days before the end" \
  'STUB_ENDS=$(day 5) rn solo >/dev/null && [[ ! -e $T_LOG/logins ]] && STUB_ENDS=$(day 2) rn solo >/dev/null && [[ $(<$T_LOG/logins) == "$X --email solo@example.test" ]]'
rm -f $T_LOG/logins; mkdir $HOME/.claude-odd
ok "renew-logins: stops at an account that ends up on another login than its own, and refuses over SSH" \
  'out=$(rn); (( $? )) && [[ $out == *"is on '"'"'other@example.test'"'"', not odd@example.test"* && $(grep -c . $T_LOG/logins) -eq 1 ]] \
     && rm $T_LOG/logins && ! SSH_CONNECTION=x CC_CONF=$T/rn.zsh bash $ROOT/bin/renew-logins.sh 2>/dev/null && [[ ! -e $T_LOG/logins ]]'
rm -rf $HOME/.claude-odd $T_LOG/logins

print -r -- "passed $pass, failed $fail"
(( fail == 0 ))
