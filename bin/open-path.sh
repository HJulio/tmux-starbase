#!/usr/bin/env bash
# Option+click on a file path in a pane: open that file in an editor pane above.
# Called from tmux with: pane id, mouse column, the pane's directory, the clicked line.
pane=$1 x=$2 dir=$3 line=$4
. "${STARBASE_HOME:-$HOME/.tmux-starbase}/bin/lib.sh"
# same choice as the file tree (nvim/init.lua): $STARBASE_EDITOR, Fresh if installed, $EDITOR, nano
editor=${STARBASE_EDITOR:-$(command -v fresh || echo "${EDITOR:-nano}")}

# the word under the mouse: everything between the nearest spaces
# shortcut: a path wrapped over two lines or after wide characters is not found; use #{mouse_hyperlink} if it matters
left=${line:0:x} right=${line:x}
word=${left##*[[:space:]│]}${right%%[[:space:]│]*}

# strip quotes, brackets, trailing punctuation and a :line[:col] suffix
word=$(sed -E 's/^[`"'"'"'(<[]+//; s/[`"'"'"')>,.;]+$//; s/\]$//; s/(:[0-9]+){1,2}:?$//' <<<"$word")
case $word in
  "~/"*) file=$HOME/${word#"~/"} ;;
  /*) file=$word ;;
  *) file=$dir/$word ;;
esac

if [ -n "$word" ] && [ -f "$file" ]; then
  tmux split-window -v -b -l 60% -t "$pane" -c "$(dirname "$file")" "$editor $(printf %q "$file")"
else
  tmux display-message "No file at: ${word:-(nothing under the mouse)}"
fi
