#!/usr/bin/env bash
# Set up a new SpareBank 1 work laptop from this repo.
# The user has no admin rights, so the script does not use sudo.
# The script is idempotent. Run it again after a failed step.
set -euo pipefail

SB1U_DIR="$(cd "$(dirname "$0")" && pwd)"
DOTFILES_DIR="$(dirname "$SB1U_DIR")"
BREW=/opt/homebrew/bin/brew

step() { printf '\n==> %s\n' "$1"; }

step "Homebrew"
# The Homebrew installer needs admin rights. Install Homebrew first.
if [ ! -x "$BREW" ]; then
	echo "Homebrew is not in /opt/homebrew."
	echo "Install Homebrew from Self Service+. Then run this script again."
	exit 1
fi
eval "$("$BREW" shellenv)"

step "Brewfile"
# Only admins can write to /Applications. Install casks in ~/Applications.
# provision-dev uses the same value.
export HOMEBREW_CASK_OPTS="${HOMEBREW_CASK_OPTS:---appdir=$HOME/Applications}"
mkdir -p "$HOME/Applications"
brew bundle --file="$SB1U_DIR/Brewfile"

step "Symlinks for dotfiles"
"$DOTFILES_DIR/ln.sh"

step "Symlinks for git and npm"
# The files are optional. Link only the files that are in the repo.
link_if_present() {
	if [ -e "$1" ]; then
		mkdir -p "$(dirname "$2")"
		ln -sfn "$1" "$2"
		echo "linked $2"
	fi
}
link_if_present "$SB1U_DIR/git/gitconfig" "$HOME/.gitconfig"
link_if_present "$SB1U_DIR/git/config" "$HOME/.config/git/config"
link_if_present "$SB1U_DIR/git/ignore" "$HOME/.config/git/ignore"
link_if_present "$SB1U_DIR/npmrc" "$HOME/.npmrc"

step "Start fish from zsh"
# zsh stays the login shell. provision-dev requires zsh, and chsh to fish
# needs admin rights to add fish to /etc/shells. The last line in ~/.zshrc
# starts fish, so fish gets the environment from provision-dev and install.py.
# These tools add lines to ~/.zshrc. The script moves the fish line to the end on each run.
fish_marker="# sb1u: start fish"
fish_line="[[ \$- == *i* ]] && [ -x /opt/homebrew/bin/fish ] && exec /opt/homebrew/bin/fish $fish_marker"
touch "$HOME/.zshrc"
grep -vF "$fish_marker" "$HOME/.zshrc" >"$HOME/.zshrc.tmp" || true
echo "$fish_line" >>"$HOME/.zshrc.tmp"
mv "$HOME/.zshrc.tmp" "$HOME/.zshrc"
echo "fish starts from the last line in ~/.zshrc"

step "Checks"
missing=0
for cmd in git gh nvim fish tmux node java mvn; do
	if ! command -v "$cmd" >/dev/null 2>&1; then
		echo "missing: $cmd"
		missing=1
	fi
done
[ -f "$HOME/.ssh/id_ed25519" ] || { echo "missing: SSH key (~/.ssh/id_ed25519)"; missing=1; }
[ -n "$(gpg --list-secret-keys 2>/dev/null)" ] || { echo "missing: GPG secret key for commit signing"; missing=1; }

if [ "$missing" -eq 1 ]; then
	echo
	echo "Some items are missing. See the manual steps in sb1u/README.md."
	echo "java and mvn come from provision-dev, not from Homebrew."
else
	echo "All checks passed."
fi
