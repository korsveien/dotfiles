-- Write the server address of this nvim to the tmux pane option @nvim_server.
-- ~/.config/tmux/open-in-nvim.py reads the option to find the nvim pane of a
-- tmux window. It then calls M.open to open a file from a link in that nvim.
-- tmux.conf reads the option to send C-w to nvim, for <C-w>h/j/k/l below.
local M = {}

-- Open path at line. open-in-nvim.py calls this function over RPC.
function M.open(path, line)
    vim.schedule(function()
        vim.cmd.stopinsert()
        -- Keep terminal and floating windows. Open the file in the previous window.
        if vim.bo.buftype == "terminal" or vim.api.nvim_win_get_config(0).relative ~= "" then
            vim.cmd.wincmd("p")
        end
        vim.cmd("edit " .. vim.fn.fnameescape(path))
        if line > 0 then
            vim.api.nvim_win_set_cursor(0, { math.min(line, vim.api.nvim_buf_line_count(0)), 0 })
            vim.cmd("normal! zz")
        end
    end)
    return 0
end

-- $NVIM is set in :terminal of another nvim. That pane already has an nvim,
-- so do not replace its address.
local pane = vim.env.TMUX_PANE
if pane and not vim.env.NVIM and vim.v.servername ~= "" then
    vim.system({ "tmux", "set-option", "-p", "-t", pane, "@nvim_server", vim.v.servername })
    vim.api.nvim_create_autocmd("VimLeavePre", {
        callback = function()
            vim.system({ "tmux", "set-option", "-p", "-u", "-t", pane, "@nvim_server" }):wait()
        end,
    })

    -- <C-w>h/j/k/l moves to the nvim window in that direction. If there is no
    -- window in that direction, it moves to the tmux pane in that direction.
    -- tmux.conf sends C-w to this pane because @nvim_server is set.
    local directions = {
        h = { flag = "-L", edge = "pane_at_left" },
        j = { flag = "-D", edge = "pane_at_bottom" },
        k = { flag = "-U", edge = "pane_at_top" },
        l = { flag = "-R", edge = "pane_at_right" },
    }
    for key, dir in pairs(directions) do
        vim.keymap.set("n", "<C-w>" .. key, function()
            local win = vim.api.nvim_get_current_win()
            vim.cmd.wincmd(key)
            if vim.api.nvim_get_current_win() == win then
                -- Do nothing at the edge of the tmux window.
                vim.system({ "tmux", "if-shell", "-F", "-t", pane, "#{" .. dir.edge .. "}", "",
                    "select-pane -t " .. pane .. " " .. dir.flag })
            end
        end, { desc = "Move to the window or tmux pane in direction " .. key })
    end
end

return M
