#!/bin/bash

# Omarchy dotfiles installer
# Run this right after a fresh Omarchy install (it assumes Omarchy / Arch Linux).

set -e  # Exit on error

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

print_info()  { echo -e "${GREEN}[INFO]${NC} $1"; }
print_warn()  { echo -e "${YELLOW}[WARN]${NC} $1"; }
print_error() { echo -e "${RED}[ERROR]${NC} $1"; }

# Backup and remove existing files/directories/symlinks before linking
backup_and_remove() {
    if [ -L "$1" ]; then
        rm "$1"
        print_info "Removed existing symlink $1"
    elif [ -e "$1" ]; then
        mv "$1" "$1.backup"
        print_info "Backed up $1 to $1.backup"
    fi
}

# Install needed packages (most already ship with Omarchy; --needed is idempotent)
install_packages() {
    print_info "Syncing package databases..."
    sudo pacman -Sy
    print_info "Installing packages..."
    sudo pacman -S --needed --noconfirm \
        zsh \
        zsh-autosuggestions \
        zsh-syntax-highlighting \
        atuin \
        fzf \
        lsd \
        btop \
        lazygit \
        wl-clipboard \
        tree \
        alacritty \
        kitty
}

# Install Oh My Zsh (unattended; keeps our .zshrc symlink intact afterwards)
install_oh_my_zsh() {
    if [ ! -d "$HOME/.oh-my-zsh" ]; then
        print_info "Installing Oh My Zsh..."
        sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended
    else
        print_info "Oh My Zsh already installed"
    fi
}

# Create symlinks for all configs
create_symlinks() {
    print_info "Creating symlinks..."

    DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

    mkdir -p ~/.config

    # Neovim
    backup_and_remove ~/.config/nvim
    ln -s "$DOTFILES_DIR/nvim" ~/.config/nvim

    # Tmux (Omarchy bakes the active theme's colors into
    # ~/.local/state/omarchy/current/theme/tmux-theme.conf, which tmux.conf sources)
    backup_and_remove ~/.config/tmux
    ln -s "$DOTFILES_DIR/tmux" ~/.config/tmux

    # Alacritty (link only the file: the rest of ~/.config/alacritty stays
    # Omarchy-managed, and the config imports the active theme automatically)
    mkdir -p ~/.config/alacritty
    backup_and_remove ~/.config/alacritty/alacritty.toml
    ln -s "$DOTFILES_DIR/alacritty/alacritty.toml" ~/.config/alacritty/alacritty.toml

    # Kitty (link only the file: Omarchy fills the rest and the theme include
    # updates colors automatically)
    mkdir -p ~/.config/kitty
    backup_and_remove ~/.config/kitty/kitty.conf
    ln -s "$DOTFILES_DIR/kitty/kitty.conf" ~/.config/kitty/kitty.conf

    # Herdr (link only config.toml; the rest of ~/.config/herdr is runtime state)
    mkdir -p ~/.config/herdr
    backup_and_remove ~/.config/herdr/config.toml
    ln -s "$DOTFILES_DIR/herdr/config.toml" ~/.config/herdr/config.toml

    # Hyprland user overrides (link only the files we own; the rest of
    # ~/.config/hypr stays Omarchy-managed)
    mkdir -p ~/.config/hypr
    backup_and_remove ~/.config/hypr/hyprland.lua
    ln -s "$DOTFILES_DIR/hypr/hyprland.lua" ~/.config/hypr/hyprland.lua
    backup_and_remove ~/.config/hypr/bindings.lua
    ln -s "$DOTFILES_DIR/hypr/bindings.lua" ~/.config/hypr/bindings.lua

    # Window opacity toggle script (~/.local/bin is on PATH)
    mkdir -p ~/.local/bin
    backup_and_remove ~/.local/bin/window-opacity-toggle
    ln -s "$DOTFILES_DIR/bin/window-opacity-toggle" ~/.local/bin/window-opacity-toggle

    # Tiling <-> floating toggle (Super+L and the bar's workspace click)
    backup_and_remove ~/.local/bin/omarchy-workspace-layout-tile-float
    ln -s "$DOTFILES_DIR/bin/omarchy-workspace-layout-tile-float" ~/.local/bin/omarchy-workspace-layout-tile-float

    # Bar workspace widget clone (cycles tiling <-> floating only)
    mkdir -p ~/.config/omarchy/plugins
    backup_and_remove ~/.config/omarchy/plugins/esteban.workspaces
    ln -s "$DOTFILES_DIR/omarchy/plugins/esteban.workspaces" ~/.config/omarchy/plugins/esteban.workspaces

    # Zsh
    backup_and_remove ~/.zshrc
    ln -s "$DOTFILES_DIR/zsh/.zshrc" ~/.zshrc
    backup_and_remove ~/.zshenv
    ln -s "$DOTFILES_DIR/zsh/.zshenv" ~/.zshenv

    # Oh My Zsh custom theme
    if [ -d "$HOME/.oh-my-zsh" ]; then
        backup_and_remove ~/.oh-my-zsh/themes/custom_clean.zsh-theme
        ln -s "$DOTFILES_DIR/zsh/custom_clean.zsh-theme" ~/.oh-my-zsh/themes/custom_clean.zsh-theme
    fi

    # Atuin
    backup_and_remove ~/.config/atuin
    ln -s "$DOTFILES_DIR/atuin" ~/.config/atuin

    # Refresh font cache
    print_info "Refreshing font cache..."
    fc-cache -f >/dev/null
}

# Point the bar at the cloned workspace widget (shell.json is Omarchy-managed,
# so only this one id is changed)
use_workspace_widget_clone() {
    local shell_json="$HOME/.config/omarchy/shell.json"
    if [ -f "$shell_json" ]; then
        sed -i 's/"id": "omarchy.workspaces"/"id": "esteban.workspaces"/' "$shell_json"
        print_info "Bar workspace widget set to esteban.workspaces"
    else
        print_warn "$shell_json not found; set the bar workspace widget id to esteban.workspaces manually"
    fi
}

# Set Omarchy + system defaults
set_defaults() {
    print_info "Setting default applications..."
    omarchy default terminal kitty
    omarchy default editor nvim

    # Zen browser (AUR) + make it the default
    if ! command -v zen-browser &> /dev/null; then
        print_info "Installing Zen browser..."
        omarchy install browser zen
    else
        print_info "Zen browser already installed"
    fi
    omarchy default browser zen

    # Set zsh as the default shell
    if [ "$SHELL" != "$(which zsh)" ]; then
        print_info "Setting zsh as the default login shell..."
        chsh -s "$(which zsh)"
    else
        print_info "zsh is already the default shell"
    fi
}

# Main installation
main() {
    print_info "Starting dotfiles installation (Omarchy)..."

    install_packages
    install_oh_my_zsh
    create_symlinks
    use_workspace_widget_clone
    set_defaults

    print_info "Dotfiles installation complete!"
    print_warn "Log out and back in (or restart) so zsh becomes your shell."
    print_warn "Neovim plugins will be installed automatically on first start."
}

main
