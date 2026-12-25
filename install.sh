#!/usr/bin/env bash
# Set up this machine from the dotfiles repo: install tools from the Brewfile,
# then symlink every config into place so edits land straight in the repo.
# Safe to re-run. Anything already at a target is moved to <target>.backup-<date>.
#   ./install.sh            brew bundle + links
#   ./install.sh --no-brew  links only
set -euo pipefail

DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STAMP="$(date +%Y%m%d-%H%M%S)"

link() {
  local src="$DOTFILES/$1" dest="$2"
  mkdir -p "$(dirname "$dest")"
  if [ -L "$dest" ] && [ "$(readlink "$dest")" = "$src" ]; then
    echo "ok      $dest"
    return
  fi
  if [ -e "$dest" ] || [ -L "$dest" ]; then
    mv "$dest" "$dest.backup-$STAMP"
    echo "backup  $dest -> $dest.backup-$STAMP"
  fi
  ln -s "$src" "$dest"
  echo "link    $dest -> $src"
}

# For scripts other apps run: macOS blocks them from reading OneDrive, so a link there fails.
copy() {
  local src="$DOTFILES/$1" dest="$2"
  mkdir -p "$(dirname "$dest")"
  if [ ! -L "$dest" ] && cmp -s "$src" "$dest"; then
    echo "ok      $dest"
    return
  fi
  if [ -L "$dest" ]; then
    rm "$dest"
  elif [ -e "$dest" ]; then
    mv "$dest" "$dest.backup-$STAMP"
    echo "backup  $dest -> $dest.backup-$STAMP"
  fi
  cp "$src" "$dest"
  echo "copy    $src -> $dest"
}

if [ "${1:-}" != "--no-brew" ]; then
  if command -v brew >/dev/null; then
    brew bundle --file="$DOTFILES/Brewfile"
  else
    echo "Homebrew not found; install it from https://brew.sh then re-run." >&2
    exit 1
  fi
fi

if [ ! -d "$HOME/.oh-my-zsh" ]; then
  echo "Oh My Zsh not found; install it from https://ohmyz.sh then re-run." >&2
  exit 1
fi

link terminal/zsh/.zshrc           "$HOME/.zshrc"
link terminal/zsh/gurbax.zsh-theme "$HOME/.oh-my-zsh/custom/themes/gurbax.zsh-theme"

link nvim                   "$HOME/.config/nvim"
link workspace/.nanorc      "$HOME/.nanorc"
link workspace/nano-syntax  "$HOME/.nano-syntax"

# Git: delta as the pager, pulled in with an include so ~/.gitconfig keeps
# your identity and credentials.
link lazygit/config.yml "$HOME/Library/Application Support/lazygit/config.yml"
if ! git config --global --get-all include.path | grep -qxF "$DOTFILES/git/delta.gitconfig"; then
  git config --global --add include.path "$DOTFILES/git/delta.gitconfig"
  echo "include ~/.gitconfig -> git/delta.gitconfig"
fi

# Claude Code theme (pick it with /theme)
link claude/themes/github-dark-plus.json "$HOME/.claude/themes/github-dark-plus.json"
# Status line; enable with "statusLine": {"type": "command", "command": "~/.claude/statusline.sh"} in settings.json
link claude/statusline.sh "$HOME/.claude/statusline.sh"
# Hooks; each one runs only once it is listed under "hooks" in settings.json
for hook in session-title.py prune-merged.py worktree-location.py; do
  link "claude/hooks/$hook" "$HOME/.claude/hooks/$hook"
done

# iTerm: Cmd+click on a file path or link opens it in nvim (the profile's Semantic History runs this)
copy terminal/iterm/iterm-nvim            "$HOME/.local/bin/iterm-nvim"
copy terminal/iterm/iterm-nvim-symbol.lua "$HOME/.local/bin/iterm-nvim-symbol.lua"
# Finder: .md files open in nvim through iterm-nvim, iTerm itself would try to run them as commands
open_in_nvim="$HOME/Applications/Open in nvim.app"
osacompile -o "$open_in_nvim" "$DOTFILES/terminal/iterm/open-in-nvim.applescript"
/usr/libexec/PlistBuddy -c "Add :CFBundleIdentifier string com.gurbaxbarhe.open-in-nvim" "$open_in_nvim/Contents/Info.plist" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.gurbaxbarhe.open-in-nvim" "$open_in_nvim/Contents/Info.plist"
codesign --force --sign - "$open_in_nvim"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$open_in_nvim"
duti -s com.gurbaxbarhe.open-in-nvim net.daringfireball.markdown all
# iTerm: Cmd+Shift+T reopens the last closed tab or pane (Edit > Undo Close)
defaults write com.googlecode.iterm2 NSUserKeyEquivalents -dict-add "Undo Close" '@$t'
# iTerm: keep the tab bar with one tab, otherwise closing down to one tab shrinks the window
defaults write com.googlecode.iterm2 HideTab -bool false

cat <<'EOF'

Done. Finish the manual steps in README.md (Setup): nvm, iTerm, Claude Code and nvim.
EOF
