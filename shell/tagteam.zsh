# Shell functions for running several Claude Code accounts side by side: cl, cl-usage, cl-doctor,
# cl-check, dev, tn.
# Install: bin/install.sh copies this file and your etc/accounts.zsh to ~/.config/claude/, sources this
# copy from ~/.zshrc and installs the hooks. Never source the repo file: agents edit the repo, and
# what runs should be the copy you installed after reading the diff.
# Rollback: bin/install.sh undo, or delete the line in ~/.zshrc and open a new terminal.

# Your accounts, folders and tailnets live in accounts.zsh; etc/accounts.example.zsh explains each
# line. These are only the values used when it sets nothing.
CC_ACCOUNTS=(); CC_MAIN_IS=; CC_MANUAL=(); CC_TAILNETS=(); CC_PIN_LOGIN=on; CC_PHONE_SHELL=off
typeset -gA CC_EMAILS=() CC_MODEL=()
CC_REPOS=$HOME/dev
CC_SCRATCH=$HOME/.cache/tagteam   # where cl-usage and cl-check run their one-word sessions
: ${CC_ROTATE:=auto}
[[ -r ${CC_CONF:=$HOME/.config/claude/accounts.zsh} ]] && source $CC_CONF
# Anything here outranks the subscription login and bills per token. cl drops them; cl-doctor reports them.
# This covers the shell only; a repo's own settings can set the same things, which the managed settings stop.
CC_BILLING_VARS=(ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN ANTHROPIC_BASE_URL ANTHROPIC_PROFILE CLAUDE_CODE_OAUTH_TOKEN
                 CLAUDE_CODE_USE_BEDROCK CLAUDE_CODE_USE_VERTEX CLAUDE_CODE_USE_FOUNDRY CLAUDE_CODE_USE_MANTLE
                 CLAUDE_CODE_USE_ANTHROPIC_AWS CLAUDE_CODE_USE_ANTHROPIC_GOOGLE_CLOUD)
# `claude <one of these>` is a subcommand, not a prompt (claude --help).
CC_SUBCOMMANDS=(accept-program agents attach auth auto-mode doctor gateway import install logs mcp plugin plugins purge respawn rm
                sessions setup-token stop kill ultrareview update upgrade)
# Mirrored in bin/new-account-dir.sh.
CC_LINKS=(CLAUDE.md settings.json skills agents commands hooks rules output-styles keybindings.json)
CC_SHARED_LINKS=(projects plugins history.jsonl file-history session-env)
CC_MCP=$HOME/.config/claude           # the installed copies, and the MCP files bin/mcp-files.sh writes (per repo: Company__repo)
CC_MANAGED='/Library/Application Support/ClaudeCode/managed-settings.json'
CC_HOOKS=$HOME/.claude/hooks          # where bin/install.sh puts this repo's hooks
CC_SSHD=/etc/ssh                      # where bin/remote-setup.sh puts the phone door's rules and key

# Sets reply=(top Company/repo) for the git top level (or $PWD) under $CC_REPOS; fails elsewhere.
# A worktree under <repo>/.claude/worktrees/ gives its own top and the repo it belongs to.
_cl_repo() {
  local top p; top=$(git rev-parse --show-toplevel 2>/dev/null) || top=$PWD
  p=${top#$CC_REPOS/}; [[ $p != $top && $p == */* ]] || return 1
  reply=($top ${p%%/*}/${${p#*/}%%/*})
}

# True when account $1 reads main's own project store: its projects is a link to ~/.claude/projects,
# not a link to just anywhere. Continuing a conversation on another account needs exactly that.
_cl_shared() {
  [[ $1 == $CC_MAIN_IS ]] && return 0
  local link=$HOME/.claude-$1/projects
  [[ -L $link && ${link:A} == ${${:-$HOME/.claude/projects}:A} ]]
}

# Prints the time (epoch seconds) until which account $1 is at its usage limit; nothing if it is not.
# From the log hooks/account-alert.sh writes. Only a line that names a reset is a usage window, and
# the hook gives each one a time.
_cl_until() {
  local name=$1 t; zmodload zsh/datetime
  [[ $name == $CC_MAIN_IS ]] && name=main   # what the hook calls ~/.claude
  # With a model as $2: until when the account has none of that model left. Such a limit ("You've hit
  # your Fable limit") leaves the account's other models usable, so it does not count for the account.
  # Only for a model in CC_FALLBACK: any other name counts for the whole account, here and in _cl_last.
  t=$(awk -F'\t' -v a=$name -v k=${2:+model:$2} -v known=" $CC_FALLBACK " '$2 == a && $3 == "rate_limit" && $5 != "-" \
        && (k == "" ? $4 != "credits_required" && !($4 ~ /^model:/ && index(known, " " substr($4, 7) " ")) : $4 == k) {l = $7} END {print l}' ~/.claude-limits.log 2>/dev/null)
  [[ $t == <-> ]] && (( t > EPOCHSECONDS )) && print $t
}
# Sets reply=(until model) from the last usage limit logged for account $1, the model empty when the
# whole account ran out. Fails when that limit is over, or there is none.
_cl_last() {
  local name=$1 t k; zmodload zsh/datetime
  [[ $name == $CC_MAIN_IS ]] && name=main
  IFS=$'\t' read -r t k < <(awk -F'\t' -v a=$name '$2 == a && $3 == "rate_limit" && $4 != "credits_required" && $5 != "-" {l = $7 "\t" $4} END {print l}' ~/.claude-limits.log 2>/dev/null)
  [[ $t == <-> ]] && (( t > EPOCHSECONDS )) || return 1
  # The log can be written from inside a session: a name cl has no fallback for is no model to it, so
  # made-up names cannot be passed on as a model, nor keep a conversation moving past the loop guard.
  k=${k#model:}; (( ${CC_FALLBACK[(Ie)$k]} )) || k=
  reply=($t "$k")
}
# Sets REPLY to the account, of those that have their folder and are not at their limit, with the most
# room left, and reply to a note per account passed over. $1 = share: only accounts that read main's
# store, which is what continuing a session needs. $2 = an account to start after and leave out
# (`cl next`). With none free: REPLY is the one that resets first, and it fails.
_cl_pick() {
  local a t why u q best= bestq=9 lead= leadu= first= soonest= i=${CC_ACCOUNTS[(Ie)${2-}]}; local -a order=($CC_ACCOUNTS[i+1,-1]) notes seen
  (( i > 1 )) && order+=($CC_ACCOUNTS[1,i-1]); zmodload zsh/datetime
  for a in $order; do
    [[ $a == $CC_MAIN_IS || -d $HOME/.claude-$a ]] || continue
    (( ${CC_MANUAL[(Ie)$a]} )) && continue
    [[ ${1-} != share ]] || _cl_shared $a || continue
    t=$(_cl_until $a) why="is at its limit"
    [[ -z $t && -n ${3-} ]] && t=$(_cl_until $a $3) why="has no $3 left"   # $3: a model it must still have
    if [[ -n $t ]]; then
      notes+=("$a $why until $(strftime '%a %H:%M' $t)")
      (( ! soonest || t < soonest )) && { soonest=$t; first=$a; }
      continue
    fi
    # Of the free ones, the one with the most room: a session started on a nearly used-up account is
    # moved a few prompts later, and every move re-reads the whole conversation. Accounts in the same
    # quarter count as equal, so the listed order decides and a few percent do not change the choice.
    # One with no figures saved counts as half used.
    u=$(_cl_used $a); q=$(( ${u:-50} / 25 ))
    [[ -n $lead ]] || lead=$a leadu=$u
    (( q < bestq )) && { best=$a bestq=$q; seen=($notes); }   # the notes up to the one chosen: those after it were never in its way
  done
  reply=($notes); REPLY=$first
  [[ -n $best ]] || return 1
  reply=($seen)
  [[ $best == $lead ]] || reply+=("$lead ${${leadu:+is $leadu% used}:-has no usage figures saved}; $best has more room")
  REPLY=$best
}
# Sets reply=(time 5h-percent 5h-reset 7d-percent 7d-reset) to the usage figures saved for account $1
# by the status line of its sessions (etc/statusline.sh) and by cl-usage: -1 for a window it has
# none for, and the time is when a figure last changed. Fails when there are none. Numbers only:
# any session can write that file.
_cl_saved() {
  local name=$1 f line
  [[ $name == $CC_MAIN_IS ]] && name=main
  f=$HOME/.local/var/tagteam/usage-$name
  [[ -f $f && ! -L $f ]] && line=$(head -c 80 $f) || return 1   # a line of figures is shorter; nothing longer is read
  [[ $line =~ '^[0-9]{1,11} -?[0-9]{1,3} [0-9]{1,11} -?[0-9]{1,3} [0-9]{1,11}$' ]] || return 1
  reply=(${=line})
}
# Prints how much of its allowance account $1 has used, 0 to 100: the fuller of its session and its
# week, where a window whose reset has passed is unused. Nothing when no figures are saved.
_cl_used() {
  local h d; zmodload zsh/datetime
  _cl_saved $1 || return 0
  h=$reply[2] d=$reply[4]
  (( reply[3] > EPOCHSECONDS && h > 0 )) || h=0
  (( reply[5] > EPOCHSECONDS && d > 0 )) || d=0
  (( h > d )) || h=$d
  print $(( h > 100 ? 100 : h ))
}
# The models a session falls back through, best first. A model used up on one account is looked for
# on the others before the next model is taken: either change costs a full re-read of the
# conversation, and the better model is worth more.
(( $+CC_FALLBACK )) || CC_FALLBACK=(fable opus sonnet)
# Sets REPLY to the family (a name in CC_FALLBACK) of the model a session for account $1 would start
# on, from the --model argument in the rest, the account's pin or the shared settings. Fails, with
# REPLY empty, when it is none of them: then cl leaves the model alone.
_cl_family() {
  local a=$1 m= f i; shift
  for (( i = 1; i <= $#; i++ )); do case $argv[i] in --model=*) m=${argv[i]#--model=} ;; --model) m=${argv[i+1]-} ;; esac; done
  [[ -n $m || -z $a ]] || m=${CC_MODEL[$a]-}
  [[ -n $m ]] || m=$(jq -r '.model // empty' ~/.claude/settings.json 2>/dev/null)
  REPLY=; for f in $CC_FALLBACK; do [[ ${(L)m} == *$f* ]] && { REPLY=$f; return 0; }; done; return 1
}
# Sets MODEL to the first model from $2 down CC_FALLBACK that account $1 has left; to $2 itself when
# it has none of them, or when $2 is not in the list.
_cl_has() {
  local m i=${CC_FALLBACK[(Ie)${2-}]}; MODEL=${2-}
  (( i )) || return 0
  for m in $CC_FALLBACK[i,-1]; do [[ -z $(_cl_until $1 $m) ]] && { MODEL=$m; return 0; }; done; return 0
}
# Sets REPLY and MODEL to the account and model a session goes on with: model $2 on any free account,
# then each model below it, and for those the account in $3 first (the one the session is on, when
# the rest of its allowance is still there). $1 as in _cl_pick. reply gets a note per account passed
# over. With nothing free it fails: MODEL is $2 and REPLY the account that resets first.
_cl_next() {
  local m rc i=${CC_FALLBACK[(Ie)${2-}]}; local -a chain notes; chain=("${2-}")
  (( i )) && chain=($CC_FALLBACK[i,-1])
  for m in "${chain[@]}"; do
    MODEL=$m
    if [[ $m != ${2-} && -n ${3-} && -z $(_cl_until $3) && -z $(_cl_until $3 $m) ]]; then REPLY=$3; reply=(${(u)notes}); return 0; fi
    _cl_pick "${1-}" '' $m; rc=$?; notes+=($reply); reply=(${(u)notes})
    (( rc )) || return 0
  done
  MODEL=${2-}; return 1
}

# cl [account] [claude args...]   e.g.  cl | cl solo | cl beta --continue | cl solo "say hi" | cl solo agents
# `main` is accepted as a name for the account in ~/.claude. No name: the first account not at its limit.
cl() {
  local acct= dir model top run= marker sid to here rc i t fam= use= out why k MODEL; local -a mcp mem envs sub keep mdl args; local -A away
  zmodload zsh/system
  (( ${CC_ACCOUNTS[(Ie)$CC_MAIN_IS]} )) || { print -u2 "cl: no accounts set, or CC_MAIN_IS is not one of CC_ACCOUNTS. Copy etc/accounts.example.zsh to etc/accounts.zsh, fill it in, and run bin/install.sh"; return 1; }
  if [[ ${1-} == main ]]; then acct=$CC_MAIN_IS; shift
  elif (( ${CC_ACCOUNTS[(Ie)${1-}]} )); then acct=$1; shift; fi
  # Started in $HOME with CLAUDE_CONFIG_DIR set, Claude records project-scope plugin installs (claude-code#97264).
  if [[ $PWD == $HOME ]]; then print -u2 "cl: start in a repo, not in \$HOME"; return 1; fi
  # Only `agents` takes MCP flags, and only after its own name; before it they are an unknown option.
  if (( ${CC_SUBCOMMANDS[(Ie)${1-}]} )); then sub=($1); shift; fi
  # The model the session would start on. An account that has none of it left is passed over while
  # another has some; when none has, or the account was named, the session starts on the next model.
  [[ -n $sub ]] || { _cl_family "$acct" "$@"; fam=$REPLY; }
  if [[ -z $acct ]]; then
    _cl_next '' "$fam" || { [[ -n $REPLY ]] || { print -u2 "cl: no account folder found (bin/new-account-dir.sh)"; return 1; }
                            reply+=("every account is at its limit; $REPLY resets first"); }
    acct=$REPLY why="no account has $fam left"; (( $#reply )) && print -u2 -l -- "cl: "$^reply
  else _cl_has $acct "$fam"; why="$acct has no $fam left"; fi
  [[ $MODEL != $fam ]] && { use=$MODEL; print -u2 "cl: $why; starting on $use"; }
  # Moving on at a limit needs to know which arguments to repeat. Flags are repeated, and whatever chose
  # the conversation is replaced. A bare word could be a prompt or a flag's value, so with one (write
  # --flag=value), with a subcommand, and for headless and background runs, cl leaves the session alone.
  if [[ $CC_ROTATE == auto && -z $sub ]]; then
    run=$sysparams[pid]
    for (( i = 1; i <= $#; i++ )); do
      case $argv[i] in
        -c|--continue|--fork-session|--resume=*|--session-id=*) ;;
        -r|--resume|--session-id) [[ ${argv[i+1]-} == -* ]] || (( i++ )) ;;
        -p|--print|--bg|--background) run=; break ;;
        -*) keep+=($argv[i]) ;;
        *) run=; break ;;
      esac
    done
  fi
  while :; do
    dir= mcp=() mem=() envs=(CL_ACCT=$acct)   # the status line shows it (etc/statusline.sh)
    # Claude Code asks before a conversation goes on under another account than it started on. Here
    # that is the point, and at a limit nobody is there to answer.
    envs+=(CLAUDE_CODE_DISABLE_ACCOUNT_DIALOG=1)
    if [[ $acct != $CC_MAIN_IS ]]; then   # main reads these servers from ~/.claude.json itself
      dir=$HOME/.claude-$acct
      [[ -d $dir ]] || { print -u2 "cl: $dir is missing (bin/new-account-dir.sh $acct)"; return 1; }
      envs+=(CLAUDE_CONFIG_DIR=$dir)
      # --mcp-config takes <configs...>; the `=` form ends the list, so a prompt in "$@" stays a prompt.
      [[ -f $CC_MCP/mcp-shared.json ]] && mcp+=(--mcp-config=$CC_MCP/mcp-shared.json)
      _cl_repo && [[ -f $CC_MCP/mcp-repo-${reply[2]/\//__}.json ]] && mcp+=(--mcp-config=$CC_MCP/mcp-repo-${reply[2]/\//__}.json)
      # Reached through the link, the shared store makes Claude ask before a shell write to memory, and a
      # background session then waits on a prompt nobody sees. Named by its real path it does not ask.
      # Claude keeps one memory folder per repo, the main checkout's for a worktree, and
      # names it after that path with non-alphanumerics as "-".
      if _cl_shared $acct; then
        top=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) && [[ ${top:t} == .git ]] && top=${top:h} \
          || top=$(git rev-parse --show-toplevel 2>/dev/null) || top=$PWD
        mem=(--settings "$(jq -nc --arg d $HOME/.claude/projects/${top//[^A-Za-z0-9]/-}/memory '{autoMemoryDirectory: $d}')")
      fi
    fi
    # The env var ranks below --model and /model, so you can still pick another model for one session.
    model=${CC_MODEL[$acct]-}; [[ -n $model ]] && envs+=(ANTHROPIC_MODEL=$model)
    # No memory folder for a subcommand: sessions `agents` dispatches can run in other repos.
    [[ -n $sub ]] && { mem=(); [[ $sub == agents ]] || mcp=(); }
    # A session can only be reopened elsewhere if this account keeps it in main's store.
    _cl_shared $acct || run=
    marker=${TMPDIR:-/tmp}/cl-rotate-$run; [[ -n $run ]] && { rm -f $marker; envs+=(CL_RUN=$run CL_MAIN=$CC_MAIN_IS); }
    # A model cl fell back to goes on the command line: it outranks the pin and the shared setting for
    # this session only, and nothing is written to the settings every account reads.
    mdl=(); if [[ -n $use ]]; then
      mdl=(--model $use) model=$use args=()
      for (( i = 1; i <= $#; i++ )); do case $argv[i] in --model=*) ;; --model) (( i++ )) ;; *) args+=("$argv[i]") ;; esac; done
      set -- "${args[@]}"
    fi
    print -P "%F{cyan}claude: $acct${model:+ ($model)}%f"
    env -u CLAUDE_CONFIG_DIR -u CLAUDE_SECURESTORAGE_CONFIG_DIR -u CL_RUN -u CL_MAIN -u CL_ACCT -u${^CC_BILLING_VARS} $envs claude $sub $mcp $mem $mdl "$@"; rc=$?
    # A hook that ended the session leaves its id in the marker: the limit hook (hooks/account-alert.sh),
    # or `cl <name>` typed inside the session (hooks/cl-move.sh), which adds the name on a second line.
    [[ -n $run && -s $marker && ! -L $marker ]] || return $rc
    { read -r sid; read -r to } < $marker; rm -f $marker
    [[ $sid =~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' ]] || return $rc
    # Anything running in the session can write that marker, not only the two hooks. So it is held to
    # what the session itself could ask for: a conversation of this folder, and never an account kept
    # for use by name. Claude files a conversation under the folder it was started in.
    here=$HOME/.claude/projects/${${PWD:A}//[^A-Za-z0-9]/-}/$sid.jsonl
    if [[ -n $to ]]; then
      # Asked for by name. Whatever goes wrong, the conversation is reopened, here if nowhere else.
      [[ $to == main ]] && to=$CC_MAIN_IS
      if [[ $to == next ]]; then
        _cl_pick share $acct && to=$REPLY || { print -u2 "cl: no other account is free: ${(j:; :)reply}"; to=$acct; }
      elif (( ! ${CC_ACCOUNTS[(Ie)$to]} )); then print -u2 "cl: $to is not one of the accounts"; to=$acct
      elif (( ${CC_MANUAL[(Ie)$to]} )); then
        print -u2 "cl: $to is used by name only, from your own prompt: /exit, then cl $to --continue"; to=$acct
      elif ! _cl_shared $to; then
        print -u2 "cl: $to does not share this conversation's store (bin/new-account-dir.sh $to --share)"; to=$acct
      fi
      [[ $to == $acct ]] || print -u2 "cl: moving this conversation from $acct to $to"
      # Claude saves a conversation at its first turn; before that there is nothing to resume.
      acct=$to; set -- $keep; [[ -f $here ]] && set -- $keep --resume $sid
      _cl_has $acct "$fam"; use=; [[ $MODEL != $fam ]] && { use=$MODEL; print -u2 "cl: $acct has no $fam left; going on with $use"; }
    else
      # The limit hook logs the limit first; without that line the marker is not its, and cl would loop on it.
      _cl_last $acct && [[ -f $here ]] || return $rc
      t=$reply[1] out=$reply[2]   # out: the one model that ran out; empty when the whole account did
      why="$acct reached its limit"; [[ -n $out ]] && why="$acct has no $out left"
      # The session can write that log too. So cl keeps its own note of when an account it left may
      # be used again, an hour at the least, and a made-up limit cannot send the conversation round
      # the accounts without end, each move a prompt nobody typed. A model that ran out is noted for
      # that account and model only, so the same account can still take the next model once.
      k=$acct${out:+ $out}; away[$k]=$(( t > EPOCHSECONDS + 3600 ? t : EPOCHSECONDS + 3600 ))
      # The whole account ran out: the best model again, on another account. One model ran out: that
      # model on another account, then the next model down, here before anywhere else.
      _cl_next share "${out:-${fam:-$use}}" ${out:+$acct} || { print -u2 "cl: $why and no other account is free: ${(j:; :)reply}"; return $rc; }
      k="$REPLY $MODEL"
      (( ${away[$REPLY]:-0} <= EPOCHSECONDS && ${away[$k]:-0} <= EPOCHSECONDS )) || { print -u2 "cl: $why, and this session already left $REPLY at its limit within the hour. Not moving again: cl --continue when you are back."; return $rc; }
      # The model is named only when the session would not start on it anyway: not for the default
      # (so a default such as fable[1m] is never rewritten), nor for the model it was already on.
      if [[ $MODEL == $fam ]]; then use=; elif [[ $MODEL != ${out:-$use} ]]; then use=$MODEL; fi
      print -u2 "cl: $why; continuing on $REPLY${use:+ with $use}"
      acct=$REPLY; set -- $keep --resume $sid "Continue from where you stopped; the session reached a usage limit."
    fi
  done
}

# cl-doctor: login, org and sign-in end per account; links still links; no paid fallback configured.
# Read-only. Prints variable NAMES only, never values. Run after setup and after CLI updates.
cl-doctor() {
  local a d f out v email org plan ends method s=~/.claude/settings.json; local -a want
  for a in $CC_ACCOUNTS; do
    d=; [[ $a != $CC_MAIN_IS ]] && d=$HOME/.claude-$a
    if [[ -n $d && ! -d $d ]]; then printf '%-9s ! %s missing (bin/new-account-dir.sh)\n' $a $d; continue; fi
    out=$(env -u CLAUDE_CONFIG_DIR -u CLAUDE_SECURESTORAGE_CONFIG_DIR ${d:+CLAUDE_CONFIG_DIR=$d} claude auth status 2>/dev/null)
    # Split on a unit separator: read merges neighbouring tabs, so an empty field would shift the rest.
    IFS=$'\x1f' read -r email org plan ends method < <(jq -r '[.email // "-", .orgName // "-", .subscriptionType // "-",
      (.loginExpiresAt // "-")[0:10], .authMethod // "none"] | join("\u001f")' <<<$out 2>/dev/null)
    printf '%-9s %s  %s  %s  sign-in ends %s\n' $a ${email:--} ${org:--} ${plan:--} ${ends:--}
    [[ $method == claude.ai ]] || print "          ! $a is on '${method:-no login}', not a subscription login"
    [[ -n ${CC_EMAILS[$a]-} && $email != ${CC_EMAILS[$a]} ]] && print "          ! expected ${CC_EMAILS[$a]} for $a"
    # A stored sign-in ends about a month after the login and nothing renews it. Claude says so only
    # in a session on that account, three days ahead; this says it for every account, the same three.
    [[ $ends == <->-<->-<-> && $ends < $(date -v+4d +%F) ]] \
      && print "          ! $a's sign-in ends on $ends: log in again at the Mac (bin/renew-logins.sh renews every one that is close)"
    # A Team org can push settings that override the shared file (models, auto mode, Remote Control, hooks).
    f=${d:-$HOME/.claude}/remote-settings.json
    [[ -s $f ]] && out=$(jq -r 'keys | join(" ")' $f 2>/dev/null) && [[ -n $out ]] && print "          org-managed settings: $out"
    [[ -z $d ]] && { print "          (this is ~/.claude)"; continue; }
    # Sharing is all or nothing: once projects is a link, the rest of the shared set must be too.
    want=($CC_LINKS)
    if _cl_shared $a; then want+=($CC_SHARED_LINKS)
    elif [[ -L $d/projects ]]; then print "          ! $d/projects is a link, but not to ~/.claude/projects: run bin/new-account-dir.sh $a --share again"
    else print "          (not sharing history and memory with ~/.claude)"; fi
    for f in $want; do
      if [[ -e $d/$f && ! -L $d/$f ]]; then print "          ! $d/$f is a real file now, not a link to ~/.claude"
      elif [[ -e ~/.claude/$f && ! -L $d/$f ]]; then print "          ! $d/$f is missing: run bin/new-account-dir.sh $a again"; fi
    done
  done
  jq empty $s 2>/dev/null || print "! $s is not valid JSON"
  for v in $CC_BILLING_VARS OPENAI_API_KEY CODEX_API_KEY; do
    [[ -n ${(P)v-} ]] && print "! $v is set in this shell: unset it (API billing or login override)"
  done
  jq -e 'has("apiKeyHelper")' $s >/dev/null 2>&1 && print "! apiKeyHelper is set in $s: remove it"
  jq -r '(.env // {}) | keys[] | select(IN($ARGS.positional[]))' $s --args $CC_BILLING_VARS 2>/dev/null \
    | while read -r v; do print "! settings env sets $v: remove it"; done
  # A repo's own settings can set a key, a key helper or a provider; only the managed file stops that everywhere.
  [[ $CC_PIN_LOGIN == off ]] || jq -e '.forceLoginMethod == "claudeai" and .enforceAnthropicSignIn == true and .allowedProviders == ["anthropic"]' $CC_MANAGED >/dev/null 2>&1 \
    || print "! managed settings do not pin the subscription login: bin/install.sh sets it (CC_PIN_LOGIN=off if you do not want it)"
  print "autoContinueAtUsageLimit: $(jq -r 'if has("autoContinueAtUsageLimit") then .autoContinueAtUsageLimit else "unset (default on)" end' $s 2>/dev/null)"
  if (( $+functions[codex] || $+commands[codex] )); then
    # The status line is not echoed: with an API key it carries part of the key.
    if [[ $(codex login status 2>&1 | head -1) == *ChatGPT* ]]; then print "codex     ChatGPT login"
    else print "! codex is not on a ChatGPT login: codex logout, then codex login"; fi
  fi
  # Only a line above the first [table] is a top-level key; below one, Codex reads it as that table's.
  [[ $CC_PIN_LOGIN == off || ! -e ~/.codex/config.toml ]] || awk '/^[[:space:]]*\[/ {exit} /^[[:space:]]*forced_login_method[[:space:]]*=[[:space:]]*["\047]chatgpt["\047]/ {f=1} END {exit !f}' ~/.codex/config.toml 2>/dev/null \
    || print "! codex: forced_login_method = \"chatgpt\" is not set above the first [table] in ~/.codex/config.toml"
  # Agents change the repo, never the installed copies: say when an install is due.
  f=$(cat $CC_MCP/repo-path 2>/dev/null); want=()   # bin/install.sh notes where it ran from
  if [[ -n $f && -d $f/hooks ]]; then
    [[ -f $CC_MCP/tagteam.zsh ]] && ! cmp -s $f/shell/tagteam.zsh $CC_MCP/tagteam.zsh && want+=(tagteam.zsh)
    [[ -f $f/etc/accounts.zsh ]] && ! cmp -s $f/etc/accounts.zsh $CC_MCP/accounts.zsh && want+=(accounts.zsh)
    [[ -f $HOME/.claude/statusline.sh ]] && ! cmp -s $f/etc/statusline.sh $HOME/.claude/statusline.sh && want+=(statusline.sh)
    for v in $f/hooks/*.sh(N:t); do [[ -f $CC_HOOKS/$v ]] && ! cmp -s $f/hooks/$v $CC_HOOKS/$v && want+=($v); done
    # diff, not git log: the installer copies the files as they are, uncommitted edits included.
    (( $#want )) && print -r -- "  installed copies are behind the repo: $want. Read what would change (diff -u $CC_MCP/tagteam.zsh $f/shell/tagteam.zsh; diff -ru $CC_HOOKS $f/hooks), then run bin/install.sh"
  fi
  print "  usage credits / extra usage: not visible from the CLI; confirm off per account"
  # Tailscale profiles keep their own shields setting, and the menu-bar app can switch without tn.
  v=$(tailscale switch --list 2>/dev/null | awk '$NF ~ /\*$/ {sub(/\*$/, "", $NF); print $NF}')
  [[ -n $v && $v != home && $(tailscale debug prefs 2>/dev/null | jq -r '.ShieldsUp') == false ]] \
    && print "! Tailscale is on $v and accepts incoming connections: tn $v (or tailscale set --shields-up=true)"
  # The phone's door. With Remote Login on, its rules and its key file must still be there and out of
  # your reach: if a system update dropped them, sshd would go back to passwords and to keys in ~/.ssh.
  if nc -z -G 1 127.0.0.1 22 >/dev/null 2>&1; then
    f=$CC_SSHD/sshd_config.d/010-remote-hardening.conf; v=$CC_SSHD/authorized_keys
    if ! grep -qx 'PasswordAuthentication no' $f 2>/dev/null || ! grep -q '^AllowUsers [^ ]*@' $f 2>/dev/null \
       || ! grep -qx 'AuthorizedKeysFile /etc/ssh/authorized_keys/%u' $f 2>/dev/null; then
      print -r -- "! Remote Login is on but its rules in $f are missing or changed: run bin/remote-setup.sh, or switch Remote Login off"
    elif [[ $(grep -c . $v/$USER 2>/dev/null) != 1 || -w $v/$USER || -w $v || -w $f ]]; then
      print -r -- "! the phone's key file $v/$USER should hold one key and not be writable by you: run bin/remote-setup.sh"
    else print "phone shell: on (rules and one protected key in place)"; fi
  else print "phone shell: off (Remote Login is off)"; fi
  # The limit hook pushes to the phone through Pushover, with keys from the Keychain, and logs a push that failed.
  v=0; for f in token user; do security find-generic-password -s claude-pushover -a $f >/dev/null 2>&1 && (( v++ )); done
  case $v in
    2) print "phone push: on" ;;
    1) print "! phone push: one of the two Pushover keys is missing from the Keychain, so nothing is sent: bin/push-setup.sh" ;;
    *) print "phone push: off (no Pushover keys in the Keychain: bin/push-setup.sh)" ;;
  esac
  # The log's text comes from sessions, so only a well-formed time or name is printed, and never escape codes.
  # The times sort as text, so the last day is a plain comparison.
  v=$(awk -F'\t' '$3 == "push_failed" && $1 ~ /^[0-9T:-]+$/ {t = $1} END {print t}' ~/.claude-limits.log 2>/dev/null)
  [[ -n $v && $v > $(date -v-1d +%FT%T) ]] \
    && print -r -- "! a phone push failed at $v: the Mac was offline, or the Pushover keys no longer work (bin/push-setup.sh sets them again)"
  print "last real limit per account:"
  awk -F'\t' '$2 ~ /^[A-Za-z0-9._-]+$/ && $3 == "rate_limit" && $4 != "credits_required" && $5 != "-" {
                gsub(/[[:cntrl:]]/, "?", $1); gsub(/[[:cntrl:]]/, "?", $5); l[$2] = $1 "  " $5 ($4 ~ /^model:[a-z]+$/ ? "  (" substr($4, 7) " only)" : "")}
              END {for (a in l) printf "  %-9s %s\n", a, l[a]}' ~/.claude-limits.log 2>/dev/null
  claude --version
}

# cl-usage: how much of each account's usage windows is spent, the time to each reset, and whether
# usage credits can be drawn. Every reply carries these figures, for company seats too, and nothing
# else reports them across accounts. So this sends one word to an account on the cheapest model, all
# of them at once: a few seconds, and about half a cent of plan usage each. An account whose sessions
# saved its figures within the hour is not asked; whether credits can be drawn shows only when it is.
cl-usage() {
  setopt local_options no_monitor no_notify
  local a d=$CC_SCRATCH t f line raw; local -a ask w; zmodload zsh/datetime; mkdir -p $d
  # Asking costs a prompt on that account. So with no name, figures that changed within the hour are
  # printed as saved (the account's own sessions keep them current), only the others are asked, and
  # one kept for use by name is never asked: its saved figures are printed, whatever their age.
  if (( $# )); then
    (( $# == 1 && ${CC_ACCOUNTS[(Ie)$1]} )) || { print -u2 "usage: cl-usage [account]"; return 1; }
    ask=($1)
  else
    for a in ${CC_ACCOUNTS:|CC_MANUAL}; do _cl_saved $a && (( reply[1] > EPOCHSECONDS - 3600 )) || ask+=($a); done
  fi
  t=$(mktemp -d)
  [[ -d $d ]] || d=$PWD
  for a in $ask; do
    [[ $a == $CC_MAIN_IS || -d $HOME/.claude-$a ]] || continue
    # Two lines: the figures to save (percent and reset per window, -1 0 for none), then the line to print.
    ( cd $d && cl $a -p "Reply with the single word ok." --model haiku --output-format stream-json --verbose 2>/dev/null \
        | jq -rRn --argjson now $EPOCHSECONDS '
          def left($t): ($t - $now) as $s
            | if $s <= 0 then "" elif $s >= 86400 then " ⟳\($s / 86400 | floor)d\($s % 86400 / 3600 | floor)h"
              else " ⟳\($s / 3600 | floor)h\($s % 3600 / 60 | floor)m" end;
          def win($k; $l): (.unifiedWindows[$k]? // empty) | "\($l) \(.utilization * 100 | round)%\(left(.resetsAt))";
          def raw($k): (.unifiedWindows[$k]? | select((.utilization | type) == "number" and (.resetsAt | type) == "number")
            | "\(.utilization * 100 | round) \(.resetsAt | floor)") // "-1 0";
          [inputs | fromjson? | select(.type == "rate_limit_event") | .rate_limit_info] | last // empty
          | ([win("five_hour"; "5h"), win("seven_day"; "7d")] | join(" · ")) as $w
          | raw("five_hour") + " " + raw("seven_day"),
            (if $w != "" then $w else "\(.rateLimitType // "limit")\(left(.resetsAt // 0))" end)
            + (if .status == "rejected" then "  AT ITS LIMIT" else "" end)
            + (if .overageStatus == "allowed" or .overageEnabled == true then "  usage credits ON: past its plan this account bills" else "" end)
          ' > $t/$a ) &
  done
  wait
  for a in ${1:-$CC_ACCOUNTS}; do
    line=
    if [[ -f $t/$a ]]; then
      { read -r raw; read -r line } < $t/$a
      # What the account itself just said replaces whatever its sessions saved.
      f=$HOME/.local/var/tagteam/usage-${${a:#$CC_MAIN_IS}:-main}
      [[ $raw =~ '^-?[0-9]{1,3} [0-9]{1,11} -?[0-9]{1,3} [0-9]{1,11}$' && $raw != "-1 0 -1 0" && ! -L $f ]] \
        && mkdir -p ${f:h} && print -r -- "$EPOCHSECONDS $raw" >| $f
      : ${line:=no figures: signed out, or see cl-doctor}
    elif _cl_saved $a; then
      w=()
      (( reply[2] >= 0 && reply[3] > EPOCHSECONDS )) && w+=("5h $reply[2]% ⟳$(_cl_span $(( reply[3] - EPOCHSECONDS )))")
      (( reply[4] >= 0 && reply[5] > EPOCHSECONDS )) && w+=("7d $reply[4]% ⟳$(_cl_span $(( reply[5] - EPOCHSECONDS )))")
      line="${${(j: · :)w}:-nothing used in a window that is still open}"
      (( reply[2] >= 100 && reply[3] > EPOCHSECONDS || reply[4] >= 100 && reply[5] > EPOCHSECONDS )) && line+="  AT ITS LIMIT"
      line+="  (as of $(_cl_span $(( EPOCHSECONDS - reply[1] ))) ago)"
    fi
    [[ -n $line ]] && printf '%-9s %s%s\n' $a $line "${${CC_MANUAL[(r)$a]}:+  (by name only)}"
  done
  (( $# )) || _cx_usage
  rm -rf $t
}
# "3d4h" or "2h12m" for a number of seconds.
_cl_span() { (( $1 >= 86400 )) && print "$(( $1 / 86400 ))d$(( $1 % 86400 / 3600 ))h" || print "$(( $1 / 3600 ))h$(( $1 % 3600 / 60 ))m"; }

# Codex's usage windows and credits, as one line for cl-usage. Codex writes them into the record of
# every session after each reply, so this costs no prompt and reads no login: the figures are those of
# its last reply, and the line says how old they are. Nothing when Codex has no session record.
_cx_usage() {
  setopt local_options null_glob
  local f line; local -a fs; zmodload zsh/datetime
  fs=(${CODEX_HOME:-$HOME/.codex}/sessions/*/*/*/*.jsonl(om[1,5]))
  for f in $fs; do line=$(tail -n 200 $f | grep '"rate_limits":{' | tail -1); [[ -n $line ]] && break; done
  [[ -n $line ]] || return 0
  # Numbers only: anything in a Codex session can write that record.
  line=$(jq -r --argjson now $EPOCHSECONDS '
    def span($s): if $s >= 86400 then "\($s / 86400 | floor)d\($s % 86400 / 3600 | floor)h" else "\($s / 3600 | floor)h\($s % 3600 / 60 | floor)m" end;
    def win: select(type == "object" and (.used_percent | type) == "number" and (.window_minutes | type) == "number")
      | "\(if .window_minutes == 300 then "5h" elif .window_minutes == 10080 then "7d" else "\(.window_minutes | floor)m" end) \(.used_percent | round)%"
        + (if (.resets_at | type) == "number" and .resets_at > $now then " ⟳" + span(.resets_at - $now) else "" end);
    (.timestamp | strings | sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601? // $now) as $at
    | .payload.rate_limits | select(type == "object")
    | ([.primary, .secondary | win] | join(" · ")) as $w | select($w != "")
    | $w + (if [.primary, .secondary | objects | .used_percent | numbers] | any(. >= 100) then "  AT ITS LIMIT" else "" end)
      + ((.credits | objects | select(.has_credits == true) | .balance | tonumber? | select(. >= 1) | "  credits \(floor): past its plan Codex draws from them") // "")
      + (if $now - $at >= 3600 then "  (as of \(span($now - $at)) ago)" else "" end)' <<<$line 2>/dev/null)
  [[ -n $line ]] && printf '%-9s %s\n' codex $line
}

# cl-ls: every running Claude session, across the accounts: whose it is, whether it is busy, idle or
# waiting for you (and for what), since when, in which folder, and its name. Waiting ones come first.
# A session whose process is gone without its note being cleared (it was killed, or the Mac
# restarted) is listed as stopped, with the line that reopens it.
# Read from the note Claude Code keeps per running session in each account folder
# (sessions/<pid>.json). That file is not documented: a field it renames shows as "?" here.
cl-ls() {
  setopt local_options null_glob
  local a d f pid key state since cwd name sid born; local -a rows; zmodload zsh/datetime
  for a in $CC_ACCOUNTS; do
    d=$HOME/.claude-$a; [[ $a == $CC_MAIN_IS ]] && d=$HOME/.claude
    for f in $d/sessions/<->.json; do
      # The note is the session's own: control characters go, and every field has a length.
      IFS=$'\t' read -r state since cwd name sid born < <(jq -r --argjson now $EPOCHSECONDS '
        def clean($n): tostring | gsub("[\\p{Cc}\\t]"; " ") | .[0:$n] | if . == "" then "-" else . end;
        def ago: ($now - (. / 1000 | floor)) as $s | if $s < 60 then "now" elif $s < 3600 then "\($s / 60 | floor)m"
          elif $s < 86400 then "\($s / 3600 | floor)h\($s % 3600 / 60 | floor)m" else "\($s / 86400 | floor)d" end;
        [ ((.status // "?" | clean(12)) + (if .waitingFor then ": " + (.waitingFor | clean(30)) else "" end)),
          (.statusUpdatedAt | if type == "number" then ago else "?" end), (.cwd // "?" | clean(200)), (.name // "" | clean(48)),
          (.sessionId // "" | clean(40)), (.procStart // "" | clean(40)) ] | join("\t")' $f 2>/dev/null) || continue
      pid=${f:t:r}
      # Still that session: the process is there, and it started when the note says (a number can be reused).
      if ! kill -0 $pid 2>/dev/null || [[ $born != - && ${(j: :)${=born}} != ${(j: :)${=$(LC_ALL=C TZ=UTC ps -o lstart= -p $pid 2>/dev/null)}} ]]; then
        state=stopped
        [[ $sid =~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' ]] && name+="  →  cl $a --resume $sid"
      fi
      case $state in waiting*) key=1 ;; busy*) key=2 ;; shell*) key=3 ;; idle*) key=4 ;; stopped) key=6 ;; *) key=5 ;; esac
      [[ $cwd == $CC_REPOS/* ]] && cwd=${cwd#$CC_REPOS/} || cwd=${cwd/#$HOME/\~}
      rows+=("$key"$'\t'"$a"$'\t'"$state"$'\t'"$since"$'\t'"$cwd"$'\t'"$name")
    done
  done
  (( $#rows )) || { print "no Claude session is running"; return 0; }
  print -rl -- $rows | sort -s -n -k1,1 | cut -f2- | column -t -s $'\t'
}

# One real session as account $1 in folder $2: a memory note, started through cl. Prints what went wrong.
_cl_live() {
  local a=$1 dir=$2 mark=$(mktemp)
  ( cd $dir && cl $a -p "Save a one-line auto-memory note named tagteam-check: this setup was last checked on $(date +%F). Replace the note if it exists." \
      --output-format stream-json --verbose 2>/dev/null ) \
  | jq -rRn --arg a $a '[inputs | fromjson? | select(.type == "result")] | last
      | if . == null then "the test session as \($a) printed no result: a flag or the output format changed"
        elif .is_error or .subtype != "success" then "the test session as \($a) failed: \(.result // .subtype | tostring | .[0:200])"
        else (.permission_denials // [] | map(.tool_name) | unique | select(length > 0)
              | "the test session as \($a) was refused permission for \(join(", ")): shared memory writes prompt again")
        end'
  # Claude names a project folder after its path, non-alphanumerics as "-".
  [[ -n $(find $HOME/.claude/projects/${dir//[^A-Za-z0-9]/-}/memory -name '*.md' -newer $mark 2>/dev/null) ]] \
    || print "the test session as $a wrote no memory file into ~/.claude/projects: memory is no longer shared"
  rm -f $mark
}

# What the daily health job runs: has a Claude Code update, a dropped login or a replaced
# link broken this setup? Prints one line per problem and fails if there is any.
# When Claude's version changes it also runs one real session on an account that shares main's store:
# only that shows a changed flag, output format or permission rule. It costs one short prompt.
# It has no deadline of its own: give it one in the job that runs it.
cl-check() {
  local v=$(claude --version 2>/dev/null) help=$(claude --help 2>&1) f a
  local dir=$CC_SCRATCH seen=$HOME/.local/var/tagteam/claude-version; local -a bad live
  bad=(${(f)"$(cl-doctor 2>&1 | sed -n 's/^[a-z0-9]* *! *//p')"})   # its warning lines, with or without the account in front
  for f in --mcp-config --continue --resume; do
    [[ $help == *$f* ]] || bad+=("claude --help no longer lists $f, which cl and the handoff use")
  done
  if [[ $v != "$(cat $seen 2>/dev/null)" ]]; then
    # An extra account that cl itself would pick: never one kept for use by name, whose test prompt
    # would land on that company's bill, and never one at its limit.
    _cl_pick share $CC_MAIN_IS && a=$REPLY || a=
    if [[ -z $a ]]; then live=("no account that shares main's store is free for it (by-name-only ones are skipped), so a new Claude version can't be tested")
    elif ! mkdir -p $dir 2>/dev/null; then live=("the test folder $dir could not be made")
    else live=(${(f)"$(_cl_live $a $dir)"}); fi
    if (( $#live )); then bad+=("after the change to Claude ${v:-(no version)}: "$^live)
    else mkdir -p ${seen:h} && print -r -- $v > $seen; fi
  fi
  (( $#bad == 0 )) || { print -l -- $bad; return 1; }
}

# dev [repo | Company/repo | home]: one tmux session per repo (Company-repo), windows shell / codex.
# No argument = the repo you are in; outside any repo, or as `dev home`, the general session called
# home, which opens in the repositories folder. -d creates without attaching. Safe to run twice.
# A part of a name is enough when only one repo has it (dev api); when several do, it lists
# them. dev <Tab> offers the names too.
# Windows open your normal interactive zsh, so a `codex` wrapper of yours applies in the codex window.
# You start tmux yourself, at the Mac: a server started over SSH cannot read the Keychain.
dev() {
  local attach=1 dir; [[ ${1-} == -d ]] && { attach=0; shift; }
  [[ $# -le 1 && ${1-} != -* ]] || { print -u2 "usage: dev [-d] [repo | Company/repo | home]"; return 1; }
  local -a hit
  if [[ -z ${1-} ]]; then
    _cl_repo && { dir=$reply[1]; hit=($CC_REPOS/$reply[2]); }
  elif [[ $1 == */* ]]; then
    [[ $1 =~ '^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$' && $1 != *..* && -d $CC_REPOS/$1 ]] && hit=($CC_REPOS/$1)
  else
    [[ $1 =~ '^[A-Za-z0-9._-]+$' && $1 != *..* ]] || { print "dev: a repo name has only letters, digits, dots and dashes"; return 1; }
    hit=($CC_REPOS/*/$1(N/))
    # No repo by that exact name: any whose name contains it. A company folder that starts with _
    # (an archive, say) is left out.
    (( $#hit )) || hit=($CC_REPOS/[^_]*/*$1*(N/))
  fi
  local repo s
  if [[ ${1-} == home || ( -z ${1-} && $#hit -eq 0 ) ]]; then s=home; dir=$CC_REPOS
  else
    (( $#hit )) || { print "dev: no repo has \"$1\" in its name. dev home is the general session."; return 1; }
    (( $#hit == 1 )) || { print "dev: several repos match, pick one:"; print -l -- "  "${^hit#$CC_REPOS/}; return 1; }
    # In a git worktree the windows open in the worktree, not the main checkout, and the session is named after it.
    repo=$hit[1]; s="${repo:h:t}-${repo:t}"
    if [[ -e ${dir-}/.git && $dir != $repo ]]; then s+=-${dir:t}; else dir=$repo; fi
    s=${s//[.:]/_}                    # tmux turns dots and colons in names into underscores
  fi
  # tmux reads #(...) in a session name or folder as a command and runs it, and anything can make a
  # worktree folder with such a name.
  [[ $dir$s != *'#'* ]] || { print "dev: this folder's path has a # in it, which tmux would read as a command. Rename the folder, or open it with a repo name."; return 1; }
  if [[ -n ${SSH_CONNECTION-} ]] && ! tmux has-session 2>/dev/null; then
    print "dev: no tmux server is running, and one started from the phone can't read the Keychain. Open a terminal at the Mac once, then try again."; return 1
  fi
  if ! tmux has-session -t "=$s" 2>/dev/null; then
    tmux new-session -d -s "$s" -c "$dir" -n shell
    [[ $s == home ]] || tmux new-window -t "=$s:" -c "$dir" -n codex
  fi
  (( attach )) || return 0
  if [[ -n ${TMUX-} ]]; then tmux switch-client -t "=$s"; else tmux attach -t "=$s"; fi
}

# tmux has to be started at the Mac: a server started over SSH can't read the Keychain, so Claude and
# Codex look logged out in its windows. So every terminal opened at the Mac makes sure the general
# session, home, is there, and a shell from the phone goes straight into it: from home, `dev <repo>`
# moves to a repo's session and `dev home` comes back. Detaching (Ctrl-b d) leaves the phone at a
# plain prompt; `tmux attach` goes back in.
_dev_tmux() {
  if [[ -z ${SSH_CONNECTION-} ]]; then tmux has-session -t '=home' 2>/dev/null || tmux new-session -d -s home -c $CC_REPOS -n shell
  # Attaching hands over the keyboard of the owner's windows, so it is only for a real login from
  # another machine. SSH_CONNECTION proves nothing (anything can set it and ask for a terminal); the
  # system's login record for this terminal, which only root writes, names the machine it came from.
  elif [[ $(who -m 2>/dev/null) != *'('*')'* ]]; then return 0
  elif tmux has-session 2>/dev/null; then tmux attach -t '=home' 2>/dev/null || tmux attach
  else print "No tmux server is running on the Mac. Open a terminal there once, then connect again."; fi
}
# Only with CC_PHONE_SHELL=on: without the phone's shell nobody needs a tmux server kept ready.
[[ ${CC_PHONE_SHELL:-off} == on && -o interactive && -t 0 && -z ${TMUX-} ]] && (( $+commands[tmux] )) && _dev_tmux
# dev <Tab>: home and every repo's name.
(( $+functions[compdef] )) && { _dev() { compadd home $CC_REPOS/[^_]*/*(N/:t) }; compdef _dev dev }

# tn: see and switch the Mac's network for company DB and log access.
#   tn                 profiles, active tailnet, WARP state
#   tn home|<company>  switch the Tailscale profile (one tailnet at a time; drops connections on the old one)
#   tn warp on|off     Cloudflare WARP, which runs beside Tailscale
# home is your own tailnet; the company ones are named in CC_TAILNETS. bin/tn-setup.sh gives the
# profiles those names once.
_tn_active() { tailscale status --json 2>/dev/null | jq -r '"active: \(.CurrentTailnet.Name // "none") (\(.BackendState))"'; }
_tn_warp() { warp-cli status 2>&1 | head -1; }
_tn_warp_wait() { local i; for i in {1..10}; do [[ $(_tn_warp) == *': Connected'* ]] && return 0; sleep 2; done; return 1; }
# The return timer's note holds its process number, the time it fires and when that process started.
# A note can outlive its timer (a restart, a logout), and by then the number may belong to something
# else: the start time tells them apart, so nothing but the timer is ever killed.
_tn_born() { print -r -- ${=$(ps -o lstart= -p $1 2>/dev/null)}; }
_tn_timer() {   # _tn_timer <note>: true if its timer is still running; reply=(pid time)
  local pid at born; [[ -s $1 && ! -L $1 ]] && read -r pid at born < $1 || return 1
  [[ $pid == <-> && $at == <->:<-> && -n $born && $(_tn_born $pid) == $born ]] && reply=($pid $at)
}
tn() {
  # Optional: a script of yours that checks and repairs name resolution after WARP connects. The path
  # can be overridden so a test can put a stand-in there.
  local heal=${DNS_HEAL:-$HOME/.local/bin/dns-heal} timer=${TMPDIR:-/tmp}/tn-return.pid secs= pid= at=
  zmodload zsh/datetime
  case ${1-} in
    '')   tailscale switch --list; _tn_active
          _tn_timer $timer && print -r -- "back to home at $reply[2]"
          (( $+commands[warp-cli] )) && print -r -- "WARP: $(_tn_warp)"
          return 0 ;;
    warp) case ${2-} in
            on)  warp-cli connect >/dev/null 2>&1
                 # A managed WARP profile's connect check can fail the first time, so retry once before reporting.
                 _tn_warp_wait || { warp-cli disconnect >/dev/null 2>&1; sleep 2; warp-cli connect >/dev/null 2>&1; _tn_warp_wait; }
                 # A half-connected WARP can break name resolution. If you keep a script that checks and
                 # repairs it, this runs it (~/.local/bin/dns-heal, or the path in DNS_HEAL).
                 [[ -x $heal ]] && $heal | tail -1
                 print -r -- "WARP: $(_tn_warp)  (if not Connected, leave the WARP app switch alone while it connects)" ;;
            off) warp-cli disconnect >/dev/null 2>&1; print -r -- "WARP: $(_tn_warp)" ;;
            *)   print "usage: tn warp on|off"; return 1 ;;
          esac ;;
    *)    # a profile: home, or a company one from CC_TAILNETS
          [[ $1 == home ]] || (( ${CC_TAILNETS[(Ie)$1]} )) || { print "usage: tn [home | ${(j:|:)CC_TAILNETS:-<company>} [90m|2h] | warp on|warp off]"; return 1; }
          # tn globex 2h: go back to home by itself after that long (90m, 2h, or plain minutes). The phone's
          # shell lives on home, so from the phone always give a time, or the way back in is gone until
          # you are at the Mac (or ask a Claude session in the app to run `tn home`).
          if [[ -n ${2-} ]]; then
            [[ $1 != home && $2 == <->(m|h|) ]] || { print -u2 "usage: tn <company> [90m|2h]"; return 1; }
            if [[ $2 == *h ]]; then secs=$(( ${2%h} * 3600 )); else secs=$(( ${2%m} * 60 )); fi
            (( secs > 0 )) || { print -u2 "usage: tn <company> [90m|2h]"; return 1; }
          fi
          # Any switch calls off a return that is still pending.
          _tn_timer $timer && { pkill -P $reply[1] 2>/dev/null; kill $reply[1] 2>/dev/null; }
          rm -f $timer
          tailscale switch "$1" || return 1
          # On a company tailnet the Mac only reaches out: shields up drops every connection coming in
          # from that tailnet, so no colleague's or compromised device gets to a port here. home is the
          # owner's own devices, which may connect (the phone's shell).
          if [[ $1 == home ]]; then tailscale set --shields-up=false
          else
            tailscale set --shields-up=true
            # A company tailnet that still accepts connections is worse than not switching: go back.
            if [[ $(tailscale debug prefs 2>/dev/null | jq -r '.ShieldsUp') != true ]]; then
              if tailscale switch home && tailscale set --shields-up=false; then
                print -u2 "tn: could not confirm shields up on $1, so went back to home"
              else
                tailscale down
                print -u2 "tn: could not confirm shields up on $1, nor go back to home, so Tailscale is off: tailscale up, then tn home"
              fi
              return 1
            fi
          fi
          if [[ -n $secs ]]; then
            # It clears the note only if the note is still its own: a newer timer may have replaced it.
            ( zmodload zsh/system; sleep $secs; tailscale switch home && tailscale set --shields-up=false
              read -r pid at < $timer && [[ $pid == $sysparams[pid] ]] && rm -f $timer ) >/dev/null 2>&1 &!
            pid=$!; at=$(strftime %H:%M $(( EPOCHSECONDS + secs )))
            # Made new, never through a link someone left at this path.
            rm -f $timer; ( setopt noclobber; print -r -- "$pid $at $(_tn_born $pid)" > $timer ) 2>/dev/null
            print "tn: back to home at $at"
          fi
          _tn_active
          [[ $1 == home ]] || print "tn: the phone's shell reaches this Mac only on home, unless $1 shares the Mac to your own account; 'tn home' when done" ;;
  esac
}
