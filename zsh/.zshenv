# Read by every zsh, including herdr panes on remote machines.
# Makes pi also send copies to the terminal via OSC 52, so they reach the
# laptop clipboard when running over SSH (herdr panes lack SSH_* variables).
export PI_CLIPBOARD_OSC52=1

# Herdr panes inherit the server's environment, which can be missing the
# graphical session variables (e.g. a server started before Hyprland or
# detached from it). Recover them from the user systemd environment so
# hyprctl and the Wayland clipboard work inside those panes.
if [[ ${HERDR_ENV:-} == 1 && ( -z ${WAYLAND_DISPLAY:-} || -z ${HYPRLAND_INSTANCE_SIGNATURE:-} ) ]]; then
  if command -v systemctl >/dev/null 2>&1; then
    _session_env=$(systemctl --user show-environment 2>/dev/null || true)
    _runtime=${XDG_RUNTIME_DIR:-/run/user/$UID}
    if [[ -z ${WAYLAND_DISPLAY:-} ]]; then
      _wd=$(print -r -- "$_session_env" | sed -n 's/^WAYLAND_DISPLAY=//p')
      [[ -n $_wd && -S $_runtime/$_wd ]] && export WAYLAND_DISPLAY=$_wd
    fi
    if [[ -z ${HYPRLAND_INSTANCE_SIGNATURE:-} ]]; then
      _sig=$(print -r -- "$_session_env" | sed -n 's/^HYPRLAND_INSTANCE_SIGNATURE=//p')
      [[ -n $_sig && -S $_runtime/hypr/$_sig/.socket.sock ]] && export HYPRLAND_INSTANCE_SIGNATURE=$_sig
    fi
    unset _session_env _runtime _wd _sig
  fi
fi
