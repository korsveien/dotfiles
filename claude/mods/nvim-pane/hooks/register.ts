import type { Register } from 'claude-code'

// /vim [file[:line]] selects the nvim pane of this tmux window, or starts nvim
// to the right of Claude. With a file, it opens the file in that nvim.
// ~/.config/tmux/open-in-nvim.py does the work. "prefix e" in tmux and
// cmd-click on file links in kitty run the same script.
export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    await $.command.register({
      name: 'vim',
      description: 'Open nvim in the right tmux pane',
      argumentHint: '[file[:line]]',
      immediate: true,
      isTerminalOnly: true,
    })
    return next(e)
  })

  on('command.run', { command: 'vim' }, async ($, e) => {
    // The output is for the person. It goes in no request to the model.
    const say = (text: string) => ({ text, isTextDisplayOnly: true as const })

    const pane = await $.env.get('TMUX_PANE')
    const home = await $.env.get('HOME')
    if (!pane || !home) return say('/vim: this session does not run in a tmux pane.')

    const window = await $.process.run(['tmux', 'display-message', '-p', '-t', pane, '#{window_id}'])
    if (window.exitCode !== 0) return say(`/vim: tmux: ${window.stderr.trim()}`)

    const argv = [`${home}/.config/tmux/open-in-nvim.py`, '--window', window.stdout.trim()]
    const [, path, line] = /^(.+?)(?::(\d+))?$/.exec(e.args.trim()) ?? []
    if (path) argv.push(path, line ? `L${line}` : '')

    const opened = await $.process.run(argv)
    if (opened.exitCode !== 0) {
      return say(`/vim: ${opened.stderr.trim() || `open-in-nvim.py stopped with exit code ${opened.exitCode}`}`)
    }
    return say(path ? `Opened ${path} in nvim.` : 'Selected the nvim pane.')
  })
}
