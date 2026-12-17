import { execFile } from "node:child_process"
import { homedir } from "node:os"
import { Plugin } from "@opencode/plugin/tui"
import type { Context } from "@opencode/plugin/tui"

// /editor [file[:line]] selects the nvim pane of this tmux window, or starts
// nvim to the right of OpenCode. With a file, it opens the file in that nvim.
// /vim [base] shows the changes of the branch of this session in that
// nvim, with the changed files in a panel on the right. Without a base, the
// diff starts at the merge base with the default branch of origin.
// OpenCode also has a built-in /editor. Ctrl+X E edits the prompt in $EDITOR.
// ~/.config/tmux/open-in-nvim.py does the work. The Claude Code mod in
// ~/dotfiles/claude/mods/nvim-pane does the same for Claude Code.
export default Plugin.define({
  id: "peder.nvim-pane",
  setup(context) {
    context.keymap.layer(() => ({
      mode: "global",
      commands: [
        {
          id: "nvim-pane.editor",
          title: "Open nvim in the right tmux pane",
          group: "nvim",
          palette: true,
          slash: { name: "editor", arguments: true },
          run: input => editor(context, args(input, "editor")),
        },
        {
          id: "nvim-pane.vim",
          title: "Show the changes of this branch in nvim",
          group: "nvim",
          palette: true,
          slash: { name: "vim", arguments: true },
          run: input => vim(context, args(input, "vim")),
        },
      ],
    }))
  },
})

async function editor(context: Context, input: string) {
  const script = await openInNvim()
  if (typeof script === "string") return say(context, `/editor: ${script}`, "error")

  const argv = [...script]
  const [, path, line] = /^(.+?)(?::(\d+))?$/.exec(input) ?? []
  if (path) argv.push(path, line ? `L${line}` : "")

  const opened = await run(argv, sessionDirectory(context))
  if (opened.code !== 0) return say(context, `/editor: ${failure(opened)}`, "error")
  say(context, path ? `Opened ${path} in nvim.` : "Selected the nvim pane.")
}

async function vim(context: Context, base: string) {
  const script = await openInNvim()
  if (typeof script === "string") return say(context, `/vim: ${script}`, "error")

  const directory = sessionDirectory(context)
  if (!directory) return say(context, "/vim: this session has no directory.", "error")

  const argv = [...script, "--review", ...(base ? ["--base", base] : []), directory]
  const opened = await run(argv, directory)
  if (opened.code !== 0) return say(context, `/vim: ${failure(opened)}`, "error")
  say(context, base ? `Showed the changes since ${base} in nvim.` : "Showed the changes of this branch in nvim.")
}

// Returns the start of the argv for open-in-nvim.py in the tmux window of
// this TUI, or an error message. The TUI runs in the tmux pane, so TMUX_PANE
// is set.
async function openInNvim(): Promise<string[] | string> {
  const pane = process.env.TMUX_PANE
  if (!pane) return "OpenCode does not run in a tmux pane."

  const window = await run(["tmux", "display-message", "-p", "-t", pane, "#{window_id}"])
  if (window.code !== 0) return `tmux: ${window.stderr.trim()}`

  return [`${homedir()}/.config/tmux/open-in-nvim.py`, "--window", window.stdout.trim()]
}

// The directory of the open session, or of the TUI when no session is open.
function sessionDirectory(context: Context): string | undefined {
  const route = context.ui.router.current()
  if (route.type === "session") {
    const directory = context.data.session.get(route.sessionID)?.location.directory
    if (directory) return directory
  }
  return context.location?.directory ?? context.data.location.default()?.directory
}

// The slash input can include the command name. Remove it.
function args(input: string | undefined, name: string): string {
  return (input ?? "").trim().replace(new RegExp(`^/${name}\\b`), "").trim()
}

function say(context: Context, message: string, variant: "success" | "error" = "success") {
  context.ui.toast.show({ message, variant })
}

function failure(result: { code: number; stderr: string }): string {
  return result.stderr.trim() || `open-in-nvim.py stopped with exit code ${result.code}`
}

function run(argv: string[], cwd?: string): Promise<{ code: number; stdout: string; stderr: string }> {
  return new Promise(resolve => {
    execFile(argv[0], argv.slice(1), { cwd }, (error, stdout, stderr) => {
      const code = error ? (typeof error.code === "number" ? error.code : 1) : 0
      resolve({ code, stdout, stderr: stderr || error?.message || "" })
    })
  })
}
