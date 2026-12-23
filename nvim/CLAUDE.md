# Neovim keymaps

- **Space is for actions.** Put every new action under `<leader>`, and suggest Space keys by default. Don't suggest `\` or a new Ctrl key for an action.
- **`]` and `[` are for the next and previous thing.** The letter names the thing and means the same in every view: `q` file, `h` change, `t` comment thread. If a plugin uses another letter, alias ours to it.
- **Ctrl belongs to vim.** Never give a built-in Ctrl key another meaning, even in one view. `Ctrl+o` / `Ctrl+i` are always back / forward. The exceptions are `Ctrl+a` / `Ctrl+e`, which are how iTerm sends Cmd+←/→.
- **Cmd is for Mac habits,** like line start and end, tabs and `Cmd+/`. It can be a second key for a `]` / `[` jump, never the only one, because it stops working without iTerm's key map (`terminal/iterm/`), which sends keys like Ctrl+A, Ctrl+E or F13.
- **Update the README's key tables** in the same commit as any key change.
- **Check for clashes first.** Read the `<leader>` keys in `init.lua` before suggesting one, because a key that extends an existing one (`<Space>pf` over `<Space>p`) doesn't work reliably.
- **Keep plugins with many keys under their own Space prefix.** Keep actions to two keys after Space. Octo's main keys are `<Space>c…` for comments and `<Space>v…` for the review, and the rest sit under `<Space>z` through `maplocalleader`.
