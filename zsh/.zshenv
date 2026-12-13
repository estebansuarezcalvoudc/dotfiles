# Read by every zsh, including herdr panes on remote machines.
# Makes pi also send copies to the terminal via OSC 52, so they reach the
# laptop clipboard when running over SSH (herdr panes lack SSH_* variables).
export PI_CLIPBOARD_OSC52=1
