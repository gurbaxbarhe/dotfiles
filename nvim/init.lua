-- Neovim config. Plugin-specific keys live with their plugin; README.md lists every key.
--
--   1. Basics           leader keys and editor options
--   2. Helpers          small functions the plugins share
--   3. Plugins          appearance, file navigation, syntax and LSP, git and diffs, GitHub PRs, AI
--   4. Editor behavior  reload on change, window bar, tmux folder
--   5. Keymaps          files, comments, selection, cursor and lines, terminal
--
-- Bigger pieces sit in lua/: ai.lua (AI completion), octo-bot-comments.lua (review bot
-- comments in Octo) and colors/ (the two color schemes).

-- =============================================================================
-- 1. Basics
-- =============================================================================

-- Leader must be set before plugins load.
vim.g.mapleader = " "
-- Octo's rarely used keys; its main ones are set in the octo.nvim spec.
vim.g.maplocalleader = " z"
-- nvim-tree replaces netrw, and bufferline needs true color at setup.
vim.g.loaded_netrw = 1
vim.g.loaded_netrwPlugin = 1
vim.opt.termguicolors = true

-- Line numbers and scrolling
vim.opt.number = true
vim.opt.relativenumber = true
vim.opt.signcolumn = "yes"
vim.opt.cursorline = true
vim.opt.scrolloff = 8

-- Indentation and search
vim.opt.expandtab = true
vim.opt.shiftwidth = 2
vim.opt.tabstop = 2
vim.opt.smartindent = true
vim.opt.ignorecase = true
vim.opt.smartcase = true

-- System clipboard, mouse, undo history and splits
vim.opt.clipboard = "unnamedplus"
vim.opt.mouse = "a"
vim.opt.undofile = true
vim.opt.splitright = true
vim.opt.splitbelow = true

-- One status line along the bottom for the focused window (section 4 builds it).
vim.o.laststatus = 3
vim.o.cmdheight = 0  -- windows reach the bottom; the command line shows only while in use
vim.o.ruler = false

-- =============================================================================
-- 2. Helpers
-- =============================================================================

local TREE_WIDTH = 32

-- The branch's PR targets (stacked PRs target another branch), else origin/HEAD. Cached per branch.
local pr_targets = {}
local function pr_target()
  local key = vim.fn.system({ "git", "rev-parse", "--show-toplevel" }) .. vim.fn.system({ "git", "branch", "--show-current" })
  if pr_targets[key] == nil then
    local out = vim.fn.system({ "gh", "pr", "view", "--json", "baseRefName", "-q", ".baseRefName" })
    local name = vim.v.shell_error == 0 and vim.trim(out) or ""
    if name ~= "" then
      vim.fn.system({ "git", "rev-parse", "--verify", "-q", "origin/" .. name })
      if vim.v.shell_error ~= 0 then vim.fn.system({ "git", "fetch", "-q", "origin", name }) end
    end
    pr_targets[key] = name ~= "" and vim.v.shell_error == 0 and "origin/" .. name or false
  end
  return pr_targets[key] or "origin/HEAD"
end

local function merge_base()
  local target = pr_target()
  local base = vim.trim(vim.fn.system({ "git", "merge-base", target, "HEAD" }))
  if vim.v.shell_error == 0 then return base end
  vim.notify("No merge base with " .. target, vim.log.levels.WARN)
end

-- Picker preview showing a file's changes in diff colors. No base means uncommitted changes.
local function diff_previewer(base)
  local putils = require("telescope.previewers.utils")
  return require("telescope.previewers").new_buffer_previewer({
    title = "Diff",
    get_buffer_by_name = function(_, entry) return entry.value end,
    define_preview = function(self, entry)
      local path = vim.fn.fnamemodify(entry.path or entry.value, ":.")
      local args = entry.status == "??" and { "--no-index", "--", "/dev/null", path } or { base or "HEAD", "--", path }
      putils.job_maker(vim.list_extend({ "git", "--no-pager", "diff" }, args), self.state.bufnr, {
        value = entry.value,
        bufname = self.state.bufname,
        callback = function(buf)
          if vim.api.nvim_buf_is_valid(buf) then vim.bo[buf].filetype = "diff" end
        end,
      })
    end,
  })
end

-- =============================================================================
-- 3. Plugins (lazy.nvim)
-- =============================================================================

local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not (vim.uv or vim.loop).fs_stat(lazypath) then
  vim.fn.system({ "git", "clone", "--filter=blob:none", "--branch=stable",
    "https://github.com/folke/lazy.nvim.git", lazypath })
end
vim.opt.rtp:prepend(lazypath)

require("lazy").setup({

  -- ---------------------------------------------------------------------------
  -- Appearance
  -- ---------------------------------------------------------------------------

  -- Color scheme. :Theme github / :Theme custom switches.
  {
    "projekt0n/github-nvim-theme",
    priority = 1000,
    config = function()
      -- "github": github.com's code colors on the old backgrounds (lua/colors/github-dotcom).
      -- "custom": the full Cursor-tuned scheme (lua/colors/custom-code-colors).
      local THEME = "github"
      local base = vim.fn.stdpath("config") .. "/lua/colors/"
      local schemes = { github = "github-dotcom", custom = "custom-code-colors" }
      local function apply(name)
        -- Each scheme's queries/ only load while it's selected; open files keep theirs until reopened.
        for _, dir in pairs(schemes) do vim.opt.rtp:remove(base .. dir) end
        vim.opt.rtp:append(base .. schemes[name])
        require("colors." .. schemes[name]).apply()
      end
      apply(THEME)
      vim.api.nvim_create_user_command("Theme", function(o) apply(o.args) end, {
        nargs = 1, complete = function() return { "github", "custom" } end,
      })
    end,
  },

  -- Colored bracket pairs.
  {
    "HiPhish/rainbow-delimiters.nvim",
    config = function()
      -- RainbowGH* are defined only by the custom theme; under stock github brackets stay plain.
      vim.g.rainbow_delimiters = {
        highlight = { "RainbowGH1", "RainbowGH2", "RainbowGH3" },
        -- VS Code does not colorize brackets inside regexes or ${...}.
        blacklist = { "regex" },
        query = { javascript = "rainbow-gh", typescript = "rainbow-gh", tsx = "rainbow-gh" },
      }
    end,
  },

  -- Open files as tabs along the top.
  {
    "akinsho/bufferline.nvim",
    lazy = false,
    dependencies = { "nvim-tree/nvim-web-devicons" },
    opts = {
      options = {
        diagnostics = "nvim_lsp",
        offsets = { { filetype = "NvimTree", text = "Explorer", separator = true } },
      },
      -- Bar behind the tabs and its separators use the editor background instead of near-black.
      highlights = {
        fill = { bg = { attribute = "bg", highlight = "Normal" } },
        offset_separator = { bg = { attribute = "bg", highlight = "Normal" } },
        trunc_marker = { bg = { attribute = "bg", highlight = "Normal" } },
      },
    },
    keys = {
      -- iTerm sends F13 / F14 for Cmd+Shift+, / Cmd+Shift+.
      { "<F13>", "<cmd>BufferLineCyclePrev<cr>", desc = "Previous tab" },
      { "<F14>", "<cmd>BufferLineCycleNext<cr>", desc = "Next tab" },
      { "<leader>w", function()
        -- From the tree (or any non-file window), close the file you were last in.
        local win = vim.api.nvim_get_current_win()
        if not vim.bo.buflisted then win = vim.fn.win_getid(vim.fn.winnr("#")) end
        local buf = win ~= 0 and vim.api.nvim_win_get_buf(win)
        if not buf or not vim.bo[buf].buflisted then return end
        if vim.bo[buf].modified then
          return vim.notify("Unsaved changes, :w first", vim.log.levels.WARN)
        end
        vim.api.nvim_win_call(win, function()
          vim.cmd("bprevious")
          if vim.api.nvim_get_current_buf() == buf then vim.cmd("enew") end
        end)
        vim.cmd("bdelete " .. buf)
      end, desc = "Close tab" },
    },
  },

  -- Pause after Space to see every shortcut that follows it.
  {
    "folke/which-key.nvim",
    event = "VeryLazy",
    opts = {
      spec = {
        { "<leader>d", group = "Git / diff" },
        { "<leader>a", group = "AI / Claude" },
        { "<leader>v", group = "GitHub review (Octo)" },
        { "<leader>z", group = "Octo, less used" },
      },
    },
  },

  -- Scrollbar with marks for changes and diagnostics. v2 drops the gitsigns handler, so stay on v1.
  {
    "petertriho/nvim-scrollbar",
    tag = "v1.0.0",
    dependencies = { "lewis6991/gitsigns.nvim" },
    config = function()
      require("scrollbar").setup({ excluded_filetypes = { "NvimTree", "TelescopePrompt", "prompt", "lazy", "mason" } })
      require("scrollbar.handlers.gitsigns").setup()
    end,
  },

  -- ---------------------------------------------------------------------------
  -- File navigation
  -- ---------------------------------------------------------------------------

  -- Fuzzy finder for files, text, recent files and commands.
  {
    "nvim-telescope/telescope.nvim",
    dependencies = {
      "nvim-lua/plenary.nvim",
      -- Native fzf sorter: same pickers, faster and better-ranked matches.
      { "nvim-telescope/telescope-fzf-native.nvim", build = "make" },
      -- live_grep that accepts rg flags: `foo -g '*.ts'`, `"exact phrase" -t py`
      "nvim-telescope/telescope-live-grep-args.nvim",
    },
    config = function()
      local telescope = require("telescope")
      telescope.setup({
        defaults = {
          file_ignore_patterns = { "%.git/", "node_modules/" },
          -- <C-q> (built in) sends results to the quickfix list; walk them with
          -- :cnext/:cprev or edit all of them with :cdo s/foo/bar/ | update
        },
        pickers = { find_files = { hidden = true } },
      })
      telescope.load_extension("fzf")
      telescope.load_extension("live_grep_args")

      local t = require("telescope.builtin")
      vim.keymap.set("n", "<leader>f", t.current_buffer_fuzzy_find, { desc = "Search this file" })
      vim.keymap.set("n", "<leader>F", t.live_grep, { desc = "Search the project" })
      vim.keymap.set("n", "<leader>G", telescope.extensions.live_grep_args.live_grep_args, { desc = "Grep with rg flags" })
      vim.keymap.set("n", "<leader>*", t.grep_string, { desc = "Grep word under cursor" })
      vim.keymap.set("n", "<leader>h", t.help_tags,  { desc = "Help" })
      vim.keymap.set("n", "<leader>r", t.oldfiles,   { desc = "Recent files" })
      vim.keymap.set("n", "<leader>p", t.find_files, { desc = "Find files" })
      vim.keymap.set("n", "<leader>P", t.commands,   { desc = "Command palette" })
    end,
  },

  -- VS Code-style explorer sidebar. Single click opens a file or toggles a folder.
  {
    "nvim-tree/nvim-tree.lua",
    lazy = false,
    dependencies = { "nvim-tree/nvim-web-devicons" },
    keys = {
      { "<leader>b", "<cmd>NvimTreeToggle<cr>",   desc = "Toggle file tree" },
      -- iTerm sends F15 for Cmd+Shift+E: hop between the tree and the file, never closing the tree.
      { "<F15>", function()
        if vim.bo.filetype ~= "NvimTree" then
          return require("nvim-tree.api").tree.find_file({ open = true, focus = true })
        end
        vim.cmd("wincmd p")
        if vim.bo.filetype == "NvimTree" then vim.cmd("wincmd h") end
      end, desc = "Toggle focus: tree / file" },
    },
    opts = {
      view = { width = TREE_WIDTH, side = "right" },
      -- Label the root from the repo down (scriptrunner-backend/src), not the full path.
      renderer = {
        root_folder_label = function(path)
          local root = vim.fs.root(path, ".git")
          if not root then return vim.fn.fnamemodify(path, ":t") end
          return vim.fn.fnamemodify(root, ":t") .. path:sub(#root + 1)
        end,
      },
      update_focused_file = { enable = true },
      -- Oil opens folders (nvim .); the tree is only the Space b sidebar.
      hijack_netrw = false,
      hijack_directories = { enable = false },
      filters = { custom = { "^.git$" } },
      git = { ignore = false },
      on_attach = function(bufnr)
        local api = require("nvim-tree.api")
        api.config.mappings.default_on_attach(bufnr)
        vim.keymap.set("n", "<LeftRelease>", api.node.open.edit, { buffer = bufnr, desc = "Open" })
      end,
    },
  },

  -- A folder as a buffer you edit: rename, create or delete lines, then :w. Opens on
  -- `nvim .`, and - from any file shows its folder.
  {
    "stevearc/oil.nvim",
    lazy = false,
    dependencies = { "nvim-tree/nvim-web-devicons" },
    opts = {
      view_options = { show_hidden = true },
      -- oil-git-status draws in the sign column.
      win_options = { signcolumn = "yes:2" },
    },
    keys = { { "-", "<cmd>Oil<cr>", desc = "Open this file's folder" } },
  },

  -- Git status markers next to each file in oil.
  {
    "refractalize/oil-git-status.nvim",
    lazy = false,
    dependencies = { "stevearc/oil.nvim" },
    config = true,
  },

  -- ---------------------------------------------------------------------------
  -- Syntax and LSP
  -- ---------------------------------------------------------------------------

  -- Treesitter: real syntax parsing; without it most tokens stay uncolored.
  {
    "nvim-treesitter/nvim-treesitter",
    branch = "main",
    build = ":TSUpdate",
    config = function()
      require("nvim-treesitter").setup()
      vim.api.nvim_create_autocmd("FileType", {
        callback = function(args)
          pcall(vim.treesitter.start, args.buf)
        end,
      })
    end,
  },

  -- Language servers: errors, go to definition, rename, code actions.
  {
    "neovim/nvim-lspconfig",
    config = function()
      -- Fall back to the global typescript when a repo has no local one.
      vim.lsp.config("ts_ls", {
        init_options = {
          hostInfo = "neovim",
          tsserver = { path = vim.fn.expand("~/.nvm/versions/node/v22.22.3/lib/node_modules/typescript/lib/tsserver.js") },
        },
      })
      -- Attach in any git repo, not only ones with a postgres-language-server.jsonc.
      vim.lsp.config("postgres_lsp", { root_markers = { ".git" }, workspace_required = false })
      vim.lsp.enable({ "ts_ls", "eslint", "pyright", "ruff", "postgres_lsp" })
      -- Hints stay off the line end: ts_ls repeats eslint's unused-var warning as one, and still fades the name.
      vim.diagnostic.config({ virtual_text = { severity = { min = vim.diagnostic.severity.INFO } } })
      vim.api.nvim_create_autocmd("LspAttach", {
        callback = function(ev)
          -- Octo review diffs are virtual files, so a server would only report false errors on them.
          if vim.api.nvim_buf_get_name(ev.buf):match("^octo://") then
            vim.schedule(function() vim.lsp.buf_detach_client(ev.buf, ev.data.client_id) end)
            return
          end
          local o = function(d) return { buffer = ev.buf, desc = d } end
          local tb = require("telescope.builtin")
          vim.keymap.set("n", "gd", vim.lsp.buf.definition,      o("Go to definition"))
          vim.keymap.set("n", "gD", vim.lsp.buf.type_definition, o("Go to type definition"))
          vim.keymap.set("n", "gr", tb.lsp_references,           o("Find references"))
          vim.keymap.set("n", "gI", tb.lsp_implementations,      o("Go to implementation"))
          vim.keymap.set("n", "K",  vim.lsp.buf.hover,           o("Hover docs"))
          vim.keymap.set("n", "<leader>O", tb.lsp_document_symbols, o("Document symbols"))
          vim.keymap.set("n", "<leader>rn", vim.lsp.buf.rename,  o("Rename symbol"))
          vim.keymap.set("n", "<leader>ca", vim.lsp.buf.code_action, o("Code action"))
          vim.keymap.set("n", "<F12>",   vim.lsp.buf.definition,  o("Go to definition"))
          vim.keymap.set("n", "<S-F12>", tb.lsp_references,       o("Find references"))
          vim.keymap.set("n", "<F2>",    vim.lsp.buf.rename,      o("Rename symbol"))
          vim.keymap.set("n", "<leader>.", vim.lsp.buf.code_action, o("Code action"))
        end,
      })
    end,
  },

  -- ---------------------------------------------------------------------------
  -- Git and diffs
  -- ---------------------------------------------------------------------------

  -- Change markers in the sign column, hunk preview/stage/blame, inline diffs.
  {
    "lewis6991/gitsigns.nvim",
    config = function()
      local gs = require("gitsigns")
      gs.setup()
      -- Backgrounds only, so code keeps its syntax colors. Same colors as diffs.nvim's review view.
      local function tint_diffs()
        for group, bg in pairs({
          GitSignsAddLn = "#1e3322", GitSignsChangeLn = "#1e3322", GitSignsDeleteVirtLn = "#312022",
          GitSignsAddInline = "#1a3a1a", GitSignsChangeInline = "#1a3a1a", GitSignsDeleteInline = "#3a1a1a",
        }) do
          vim.api.nvim_set_hl(0, group, { bg = bg })
        end
      end
      tint_diffs()
      vim.api.nvim_create_autocmd("ColorScheme", { callback = tint_diffs })
      vim.keymap.set("n", "]h", function() gs.nav_hunk("next") end, { desc = "Next git hunk" })
      vim.keymap.set("n", "[h", function() gs.nav_hunk("prev") end, { desc = "Prev git hunk" })
      vim.keymap.set("n", "<leader>df", function() gs.nav_hunk("first") end, { desc = "First git hunk" })
      vim.keymap.set("n", "<leader>dp", gs.preview_hunk, { desc = "Preview hunk" })
      vim.keymap.set("n", "<leader>ds", gs.stage_hunk,   { desc = "Stage hunk" })
      vim.keymap.set("n", "<leader>dx", gs.reset_hunk,   { desc = "Reset hunk" })
      vim.keymap.set("n", "<leader>db", gs.blame_line,   { desc = "Blame line" })
      -- Inline diffs in the file itself, deleted lines in red. No base means uncommitted
      -- changes; a base shows everything since the branch left the default branch.
      local inline = false
      local function set_inline(on, base)
        inline = on
        if base then gs.change_base(base, true) else gs.reset_base(true) end
        gs.toggle_linehl(on)
        gs.toggle_word_diff(on)
        gs.toggle_deleted(on)
      end
      vim.keymap.set("n", "<leader>du", function()
        if inline then return set_inline(false) end
        local base = merge_base()
        if base then set_inline(true, base) end
      end, { desc = "Toggle inline PR diff" })
      vim.keymap.set("n", "<leader>dm", function()
        local base = merge_base()
        if not base then return end
        set_inline(true, base)
        require("telescope.builtin").git_files({ prompt_title = "Changed on branch",
          git_command = { "git", "diff", "--name-only", "--relative", base },
          previewer = diff_previewer(base) })
      end, { desc = "PR changes, inline" })
      vim.keymap.set("n", "<leader>dd", function()
        if vim.fn.system({ "git", "status", "--porcelain" }) == "" then
          return vim.notify("No uncommitted changes")
        end
        set_inline(true)
        require("telescope.builtin").git_status({ prompt_title = "Uncommitted changes", previewer = diff_previewer() })
      end, { desc = "Uncommitted changes, inline" })
      vim.keymap.set("n", "<leader>dq", function()
        set_inline(false)
        pcall(vim.cmd, "DiffviewClose")
      end, { desc = "Close diff" })
    end,
  },

  -- Merge conflicts: co / ct / cb / c0 keep ours / theirs / both / none, ]x [x jump.
  { "akinsho/git-conflict.nvim", version = "*", config = true },

  -- File history only; diffs are inline through gitsigns.
  {
    "sindrets/diffview.nvim",
    cmd = { "DiffviewOpen", "DiffviewFileHistory" },
    dependencies = { "nvim-tree/nvim-web-devicons" },
    keys = {
      { "<leader>dh", "<cmd>DiffviewFileHistory %<cr>", desc = "File history" },
    },
  },

  -- Code colors inside diff buffers, like Octo's full PR diff (<leader>vp), and :Diff review.
  {
    "barrettruth/diffs.nvim",
    init = function()
      vim.g.diffs = { extra_filetypes = { "diff" } }
    end,
    config = function()
      -- :Diff review splits the current window, so run it from a file window and let it take that window's place.
      local came_from = {}
      local function open_review(args)
        local function is_host(win)
          return vim.api.nvim_win_get_config(win).relative == ""
            and vim.bo[vim.api.nvim_win_get_buf(win)].filetype ~= "NvimTree"
        end
        local host = vim.api.nvim_get_current_win()
        if not is_host(host) then
          host = vim.tbl_filter(is_host, vim.api.nvim_tabpage_list_wins(0))[1]
          if host then
            vim.api.nvim_set_current_win(host)
          else
            local tree = vim.api.nvim_get_current_win()
            local width = vim.api.nvim_win_get_width(tree)
            vim.cmd("topleft vnew")
            host = vim.api.nvim_get_current_win()
            vim.api.nvim_win_set_width(tree, math.min(width, TREE_WIDTH))
          end
        end
        -- Remember the file or folder for q. Oil drops hidden folder buffers, so keep the path.
        local from = vim.api.nvim_win_get_buf(host)
        if not vim.api.nvim_buf_get_name(from):match("^diffs://") then
          came_from = { buf = from, dir = vim.bo[from].filetype == "oil" and require("oil").get_current_dir(from) or nil }
        end
        local count = #vim.api.nvim_tabpage_list_wins(0)
        vim.cmd("Diff review " .. args)
        if #vim.api.nvim_tabpage_list_wins(0) > count then vim.api.nvim_win_close(host, false) end
      end
      -- Against the PR's base, like <leader>dm, so a stacked PR shows only its own files.
      local review_title
      local function review(args)
        local base = merge_base()
        if not base then return end
        local target = pr_target()
        if target == "origin/HEAD" then
          target = vim.trim(vim.fn.system({ "git", "symbolic-ref", "--short", "refs/remotes/origin/HEAD" }))
        end
        review_title = { (target:gsub("^origin/", "")), vim.trim(vim.fn.system({ "git", "branch", "--show-current" })) }
        open_review(args .. base)
      end
      vim.keymap.set("n", "<leader>dr", function() review("++nountracked ") end, { desc = "Review all changes" })
      vim.keymap.set("n", "<leader>dR", function() review("") end, { desc = "Review all changes + untracked" })

      -- Pick commits on this branch and review them in the same one-page view. Tab picks several,
      -- reviewed as one range from the oldest to the newest. Its own picker, so no reset or checkout keys.
      vim.keymap.set("n", "<leader>dc", function()
        local base = merge_base()
        if not base then return end
        local opts = {}
        local actions, state = require("telescope.actions"), require("telescope.actions.state")
        local previewers = require("telescope.previewers")
        require("telescope.pickers").new(opts, {
          prompt_title = "Commits on branch",
          finder = require("telescope.finders").new_oneshot_job(
            { "git", "log", "--pretty=oneline", "--abbrev-commit", base .. "..HEAD" },
            { entry_maker = require("telescope.make_entry").gen_from_git_commits(opts) }),
          sorter = require("telescope.config").values.generic_sorter(opts),
          -- Against the first parent, like the review, so merge commits preview too.
          previewer = previewers.new_buffer_previewer({
            title = "Commit",
            get_buffer_by_name = function(_, entry) return entry.value end,
            define_preview = function(self, entry)
              require("telescope.previewers.utils").job_maker({ "git", "--no-pager", "show", "-m", "--first-parent",
                "--stat", "--patch", "--format=%s%n%an, %ar%n", entry.value }, self.state.bufnr, {
                value = entry.value,
                bufname = self.state.bufname,
                callback = function(buf) if vim.api.nvim_buf_is_valid(buf) then vim.bo[buf].filetype = "diff" end end,
              })
            end,
          }),
          attach_mappings = function(bufnr)
            actions.select_default:replace(function()
              local picker = state.get_current_picker(bufnr)
              local picked = picker:get_multi_selection()
              if #picked == 0 then picked = { state.get_selected_entry() } end
              actions.close(bufnr)
              table.sort(picked, function(a, b) return a.index < b.index end)
              local newest, oldest = picked[1], picked[#picked]
              local more = #picked > 1 and (" (+" .. (#picked - 1) .. " more)") or ""
              review_title = { oldest.value .. "~1", newest.value .. " " .. newest.msg .. more }
              open_review(oldest.value .. "~1.." .. newest.value)
            end)
            return true
          end,
        }):find()
      end, { desc = "Review picked commits" })

      -- Cycle with wraparound, like the tab keys. Quiet because cmdheight is 0.
      local function cycle(step, wrap)
        return function()
          if not pcall(vim.cmd, "silent " .. step) then pcall(vim.cmd, "silent " .. wrap) end
        end
      end
      -- iTerm sends F16 / F17 for Cmd+Down / Cmd+Up, which nvim can read as S-F4 / S-F5 depending on
      -- the terminal type. Cmd+Left / Cmd+Right stay line start / end.
      vim.api.nvim_create_autocmd("BufWinEnter", {
        pattern = "diffs://*",
        callback = function(ev)
          local function map(lhs, fn, desc) vim.keymap.set("n", lhs, fn, { buffer = ev.buf, desc = desc }) end
          -- The rails already show the file's old and new line numbers, like GitHub's two columns.
          vim.opt_local.number, vim.opt_local.relativenumber = false, false
          -- File jumps put the file's header at the top of the window, like scrolling to it on GitHub.
          vim.opt_local.scrolloff = 0
          -- gg also shows the title line above the first file in commit reviews.
          map("gg", function() vim.cmd("normal! gg") vim.fn.winrestview({ topfill = 2 }) end, "Top of review")
          local function to_file(step, wrap)
            local jump = cycle(step, wrap)
            return function() jump() vim.cmd("normal! zt") end
          end
          local function alias(lhs, rhs, desc)
            vim.keymap.set("n", lhs, rhs, { buffer = ev.buf, remap = true, desc = desc })
          end
          for _, lhs in ipairs({ "<F16>", "<S-F4>" }) do alias(lhs, "]q", "Next file") end
          for _, lhs in ipairs({ "<F17>", "<S-F5>" }) do alias(lhs, "[q", "Previous file") end
          -- Side by side (gs), diffs.nvim maps ]q itself and calls changes ]c.
          if vim.api.nvim_buf_get_name(ev.buf):match("^diffs://split") then
            alias("]h", "]c", "Next change")
            alias("[h", "[c", "Previous change")
          end
          -- The review is built from commits, which diffs.nvim won't open. The branch is checked out,
          -- so open the file on disk at the new-side line instead (or the nearest one, on a removed line).
          if vim.api.nvim_buf_get_name(ev.buf):match("^diffs://review") then
            map("]q", to_file("cafter", "cfirst"), "Next file")
            map("[q", to_file("cbefore", "clast"), "Previous file")
            map("]h", cycle("lafter", "lfirst"), "Next change")
            map("[h", cycle("lbefore", "llast"), "Previous change")
            -- The review takes over a window, so q puts the previous file or folder back there instead of
            -- closing the window (which fails when it's the only one).
            map("q", function()
              if came_from.dir then
                require("oil").open(came_from.dir)
              elseif came_from.buf and vim.api.nvim_buf_is_valid(came_from.buf) then
                vim.api.nvim_win_set_buf(0, came_from.buf)
              else
                vim.cmd("enew")
              end
              pcall(vim.api.nvim_buf_delete, ev.buf, { force = true })
            end, "Close review")
            map("<CR>", function()
              local lines = vim.api.nvim_buf_get_lines(ev.buf, 0, -1, false)
              local row = vim.api.nvim_win_get_cursor(0)[1]
              local function new_lnum(i) return tonumber((lines[i] or ""):match("(%d+) │")) end
              local function file_at(i) return (lines[i] or ""):match("│ diff %-%-git a/.- b/(.*)$") end
              local path, start
              for i = row, 1, -1 do
                path = file_at(i)
                if path then start = i break end
              end
              if not path then return end
              local lnum
              for i = row, #lines do
                if i > row and file_at(i) then break end
                lnum = new_lnum(i)
                if lnum then break end
              end
              for i = row, start, -1 do
                if lnum then break end
                lnum = new_lnum(i)
              end
              local root = vim.b[ev.buf].diffs_repo_root or vim.fn.getcwd()
              vim.cmd.edit(vim.fn.fnameescape(vim.fs.joinpath(root, path)))
              pcall(vim.api.nvim_win_set_cursor, 0, { lnum or 1, 0 })
            end, "Open this line in the file")
          end
        end,
      })

      -- File headers like GitHub's: a bar with the icon, path, status and +/- counts in place of
      -- "diff --git", with the index/---/+++ lines hidden.
      local function header_colors()
        vim.api.nvim_set_hl(0, "ReviewFile", { fg = "#e6edf3", bg = "#2f363d", bold = true })
        vim.api.nvim_set_hl(0, "ReviewFileMuted", { fg = "#8b949e", bg = "#2f363d" })
        vim.api.nvim_set_hl(0, "ReviewFileAdd", { fg = "#3fb950", bg = "#2f363d", bold = true })
        vim.api.nvim_set_hl(0, "ReviewFileDel", { fg = "#f85149", bg = "#2f363d", bold = true })
        -- Branch names as GitHub's blue pills.
        vim.api.nvim_set_hl(0, "ReviewBranch", { fg = "#4493f8", bg = "#172a45" })
        vim.api.nvim_set_hl(0, "ReviewArrow", { fg = "#4493f8" })
        vim.api.nvim_set_hl(0, "ReviewBranchIcon", { fg = "#4493f8" })
      end
      header_colors()
      vim.api.nvim_create_autocmd("ColorScheme", { callback = header_colors })

      local ns = vim.api.nvim_create_namespace("review_headers")
      local function decorate(buf)
        vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
        local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
        local files, file = {}, nil
        for i, line in ipairs(lines) do
          local text = line:match("│ (.*)$") or line
          -- The first line names the base by commit; show base ← branch like GitHub instead.
          if i == 1 and review_title then
            local chunks = { { "\u{131b1}  ", "ReviewBranchIcon" }, { " " .. review_title[1] .. " ", "ReviewBranch" },
              { " ← ", "ReviewArrow" }, { " " .. review_title[2] .. " ", "ReviewBranch" } }
            if text:match("^# Branch:") then
              local width = 0
              for _, chunk in ipairs(chunks) do width = width + vim.fn.strdisplaywidth(chunk[1]) end
              chunks[#chunks + 1] = { string.rep(" ", math.max(vim.fn.strdisplaywidth(line) - width, 0)), "Normal" }
              vim.api.nvim_buf_set_extmark(buf, ns, 0, 0, { virt_text = chunks, virt_text_pos = "overlay" })
            else
              -- Commit reviews have no title line, so add one above the first file and scroll it into view.
              vim.api.nvim_buf_set_extmark(buf, ns, 0, 0, { virt_lines = { chunks, {} }, virt_lines_above = true })
              for _, win in ipairs(vim.fn.win_findbuf(buf)) do
                vim.api.nvim_win_call(win, function()
                  if vim.fn.line("w0") == 1 then vim.fn.winrestview({ topfill = 2 }) end
                end)
              end
            end
          end
          local a, b = text:match("^diff %-%-git a/(.-) b/(.*)$")
          if a then
            file = { row = i - 1, old = a, new = b, add = 0, del = 0, meta = {}, in_hunk = false }
            files[#files + 1] = file
          elseif file and not file.in_hunk then
            if text:match("^@@") then
              file.in_hunk = true
            elseif not text:match("^Binary") then
              file.meta[#file.meta + 1] = i - 1
              if text:match("^new file") then file.status = "added" end
              if text:match("^deleted file") then file.status = "deleted" end
              if text:match("^rename from") then file.status = "renamed" end
            end
          elseif file then
            local c = text:sub(1, 1)
            if c == "+" then file.add = file.add + 1 elseif c == "-" then file.del = file.del + 1 end
          end
        end
        local devicons = package.loaded["nvim-web-devicons"] or pcall(require, "nvim-web-devicons") and require("nvim-web-devicons")
        for n, f in ipairs(files) do
          local path = f.status == "renamed" and (f.old .. " → " .. f.new) or f.new
          local icon = devicons and devicons.get_icon(vim.fn.fnamemodify(f.new, ":t"), nil, { default = true }) or ""
          local chunks = { { "  " .. icon .. " " .. path, "ReviewFile" } }
          if f.status then chunks[#chunks + 1] = { "  " .. f.status, "ReviewFileMuted" } end
          chunks[#chunks + 1] = { "  +" .. f.add, "ReviewFileAdd" }
          chunks[#chunks + 1] = { " -" .. f.del, "ReviewFileDel" }
          local width = 0
          for _, chunk in ipairs(chunks) do width = width + vim.fn.strdisplaywidth(chunk[1]) end
          local pad = vim.fn.strdisplaywidth(lines[f.row + 1]) - width
          if pad > 0 then chunks[#chunks + 1] = { string.rep(" ", pad), "ReviewFile" } end
          vim.api.nvim_buf_set_extmark(buf, ns, f.row, 0, {
            virt_text = chunks, virt_text_pos = "overlay", line_hl_group = "ReviewFile",
            virt_lines_above = n > 1, virt_lines = n > 1 and { { { "", "Normal" } } } or nil,
          })
          for _, row in ipairs(f.meta) do vim.api.nvim_buf_set_extmark(buf, ns, row, 0, { conceal_lines = "" }) end
        end
      end
      vim.api.nvim_create_autocmd({ "BufWinEnter", "TextChanged" }, {
        pattern = "diffs://review*",
        callback = function(ev)
          vim.opt_local.conceallevel, vim.opt_local.concealcursor = 2, "nc"
          vim.schedule(function()
            if vim.api.nvim_buf_is_valid(ev.buf) then decorate(ev.buf) end
          end)
        end,
      })
    end,
  },

  -- ---------------------------------------------------------------------------
  -- GitHub PRs
  -- ---------------------------------------------------------------------------

  -- PRs and issues inside nvim via gh: list, review, comment, approve.
  {
    "pwntester/octo.nvim",
    cmd = "Octo",
    dependencies = { "nvim-lua/plenary.nvim", "nvim-telescope/telescope.nvim" },
    config = function()
      local function keys(map)
        return vim.tbl_map(function(lhs) return { lhs = lhs } end, map)
      end
      local comments = { add_comment = "<leader>ca", add_reply = "<leader>cr", delete_comment = "<leader>cd" }
      local threads = { resolve_thread = "<leader>ct", unresolve_thread = "<leader>cT" }
      local files = { focus_files = "<leader>ve", toggle_files = "<leader>vb", toggle_viewed = "<leader>vm" }
      local submit = { submit_review = "<leader>vs", discard_review = "<leader>vd" }
      require("octo").setup({
        -- Merging only through :Octo pr merge. A blank lhs skips the key; the picker needs one it can map.
        picker_config = { mappings = { merge_pr = { lhs = "<Plug>(octo-picker-merge-disabled)" } } },
        mappings = {
          issue = keys(comments),
          discussion = keys(comments),
          pull_request = keys(vim.tbl_extend("error", comments, threads, {
            review_start = "<leader>vs", review_resume = "<leader>vr",
            list_changed_files = "<leader>vf", show_pr_diff = "<leader>vp",
            merge_pr = "", squash_and_merge_pr = "", rebase_and_merge_pr = "", merge_pr_stack = "",
            merge_pr_queue = "", squash_and_merge_queue = "", rebase_and_merge_queue = "",
            -- Its menu can squash and merge, and approve_pr approves with no submit window.
            pr_options = "", approve_pr = "",
          })),
          review_thread = keys(vim.tbl_extend("error", comments, threads, { add_suggestion = "<leader>cs" })),
          review_diff = keys(vim.tbl_extend("error", files, submit, {
            add_review_comment = "<leader>ca", add_review_suggestion = "<leader>cs",
          })),
          file_panel = keys(vim.tbl_extend("error", files, submit)),
          submit_win = keys({ approve_review = "<leader>va" }),
        },
      })
      require("octo-bot-comments").setup()
      -- Octo's changed-files preview has no file header, so diffs.nvim can't tell the language.
      require("octo.pickers.telescope.previewers").changed_files = {
        new = function()
          return require("telescope.previewers").new_buffer_previewer({
            title = "Diff",
            keep_last_buf = true, -- Enter opens this buffer
            get_buffer_by_name = function(_, entry) return entry.change.filename end,
            define_preview = function(self, entry)
              local file, patch = entry.change.filename, entry.change.patch
              if not patch then return end
              local lines = vim.split(("diff --git a/%s b/%s\n%s"):format(file, file, patch), "\n")
              vim.api.nvim_buf_set_lines(self.state.bufnr, 0, -1, false, lines)
              vim.bo[self.state.bufnr].filetype = "diff"
            end,
          })
        end,
      }
    end,
    keys = {
      { "<leader>o", "<cmd>Octo pr list<cr>", desc = "GitHub PRs" },
    },
  },

  -- ---------------------------------------------------------------------------
  -- AI
  -- ---------------------------------------------------------------------------

  -- Ghost-text completion. Both load on demand; lua/ai.lua picks which one
  -- runs (<leader>ai on/off, <leader>ap switch provider).
  {
    "zbirenbaum/copilot.lua",
    lazy = true,
    opts = {
      panel = { enabled = false },
      -- <Tab> is owned by lua/ai.lua so the two providers don't fight over it.
      suggestion = { auto_trigger = true, keymap = { accept = false } },
    },
  },
  {
    "Exafunction/windsurf.nvim",
    lazy = true,
    dependencies = { "nvim-lua/plenary.nvim" },
    config = function()
      require("codeium").setup({
        enable_cmp_source = false,
        enable_chat = false,
        virtual_text = { enabled = true, map_keys = false },
      })
    end,
  },

  -- Lets the Claude Code session in the next tmux pane see this nvim: run /ide
  -- in Claude to connect. Its edits open here as diffs to accept/deny.
  {
    "coder/claudecode.nvim",
    lazy = false,
    opts = { terminal = { provider = "none" } },
    keys = {
      { "<leader>as", "<cmd>ClaudeCodeSend<cr>",       mode = "v", desc = "Send selection to Claude" },
      { "<leader>ab", "<cmd>ClaudeCodeAdd %<cr>",      desc = "Add buffer to Claude" },
      { "<leader>aa", "<cmd>ClaudeCodeDiffAccept<cr>", desc = "Accept Claude diff" },
      { "<leader>ad", "<cmd>ClaudeCodeDiffDeny<cr>",   desc = "Deny Claude diff" },
    },
  },
})

require("ai").setup()

-- =============================================================================
-- 4. Editor behavior
-- =============================================================================

-- Claude edits files under open buffers; reload them instead of clobbering on :w.
vim.api.nvim_create_autocmd({ "FocusGained", "BufEnter", "CursorHold", "TermClose", "TermLeave" }, {
  command = "if mode() != 'c' | checktime | endif",
})
vim.api.nvim_create_autocmd("FileChangedShellPost", {
  callback = function()
    vim.notify("File changed on disk — buffer reloaded", vim.log.levels.WARN)
  end,
})

-- Status line: mode, branch and repo/path on the left; AI provider, line and column on the right.
local MODES = {
  n = { "NORMAL", "#79c0ff" }, i = { "INSERT", "#7ee787" }, R = { "REPLACE", "#ff7b72" },
  v = { "VISUAL", "#d2a8ff" }, V = { "V-LINE", "#d2a8ff" }, ["\22"] = { "V-BLOCK", "#d2a8ff" },
  s = { "SELECT", "#d2a8ff" }, S = { "S-LINE", "#d2a8ff" }, ["\19"] = { "S-BLOCK", "#d2a8ff" },
  c = { "COMMAND", "#ffa657" }, t = { "TERMINAL", "#7ee787" },
}
local SL_BG, BRANCH_BG = "#1f2428", "#2f363d"
local function statusline_colors()
  vim.api.nvim_set_hl(0, "StatusLine", { fg = "#f0f6fc", bg = SL_BG })
  vim.api.nvim_set_hl(0, "StatusLineNC", { fg = "#959da5", bg = SL_BG })
  vim.api.nvim_set_hl(0, "SLBranch", { fg = "#f0f6fc", bg = BRANCH_BG })
  vim.api.nvim_set_hl(0, "SLBranchEnd", { fg = BRANCH_BG, bg = SL_BG })
  vim.api.nvim_set_hl(0, "SLMuted", { fg = "#959da5", bg = SL_BG })
  for key, m in pairs(MODES) do
    local name = "SLMode" .. key:byte()
    vim.api.nvim_set_hl(0, name, { fg = "#1f2428", bg = m[2], bold = true })
    -- Arrow out of the mode block, into the branch block or straight into the bar.
    vim.api.nvim_set_hl(0, name .. "B", { fg = m[2], bg = BRANCH_BG })
    vim.api.nvim_set_hl(0, name .. "E", { fg = m[2], bg = SL_BG })
  end
end
statusline_colors()
vim.api.nvim_create_autocmd("ColorScheme", { callback = statusline_colors })

-- The current line number takes the mode's color too.
local function line_nr_color()
  local mode = MODES[vim.api.nvim_get_mode().mode:sub(1, 1)] or MODES.n
  local hl = vim.api.nvim_get_hl(0, { name = "CursorLineNr", link = false })
  hl.fg, hl.bold = mode[2], true
  vim.api.nvim_set_hl(0, "CursorLineNr", hl)
end
line_nr_color()
vim.api.nvim_create_autocmd({ "ModeChanged", "ColorScheme" }, { callback = line_nr_color })

-- gitsigns knows the branch for files; folders (oil) ask git once, again on refocus.
local branches = {}
vim.api.nvim_create_autocmd("FocusGained", { callback = function() branches = {} end })
local function branch(dir)
  if vim.b.gitsigns_head then return vim.b.gitsigns_head end
  if branches[dir] == nil then
    local out = vim.fn.systemlist({ "git", "-C", dir, "branch", "--show-current" })
    branches[dir] = vim.v.shell_error == 0 and out[1] or ""
  end
  return branches[dir]
end

-- repo/path/to/file, or for a file outside a repo its folder/file.
local function location()
  local path, is_dir
  if vim.bo.filetype == "NvimTree" then return "Explorer", vim.fn.getcwd() end
  if vim.bo.filetype == "oil" then
    path, is_dir = require("oil").get_current_dir(), true
  elseif vim.bo.buftype == "" and vim.api.nvim_buf_get_name(0) ~= "" then
    path = vim.api.nvim_buf_get_name(0)
  end
  if not path then return vim.fn.expand("%:t"), vim.fn.getcwd() end
  path = path:gsub("/$", "")
  local dir = is_dir and path or vim.fs.dirname(path)
  local root = vim.fs.root(dir, ".git")
  local base = vim.fs.dirname(root or (is_dir and path or dir))
  return path:sub(#base + 2) .. (is_dir and "/" or ""), dir
end

function _G.statusline()
  local mode = vim.api.nvim_get_mode().mode:sub(1, 1)
  local m = MODES[mode] or { mode:upper(), "#79c0ff" }
  local hl = "SLMode" .. mode:byte()
  if not MODES[mode] then hl = "SLMode" .. ("n"):byte() end
  local where, dir = location()
  local head = dir and branch(dir) or ""
  local left = ("%%#%s# %s "):format(hl, m[1])
  if head ~= "" then
    left = left .. ("%%#%sB#%%#SLBranch#  %s %%#SLBranchEnd#"):format(hl, head:gsub("%%", "%%%%"))
  else
    left = left .. ("%%#%sE#"):format(hl)
  end
  local modified = vim.bo.modified and " ●" or ""
  return left .. "%#StatusLine# " .. where:gsub("%%", "%%%%") .. modified
    .. "%=%#SLMuted#" .. require("ai").status() .. "  Ln %l, Col %c "
end
vim.o.statusline = "%{%v:lua.statusline()%}"

-- Tell tmux which folder this pane is "in" (the current file's), so tmux
-- splits from an nvim pane open there instead of where nvim was launched.
if vim.env.TMUX then
  vim.api.nvim_create_autocmd({ "BufEnter", "DirChanged" }, {
    callback = function()
      local dir = vim.fn.expand("%:p:h")
      if vim.bo.buftype ~= "" or vim.fn.isdirectory(dir) == 0 then dir = vim.fn.getcwd() end
      vim.system({ "tmux", "set-option", "-p", "-t", vim.env.TMUX_PANE, "@nvim_dir", dir })
    end,
  })
  vim.api.nvim_create_autocmd("VimLeavePre", {
    callback = function()
      vim.system({ "tmux", "set-option", "-p", "-u", "-t", vim.env.TMUX_PANE, "@nvim_dir" }):wait()
    end,
  })
end

-- =============================================================================
-- 5. Keymaps (the ones not tied to a plugin)
-- =============================================================================

-- Files: Cursor shortcuts as Space + the same key (Cmd+S -> Space s).
vim.keymap.set("n", "<leader>s", "<cmd>w<cr>", { desc = "Save" })
vim.keymap.set("n", "<leader>n", function()
  local dir = vim.bo.buflisted and vim.fn.expand("%:.:h") or ""
  dir = (dir == "" or dir == ".") and "" or dir .. "/"
  vim.ui.input({ prompt = "New file: ", default = dir, completion = "file" }, function(path)
    if not path or path == "" or path:sub(-1) == "/" then return end
    vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
    vim.cmd.edit(vim.fn.fnameescape(path))
  end)
end, { desc = "New file" })

-- Comments: Space / and Cmd+/, which iTerm sends as S-F6 (F18 under some terminal types).
vim.keymap.set("n", "<leader>/", "gcc", { remap = true, desc = "Toggle comment" })
vim.keymap.set("x", "<leader>/", "gc", { remap = true, desc = "Toggle comment" })
for _, lhs in ipairs({ "<S-F6>", "<F18>" }) do
  vim.keymap.set("n", lhs, "gcc", { remap = true, desc = "Toggle comment" })
  vim.keymap.set("x", lhs, "gc", { remap = true, desc = "Toggle comment" })
  -- Works while typing, keeping the cursor on the same text, shifted by the comment marker.
  vim.keymap.set("i", lhs, function()
    local row, col = unpack(vim.api.nvim_win_get_cursor(0))
    local before = #vim.api.nvim_get_current_line()
    vim.cmd.normal("gcc")
    local shift = #vim.api.nvim_get_current_line() - before
    vim.api.nvim_win_set_cursor(0, { row, math.max(col + shift, 0) })
  end, { desc = "Toggle comment" })
end

-- Selection, Mac style: Shift+arrows by character, Option+Shift+Left/Right by word.
-- iTerm keeps Cmd+C, so selections copy as they grow (mouse ones on release).
vim.opt.keymodel = "stopsel"
vim.keymap.set("x", "<LeftRelease>", "<LeftRelease>ygv")
vim.keymap.set("x", "<2-LeftRelease>", "<2-LeftRelease>ygv")
-- { first press (one char, like a Mac), each press after }; `^ is where insert left the cursor.
for key, m in pairs({ ["<S-Left>"] = { "hv", "h" }, ["<S-Right>"] = { "v", "l" },
                      ["<S-Up>"] = { "vk", "k" }, ["<S-Down>"] = { "vj", "j" },
                      ["<M-S-Left>"] = { "vb", "b" }, ["<M-S-Right>"] = { "ve", "e" } }) do
  vim.keymap.set("n", key, m[1] .. "ygv")
  vim.keymap.set("i", key, "<Esc>`^" .. m[1] .. "ygv")
  vim.keymap.set("x", key, m[2] .. "ygv")
end

-- Cursor: Mac line/word jumps. iTerm sends Ctrl+A / Ctrl+E for Cmd+Left / Cmd+Right.
for _, k in ipairs({ { "<C-a>", "^", "<C-o>^" }, { "<C-e>", "$", "<End>" },
                     { "<M-Left>", "b", "<C-o>b" }, { "<M-Right>", "e", "<C-o>e<Right>" } }) do
  vim.keymap.set({ "n", "x" }, k[1], k[2])
  vim.keymap.set("i", k[1], k[3])
end

-- Lines: Option+Up/Down moves the line or selection.
vim.keymap.set("n", "<M-Up>", "<cmd>m .-2<cr>==", { desc = "Move line up" })
vim.keymap.set("n", "<M-Down>", "<cmd>m .+1<cr>==", { desc = "Move line down" })
vim.keymap.set("i", "<M-Up>", "<Esc><cmd>m .-2<cr>==gi", { desc = "Move line up" })
vim.keymap.set("i", "<M-Down>", "<Esc><cmd>m .+1<cr>==gi", { desc = "Move line down" })
vim.keymap.set("x", "<M-Up>", ":m '<-2<cr>gv=gv", { desc = "Move selection up" })
vim.keymap.set("x", "<M-Down>", ":m '>+1<cr>gv=gv", { desc = "Move selection down" })

-- Terminal: Esc twice leaves terminal mode.
vim.keymap.set("t", "<Esc><Esc>", "<C-\\><C-n>")
