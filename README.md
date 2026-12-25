# dotfiles
My dev environment: nvim, zsh, iTerm and Claude Code, all in GitHub Dark colors.

## Setup
1. Install [Homebrew](https://brew.sh) and [Oh My Zsh](https://ohmyz.sh).
2. Run `./install.sh`. It installs the `Brewfile` and symlinks each config, so editing `~/.zshrc` or `~/.config/nvim` edits this repo. Existing files are kept as `*.backup-<date>`.
3. Install [nvm](https://github.com/nvm-sh/nvm) and Node, then `npm i -g typescript typescript-language-server`.
4. iTerm. It keeps its own copy of both files, so redo these after editing either one. Without the key map, the Cmd shortcuts below (Cmd+/, Cmd+↓ and others) never reach nvim.
   - Keys: Settings > Keys > Key Bindings > Presets… > Import…, pick `terminal/iterm/iterm_keys.itermkeymap`, and replace the existing bindings. If a key was removed from the file, check the list and delete its row with `–`, since an import can leave it behind.
   - Colors and font: Settings > Profiles > Other Actions… > Import JSON Profiles…, pick `terminal/iterm/terminal.json`, and set it as the default profile.
   - Cmd+click a file path or a Claude Code file link to open it in nvim in a new tab, at the line when there is one. The profile's Semantic History runs `~/.local/bin/iterm-nvim`, which `install.sh` copies there, so re-run `./install.sh --no-brew` after editing it. File types it does not list still open with the macOS default app.
5. Claude Code: run `/theme` and pick "GitHub Dark+". For the status line, add `"statusLine": {"type": "command", "command": "~/.claude/statusline.sh"}` to `~/.claude/settings.json`.
   - Hooks: `install.sh` links `claude/hooks` into `~/.claude/hooks`, but each one runs only once `~/.claude/settings.json` lists it, so add this there too. `session-title.py` names the tab after the PR or issue, `prune-merged.py` deletes local branches and worktrees whose PR has merged, and `worktree-location.py` keeps worktrees in `<repo>/.claude/worktrees`. The last two only cover repos in the folder their `REPOS_ROOT` names.
     ```json
     "hooks": {
       "UserPromptSubmit": [{ "hooks": [{ "type": "command", "command": "python3 ~/.claude/hooks/session-title.py", "timeout": 10 }] }],
       "SessionStart": [{ "hooks": [{ "type": "command", "command": "python3 ~/.claude/hooks/prune-merged.py", "timeout": 180, "async": true }] }],
       "PreToolUse": [{ "matcher": "Bash|EnterWorktree|Agent|Task", "hooks": [{ "type": "command", "command": "python3 ~/.claude/hooks/worktree-location.py", "timeout": 15 }] }]
     }
     ```
6. nvim: `:TSInstall` the languages you need, plus `:Codeium Auth` or `:Copilot auth` for AI completion.

`workspace/ide.json` and `key_bindings.json` are Cursor settings that `install.sh` doesn't link.

## nvim (leader `Space`)
Each kind of key has one job, in every view:

| Key | Job | Examples |
| --- | --- | --- |
| `Space` | Do something | `<leader>dr` review, `<leader>f` search |
| `]` / `[` | Next / previous thing | `]q` file, `]h` change, `]t` thread |
| `Ctrl` | Vim's own keys, never remapped to something else | `Ctrl+o` / `Ctrl+i` back / forward, `Ctrl+r` redo |
| `Cmd` | Mac habits | `Cmd+→` line end, `Cmd+Shift+.` next tab |

[`nvim/CLAUDE.md`](nvim/CLAUDE.md) has the full rule for adding a key.

| Keys | Does |
| --- | --- |
| `<leader>b` / `Cmd+Shift+E` | Toggle file tree / hop between tree and file |
| `nvim .` / `-` | Open a folder / this file's folder in oil. Edit, add or delete lines, then `:w` to rename, create or delete files. `-` goes up |
| `<leader>p` / `P` / `r` | Find file / command palette / recent files |
| `<leader>f` / `F` / `G` / `*` | Search file / project / project with rg flags / word under cursor |
| `<leader>n` / `s` / `w` | New file / save / close tab |
| `Cmd+Shift+,` / `.` | Previous / next tab |
| `<leader>/` or `Cmd+/` / `<leader>?` | Toggle comment (`Cmd+/` also while typing) / AI completion |
| `<leader>h` | Help |
| `:Theme github` / `custom` | Switch color scheme |

**Editing**

| Keys | Does |
| --- | --- |
| `Cmd+←` / `→`, `Option+←` / `→` | Line start / end, back / forward a word |
| `Option+↑` / `↓` | Move line or selection |
| `Shift+arrows`, mouse drag | Select and copy, then `Cmd+V` pastes |
| `<C-q>` in a picker | Send results to quickfix |
| `Esc Esc` | Leave terminal mode |

**Code**

| Keys | Does |
| --- | --- |
| `gd` / `gD` / `gI` | Definition / type definition / implementation |
| `gr` / `K` | References / hover |
| `<leader>rn` / `<leader>.` / `<leader>O` | Rename / code action / symbols in file |
| `F12` / `Shift+F12` / `F2` | Definition / references / rename |

**Git and diffs**

| Keys | Does |
| --- | --- |
| `<leader>dr` / `dR` | Review the branch's changes on one page, against the PR's base (`develop` without a PR) / plus untracked. `gs` side by side, `q` closes |
| `<leader>dc` | Pick commits on this branch and review them the same way. `Tab` picks several, shown as one range |
| `]q` / `[q`, `]h` / `[h` | In a review: next / previous file (also `Cmd+↓` / `↑`), next / previous change. `Enter` opens the line in its file, `Ctrl+o` comes back |
| `<leader>dm` / `dd` | Pick a file this PR changes / an uncommitted file, with inline diffs on |
| `<leader>du` / `dq` | Toggle inline diffs for this branch / turn them off |
| `]h` / `[h` / `<leader>df` | Next / previous / first hunk. The scrollbar marks where they are |
| `<leader>dp` / `ds` / `dx` / `db` | Preview / stage / reset hunk, blame line |
| `<leader>dh` | File history |

**GitHub PRs (Octo)**

| Keys | Does |
| --- | --- |
| `<leader>o` | PR list |
| `<leader>vp` / `vf` | Full PR diff / changed files |
| `<leader>vs` / `vr` / `vd` | Start or submit a review / resume / discard |
| `<leader>va` | Approve, in the submit window after `Esc` |
| `<leader>ca` / `cr` / `cs` / `cd` | Add comment / reply / suggestion / delete |
| `<leader>ct` / `cT` | Resolve / unresolve thread |
| `<leader>ve` / `vb` / `vm` | Focus files / toggle files / mark viewed |
| `]q` / `[q`, `]t` / `[t` | Next / previous file, next / previous thread |
| `<C-c>` | Close the review |

`:Octo review browse` reads a PR without starting a review. Merging only works through `:Octo pr merge`. Less used keys are under `<leader>z`.

**AI**

| Keys | Does |
| --- | --- |
| `<leader>ai` / `ap` | AI completion on or off / switch windsurf and copilot |
| `Tab` | Accept suggestion |
| `<leader>as` / `ab` | Send selection / file to Claude (run `/ide` in Claude first) |
| `<leader>aa` / `ad` | Accept / deny Claude's diff |
