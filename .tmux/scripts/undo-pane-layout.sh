#!/bin/bash
# Undo last pane arrangement change by restoring the previous layout.
# Swaps current and prev so pressing undo again acts as redo.

UNDO_DIR="/tmp/tmux-layout-undo"

SESSION=$(tmux display-message -p '#{session_name}')
WINDOW=$(tmux display-message -p '#{window_index}')

KEY="${SESSION}_w${WINDOW}"
CURRENT_FILE="$UNDO_DIR/$KEY.current"
PREV_FILE="$UNDO_DIR/$KEY.prev"

if [ ! -f "$PREV_FILE" ]; then
    tmux display-message "No layout to undo"
    exit 0
fi

PREV_LAYOUT=$(cat "$PREV_FILE")

tmux select-layout "$PREV_LAYOUT"

# Swap current and prev (so undo again = redo)
if [ -f "$CURRENT_FILE" ]; then
    TMP_FILE="$UNDO_DIR/$KEY.tmp"
    mv "$CURRENT_FILE" "$TMP_FILE"
    mv "$PREV_FILE" "$CURRENT_FILE"
    mv "$TMP_FILE" "$PREV_FILE"
else
    mv "$PREV_FILE" "$CURRENT_FILE"
fi
