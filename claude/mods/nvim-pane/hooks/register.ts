import type { Hook, Register } from 'claude-code'

// /vim [file[:line]] selects the nvim pane of this tmux window, or starts nvim
// to the right of Claude. With a file, it opens the file in that nvim.
// /vimdiff [base] shows the changes of the branch of this session in that
// nvim, with the changed files in a panel on the right. Without a base, the
// diff starts at the merge base with the default branch of origin.
// ~/.config/tmux/open-in-nvim.py does the work. "prefix e" in tmux and
// cmd-click on file links in kitty run the same script.
// /vim replaces the built-in /vim. /vim-mode turns vim mode on and off.
export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    await $.command.register({
      name: 'vim',
      description: 'Open nvim in the right tmux pane',
      argumentHint: '[file[:line]]',
      immediate: true,
      isTerminalOnly: true,
    })
    await $.command.register({
      name: 'vimdiff',
      description: 'Show the changes of this branch in nvim in the right tmux pane',
      argumentHint: '[base]',
      immediate: true,
      isTerminalOnly: true,
    })
    await $.command.register({
      name: 'vim-mode',
      description: 'Turn vim mode in the prompt on or off',
      immediate: true,
    })
    return next(e)
  })

  on('command.run', { command: 'vim-mode' }, async $ => {
    const say = (text: string) => ({ text, isTextDisplayOnly: true as const })

    // The /config row for the editor mode. Its key is the panel id.
    const row = (await $.config.list()).find(
      r => r.key === 'editorMode' || /editor mode/i.test(r.label),
    )
    if (!row) return say('/vim-mode: /config has no row for the editor mode.')

    const normal = row.options?.find(option => option !== 'vim') ?? 'normal'
    const value = row.value === 'vim' ? normal : 'vim'
    const result = await $.config.set({ key: row.key, value })
    if ('deny' in result && result.deny) return say(`/vim-mode: ${result.deny}`)
    return say(value === 'vim' ? 'Vim mode is on.' : 'Vim mode is off.')
  })

  on('command.run', { command: 'vim' }, async ($, e) => {
    // The output is for the person. It goes in no request to the model.
    const say = (text: string) => ({ text, isTextDisplayOnly: true as const })

    const script = await openInNvim($)
    if (typeof script === 'string') return say(`/vim:${script}`)

    const argv = [...script]
    const [, path, line] = /^(.+?)(?::(\d+))?$/.exec(e.args.trim()) ?? []
    if (path) argv.push(path, line ? `L${line}` : '')

    const opened = await $.process.run(argv)
    if (opened.exitCode !== 0) {
      return say(`/vim:${opened.stderr.trim() || `open-in-nvim.py stopped with exit code ${opened.exitCode}`}`)
    }
    return say(path ? `Opened ${path} in nvim.` : 'Selected the nvim pane.')
  })

  on('command.run', { command: 'vimdiff' }, async ($, e) => {
    const say = (text: string) => ({ text, isTextDisplayOnly: true as const })

    const script = await openInNvim($)
    if (typeof script === 'string') return say(`/vimdiff: ${script}`)

    const base = e.args.trim()
    const argv = [...script, '--review', ...(base ? ['--base', base] : []), await $.session.cwd()]

    const opened = await $.process.run(argv)
    if (opened.exitCode !== 0) {
      return say(`/vimdiff: ${opened.stderr.trim() || `open-in-nvim.py stopped with exit code ${opened.exitCode}`}`)
    }
    return say(base ? `Showed the changes since ${base} in nvim.` : 'Showed the changes of this branch in nvim.')
  })
}

// Returns the start of the argv for open-in-nvim.py in the tmux window of this
// session, or an error message.
async function openInNvim($: Parameters<Hook<'command.run'>>[0]): Promise<string[] | string> {
  const pane = await $.env.get('TMUX_PANE')
  const home = await $.env.get('HOME')
  if (!pane || !home) return 'this session does not run in a tmux pane.'

  const window = await $.process.run(['tmux', 'display-message', '-p', '-t', pane, '#{window_id}'])
  if (window.exitCode !== 0) return `tmux: ${window.stderr.trim()}`

  return [`${home}/.config/tmux/open-in-nvim.py`, '--window', window.stdout.trim()]
}
