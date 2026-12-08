local actions = require("telescope.actions")
require 'telescope'.setup({
  defaults = {
    prompt_prefix = "  ",
    selection_caret = "  ",
    entry_prefix = "  ",
    initial_mode = "insert",
    mappings = {
      i = {
        ["<C-j>"] = actions.move_selection_next,
        ["<C-k>"] = actions.move_selection_previous,
      },
      n = {
        ["<esc>"] = actions.close,
      },
    },
    sorting_strategy = "ascending",
    layout_strategy = "vertical",
    file_ignore_patterns = {
      "node_modules",
      "plugged",
      "target",
      ".git",
      "pkg",
    },
  },
  pickers = {
    find_files = {
      layout_strategy = "center",
      previewer = false,
      hidden = true,
    },
    marks = {
      layout_strategy = "center",
      previewer = false,
      hidden = true,
    },
    buffers = {
      layout_strategy = "center",
      previewer = false,
      hidden = true,
    },
    lsp_document_symbols = {
      layout_strategy = "center",
      previewer = false,
      hidden = true,
    },
  },
})

local builtin = require('telescope.builtin')

-- Search from the root of the project, for example the directory of the team
-- in awl-monorepo. See project_root.lua.
local function in_project(picker)
  return function()
    picker({ cwd = require('project_root').for_dir(vim.fn.getcwd()) })
  end
end

vim.keymap.set('n', '<C-p>', in_project(builtin.find_files), { desc = 'Telescope find files' })
vim.keymap.set('n', '<C-f>', in_project(builtin.live_grep), { desc = 'Telescope live grep' })
vim.keymap.set('n', '<C-m>', builtin.lsp_document_symbols, { desc = 'Telescope document symbols' })
vim.keymap.set('n', '<C-e>', builtin.buffers, { desc = 'Telescope buffers' })
vim.keymap.set('n', '<C-.>', builtin.diagnostics, { desc = 'Telescope diagnostics' })
