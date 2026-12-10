import type { Register } from 'claude-code'

// The skill undeployed shows the output of `undeployed.py --color=never` in a
// code block with the language `undeployed`. This mod draws that block with
// the colours that the script uses in a terminal. The text stays the same, so
// the columns of the boxes stay aligned. Other surfaces show the plain block.

export type Segment = {
  text: string
  color?: string
  bold?: boolean
  dim?: boolean
  // A segment with an href is a hyperlink, drawn with an underline.
  href?: string
}

const BORDER = 'blue'
const ADDED = 'green'
const DELETED = 'red'
const SHA = 'yellow'
const URL_COLOUR = 'cyan'
// The colours of the graph columns, in the sequence that git uses.
const COLUMNS = ['red', 'green', 'yellow', 'blue', 'magenta', 'cyan']

const RULE = /^[┌├└]─*[┐┤┘]$/
const COMMIT = /^([*|/\\_. -]*?) ([0-9a-f]{11})(.*)$/
const EDGES = /^[*|/\\_. -]*$/
const URL = /https:\/\/\S+/
const SHARED = /\s{2}\[[^\]]*\]\s*$/
const COUNTS = /^(\S+)(\s+)(\+\d+) (-\d+)$/
const STATUS = /^(\S+)(\s+)(.*)$/
const WARNING = /^(new migration|warning):/

function group(m: RegExpExecArray, i: number): string {
  return m[i] ?? ''
}

function graph(text: string): Segment[] {
  return [...text].map((c, i) =>
    c === ' ' || c === '*'
      ? { text: c }
      : { text: c, color: COLUMNS[Math.floor(i / 2) % COLUMNS.length] },
  )
}

// The subject, the PR URL and the shared paths after the sha.
function rest(text: string): Segment[] {
  const shared = SHARED.exec(text)
  const main = shared ? text.slice(0, shared.index) : text
  const out: Segment[] = []
  const url = URL.exec(main)
  if (url) {
    out.push({ text: main.slice(0, url.index) })
    out.push({ text: group(url, 0), color: URL_COLOUR, href: group(url, 0) })
    out.push({ text: main.slice(url.index + group(url, 0).length) })
  } else {
    out.push({ text: main })
  }
  if (shared) {
    out.push({ text: group(shared, 0), dim: true })
  }
  return out
}

function header(inner: string): Segment[] {
  const counts = COUNTS.exec(inner)
  if (counts) {
    return [
      { text: group(counts, 1), bold: true },
      { text: group(counts, 2) },
      { text: group(counts, 3), color: ADDED },
      { text: ' ' },
      { text: group(counts, 4), color: DELETED },
    ]
  }
  const status = STATUS.exec(inner)
  if (status) {
    return [{ text: group(status, 1), bold: true }, { text: group(status, 2) }, { text: group(status, 3), dim: true }]
  }
  return [{ text: inner, bold: true }]
}

function body(inner: string): Segment[] {
  if (WARNING.test(inner.trim())) {
    return [{ text: inner, color: DELETED }]
  }
  const commit = COMMIT.exec(inner)
  if (commit) {
    return [
      ...graph(group(commit, 1)),
      { text: ' ' },
      { text: group(commit, 2), color: SHA },
      ...rest(group(commit, 3)),
    ]
  }
  if (EDGES.test(inner)) {
    return graph(inner)
  }
  return [{ text: inner }]
}

/** Split the output of the script into lines of coloured segments. */
export function colour(source: string): Segment[][] {
  const lines = source.replace(/\n+$/, '').split('\n')
  let isHeader = false
  return lines.map(line => {
    if (RULE.test(line)) {
      isHeader = line.startsWith('┌')
      return [{ text: line, color: BORDER }]
    }
    if (line.length >= 4 && line.startsWith('│ ') && line.endsWith(' │')) {
      const inner = line.slice(2, -2)
      const segments = isHeader ? header(inner) : body(inner)
      isHeader = false
      return [{ text: '│ ', color: BORDER }, ...segments, { text: ' │', color: BORDER }]
    }
    isHeader = false
    return [{ text: line }]
  })
}

export const register: Register = on => {
  on('ui.render', { component: 'CodeBlock', props: { language: 'undeployed' } }, ($, e, next) => {
    if (!e.props.isClosed) {
      return next(e)
    }
    const { Box, Link, Text } = $.ui.resolve(e)
    const text = (s: Segment) => (
      <Text color={s.color} weight={s.bold ? 'bold' : undefined} dimColor={s.dim} underline={!!s.href}>
        {s.text}
      </Text>
    )
    return (
      <Box flexDirection="column">
        {colour(e.props.source).map(segments =>
          // A Link cannot be in a Text, so a line with a link is a row of parts.
          segments.some(s => s.href) ? (
            <Box flexDirection="row">
              {segments.map(s => (s.href ? <Link href={s.href}>{text(s)}</Link> : text(s)))}
            </Box>
          ) : (
            <Text wrap="truncate-end">{segments.map(text)}</Text>
          ),
        )}
      </Box>
    )
  })
}
