#!/bin/sh
# deviceuntu-mac-flex installer (POSIX sh)
# Creates ~/.deviceuntu-mac-flex with bin, user, system
# Installs brew packages (tmux, htop, ranger) if requested
# Writes a small hm-mac framework, tmux session starter, and helper scripts
#
# Usage:
#   sh setup.sh           # interactive
#   sh setup.sh --yes     # run non-interactively (will install brew packages)
#   sh setup.sh --uninstall   # remove ~/.deviceuntu-mac-flex and installers
#   sh setup.sh --dry-run     # show actions without running them

set -eu

PREFIX="${HOME}/.deviceuntu-mac-flex"
BIN_DIR="${PREFIX}/bin"
USER_DIR="${PREFIX}/user"
SYSTEM_DIR="${PREFIX}/system"
HM_MAC_DIR="${SYSTEM_DIR}/hm-mac"
TMUX_SESSION_NAME="deviceuntu-mac-flex"
DRY_RUN=0
AUTO_YES=0
UNINSTALL=0

info() { printf "\033[1;34m[INFO]\033[0m %s\n" "$*"; }
warn() { printf "\033[1;33m[WARN]\033[0m %s\n" "$*"; }
err() { printf "\033[1;31m[ERROR]\033[0m %s\n" "$*" >&2; }
run() {
  if [ "$DRY_RUN" -eq 1 ]; then
    printf "DRY RUN: %s\n" "$*"
  else
    eval "$@"
  fi
}

usage() {
  cat <<EOF
Usage: sh setup.sh [options]
Options:
  --yes        non-interactive accept prompts (installs brew packages)
  --dry-run    show actions, do not perform them
  --uninstall  remove ${PREFIX} and installed helpers
  -h|--help    show this help
EOF
  exit 0
}

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=1; shift ;;
    --yes) AUTO_YES=1; shift ;;
    --uninstall) UNINSTALL=1; shift ;;
    -h|--help) usage ;;
    *) warn "Unknown arg: $1"; usage ;;
  esac
done

if [ "$UNINSTALL" -eq 1 ]; then
  if [ "$DRY_RUN" -eq 1 ]; then
    echo "DRY RUN: rm -rf ${PREFIX}"
  else
    printf "Are you sure you want to remove %s? [y/N] " "$PREFIX"
    read ans || true
    case "$ans" in
      y|Y)
        rm -rf "$PREFIX"
        info "Removed ${PREFIX}"
        ;;
      *)
        info "Uninstall cancelled."
        ;;
    esac
  fi
  exit 0
fi

confirm() {
  if [ "$AUTO_YES" -eq 1 ]; then
    return 0
  fi
  printf "%s [y/N] " "$1"
  read ans || true
  case "$ans" in
    y|Y) return 0 ;;
    *) return 1 ;;
  esac
}

# Create directory structure
info "Creating directory structure under ${PREFIX}..."
run "mkdir -p \"${BIN_DIR}\" \"${USER_DIR}\" \"${SYSTEM_DIR}\" \"${HM_MAC_DIR}\""

# Helper to check commands
has_cmd() {
  command -v "$1" >/dev/null 2>&1
}

# Ensure Homebrew
ensure_brew() {
  if has_cmd brew; then
    info "Homebrew is installed."
    return 0
  fi

  warn "Homebrew not found."
  if [ "$AUTO_YES" -eq 1 ] || confirm "Install Homebrew now? (this runs the official installer)"; then
    info "Installing Homebrew..."
    # Official install requires bash; run the official installer script
    run '/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"'
    info "Homebrew install attempted; make sure your shell environment is updated per brew's output."
  else
    warn "Skipping Homebrew installation. You must install tmux, htop, and ranger manually."
  fi
}

# Install brew packages if missing
install_packages() {
  PACKS="tmux htop ranger"
  for pkg in $PACKS; do
    if has_cmd "$pkg"; then
      info "$pkg already installed."
    else
      if has_cmd brew; then
        info "Installing $pkg via brew..."
        run "brew install $pkg"
      else
        warn "Cannot install $pkg: brew not available. Please install it manually."
      fi
    fi
  done
}

# Write hm-mac framework
write_hm_mac() {
  HM_FILE="${HM_MAC_DIR}/hm-mac.sh"
  info "Writing hm-mac framework to ${HM_FILE}..."
  run "cat > \"${HM_FILE}\" <<'HMEOF'
# hm-mac - tiny framework for cursor and arrow helper commands
# Usage: source ~/.deviceuntu-mac-flex/system/hm-mac/hm-mac.sh
# Provides:
#  - hm_cursor_left / right / up / down : move cursor by printing escape sequences
#  - hm_bind_arrows : bind arrow keys in bash readline (works in bash)
# Note: Terminal behavior varies; this is a small helper library.

hm_cursor_left() { printf '\033[D'; }
hm_cursor_right() { printf '\033[C'; }
hm_cursor_up() { printf '\033[A'; }
hm_cursor_down() { printf '\033[B'; }

# Example: read one key and move cursor accordingly (blocking)
hm_read_and_move() {
  # read a single key (works in bash/zsh)
  IFS= read -rsn1 key 2>/dev/null || return 1
  case \"\$key\" in
    $'\\x1b') # escape sequence
      IFS= read -rsn2 -t 0.001 rest 2>/dev/null || true
      key=\"\$key\$rest\"
      ;;
  esac
  case \"\$key\" in
    $'\\x1b[D') hm_cursor_left ;;
    $'\\x1b[C') hm_cursor_right ;;
    $'\\x1b[A') hm_cursor_up ;;
    $'\\x1b[B') hm_cursor_down ;;
    *) printf \"Key: %s\\n\" \"\$key\" ;;
  esac
}

# Provide a convenience command to start a simple arrow key loop
hm_arrow_loop() {
  printf \"hm-mac arrow loop: press q to quit\\n\"
  while :; do
    IFS= read -rsn1 k 2>/dev/null || break
    if [ \"\$k\" = \"q\" ]; then break; fi
    # delegate to read-and-move (handles escape sequences)
    printf '%s' \"\$k\" | hm_read_and_move
  done
}
HMEOF"
  run "chmod 644 \"${HM_FILE}\""
}

# Write tmux session starter
write_tmux_starter() {
  STARTER="${BIN_DIR}/deviceuntu-start"
  info "Writing tmux starter to ${STARTER}..."
  run "cat > \"${STARTER}\" <<'SHEOF'
#!/bin/sh
# Start or attach to a tmux session preconfigured for deviceuntu-mac-flex
SESSION=\"${TMUX_SESSION_NAME}\"

# If tmux not installed, inform user
if ! command -v tmux >/dev/null 2>&1; then
  echo "tmux not found. Please install tmux (brew install tmux) or run setup.sh --yes."
  exit 1
fi

# If session exists, attach
if tmux has-session -t \"${TMUX_SESSION_NAME}\" 2>/dev/null; then
  echo "Attaching to existing tmux session ${TMUX_SESSION_NAME}..."
  tmux attach -t \"${TMUX_SESSION_NAME}\"
  exit 0
fi

# Start new session with layout:
# - left pane (30%) running htop
# - right top pane running ranger
# - right bottom pane is an interactive shell (cursor/blinky)
tmux new-session -d -s \"${TMUX_SESSION_NAME}\" -n main

# split vertical: left pane (30%) and right pane
tmux split-window -h -p 30 -t \"${TMUX_SESSION_NAME}:0\"
# left pane index should be 1 (depending on tmux version). Send htop to left pane
tmux select-pane -t \"${TMUX_SESSION_NAME}:0.0\" >/dev/null 2>&1 || true
tmux send-keys -t \"${TMUX_SESSION_NAME}:0.0\" 'htop' C-m

# focus right pane and split it into top (ranger) and bottom (shell)
tmux select-pane -t \"${TMUX_SESSION_NAME}:0.1\" >/dev/null 2>&1 || true
tmux split-window -v -p 50 -t \"${TMUX_SESSION_NAME}:0.1\"
# top-right -> run ranger
tmux send-keys -t \"${TMUX_SESSION_NAME}:0.1\" 'ranger' C-m

# ensure bottom-right pane is focused (the terminal with the "blinky thingy")
tmux select-pane -t \"${TMUX_SESSION_NAME}:0.2\"

# set pane titles for easier navigation
tmux select-pane -T 'task-manager' -t \"${TMUX_SESSION_NAME}:0.0\"
tmux select-pane -T 'file-manager' -t \"${TMUX_SESSION_NAME}:0.1\"
tmux select-pane -T 'terminal' -t \"${TMUX_SESSION_NAME}:0.2\"

# attach to session
tmux attach -t \"${TMUX_SESSION_NAME}\"
SHEOF"
  run "chmod +x \"${STARTER}\""
}

# Write tmux configuration (session-local enhancements)
write_tmux_conf() {
  TMUX_CONF="${SYSTEM_DIR}/tmux-deviceuntu.conf"
  info "Writing tmux configuration to ${TMUX_CONF}..."
  run "cat > \"${TMUX_CONF}\" <<'TMUXEOF'
# deviceuntu-mac-flex tmux config (session-local)
# Enable mouse so clicking on panes/windows focuses them
set -g mouse on

# Make status bar minimal
set -g status off

# Bind Ctrl+Delete to a task switcher menu (choose-tree / choose-window)
# tmux key names for Delete vary; add a few variants.
bind -n C-Delete choose-tree -w
bind -n C-Del choose-tree -w
# As fallback bind Prefix + D to choose-tree
bind-key D choose-tree -w

# Optional: fast pane switching using Alt+arrow keys (if terminal sends them)
bind -n M-Left select-pane -L
bind -n M-Right select-pane -R
bind -n M-Up select-pane -U
bind -n M-Down select-pane -D

# Ensure panes are numbered and selectable
set -g pane-active-border-style fg=green
TMUXEOF"
  run "chmod 644 \"${TMUX_CONF}\""
}

# Helper to create a small README and launch wrapper that sources hm-mac
create_readme_and_env() {
  README="${PREFIX}/README.md"
  info "Writing README to ${README}..."
  run "cat > \"${README}\" <<'RD'
deviceuntu-mac-flex
-------------------
A small installer that sets up a tmux layout with:
 - htop on the left (task manager)
 - ranger on the top-right (file manager)
 - interactive terminal on the bottom-right (cursor 'blinky' lives here)

Directories:
 - bin/     : helper launch scripts (deviceuntu-start)
 - system/  : tmux conf, hm-mac framework
 - user/    : place your personal scripts here

To start:
  ~/.deviceuntu-mac-flex/bin/deviceuntu-start

RD"

  ENV_WRAPPER="${BIN_DIR}/deviceuntu-env"
  info "Writing environment wrapper to ${ENV_WRAPPER}..."
  run "cat > \"${ENV_WRAPPER}\" <<'ENVEOF'
#!/bin/sh
# Export PATH to include deviceuntu bin and optionally source hm-mac
export DEVICEUNTU_HOME=\"${PREFIX}\"
export PATH=\"\$DEVICEUNTU_HOME/bin:\$PATH\"
# Source hm-mac if present
if [ -f \"\$DEVICEUNTU_HOME/system/hm-mac/hm-mac.sh\" ]; then
  # shellcheck disable=SC1090
  . \"\$DEVICEUNTU_HOME/system/hm-mac/hm-mac.sh\"
fi
ENVEOF"
  run "chmod +x \"${ENV_WRAPPER}\""
}

main() {
  ensure_brew
  install_packages
  write_hm_mac
  write_tmux_conf
  write_tmux_starter
  create_readme_and_env

  info "Installation files created under ${PREFIX}."

  info "Final notes / how to use:"
  cat <<NOTES
- Start the layout with:
    ${BIN_DIR}/deviceuntu-start

  This will create a tmux session named '${TMUX_SESSION_NAME}' with:
    left pane  -> htop (task manager)
    top right  -> ranger (file manager)
    bottom right -> interactive shell (cursor/blinky)

- Mouse support is enabled in tmux so you can click panes to focus them.
- Ctrl+Delete (try both C-Delete and C-Del) is bound to tmux's choose-tree which serves as a task switcher.
- The hm-mac helper library is at:
    ${HM_MAC_DIR}/hm-mac.sh
  Source it in your shell to use small cursor helper commands.

- If you want this environment available in new shells, add this to your shell RC:
    . \"${PREFIX}/bin/deviceuntu-env\"
NOTES

  info "Done. Run '${BIN_DIR}/deviceuntu-start' to launch the layout."
}

main
