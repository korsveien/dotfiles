-- PR review and GitHub issues with octo.nvim. octo uses the gh CLI.
--
-- :Octo review browse shows the diff and the comment threads of the PR for the
-- current branch. It makes no pending review on GitHub. Start or resume a review
-- before you add comments. In a review, <localleader>ca adds a comment,
-- <localleader>rt resolves a thread, ]t goes to the next thread and
-- <localleader>vs submits the review.
local ok, octo = pcall(require, "octo")
if not ok then
    return
end

octo.setup({
    picker = "telescope",
    -- :Octo without arguments shows a list of the actions.
    enable_builtin = true,
    -- Read the right side of a review from the worktree when the PR branch is
    -- checked out, so that LSP and gitsigns work in it.
    use_local_fs = true,
})

local map = vim.keymap.set
map("n", "<leader>oo", "<Cmd>Octo<CR>", { desc = "Octo actions" })
map("n", "<leader>op", "<Cmd>Octo pr list<CR>", { desc = "List PRs" })
map("n", "<leader>ob", "<Cmd>Octo review browse<CR>", { desc = "Browse the PR of this branch" })
map("n", "<leader>os", "<Cmd>Octo review start<CR>", { desc = "Start a review" })
map("n", "<leader>or", "<Cmd>Octo review resume<CR>", { desc = "Resume the pending review" })
