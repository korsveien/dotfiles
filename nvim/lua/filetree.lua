-- https://github.com/kyazdani42/nvim-tree.lua/blob/master/doc/nvim-tree-lua.txt
require("nvim-tree").setup(
  {
    update_focused_file = {
        enable = true,
    },
    view = {
        side = 'right',
        adaptive_size = true,
        signcolumn = 'no',
        centralize_selection = true,
    },
    git = {
        enable = true,
        ignore = false,
        timeout = 300,
    },
    renderer = {
        full_name = true,
        root_folder_modifier = ':.',
        root_folder_label = false,
        icons = {
            glyphs = {
                git = {
                    ignored = '',
                    staged = '',
                    unstaged = '',
                    untracked = '',
                }
            }
        }
    },
    filesystem_watchers = {
        enable = true
    },
}
)

-- The root of the tree is the root of the project for the current directory,
-- for example the directory of the team in awl-monorepo. See project_root.lua.
-- This replaces sync_root_with_cwd and respect_buf_cwd.
local function project_root()
  return require("project_root").for_dir(vim.fn.getcwd())
end

local api = require("nvim-tree.api")

-- Return true if the pid or one of its child processes is Claude Code.
-- saker.py starts Claude Code with `fish -C claude`, and then tmux shows fish
-- as the command of the pane.
local function runs_claude(pid)
  return vim.system({ "pgrep", "-x", "-P", pid, "claude" }):wait().code == 0
end

-- Return "right" if the tmux pane on the left of nvim runs Claude Code, else
-- "left". Then the tree is not between Claude Code and the code.
local function tree_side()
  local pane = vim.env.TMUX_PANE
  if not pane then
    return "left"
  end
  local out = vim.system({ "tmux", "list-panes", "-t", pane, "-F",
    "#{pane_id} #{pane_left} #{pane_right} #{pane_top} #{pane_bottom} #{pane_pid} #{pane_current_command}" }):wait().stdout or ""
  local panes, own = {}, nil
  for line in out:gmatch("[^\n]+") do
    local id, left, right, top, bottom, pid, command = line:match("^(%S+) (%d+) (%d+) (%d+) (%d+) (%d+) (.*)$")
    if id then
      local p = { id = id, left = tonumber(left), right = tonumber(right), top = tonumber(top),
        bottom = tonumber(bottom), pid = pid, command = command }
      table.insert(panes, p)
      if id == pane then
        own = p
      end
    end
  end
  if not own then
    return "left"
  end
  for _, p in ipairs(panes) do
    -- One column of border is between two panes.
    local on_left = p.right + 2 == own.left and p.top <= own.bottom and p.bottom >= own.top
    if on_left and (p.command == "claude" or runs_claude(p.pid)) then
      return "right"
    end
  end
  return "left"
end

vim.keymap.set("n", "<C-h>", function()
  -- nvim-tree reads View.side when it opens the window. View is internal to
  -- nvim-tree, so an update of nvim-tree can change it.
  require("nvim-tree.view").View.side = tree_side()
  api.tree.toggle({ path = project_root(), find_file = false })
end, { desc = "Toggle the file tree" })

vim.api.nvim_create_autocmd("DirChanged", {
  group = vim.api.nvim_create_augroup("filetree_root", { clear = true }),
  callback = function()
    if api.tree.is_visible() then
      api.tree.change_root(project_root())
    end
  end,
})
