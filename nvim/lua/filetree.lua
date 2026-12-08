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

vim.keymap.set("n", "<C-h>", function()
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
