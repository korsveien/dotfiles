-- Show the changes of a branch as the review view in Zed: a panel on the right
-- lists the changed files, and the window on the left shows one file with an
-- inline diff from unified.nvim. The diff goes from the merge base with the
-- base branch to the worktree, with uncommitted and untracked files.
--
-- <leader>gd opens the view for the current directory. /vimdiff in Claude Code
-- runs ~/.config/tmux/open-in-nvim.py --review, which calls M.open over RPC.
--
-- The window on the left shows the file under the cursor in the panel.
--
-- In the panel:  j and k        next and previous file in the list
--                Enter or o     go to the file
--                ]f and [f      next and previous file in the list
--                -              git add an untracked file, or make a new file
--                               untracked again (also in visual mode)
--                R              read the changes again
--                q              close the view and its tab
-- Everywhere:    ]h and [h      next and previous hunk
--                ]f and [f      next and previous changed file, from the open file
local M = {}

local PANEL_WIDTH = 50

-- Milliseconds from the last cursor movement in the panel to the diff.
local PREVIEW_DELAY = 50

local ns = vim.api.nvim_create_namespace("branch_diff_panel")

local configured = false

-- The open view: root, base, tab, panel_buf, panel_win, main_win, files (in
-- panel order), rows (line number to file) and current (path of the open file).
local view = nil

local function valid_win(win)
    return win and vim.api.nvim_win_is_valid(win)
end

local function panel_is_open()
    return view ~= nil and valid_win(view.panel_win) and vim.api.nvim_buf_is_valid(view.panel_buf)
end

local function set_highlights()
    local links = {
        BranchDiffTitle = "Title",
        BranchDiffGroup = "Comment",
        BranchDiffDir = "Comment",
        BranchDiffApp = "Directory",
        BranchDiffAdded = "Added",
        BranchDiffRemoved = "Removed",
        BranchDiffNew = "Added",
        BranchDiffDeleted = "Removed",
        BranchDiffCurrent = "Special",
    }
    for name, target in pairs(links) do
        vim.api.nvim_set_hl(0, name, { link = target, default = true })
    end
end

-- Close the view and the tabs that M.open made. The tab variable branch_diff
-- marks these tabs.
local function close()
    pcall(function() require("unified.command").reset() end)
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        -- unified.nvim fills a buffer for a deleted file with the old content.
        if vim.api.nvim_buf_is_valid(buf) and vim.b[buf].unified_deleted_view then
            pcall(vim.api.nvim_buf_delete, buf, { force = true })
        end
    end
    for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
        if vim.t[tab].branch_diff and #vim.api.nvim_list_tabpages() > 1 then
            vim.cmd.tabclose(vim.api.nvim_tabpage_get_number(tab))
        end
    end
    view = nil
end

local function git(root, ...)
    local result = vim.system({ "git", "-c", "core.quotePath=false", "-C", root, ... }, { text = true }):wait()
    return result.code == 0 and vim.trim(result.stdout) or nil
end

local function lines(text)
    return vim.split(text or "", "\n", { trimempty = true })
end

-- The number of lines in a file, or nil for a binary file.
local function count_lines(file)
    local handle = io.open(file, "rb")
    if not handle then
        return nil
    end
    local text = handle:read("*a")
    handle:close()
    if text:find("\0", 1, true) then
        return nil
    end
    local _, count = text:gsub("\n", "")
    if #text > 0 and text:sub(-1) ~= "\n" then
        count = count + 1
    end
    return count
end

local function by_path(a, b)
    return a.path < b.path
end

-- The tracked files that differ from base, and the untracked files. A file has
-- path, status (A, D, M or ? for untracked), added and deleted. Binary files
-- have no counts.
local function changed_files(root, base)
    local status = {}
    for _, line in ipairs(lines(git(root, "diff", "--name-status", "--no-renames", base))) do
        local code, path = line:match("^(%a)%a*\t(.+)$")
        if code then
            status[path] = code
        end
    end
    local tracked = {}
    for _, line in ipairs(lines(git(root, "diff", "--numstat", "--no-renames", base))) do
        local added, deleted, path = line:match("^(%S+)\t(%S+)\t(.+)$")
        if path then
            table.insert(tracked, {
                path = path,
                status = status[path] or "M",
                added = tonumber(added),
                deleted = tonumber(deleted),
            })
        end
    end
    local untracked = {}
    for _, path in ipairs(lines(git(root, "ls-files", "--others", "--exclude-standard"))) do
        local added = count_lines(vim.fs.joinpath(root, path))
        table.insert(untracked, { path = path, status = "?", added = added, deleted = added and 0 })
    end
    table.sort(tracked, by_path)
    table.sort(untracked, by_path)
    return tracked, untracked
end

local width = vim.api.nvim_strwidth

-- Make dir fit in the given width. Remove directories from the start, so the
-- reader sees the directory nearest to the file. If the nearest directory does
-- not fit, show no directory.
local function shorten_dir(dir, max)
    if dir == "" or max < 4 then
        return ""
    end
    if width(dir) <= max then
        return dir
    end
    local parts = vim.split(dir, "/", { plain = true })
    for i = 2, #parts do
        local tail = "…/" .. table.concat(parts, "/", i)
        if width(tail) <= max then
            return tail
        end
    end
    return ""
end

local function counts(added, deleted)
    if not added then
        return { { "binary", "BranchDiffDir" }, { " " } }
    end
    return {
        { "+" .. added, "BranchDiffAdded" },
        { " " },
        { "−" .. deleted, "BranchDiffRemoved" },
        { " " },
    }
end

local function chunks_width(chunks)
    local total = 0
    for _, chunk in ipairs(chunks) do
        total = total + width(chunk[1])
    end
    return total
end

local function icon_for(name)
    local ok, devicons = pcall(require, "nvim-web-devicons")
    if not ok then
        return "", nil
    end
    local icon, hl = devicons.get_icon(name, vim.fn.fnamemodify(name, ":e"), { default = true })
    return icon or "", hl
end

local NAME_HIGHLIGHT = { A = "BranchDiffNew", ["?"] = "BranchDiffNew", D = "BranchDiffDeleted" }

local function dirname(path)
    local dir = vim.fs.dirname(path)
    return dir == "." and "" or dir
end

-- The rows of a group in the panel: { file, dir } for a file, and { label }
-- for a header. In a repository with a root subdirectory (see project_root.lua)
-- the files are in sections, one for each directory directly below the
-- subdirectory, which is an app in awl-monorepo. dir is then relative to that
-- directory. Files outside the subdirectory are in a section with the name of
-- the repository, and dir is relative to the repository root.
local function sections_of(files)
    local project_root = require("project_root")
    local subdirectory = project_root.subdirectory(view.root)
    if not subdirectory then
        return vim.tbl_map(function(file) return { file = file, dir = dirname(file.path) } end, files)
    end
    local sections = {}
    for _, file in ipairs(files) do
        local label, rest
        local relative = project_root.relative(view.root, file.path)
        if relative == file.path then
            label, rest = vim.fs.basename(view.root), file.path
        else
            label, rest = relative:match("^([^/]+)/(.+)$")
            if not label then
                label, rest = vim.fs.basename(subdirectory), relative
            end
        end
        sections[label] = sections[label] or {}
        table.insert(sections[label], { file = file, dir = dirname(rest) })
    end
    local labels = vim.tbl_keys(sections)
    table.sort(labels)
    local entries = {}
    for _, label in ipairs(labels) do
        table.insert(entries, { label = label })
        vim.list_extend(entries, sections[label])
    end
    return entries
end

-- Write the panel again from view.files. Each line gets its highlights and its
-- counts as extmarks, with the counts at the right edge of the window.
local function render()
    local buf = view.panel_buf
    local max = valid_win(view.panel_win) and vim.api.nvim_win_get_width(view.panel_win) or PANEL_WIDTH
    local text, marks = {}, {}
    view.rows = {}

    local function add(line, highlights, right)
        table.insert(text, line)
        table.insert(marks, { highlights = highlights or {}, right = right })
    end

    local total_added, total_deleted = 0, 0
    for _, group in ipairs(view.groups) do
        for _, file in ipairs(group.files) do
            total_added = total_added + (file.added or 0)
            total_deleted = total_deleted + (file.deleted or 0)
        end
    end
    local title = " Changes (" .. #view.files .. ")"
    add(title, { { 0, #title, "BranchDiffTitle" } }, counts(total_added, total_deleted))

    for _, group in ipairs(view.groups) do
        if #group.files > 0 then
            add("")
            local label = " " .. group.name .. " (" .. #group.files .. ")"
            add(label, { { 0, #label, "BranchDiffGroup" } })
            for _, entry in ipairs(sections_of(group.files)) do
                if entry.label then
                    local app = "  " .. entry.label
                    add(app, { { 0, #app, "BranchDiffApp" } })
                    goto continue
                end
                local file, dir = entry.file, entry.dir
                local name = vim.fs.basename(file.path)
                local icon, icon_hl = icon_for(name)
                local right = counts(file.added, file.deleted)
                local prefix = "   " .. (icon ~= "" and icon .. " " or "")
                local room = max - width(prefix) - width(name) - 2 - chunks_width(right) - 1
                local short = shorten_dir(dir, room)
                local line = prefix .. name .. (short ~= "" and "  " .. short or "")
                local name_start = #prefix
                local highlights = {}
                if icon_hl then
                    table.insert(highlights, { 3, 3 + #icon, icon_hl })
                end
                if NAME_HIGHLIGHT[file.status] then
                    table.insert(highlights, { name_start, name_start + #name, NAME_HIGHLIGHT[file.status] })
                end
                if short ~= "" then
                    table.insert(highlights, { name_start + #name + 2, #line, "BranchDiffDir" })
                end
                add(line, highlights, right)
                marks[#marks].current = file.path == view.current
                view.rows[#text] = file
                ::continue::
            end
        end
    end
    if #view.files == 0 then
        add("")
        add(" No changes", { { 0, 11, "BranchDiffGroup" } })
    end

    vim.bo[buf].modifiable = true
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, text)
    vim.bo[buf].modifiable = false
    vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    for row, mark in ipairs(marks) do
        for _, highlight in ipairs(mark.highlights) do
            vim.api.nvim_buf_set_extmark(buf, ns, row - 1, highlight[1],
                { end_col = highlight[2], hl_group = highlight[3] })
        end
        if mark.current then
            vim.api.nvim_buf_set_extmark(buf, ns, row - 1, 0,
                { virt_text = { { "▎", "BranchDiffCurrent" } }, virt_text_pos = "overlay" })
        end
        if mark.right then
            vim.api.nvim_buf_set_extmark(buf, ns, row - 1, 0,
                { virt_text = mark.right, virt_text_pos = "right_align" })
        end
    end
end

-- Read the changes from git again and write the panel.
local function refresh()
    if not panel_is_open() then
        return
    end
    local tracked, untracked = changed_files(view.root, view.base)
    view.groups = { { name = "Tracked", files = tracked }, { name = "Untracked", files = untracked } }
    view.files = vim.list_extend(vim.list_extend({}, tracked), untracked)
    render()
end

local function row_of(path)
    for row, file in pairs(view.rows) do
        if file.path == path then
            return row
        end
    end
end

-- Show file in the window on the left with the inline diff against view.base.
local function show(file, focus)
    if not valid_win(view.main_win) then
        vim.api.nvim_set_current_win(view.panel_win)
        vim.cmd("leftabove vnew")
        view.main_win = vim.api.nvim_get_current_win()
        vim.api.nvim_win_set_width(view.panel_win, PANEL_WIDTH)
    end
    local state = require("unified.state")
    state.main_win = view.main_win
    local path = vim.fs.joinpath(view.root, file.path)
    vim.api.nvim_win_call(view.main_win, function()
        vim.cmd.edit(vim.fn.fnameescape(path))
    end)
    local buf = vim.api.nvim_win_get_buf(view.main_win)
    require("unified.git").show_git_diff_against_commit(view.base, buf)
    require("unified.auto_refresh").setup(buf)
    require("unified.navigation").jump_to_first_hunk(view.main_win, buf)

    view.current = file.path
    render()
    local row = row_of(file.path)
    if row then
        vim.api.nvim_win_set_cursor(view.panel_win, { row, 0 })
    end
    vim.api.nvim_set_current_win(focus and view.main_win or view.panel_win)
end

local function file_under_cursor()
    return view.rows[vim.api.nvim_win_get_cursor(0)[1]]
end

-- The panel row of the next (step 1) or the previous (step -1) file from row.
local function next_row(row, step)
    local rows = vim.tbl_keys(view.rows)
    table.sort(rows)
    if step > 0 then
        for _, candidate in ipairs(rows) do
            if candidate > row then
                return candidate
            end
        end
    else
        for i = #rows, 1, -1 do
            if rows[i] < row then
                return rows[i]
            end
        end
    end
end

-- Show the next (step 1) or the previous (step -1) file. In the panel, start
-- at the cursor and stay in the panel. In another window, start at the open
-- file and go to the file.
local function step_file(step)
    if not panel_is_open() or #view.files == 0 then
        return
    end
    local in_panel = vim.api.nvim_get_current_win() == view.panel_win
    local from = in_panel and vim.api.nvim_win_get_cursor(view.panel_win)[1] or row_of(view.current)
    from = from or (step > 0 and 0 or math.huge)
    for _ = 2, vim.v.count1 do
        from = next_row(from, step) or from
    end
    local row = next_row(from, step)
    if row then
        show(view.rows[row], not in_panel)
    end
end

-- Move the cursor in the panel to the next (step 1) or the previous (step -1)
-- file. Headers and empty lines have no file, so the cursor does not stop there.
local function move_cursor(step)
    local row = vim.api.nvim_win_get_cursor(0)[1]
    for _ = 1, vim.v.count1 do
        row = next_row(row, step) or row
    end
    vim.api.nvim_win_set_cursor(0, { row, 0 })
end

-- The files on the row under the cursor, or in the visual selection. Stops
-- the visual mode.
local function selected_files()
    local first, last = vim.fn.line("v"), vim.fn.line(".")
    if vim.fn.mode():find("^[vV\22]") then
        vim.cmd("normal! \27")
    else
        first = last
    end
    local files = {}
    for row = math.min(first, last), math.max(first, last) do
        table.insert(files, view.rows[row])
    end
    return files
end

local function run_git(args, paths)
    if #paths == 0 then
        return
    end
    local command = vim.list_extend({ "git", "-C", view.root }, args)
    table.insert(command, "--")
    local result = vim.system(vim.list_extend(command, paths), { text = true }):wait()
    if result.code ~= 0 then
        vim.notify(vim.trim(result.stderr), vim.log.levels.ERROR)
    end
end

-- Add the untracked files to git, and make the new files untracked again, as
-- - in fugitive and lazygit. git reset does not change a file that a commit
-- on the branch adds, because the index is the same as HEAD. The cursor stays
-- on the first file.
local function toggle_tracked()
    local untracked, added = {}, {}
    local files = selected_files()
    for _, file in ipairs(files) do
        if file.status == "?" then
            table.insert(untracked, file.path)
        elseif file.status == "A" then
            table.insert(added, file.path)
        end
    end
    run_git({ "add" }, untracked)
    run_git({ "reset", "-q" }, added)
    refresh()
    local row = files[1] and row_of(files[1].path)
    if row then
        vim.api.nvim_win_set_cursor(view.panel_win, { row, 0 })
    end
end

local function map_panel(buf)
    local function map(keys, fn, desc)
        for _, key in ipairs(keys) do
            vim.keymap.set("n", key, fn, { buffer = buf, nowait = true, desc = desc })
        end
    end
    -- Enter is <C-m>, and picker.lua maps <C-m> to the document symbols. The
    -- buffer mapping takes priority.
    map({ "<CR>", "o" }, function()
        local file = file_under_cursor()
        if not file then
            return
        end
        if file.path == view.current and valid_win(view.main_win) then
            vim.api.nvim_set_current_win(view.main_win)
        else
            show(file, true)
        end
    end, "Go to the file")
    map({ "j", "<Down>" }, function() move_cursor(1) end, "Next file in the list")
    map({ "k", "<Up>" }, function() move_cursor(-1) end, "Previous file in the list")
    vim.keymap.set({ "n", "x" }, "-", toggle_tracked,
        { buffer = buf, nowait = true, desc = "Add or remove the files in git" })
    map({ "R" }, refresh, "Read the changes again")
    map({ "q" }, close, "Close the diff")

    -- Show the file under the cursor when the cursor stops. The delay prevents
    -- a diff for each line when j is held down.
    local timer
    vim.api.nvim_create_autocmd("CursorMoved", {
        buffer = buf,
        callback = function()
            if timer and not timer:is_closing() then
                timer:stop()
                timer:close()
            end
            timer = vim.defer_fn(function()
                timer = nil
                if not panel_is_open() or vim.api.nvim_get_current_win() ~= view.panel_win then
                    return
                end
                local file = file_under_cursor()
                if file and file.path ~= view.current then
                    show(file, false)
                end
            end, PREVIEW_DELAY)
        end,
    })
end

local function setup()
    if configured then
        return true
    end
    -- An nvim that started before init.lua had unified.nvim does not have it
    -- in runtimepath.
    pcall(vim.cmd.packadd, "unified.nvim")
    local ok, unified = pcall(require, "unified")
    if not ok then
        vim.notify("unified.nvim is not installed. Add axkirillov/unified.nvim to vim.pack.add in init.lua "
            .. "and start nvim again.", vim.log.levels.ERROR)
        return false
    end
    -- A reload of this module must not add the autocmds of unified.nvim again.
    if vim.fn.exists(":Unified") ~= 2 then
        unified.setup({ file_tree = { enabled = false } })
    end
    -- The panel replaces the tree of unified.nvim.
    require("unified.config").values.file_tree.enabled = false

    -- The debounce of unified.nvim stops the timer from vim.defer_fn with
    -- vim.fn.timer_stop. That timer is a libuv timer, so the call fails when a
    -- buffer changes two times within the delay.
    require("unified.utils.async").debounce = function(func, delay)
        local timer
        return function(...)
            local args = { ... }
            if timer and not timer:is_closing() then
                timer:stop()
                timer:close()
            end
            timer = vim.defer_fn(function()
                timer = nil
                func(unpack(args))
            end, delay)
        end
    end

    set_highlights()
    local group = vim.api.nvim_create_augroup("branch_diff", { clear = true })
    vim.api.nvim_create_autocmd("ColorScheme", { group = group, callback = set_highlights })
    vim.api.nvim_create_autocmd("BufWritePost", {
        group = group,
        callback = function(event)
            if panel_is_open() and vim.startswith(vim.api.nvim_buf_get_name(event.buf), view.root .. "/") then
                refresh()
            end
        end,
    })
    vim.api.nvim_create_autocmd("WinResized", {
        group = group,
        callback = function()
            if panel_is_open() and vim.tbl_contains(vim.v.event.windows, view.panel_win) then
                render()
            end
        end,
    })

    vim.keymap.set("n", "]h", function() require("unified.navigation").next_hunk() end,
        { desc = "Next hunk in the inline diff" })
    vim.keymap.set("n", "[h", function() require("unified.navigation").previous_hunk() end,
        { desc = "Previous hunk in the inline diff" })
    vim.keymap.set("n", "]f", function() step_file(1) end, { desc = "Next changed file" })
    vim.keymap.set("n", "[f", function() step_file(-1) end, { desc = "Previous changed file" })
    configured = true
    return true
end

-- The merge base with the default branch of origin. A PR with another base
-- branch needs the base as an argument.
local function merge_base(root)
    local default_branch = git(root, "symbolic-ref", "--short", "refs/remotes/origin/HEAD") or "origin/main"
    return git(root, "merge-base", default_branch, "HEAD")
end

-- Open the view for the git repository that holds dir, from base to the
-- worktree, in a new tab. An empty base gives the merge base with the default
-- branch.
function M.open(dir, base)
    vim.schedule(function()
        if not setup() then
            return
        end
        local root = require("project_root").repository_root(dir)
        if not root then
            vim.notify(dir .. " is not in a git repository and has no single repository below it.",
                vim.log.levels.ERROR)
            return
        end
        base = (base and base ~= "") and base or merge_base(root)
        if not base then
            vim.notify("Found no merge base with the default branch of origin.", vim.log.levels.ERROR)
            return
        end
        vim.cmd.stopinsert()
        close()
        vim.cmd.tabnew()
        vim.t.branch_diff = true
        vim.cmd.tcd(vim.fn.fnameescape(root))
        local main_win = vim.api.nvim_get_current_win()

        -- unified.nvim refreshes the diff while the file changes only when its
        -- state is active and has a base.
        local state = require("unified.state")
        state.set_active(true)
        state.set_commit_base(base)
        state.main_win = main_win

        local buf = vim.api.nvim_create_buf(false, true)
        vim.bo[buf].bufhidden = "wipe"
        vim.bo[buf].filetype = "branch_diff"
        pcall(vim.api.nvim_buf_set_name, buf, "Changes")
        vim.cmd("botright vsplit")
        local panel_win = vim.api.nvim_get_current_win()
        vim.api.nvim_win_set_buf(panel_win, buf)
        vim.api.nvim_win_set_width(panel_win, PANEL_WIDTH)
        local options = {
            winfixwidth = true, cursorline = true, number = false, relativenumber = false,
            signcolumn = "no", foldenable = false, list = false, wrap = false,
            statusline = " " .. vim.fs.basename(require("project_root").for_dir(root)) .. " against " .. base:sub(1, 8),
        }
        for name, value in pairs(options) do
            vim.wo[panel_win][name] = value
        end

        view = { root = root, base = base, panel_buf = buf, panel_win = panel_win, main_win = main_win }
        map_panel(buf)
        refresh()
        local first = next_row(0, 1)
        if first then
            show(view.rows[first], false)
        end
    end)
    return 0
end

vim.keymap.set("n", "<leader>gd", function() M.open(vim.fn.getcwd()) end,
    { desc = "Show the changes of this branch" })

return M
