#!/bin/bash
# Auto-save current window layout for undo support.
# Called on after-select-pane and after-select-window hooks.
# Maintains a 2-slot buffer: current and prev.

UNDO_DIR="/tmp/tmux-layout-undo"
mkdir -p "$UNDO_DIR"

SESSION=$(tmux display-message -p '#{session_name}')
WINDOW=$(tmux display-message -p '#{window_index}')
LAYOUT=$(tmux display-message -p '#{window_layout}')

KEY="${SESSION}_w${WINDOW}"
CURRENT_FILE="$UNDO_DIR/$KEY.current"
PREV_FILE="$UNDO_DIR/$KEY.prev"

# Only rotate if layout actually changed
if [ -f "$CURRENT_FILE" ]; then
    OLD_LAYOUT=$(cat "$CURRENT_FILE")
    if [ "$OLD_LAYOUT" = "$LAYOUT" ]; then
        exit 0
    fi
    # Layout changed -- rotate: current becomes prev
    mv "$CURRENT_FILE" "$PREV_FILE"
fi

printf '%s' "$LAYOUT" > "$CURRENT_FILE"
