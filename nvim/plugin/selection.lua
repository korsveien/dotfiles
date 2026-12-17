-- In visual mode, v expands the selection to the parent node and V reduces it
-- to the previous child node, as Ctrl-W and Ctrl-Shift-W in IntelliJ.
-- an and in are the defaults of nvim (:help v_an). They use the treesitter
-- parser of the buffer. A buffer without a parser uses selectionRange from LSP.
-- nvim loads this file after init.lua.

vim.keymap.set("x", "v", "an", { remap = true, desc = "Expand selection" })
vim.keymap.set("x", "V", "in", { remap = true, desc = "Reduce selection" })

-- nvim has no JSON parser. tree-sitter-json has one C file, so cc builds the
-- parser into parser/json.so in the plugin directory, which is on
-- 'runtimepath'. The build runs when the parser is missing, and after an
-- update of tree-sitter-json.
local function build_json_parser(path)
    vim.fn.mkdir(path .. "/parser", "p")
    local result = vim.system({
        "cc", "-shared", "-fPIC", "-O2", "-I", path .. "/src",
        path .. "/src/parser.c", "-o", path .. "/parser/json.so",
    }):wait()
    if result.code ~= 0 then
        vim.notify("Cannot build the JSON parser: " .. result.stderr, vim.log.levels.ERROR)
    end
end

vim.api.nvim_create_autocmd("PackChanged", {
    callback = function(ev)
        if ev.data.spec.name == "tree-sitter-json" and ev.data.kind == "update" then
            build_json_parser(ev.data.path)
        end
    end,
})

vim.pack.add({ "https://github.com/tree-sitter/tree-sitter-json" })

local json = vim.pack.get({ "tree-sitter-json" }, { info = false })[1]
if json and vim.fn.filereadable(json.path .. "/parser/json.so") == 0 then
    build_json_parser(json.path)
end
