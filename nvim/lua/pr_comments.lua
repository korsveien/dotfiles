-- Show the review comments of the GitHub PR for the branch in the buffers of
-- the files. The comments come from gh (GitHub CLI), from the PR that
-- `gh pr view` finds for the branch of the repository.
--
-- An open thread on a line of the new file shows as a virtual line below that
-- line, with the author and the first line of the first comment. Resolved
-- threads and threads on removed lines do not show in the buffer. The line in
-- the PR maps to the line on disk with `git diff` from the head of the PR, so
-- a thread stays on its line after a local change.
--
--   ]t and [t            next and previous thread. After the last thread in
--                        the buffer, go to the next file with threads.
--   gx                   open the thread on the line on GitHub. On a line
--                        without a thread, gx opens the URL under the cursor.
--                        In the view of branch_diff.lua, gx opens the PR when
--                        the line has no thread and the cursor is not on a URL.
--   <leader>pc           show the threads on the line in a float. Press it
--                        again to go into the float. In the float, r replies
--                        to the thread under the cursor, x resolves it and gx
--                        opens the comment under the cursor on GitHub.
--   <leader>pr           reply to the thread on the line
--   <leader>px           resolve the thread on the line
--   <leader>pn           write a new comment on the line, or on the lines of
--                        the visual selection
--   :PrComments          put the open threads of the PR in the quickfix list
--   :PrCommentsRefresh   read the comments from GitHub again
--
-- A comment goes to GitHub at once, as a single comment and not in a review.
-- In the window for the comment, Enter sends the comment, Shift+Enter makes a
-- new line and q closes the window. A closed window keeps its text as a draft.
--
-- nvim reads the comments again on FocusGained when they are older than
-- REFRESH_AFTER seconds. branch_diff.lua shows the number of open threads for
-- each file in its panel.
local M = {}

local REFRESH_AFTER = 30

local ICON = "\u{ea6b}" -- nf-cod-comment, a speech bubble

local ns = vim.api.nvim_create_namespace("pr_comments")

-- For each repository root: pr ({ number, url, head, owner, name } or false
-- when the branch has no PR), threads, fetched_at and loading.
local cache = {}

-- For each buffer: extmark id to thread.
local marks = {}

local QUERY = [[
query($owner: String!, $name: String!, $number: Int!) {
  repository(owner: $owner, name: $name) {
    pullRequest(number: $number) {
      reviewThreads(first: 100) {
        nodes {
          id
          isResolved
          path
          line
          originalLine
          diffSide
          comments(first: 100) {
            nodes { databaseId author { login } body createdAt url }
          }
        }
      }
    }
  }
}
]]

local function set_highlights()
    local links = {
        PrCommentBar = "DiagnosticInfo",
        PrCommentAuthor = "DiagnosticInfo",
        PrCommentText = "DiagnosticVirtualTextInfo",
        PrCommentCount = "DiagnosticInfo",
    }
    for name, target in pairs(links) do
        vim.api.nvim_set_hl(0, name, { link = target, default = true })
    end
end

-- The repository root and the path in the repository of the file in buf, or
-- nil for a buffer without a file in a git repository.
local function location(buf)
    if vim.bo[buf].buftype ~= "" or vim.b[buf].unified_deleted_view then
        return nil
    end
    local name = vim.api.nvim_buf_get_name(buf)
    if name == "" then
        return nil
    end
    local file = vim.uv.fs_realpath(name) or name
    local root = vim.fs.root(file, ".git")
    if not root then
        return nil
    end
    return root, file:sub(#root + 2)
end

local function current_root()
    local root = location(vim.api.nvim_get_current_buf())
    if root then
        return root
    end
    local cwd = vim.fn.getcwd()
    return vim.fs.root(vim.uv.fs_realpath(cwd) or cwd, ".git")
end

local function author(comment)
    return comment.author and comment.author.login or "ghost"
end

-- The first line of text in a comment, without Markdown emphasis.
local function summary(body)
    for line in vim.gsplit(body or "", "\r?\n") do
        local text = vim.trim(line)
        if text:match("^```suggestion") then
            return "Suggested change"
        end
        if text ~= "" and not text:match("^```") then
            text = text:gsub("^[#>%s]+", ""):gsub("%*%*", ""):gsub("__", "")
            return text
        end
    end
    return ""
end

-- The hunks from the head commit of the PR to the file on disk, for each
-- root, head, path, modification time and size of the file.
local hunk_cache = {}

-- Give on_done two functions: one maps a line in the head commit of the PR to
-- the line in the file on disk, and one maps a line on disk to the line in the
-- head commit. git diff -U0 gives the changed hunks, without blocking.
-- A line of the head commit in a changed hunk maps to the first line of the
-- new hunk. A line on disk in a changed hunk is not in the head commit and
-- maps to nil. Without the head commit, the lines do not change.
local function with_line_map(root, head, path, on_done)
    local function to_head_of(hunks)
        return function(line)
            local shift = 0
            for _, hunk in ipairs(hunks) do
                local old_start, old_count, new_start, new_count = unpack(hunk)
                if new_count == 0 then
                    -- The hunk removes lines after new_start.
                    if line <= new_start then
                        break
                    end
                    shift = shift + old_count
                elseif line >= new_start + new_count then
                    shift = shift + old_count - new_count
                elseif line >= new_start then
                    return nil
                else
                    break
                end
            end
            return line + shift
        end
    end

    local function map_of(hunks)
        return function(line)
            local shift = 0
            for _, hunk in ipairs(hunks) do
                local old_start, old_count, new_start, new_count = unpack(hunk)
                if old_count == 0 then
                    -- The hunk adds lines after old_start.
                    if line <= old_start then
                        break
                    end
                    shift = shift + new_count
                elseif line >= old_start + old_count then
                    shift = shift + new_count - old_count
                elseif line >= old_start then
                    return math.max(new_start, 1)
                else
                    break
                end
            end
            return line + shift
        end
    end

    local stat = vim.uv.fs_stat(vim.fs.joinpath(root, path))
    local key = table.concat({ root, head, path,
        stat and stat.mtime.sec or 0, stat and stat.mtime.nsec or 0, stat and stat.size or 0 }, "\0")
    if hunk_cache[key] then
        on_done(map_of(hunk_cache[key]), to_head_of(hunk_cache[key]))
        return
    end
    vim.system({ "git", "--no-optional-locks", "-C", root, "diff", "-U0", "--no-ext-diff", head, "--", path },
        { text = true }, function(result)
            local hunks = {}
            if result.code == 0 then
                for old_start, old_count, new_start, new_count in
                result.stdout:gmatch("\n@@ %-(%d+),?(%d*) %+(%d+),?(%d*) @@") do
                    table.insert(hunks, {
                        tonumber(old_start), old_count == "" and 1 or tonumber(old_count),
                        tonumber(new_start), new_count == "" and 1 or tonumber(new_count),
                    })
                end
                hunk_cache[key] = hunks
            end
            vim.schedule(function() on_done(map_of(hunks), to_head_of(hunks)) end)
        end)
end

local function is_open(thread)
    return not thread.isResolved
end

local function on_new_line(thread)
    return is_open(thread) and thread.diffSide == "RIGHT" and thread.line ~= nil
end

local function threads_of(root, path, filter)
    local entry = cache[root]
    local threads = {}
    for _, thread in ipairs(entry and entry.threads or {}) do
        if thread.path == path and filter(thread) then
            table.insert(threads, thread)
        end
    end
    return threads
end

-- Place the threads in buf. A later call for the same buffer replaces the
-- marks, also when the git diff of an earlier call ends after it.
local generations = {}

local function place(buf, threads, map)
    vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    marks[buf] = {}
    local count = vim.api.nvim_buf_line_count(buf)
    local tab = string.rep(" ", vim.bo[buf].tabstop)
    for _, thread in ipairs(threads) do
        local row = math.max(math.min(map(thread.line), count), 1) - 1
        local first = thread.comments.nodes[1]
        local text = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1] or ""
        local indent = text:match("^%s*"):gsub("\t", tab)
        local virt_lines = { {
            { indent .. "▎ ", "PrCommentBar" },
            { author(first) .. ": ", "PrCommentAuthor" },
            { summary(first.body), "PrCommentText" },
        } }
        -- The last reply shows on a second line. The other replies show as a count.
        local comments = thread.comments.nodes
        if #comments > 1 then
            local last_reply = comments[#comments]
            local reply_line = {
                { indent .. "▎ └ ", "PrCommentBar" },
                { author(last_reply) .. ": ", "PrCommentAuthor" },
                { summary(last_reply.body), "PrCommentText" },
            }
            if #comments > 2 then
                table.insert(reply_line, { "  +" .. (#comments - 2) .. " earlier", "PrCommentBar" })
            end
            table.insert(virt_lines, reply_line)
        end
        local id = vim.api.nvim_buf_set_extmark(buf, ns, row, 0, { virt_lines = virt_lines })
        marks[buf][id] = thread
    end
end

local function decorate(buf)
    if not vim.api.nvim_buf_is_loaded(buf) then
        return
    end
    generations[buf] = (generations[buf] or 0) + 1
    local generation = generations[buf]
    local root, path = location(buf)
    local entry = root and cache[root]
    local threads = entry and entry.pr and threads_of(root, path, on_new_line) or {}
    if #threads == 0 then
        vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
        marks[buf] = {}
        return
    end
    with_line_map(root, entry.pr.head, path, function(map)
        if vim.api.nvim_buf_is_loaded(buf) and generations[buf] == generation then
            place(buf, threads, map)
        end
    end)
end

local function decorate_root(root)
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_loaded(buf) and location(buf) == root then
            decorate(buf)
        end
    end
    vim.api.nvim_exec_autocmds("User", { pattern = "PrCommentsChanged", data = { root = root } })
end

local function run(command, root, on_done)
    vim.system(command, { cwd = root, text = true }, function(result)
        vim.schedule(function()
            on_done(result.code == 0 and result.stdout or nil, result.stderr)
        end)
    end)
end

-- Read the PR of the branch and its review threads from GitHub, and show them.
function M.refresh(root)
    root = root or current_root()
    if not root or (cache[root] and cache[root].loading) then
        return
    end
    cache[root] = cache[root] or { pr = false, threads = {} }
    cache[root].loading = true

    local function finish(pr, threads)
        cache[root] = { pr = pr, threads = threads, fetched_at = os.time() }
        decorate_root(root)
    end

    run({ "gh", "pr", "view", "--json", "number,url,headRefOid" }, root, function(out)
        local ok, pr = pcall(vim.json.decode, out or "")
        if not ok or type(pr) ~= "table" then
            -- The branch has no PR, or gh cannot reach GitHub.
            finish(false, {})
            return
        end
        local owner, name = pr.url:match("github%.com/([^/]+)/([^/]+)/pull/")
        run({
            "gh", "api", "graphql", "-f", "query=" .. QUERY,
            "-f", "owner=" .. owner, "-f", "name=" .. name, "-F", "number=" .. pr.number,
        }, root, function(data, err)
            local decoded = data and vim.json.decode(data, { luanil = { object = true, array = true } })
            local threads = decoded
                and vim.tbl_get(decoded, "data", "repository", "pullRequest", "reviewThreads", "nodes")
            if not threads then
                vim.notify("Could not read the review comments of PR #" .. pr.number .. ": " .. vim.trim(err or ""),
                    vim.log.levels.WARN)
                cache[root].loading = false
                return
            end
            local info = { number = pr.number, url = pr.url, head = pr.headRefOid, owner = owner, name = name }
            -- line_map needs the head commit. A commit that another person
            -- pushed is not local. git fetch of one commit changes only FETCH_HEAD.
            run({ "git", "cat-file", "-e", pr.headRefOid .. "^{commit}" }, root, function(present)
                if present then
                    finish(info, threads)
                else
                    run({ "git", "fetch", "--quiet", "--no-tags", "origin", pr.headRefOid }, root, function()
                        finish(info, threads)
                    end)
                end
            end)
        end)
    end)
end

-- Read the comments for root if nvim has not read them yet.
function M.ensure(root)
    if root and not cache[root] then
        M.refresh(root)
    end
end

-- The PR of the branch in root ({ number, url, head }), or nil.
function M.pr(root)
    return cache[root] and cache[root].pr or nil
end

-- The number of open threads on path, or in the PR when path is nil.
function M.count(root, path)
    local entry = cache[root]
    local total = 0
    for _, thread in ipairs(entry and entry.threads or {}) do
        if is_open(thread) and (path == nil or thread.path == path) then
            total = total + 1
        end
    end
    return total
end

-- The chunks for the number of open threads, for virt_text. Empty when there
-- are none.
function M.count_chunks(root, path)
    local total = M.count(root, path)
    if total == 0 then
        return {}
    end
    return { { ICON .. " " .. total, "PrCommentCount" }, { " " } }
end

local function date(timestamp)
    return (timestamp or ""):sub(1, 10)
end

local function threads_on_line(buf, row)
    local threads = {}
    for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, ns, { row, 0 }, { row, -1 }, {})) do
        table.insert(threads, (marks[buf] or {})[mark[1]])
    end
    return threads
end

-- The texts of the closed comment windows, for each thread id or line.
local drafts = {}

-- Open a window below the cursor to write a comment. Enter gives the text to
-- send, Shift+Enter makes a new line, and q or Esc closes the window. A closed
-- window keeps the text in drafts[key], also after send, so that a failed send
-- does not lose the text. The caller clears the draft after a send.
local function compose(title, key, send)
    local buf = vim.api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = "wipe"
    vim.bo[buf].filetype = "markdown"
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, drafts[key] or { "" })
    local win = vim.api.nvim_open_win(buf, true, {
        relative = "cursor", row = 1, col = 0, width = math.min(80, vim.o.columns - 4), height = 5,
        border = "rounded", style = "minimal",
        title = " " .. title .. " ", title_pos = "left",
        footer = " <CR> send · <S-CR> new line · q close ", footer_pos = "right",
    })
    vim.wo[win].wrap = true

    local function keep()
        if vim.api.nvim_buf_is_valid(buf) then
            drafts[key] = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
        end
    end
    local function close()
        keep()
        if vim.api.nvim_win_is_valid(win) then
            vim.api.nvim_win_close(win, true)
        end
    end
    local function submit()
        local text = vim.trim(table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n"))
        vim.cmd.stopinsert()
        close()
        if text ~= "" then
            send(text)
        end
    end

    local opts = { buffer = buf, nowait = true }
    vim.keymap.set({ "n", "i" }, "<CR>", submit, opts)
    -- kitty sends Shift+Enter as Alt+Enter (kitty.conf).
    vim.keymap.set("i", "<S-CR>", "<CR>", opts)
    vim.keymap.set("i", "<M-CR>", "<CR>", opts)
    vim.keymap.set("n", "q", close, opts)
    vim.keymap.set("n", "<Esc>", close, opts)
    vim.api.nvim_create_autocmd("WinLeave", {
        buffer = buf, once = true, callback = function() vim.schedule(close) end,
    })
    vim.cmd.startinsert({ bang = true })
end

local function post_failed(what, err)
    local text = vim.trim(err or "")
    if text:find("must be part of the diff", 1, true) then
        text = "GitHub accepts a comment only on a line in the diff of the PR."
    end
    vim.notify("Could not " .. what .. ": " .. text, vim.log.levels.ERROR)
end

local function pr_api(pr, suffix)
    return ("repos/%s/%s/pulls/%d/comments%s"):format(pr.owner, pr.name, pr.number, suffix)
end

-- Post a reply to thread. The reply shows in the buffer when GitHub has it,
-- and then nvim reads all the comments again.
local function reply(root, thread)
    local pr = cache[root] and cache[root].pr
    if not pr then
        return
    end
    local first = thread.comments.nodes[1]
    local title = "Reply to " .. author(first) .. " · " .. vim.fs.basename(thread.path)
        .. ":" .. (thread.line or thread.originalLine or "?")
    compose(title, thread.id, function(body)
        run({ "gh", "api", "-X", "POST", pr_api(pr, "/" .. first.databaseId .. "/replies"), "-f", "body=" .. body },
            root, function(out, err)
                if not out then
                    post_failed("post the reply", err)
                    return
                end
                drafts[thread.id] = nil
                local ok, comment = pcall(vim.json.decode, out)
                if ok and type(comment) == "table" then
                    table.insert(thread.comments.nodes, {
                        databaseId = comment.id, author = { login = vim.tbl_get(comment, "user", "login") },
                        body = comment.body, createdAt = comment.created_at, url = comment.html_url,
                    })
                    decorate_root(root)
                end
                vim.notify("Posted the reply.")
                M.refresh(root)
            end)
    end)
end

-- Resolve thread on GitHub. The thread goes away from the buffer at once.
local function resolve(root, thread)
    thread.isResolved = true
    decorate_root(root)
    run({
        "gh", "api", "graphql", "-f", "id=" .. thread.id,
        "-f", "query=mutation($id: ID!) { resolveReviewThread(input: {threadId: $id}) { thread { isResolved } } }",
    }, root, function(out, err)
        if not out then
            thread.isResolved = false
            decorate_root(root)
            post_failed("resolve the thread", err)
            return
        end
        vim.notify("Resolved the thread.")
        M.refresh(root)
    end)
end

-- Post a new comment on the lines first to last of the file in the current
-- buffer. The lines map to the head commit of the PR. A line that changed
-- after the last push is not in the head commit, and gets no comment.
local function new_comment(first, last)
    local buf = vim.api.nvim_get_current_buf()
    local root, path = location(buf)
    local pr = root and cache[root] and cache[root].pr
    if not pr then
        vim.notify("Found no PR for the branch.")
        return
    end
    with_line_map(root, pr.head, path, function(_, to_head)
        local line, start_line = to_head(last), first ~= last and to_head(first) or nil
        if not line or (first ~= last and not start_line) then
            vim.notify("The line changed after the last push. Push the change before you comment on it.",
                vim.log.levels.WARN)
            return
        end
        local where = first ~= last and first .. "-" .. last or tostring(last)
        local key = table.concat({ root, path, start_line or line, line }, "\0")
        compose("New comment · " .. vim.fs.basename(path) .. ":" .. where, key, function(body)
            local args = {
                "gh", "api", "-X", "POST", pr_api(pr, ""), "-f", "body=" .. body, "-f", "commit_id=" .. pr.head,
                "-f", "path=" .. path, "-F", "line=" .. line, "-f", "side=RIGHT",
            }
            if start_line then
                vim.list_extend(args, { "-F", "start_line=" .. start_line, "-f", "start_side=RIGHT" })
            end
            run(args, root, function(out, err)
                if not out then
                    post_failed("post the comment", err)
                    return
                end
                drafts[key] = nil
                vim.notify("Posted the comment.")
                M.refresh(root)
            end)
        end)
    end)
end

-- Run action (reply or resolve) on the thread on the line of the cursor.
local function on_line_thread(action)
    local buf = vim.api.nvim_get_current_buf()
    local threads = threads_on_line(buf, vim.api.nvim_win_get_cursor(0)[1] - 1)
    if #threads == 0 then
        vim.notify("No PR comment on this line.")
        return
    end
    action((location(buf)), threads[1])
end

local function show_threads()
    local buf = vim.api.nvim_get_current_buf()
    local origin = vim.api.nvim_get_current_win()
    local threads = threads_on_line(buf, vim.api.nvim_win_get_cursor(0)[1] - 1)
    if #threads == 0 then
        vim.notify("No PR comment on this line.")
        return
    end
    local root = location(buf)
    -- For each line in the float, the thread and the comment that the line is
    -- part of. The link line of a thread is part of its first comment.
    local lines, thread_of_line, comment_of_line = {}, {}, {}
    for i, thread in ipairs(threads) do
        if i > 1 then
            vim.list_extend(lines, { "", "---", "" })
        end
        for j, comment in ipairs(thread.comments.nodes) do
            if j > 1 then
                table.insert(lines, "")
            end
            table.insert(lines, "**" .. author(comment) .. "** · " .. date(comment.createdAt))
            table.insert(lines, "")
            vim.list_extend(lines, vim.split(comment.body or "", "\r?\n"))
            for line = #comment_of_line + 1, #lines do
                comment_of_line[line] = comment
            end
        end
        vim.list_extend(lines, { "", "[Open on GitHub](" .. thread.comments.nodes[1].url .. ")" })
        for line = #thread_of_line + 1, #lines do
            thread_of_line[line] = thread
            comment_of_line[line] = comment_of_line[line] or thread.comments.nodes[1]
        end
    end
    vim.list_extend(lines, { "", "`r` reply · `x` resolve · `gx` open on GitHub" })
    local float_buf, float_win = vim.lsp.util.open_floating_preview(lines, "markdown", {
        border = "rounded", focus_id = "pr_comments", max_width = 100, wrap = true,
    })

    -- In the float: act on the thread under the cursor, from the window of the file.
    local function act(action)
        return function()
            local line = vim.api.nvim_win_get_cursor(0)[1]
            local thread = thread_of_line[math.min(line, #thread_of_line)]
            vim.api.nvim_win_close(float_win, true)
            if vim.api.nvim_win_is_valid(origin) then
                vim.api.nvim_set_current_win(origin)
            end
            action(root, thread)
        end
    end
    vim.keymap.set("n", "r", act(reply), { buffer = float_buf, nowait = true })
    vim.keymap.set("n", "x", act(resolve), { buffer = float_buf, nowait = true })
    vim.keymap.set("n", "gx", function()
        local line = vim.api.nvim_win_get_cursor(0)[1]
        local comment = comment_of_line[math.min(line, #comment_of_line)]
        vim.ui.open(comment.url)
    end, { buffer = float_buf, desc = "Open the comment on GitHub" })
end

-- gx on a line with a thread opens the thread on GitHub. On other lines gx
-- does what it did before this module, for example open the URL under the
-- cursor.
local function open_on_github()
    local threads = threads_on_line(vim.api.nvim_get_current_buf(), vim.api.nvim_win_get_cursor(0)[1] - 1)
    return threads[1] and threads[1].comments.nodes[1].url
end

-- The sorted paths of the files with threads that show in a buffer.
local function thread_paths(root)
    local seen, paths = {}, {}
    for _, thread in ipairs(cache[root] and cache[root].threads or {}) do
        if on_new_line(thread) and not seen[thread.path] then
            seen[thread.path] = true
            table.insert(paths, thread.path)
        end
    end
    table.sort(paths)
    return paths
end

local function set_cursor(win, row)
    vim.api.nvim_win_set_cursor(win, { row, 0 })
    vim.api.nvim_win_call(win, function() vim.cmd("normal! zz") end)
end

-- Open the file at path and go to its first thread (step 1) or its last
-- thread (step -1). In the window of the branch diff, branch_diff.lua opens
-- the file, so that the diff and the panel show it.
local function open_thread_in(root, path, step)
    local ok, branch_diff = pcall(require, "branch_diff")
    if not (ok and branch_diff.show_path(root, path)) then
        vim.cmd.edit(vim.fn.fnameescape(vim.fs.joinpath(root, path)))
    end
    local lines = {}
    for _, thread in ipairs(threads_of(root, path, on_new_line)) do
        table.insert(lines, thread.line)
    end
    table.sort(lines)
    local line = step > 0 and lines[1] or lines[#lines]
    local win, buf = vim.api.nvim_get_current_win(), vim.api.nvim_get_current_buf()
    with_line_map(root, cache[root].pr.head, path, function(map)
        if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == buf then
            set_cursor(win, math.max(math.min(map(line), vim.api.nvim_buf_line_count(buf)), 1))
        end
    end)
end

-- Go to the next (step 1) or the previous (step -1) thread in the buffer.
-- After the last thread in the buffer, go to the first thread in the next
-- file with threads, in the order of the paths. After the last file, start
-- again at the first file.
local function jump(step)
    local win = vim.api.nvim_get_current_win()
    local row = vim.api.nvim_win_get_cursor(win)[1] - 1
    local rows = {}
    for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, {})) do
        rows[#rows + 1] = mark[2]
    end
    table.sort(rows)
    local moved = false
    for _ = 1, vim.v.count1 do
        local target
        if step > 0 then
            for _, candidate in ipairs(rows) do
                if candidate > row then
                    target = candidate
                    break
                end
            end
        else
            for i = #rows, 1, -1 do
                if rows[i] < row then
                    target = rows[i]
                    break
                end
            end
        end
        if not target then
            break
        end
        row, moved = target, true
    end
    if moved then
        set_cursor(win, row + 1)
        return
    end

    local root, path = location(vim.api.nvim_get_current_buf())
    root = root or current_root()
    local paths = root and cache[root] and cache[root].pr and thread_paths(root) or {}
    if #paths == 0 then
        vim.notify("The PR has no open comments.")
        return
    end
    local target_path
    if step > 0 then
        for _, candidate in ipairs(paths) do
            if not path or candidate > path then
                target_path = candidate
                break
            end
        end
    else
        for i = #paths, 1, -1 do
            if not path or paths[i] < path then
                target_path = paths[i]
                break
            end
        end
    end
    if not target_path then
        target_path = step > 0 and paths[1] or paths[#paths]
        vim.api.nvim_echo({ { step > 0 and "Wrapped to the first PR comment" or "Wrapped to the last PR comment",
            "WarningMsg" } }, false, {})
    end
    if target_path == path and #rows > 0 then
        set_cursor(win, (step > 0 and rows[1] or rows[#rows]) + 1)
        return
    end
    open_thread_in(root, target_path, step)
end

local function quickfix()
    local root = current_root()
    local entry = root and cache[root]
    if not entry or not entry.pr then
        vim.notify("Found no PR for the branch. Run :PrCommentsRefresh to read it again.")
        return
    end
    local maps, left = {}, 0
    for _, thread in ipairs(entry.threads) do
        if on_new_line(thread) and not maps[thread.path] then
            maps[thread.path] = true
            left = left + 1
        end
    end

    local function fill()
        local items = {}
        for _, thread in ipairs(entry.threads) do
            if is_open(thread) then
                local first = thread.comments.nodes[1]
                local line, note = thread.line, ""
                if thread.diffSide ~= "RIGHT" then
                    line, note = thread.originalLine, " (removed line)"
                elseif not line then
                    line, note = thread.originalLine, " (outdated)"
                else
                    line = maps[thread.path](line)
                end
                table.insert(items, {
                    filename = vim.fs.joinpath(root, thread.path),
                    lnum = line or 1,
                    text = author(first) .. ": " .. summary(first.body) .. note,
                })
            end
        end
        vim.fn.setqflist({}, " ", { title = "PR #" .. entry.pr.number, items = items })
        vim.cmd.copen()
    end

    if left == 0 then
        fill()
        return
    end
    for path in pairs(maps) do
        with_line_map(root, entry.pr.head, path, function(map)
            maps[path] = map
            left = left - 1
            if left == 0 then
                fill()
            end
        end)
    end
end

set_highlights()
local group = vim.api.nvim_create_augroup("pr_comments", { clear = true })
vim.api.nvim_create_autocmd("ColorScheme", { group = group, callback = set_highlights })
vim.api.nvim_create_autocmd("BufReadPost", {
    group = group,
    callback = function(event)
        local root = location(event.buf)
        if not root then
            return
        end
        if cache[root] then
            decorate(event.buf)
        else
            M.ensure(root)
        end
    end,
})
vim.api.nvim_create_autocmd("BufWipeout", {
    group = group,
    callback = function(event) marks[event.buf] = nil end,
})
vim.api.nvim_create_autocmd("FocusGained", {
    group = group,
    callback = function()
        for root, entry in pairs(cache) do
            if entry.fetched_at and os.time() - entry.fetched_at >= REFRESH_AFTER then
                M.refresh(root)
            end
        end
    end,
})

vim.api.nvim_create_user_command("PrComments", quickfix, { desc = "Open threads of the PR in the quickfix list" })
vim.api.nvim_create_user_command("PrCommentsRefresh", function() M.refresh() end,
    { desc = "Read the PR comments from GitHub again" })
vim.keymap.set("n", "]t", function() jump(1) end, { desc = "Next PR comment" })
vim.keymap.set("n", "[t", function() jump(-1) end, { desc = "Previous PR comment" })
vim.keymap.set("n", "<leader>pc", show_threads, { desc = "Show the PR comments on the line" })
vim.keymap.set("n", "<leader>pr", function() on_line_thread(reply) end, { desc = "Reply to the PR comment on the line" })

-- The gx of nvim (vim/_defaults.lua), or of another plugin. A reload of this
-- module must not take its own mapping as the old one.
local previous_gx = vim.fn.maparg("gx", "n", false, true)
if previous_gx.desc == "Open the PR comment on GitHub, or the URL under the cursor" then
    previous_gx = _G.pr_comments_previous_gx or {}
end
_G.pr_comments_previous_gx = previous_gx
vim.keymap.set("n", "gx", function()
    local url = open_on_github()
    local view_root = require("branch_diff").root()
    if url then
        vim.ui.open(url)
    elseif view_root and not vim.fn.expand("<cWORD>"):find("https?://") then
        local pr = M.pr(view_root)
        if pr then
            vim.ui.open(pr.url)
        else
            vim.notify("Found no PR for the branch.", vim.log.levels.WARN)
        end
    elseif previous_gx.callback then
        previous_gx.callback()
    elseif previous_gx.rhs then
        vim.api.nvim_feedkeys(vim.keycode(previous_gx.rhs), previous_gx.noremap == 1 and "n" or "m", false)
    end
end, { desc = "Open the PR comment on GitHub, or the URL under the cursor" })
vim.keymap.set("n", "<leader>px", function() on_line_thread(resolve) end, { desc = "Resolve the PR comment on the line" })
vim.keymap.set("n", "<leader>pn", function()
    local line = vim.api.nvim_win_get_cursor(0)[1]
    new_comment(line, line)
end, { desc = "New PR comment on the line" })
vim.keymap.set("x", "<leader>pn", function()
    local first, last = vim.fn.line("v"), vim.fn.line(".")
    vim.cmd("normal! \27")
    new_comment(math.min(first, last), math.max(first, last))
end, { desc = "New PR comment on the lines" })

-- Read the comments for the buffers that are open when this module loads.
for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    local root = vim.api.nvim_buf_is_loaded(buf) and location(buf)
    if root then
        M.ensure(root)
    end
end

return M
