#!/bin/bash
# Frees the RAM held by the Claude sessions without losing the tabs. Both actions are in the
# Ctrl-b menu.
#
#   claude-sessions.sh suspend  -> ends every Claude running in a tab, leaves its resume command
#                                  on the pane (@claude_suspended) and locks the pane (hold)
#   claude-sessions.sh resume   -> runs that command again in each of those panes
#   claude-sessions.sh hold     -> run inside a suspended pane: says the pane is reserved and
#                                  waits for r/Enter (resume here) or x (give the pane up)
#
# Sessions started with --remote-control are left running: a plain --resume would
# bring them back without their remote link. So is the session that ran this script, when one
# was asked to do it: ending it would stop the script halfway. A session that is mid-task is
# interrupted like any other; the conversation is kept, the unfinished step is not.
# @claude_suspended is copied into each tmux-resurrect snapshot (save-claude-sessions.sh) and put
# back by `starbase` after a reboot, so suspended tabs survive one.

. "${STARBASE_HOME:-$HOME/.tmux-starbase}/bin/lib.sh"

# TMUX_CMD="tmux -L test" runs it against a throwaway server
T=${TMUX_CMD:-tmux}
SELF=$(cd "$(dirname "$0")" && pwd)/$(basename "$0")
n=0
skipped=0

case $1 in
suspend)
  # this script's ancestors, to recognise the Claude that launched it
  p=$$
  mine=" "
  while [ -n "$p" ] && [ "$p" -gt 1 ]; do
    mine="$mine$p "
    p=$(ps -o ppid= -p "$p" | tr -d ' ')
  done
  ended=()
  while IFS='|' read -r pane pid id; do
    [ -n "$id" ] || continue
    cpid=$(pgrep -P "$pid" -x claude | head -1)
    [ -n "$cpid" ] || continue
    args=$(ps -o args= -p "$cpid")
    case $args in *--remote-control*) skipped=$((skipped + 1)); continue ;; esac
    case $mine in *" $cpid "*) skipped=$((skipped + 1)); continue ;; esac
    auto=""
    case $args in *"--permission-mode auto"*) auto=" --permission-mode auto" ;; esac
    # set before the kill: the SessionEnd hook clears @claude_session as Claude exits
    $T set -p -t "$pane" @claude_suspended "claude --resume $id$auto"
    $T set -w -t "$pane" @claude_asleep 1 # the tab shows a moon while this is set
    kill -TERM "$cpid" && n=$((n + 1)) && ended+=("$pane $cpid")
  done < <($T list-panes -a -F '#{pane_id}|#{pane_pid}|#{@claude_session}')
  # lock each pane once its Claude is gone and the shell is back (typed any sooner, the
  # command would land in Claude). One that has not exited after 5 s is left unlocked.
  for e in "${ended[@]}"; do
    i=0
    while kill -0 "${e#* }" 2>/dev/null && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
    # leading space: kept out of the shell history where HIST_IGNORE_SPACE is set
    kill -0 "${e#* }" 2>/dev/null || $T send-keys -t "${e% *}" " $SELF hold" Enter
  done
  $T display-message " Suspended $n Claude sessions ($skipped left running) "
  ;;
resume)
  while IFS='|' read -r pane current held cmd; do
    [ -n "$cmd" ] || continue
    if [ -n "$held" ]; then
      $T send-keys -t "$pane" r && n=$((n + 1)) # the hold prompt takes it from there
      continue
    fi
    $T set -pu -t "$pane" @claude_suspended
    $T set -wu -t "$pane" @claude_asleep
    # only into a shell prompt: if something else runs there now, the note is stale
    case $current in zsh | bash | fish) $T send-keys -t "$pane" "$cmd" Enter && n=$((n + 1)) ;; esac
  done < <($T list-panes -a -F '#{pane_id}|#{pane_current_command}|#{@claude_held}|#{@claude_suspended}')
  $T display-message " Resumed $n Claude sessions "
  ;;
hold)
  [ -n "$TMUX_PANE" ] || exit 0
  cmd=$($T display -p -t "$TMUX_PANE" '#{@claude_suspended}')
  [ -n "$cmd" ] || exit 0
  release() {
    $T set -pu -t "$TMUX_PANE" @claude_held
    $T set -pu -t "$TMUX_PANE" @claude_suspended
    $T set -wu -t "$TMUX_PANE" @claude_asleep
  }
  trap '' INT # Ctrl-C must not drop the lock by accident
  $T set -p -t "$TMUX_PANE" @claude_held 1
  clear
  cat <<'EOF'

   Claude session suspended to free RAM.
   This pane is reserved: the session resumes here.

     r / Enter   resume it now
     x           give the pane up and use it as a normal shell
                 (the conversation stays available in `claude --resume`)

   Need a terminal meanwhile? Ctrl-b c opens a new tab, Ctrl-b % a split.

EOF
  while IFS= read -rsn1 key; do
    case $key in
    r | R | "")
      release
      clear
      trap - INT
      # exec: Claude must be the shell's direct child again, as suspend expects
      exec $cmd
      ;;
    x | X)
      release
      clear
      exit 0
      ;;
    esac
  done
  ;;
*)
  echo "usage: $0 suspend|resume|hold" >&2
  exit 2
  ;;
esac
