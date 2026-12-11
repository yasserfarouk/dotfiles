#!/usr/bin/env bash
# Show the JankyBorders highlight around the focused window only when its workspace (what is on the
# focused screen) has more than one window; with a single window (or none) it is hidden. Run by
# AeroSpace's on-focus-changed / exec-on-workspace-change and after startup, and by on-window-closed.sh.
# `borders ARGS` updates the running instance; if none runs (startup) it is started detached.
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
state=$HOME/.cache/aerospace-layout; mkdir -p "$state"
color=0xff3d8bfd
args=(inactive_color=0x00000000 width=6.0)

# one at a time, so a burst of focus events ends with the state of the last one
[ -n "$BORDERS_AUTO_LOCKED" ] || BORDERS_AUTO_LOCKED=1 exec lockf -k "$state/.borders.lock" "$0" "$@"
n=$(aerospace list-windows --workspace focused --count 2>/dev/null) || exit 0
[ "$n" -gt 1 ] && want=$color || want=0x00000000

if ! pgrep -xq borders; then
  nohup borders active_color=$want "${args[@]}" >/dev/null 2>&1 </dev/null &
  disown
elif [ "$(cat "$state/.borders" 2>/dev/null)" != "$want" ]; then
  borders active_color=$want "${args[@]}"
fi
echo "$want" >"$state/.borders"
