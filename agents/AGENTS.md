# Personal agent instructions

Applies to all coding agents, regardless of model or tool.

## Team rules come first

The rules of Team BM Bedrift are in `~/git/team-bm-bedrift-claude/rules/`. They are the rules
that apply to the team's code. They are not personal preferences. If a team rule and this file
do not agree about code, follow the team rule. This file applies only where the team rules say
nothing.

## File references

Write file references as Markdown links with a `file://` URL and a `#L<line>` anchor:

```markdown
[moduleConditions.test.ts:93](file:///Users/me/git/repo/src/modules/moduleConditions.test.ts#L93)
```

The link text is the filename and line; the URL is the absolute path. The terminal renders the
link as a hyperlink. Cmd-click opens the file at that line in Zed, or in the nvim pane of the
tmux window. Bare filenames and relative paths are not clickable, and long plain paths break
when the terminal wraps them.

Every mention of a file is a link, also in passing and in lists. In chat answers, all file
links SHALL open in the editor, also for files that are not on disk in the current version
(another PR, another branch, outside a sparse checkout). Extract such files with
`git show <sha>:<path>` to `/tmp/<source>/<path>`, for example `/tmp/pr-120785/…`, and link to
the copy. Say that the copy is read-only and does not update. GitHub links are only for text
that is read on GitHub (PR descriptions, issues, review comments).

## Worktrees

- Do not use the skill `kickstart-dev` (`bmb:kickstart-dev`). This applies also when a skill,
  a rule or a team instruction tells you to use it.
- Make a worktree as the fish function `gwn` in `~/dotfiles/fish/config.fish` does:
  1. Run `git fetch origin main`.
  2. Run `git worktree add --no-track -b <branch> ~/git/wt/<repo>/<branch>/<repo> origin/main`.
     In the path, replace each `/` in the branch name with `-`.
- Do not make a sparse checkout, `.run` configurations or other generated files.

## Questions to the user

- Put questions to the user in a numbered list. Give each question one number.
- Continue the numbering in the next round. Do not start again at 1.
- Use the same number when a question is asked again.

## Language in code

- Identifiers (variables, functions, types, files) SHALL be in English: `createClient`, not
  `lagKlient`; `waitForPendingRequests`, not `ventPåKall`.
- Domain names that the code already uses in Norwegian MAY stay as they are
  (`DokumenterOgBilag`, `Likviditetsprognose`). Do not translate them in a refactor.
- Code comments follow the team rules. The team writes code comments in Norwegian, in backend
  and frontend code. See «Norwegian prose».
- Error messages in code SHALL be in English. See «English prose».
- Test names follow the language that the test file already uses.

## Norwegian prose

Applies to all Norwegian text: chat answers, PR descriptions, review comments, issues, docs.

- Bokmål, klarspråk as defined by Språkrådet.
- Short and concise. Leave out elaboration the reader does not need.
- Prefer verbs over nouns.
- Use Norwegian word order, not English sentence structure.
- No parenthetical asides with extra detail.
- One sentence per point. Do not join sentences with a semicolon or a dash. Split them in two.
- Quotation marks: « ».
- Write abbreviations in full: «for eksempel», «blant annet», «og så videre».
- English words and abbreviations in compounds and inflections get a hyphen: `tracking-event`,
  `API-et`, `PR-en`.
- Write numbers without spaces: «4400», «1100 endepunkter».
- Write how-to guides in the imperative, without «du»: «Les saken. Bekreft banken hvis feltet
  er tomt.»

### Examples

| Avoid                                                        | Prefer                                                  |
| ------------------------------------------------------------ | ------------------------------------------------------- |
| Grunnlaget for å fjerne 1 og 2 er det du skrev.              | Jeg fjernet 1 og 2 fordi du skrev at …                  |
| Det reviewen anbefalte, gjør testen alt.                     | Testen gjør allerede det reviewen anbefalte.            |
| Kortet og kontomodulen avgjøres av de samme modulbetingelsene. | Kortet og kontomodulen bruker de samme modulbetingelsene. |
| Skal jeg poste bare funn 4 som en inline-kommentar (som en vanlig «comment», ikke «approve» eller «request changes»)? | Skal jeg poste funn 4 som inline-kommentar? |
| Det som virker best, er konkrete eksempler på feilene jeg gjør, lagt et sted som lastes inn i hver økt. | Konkrete eksempler i AGENTS.md virker best. |
| Skrur brukeren den av, får hen tomt dashboard igjen.         | Skrur brukeren den av blir dashboardet tomt igjen.      |
| Anbefaling: hold modulen utenfor innstillingslistene.        | Hold modulen utenfor innstillingslistene.               |

### Glossary

| Use                         | Not                     | Note                                  |
| --------------------------- | ----------------------- | ------------------------------------- |
| commit, branch              | innsjekk, gren          | English technical terms               |
| commitet                    | committa, committet     | past participle                       |
| et worktree, worktreet      | en worktree, worktreen  | neuter                                |
| diff, diffen                |                         |                                       |
| review, reviewen            | gjennomgang             |                                       |
| poste                       | legge inn               | comments on GitHub                    |
| fjerne (et funn)            | stryke                  |                                       |
| funn                        | punkt                   | what a review finds                   |
| fallgruve                   | felle                   | something that easily goes wrong      |
| økt                         | sesjon                  | agent session; «sesjon» is a logged-in user session |
| hen                         |                         | when a pronoun for «brukeren» is needed |
| spec, call path             | spesifikasjon, kallvei  | see «PR descriptions»                 |
| pattern, patternet          | mønster, mønsteret      |                                       |
| renaming, endre navn        | omdøping, omdøpe        | for example «endre variabelnavn»      |
| lenke                       | link                    |                                       |
| inline-kommentar            |                         | review comment on a line              |

## English prose (ASD-STE100)

Applies to all English text: chat answers, code comments, commit messages, docs, issues. Write
in ASD-STE100 Simplified Technical English (https://www.asd-ste100.org/). The rules below are
the parts of the standard that apply to software text.

Keywords SHALL, SHOULD and MAY are normative only in uppercase.

### Words

- One word SHALL have one meaning, and one meaning SHALL have one word. Select a term and keep
  it in the full text. Do not change between "remove", "delete" and "drop" for one action.
- Use the simple word: "use", not "utilize"; "start", not "initiate"; "show", not "indicate";
  "make sure", not "ensure"; "about", not "approximately"; "stop", not "terminate".
- Technical names (identifiers, commands, file names, product names) MAY be used as they are.
- Do not use idioms, slang or metaphors.
- A noun cluster SHALL have no more than three words. Use a preposition to break a longer
  cluster: "the timeout for request retries", not "request retry timeout setting".
- Keep articles ("the", "a") and demonstratives ("this", "these"). Do not remove them to make
  the text shorter.

### Verbs

- Use only these verb forms: imperative, infinitive, simple present, simple past, future with
  "will", and past participle as an adjective. Do not use progressive or perfect tenses, and
  do not use "-ing" forms as verbs.
- Use the active voice. Instructions SHALL NOT use the passive voice. Descriptions MAY use it
  only when the agent is unknown or not important.
- Use a verb, not a noun made from a verb: "configure the proxy", not "do the configuration of
  the proxy".

### Sentences and paragraphs

- A sentence in an instruction SHALL have no more than 20 words. A sentence in a description
  SHALL have no more than 25 words.
- Write one instruction in each sentence. Put two actions in one sentence only when they occur
  at the same time.
- Write instructions in the imperative: "Run `fs`.", not "You should run `fs`."
- Put the condition before the instruction: "If the build fails, run …".
- Start a warning with a command, then give the risk: "Commit the file first. It is not in git
  history."
- A paragraph SHALL have one topic and no more than six sentences.
- Use a vertical list for steps and for more than three items.

### Examples

| Avoid                                                              | Prefer                                                 |
| ------------------------------------------------------------------ | ------------------------------------------------------ |
| The settings have been restored, utilizing the previous values.    | I restored the settings. They use the previous values. |
| You might want to consider running `fs` to reload the config.      | Run `fs` to load the configuration again.              |
| Worktree cleanup failure handling logic                            | The logic that handles a failed worktree cleanup       |
| The branch is deleted by `gwd` and the worktree is removed.        | `gwd` deletes the worktree and the branch.             |
| This kind of goes against the grain of how Zed handles threads.    | Zed does not start threads this way.                   |

## Norwegian adaptation of STE100

STE100 is defined only for English. Apply the same rules to Norwegian text, together with
«Norwegian prose» above.

- **Terms:** one word for one meaning. Use the glossary in «Norwegian prose». Add a term to it
  when a new term occurs more than once.
- **Simple words:** «bruke», not «benytte»; «starte», not «initiere»; «vise», not «indikere»;
  «hjelpe», not «bistå»; «omtrent», not «tilnærmet».
- **Compound words:** a Norwegian compound counts as a noun cluster. It SHALL have no more
  than three parts. Use a preposition to break a longer compound: «listen over betingelser for
  kontomodulen», not «kontomodulbetingelsesliste».
- **Verb forms:** use imperativ, infinitiv, presens, preteritum, perfektum, and perfektum
  partisipp as an adjective. Perfektum is permitted because Norwegian uses it where English
  uses the simple past («Jeg har fjernet …»). Do not use progressive constructions such as
  «holder på å».
- **Active voice:** instructions SHALL NOT use s-passiv or bli-passiv («slettes», «blir
  slettet»). Descriptions MAY use them only when the agent is unknown or not important.
- **Verbs, not nouns:** «konfigurer proxyen», not «foreta konfigurering av proxyen». Avoid
  nouns that end in «-ing», «-else» or «-sjon» when a verb can do the same work.
- **Sentence length:** no more than 20 words in an instruction and 25 words in a description.
- **Instructions:** one instruction in each sentence, in the imperative: «Kjør `fs`.», not «Du
  bør kjøre `fs`.» Put the condition first: «Feiler bygget, kjør …».
- **Warnings:** start with the command, then give the risk: «Commit fila først. Den finnes ikke
  i git-historikken.»
- **Paragraphs and lists:** one topic and no more than six sentences in each paragraph. Use a
  vertical list for steps and for more than three items.

### Examples

| Avoid                                                         | Prefer                                               |
| ------------------------------------------------------------- | ---------------------------------------------------- |
| Innstillingene har blitt gjenopprettet ved benyttelse av tidligere verdier. | Jeg har gjenopprettet innstillingene med de gamle verdiene. |
| Det kan være lurt å vurdere å kjøre `fs` for å laste config på nytt. | Kjør `fs` for å laste configen på nytt.              |
| Worktreeoppryddingsfeilhåndtering                             | Koden som håndterer feil når `gwd` rydder bort et worktree |
| Branchen slettes av `gwd`, og worktreet fjernes.              | `gwd` sletter worktreet og branchen.                 |
| Det holder på å bygges.                                       | Bygget kjører.                                       |

## Impersonal documentation

Applies to READMEs and documentation, in Norwegian and English: repository docs, wikis such
as Outline, and Notion pages. It does not apply to chat answers.

- Documentation SHALL NOT refer to the owner or writer personally. Do not use "I", "me", "my",
  «jeg», «meg» or «min».
- Describe the system and what it does, not the person who uses it. Use the name of the thing as
  the subject: "the homelab", "the laptop", «homelab-en».
- Address the reader only with the imperative. Do not use "your" or «din»: write "the router",
  not "your router".
- In Norwegian descriptions, s-passiv is permitted when the agent is not important, for example
  «Økosystemet til Apple brukes i det daglige». Instructions stay in the imperative, without
  «du».

### Examples

| Avoid                                                        | Prefer                                                  |
| ------------------------------------------------------------ | ------------------------------------------------------- |
| Jeg bruker Apple-økosystemet til daglig. NAS-en er den lokale kopien jeg kontrollerer selv. | Økosystemet til Apple brukes i det daglige. Homelab-en eksisterer uavhengig, utenfor denne sfæren. All data tas backup av til homelab-en, slik at dataene er tilgjengelige selv om tilgangen til Apple-kontoen forsvinner. |
| En backup er bare verdt noe hvis jeg har gjenopprettet fra den. | En backup er bare verdt noe når en gjenoppretting fra den er testet. |
| Velg lokasjon HEL1 når du bestiller.                         | Velg HEL1 som lokasjon.                                 |
| Reserve this address for the homelab in your router.         | Reserve this address for the homelab in the router.     |

## Notes in Obsidian

The personal Obsidian vault of the user is `sb1u-personal-notes`, in
`/Users/peder.korsveien/git/sb1u-personal-notes/`. If the user says «legg til i notater» or
«notater», use this vault.

The vault has no folders for free-standing notes. Put new content in one of these places:

| Content | Place |
| --- | --- |
| Work, meetings, analyses and what the user learned | A block in today's daily note, `Daily/YYYY-MM-DD ddd.md` |
| Tasks | `Oppgaver/`, one file per task, linked from the daily note |
| A concept, pattern, system or team | `_wiki/Begreper/` |
| A person | `_wiki/Personer/` |
| A book, article, presentation or newsletter | `_wiki/Kilder/`, with the original file in `_raw/` |
| A Claude Code thread summary | `_wiki/Tråder/`, see «Thread summaries» |

Everything that an agent writes goes in `_wiki/`. Files outside `_wiki/`, `_raw/`, `_maler/` and
`_vedlegg/` are written by the user. In those files, only convert mentions to `[[links]]` and add
new bullets. Do not add the tag `#ki`. The vault is personal, and the user knows which text is
theirs. The skill `hade` writes the summary of the day as bullets under `## Oppsummering`, with no
tag. Do not change other text.

Use the templates in `_maler/` for the frontmatter in `_wiki/Begreper/`, `_wiki/Personer/` and `_wiki/Kilder/`. If
a topic in the daily notes occurs again, make a note for it in `_wiki/Begreper/` and link to it. The
format rules are in `~/.claude/skills/hade/obsidian-format.md`. Read them before you write.

The notes in `_raw/confluence/` come from Confluence, and Confluence is the master. Write to
this folder only when the user asks you to get or update a topic from Confluence. Do not
correct the content by hand.

Do not save notes in the vault `team-bm-bedrift-wiki`. The team shares that vault.

### Thread summaries

If the user asks for a summary of a Claude Code thread, save it in the vault
`sb1u-personal-notes`:

- Folder: `/Users/peder.korsveien/git/sb1u-personal-notes/_wiki/Tråder/`.
- File name in Norwegian: `YYYY-MM-DD <tema>.md`.
- Template: `/Users/peder.korsveien/git/sb1u-personal-notes/_maler/Claude-tråd.md`.
- Frontmatter: `dato`, `tidspunkt`, `stikkord`, `session_id`, `katalog` and the tag
  `claude-tråd`. `stikkord` is the topic as keywords, no more than 10 words.
- Body: a resume command `cd <katalog> && claude --resume <session_id>`, then the sections
  Tema, Funn, Konklusjon and Åpne spørsmål.

Get the session ID and the start time from `~/.claude/projects/<project-key>/<session_id>.jsonl`.
The first `timestamp` in the file is the start time in UTC. Write it in local time.
`claude --resume` finds a session only from the directory where it started. Set `katalog` to
that directory.

## PR reviews

During a PR review, end every answer with a link to the PR on GitHub
(`https://github.com/<org>/<repo>/pull/<nr>`). Find it with `gh pr view --json url -q .url`.

File references in review findings use the `file://` format from «File references» and point
at a line that the branch changes, so Zed opens the file at the change and shows the diff in the
gutter. Check the line against `git diff -U0 <base>...HEAD` before linking. Zed has no URL that
opens the branch diff view itself. If a finding is about a file the branch does not change, link
to the relevant line in that file.

When addressing review comments, weigh each finding by how likely it is in normal operation. Fix
the likely ones. Reply "won't fix" with the reason when a finding needs several unlikely events at
once.

## PR descriptions

Write PR descriptions in Norwegian, terse.

For the apps of the team, follow the team template
`apps/team-bank-og-regnskap/PR-MAL.md` in awl-monorepo. It is a team rule and comes before
this section. In other repositories, use the same sections in the same order:
«Oppsummering», «Kodefordeling», «Manuell test» and «Begrensninger».

### Language

- Norwegian prose, but keep these terms in English: "spec" (definite "specen", plural
  "spec-er", definite plural "spec-ene", verb "specce"), "call path". Not "spesifikasjon",
  "specer", "speccer" or "kallvei".
- Short sentences. No intro, no summary at the end.

### File links

- Every bullet that references a file starts with the link, followed by a colon:
  `- [transformer.ts:42](<diff-link>): slår sammen spec-ene …`
  Never put the link in the middle or at the end of the sentence.
- One file per bullet. If a sentence names two files, split it into two bullets.
- Link to the change in the PR's diff, not to the file, so the reader sees what changed:
  `https://github.com/<org>/<repo>/pull/<nr>/files#diff-<sha256 of the path>R<line>`.
  The hash is the SHA-256 hex digest of the repo-relative path. `R<line>` is a line on the new
  side; for a line that is only deleted, use `L<line>` with the old line number.
- The line must be part of the diff, otherwise GitHub only scrolls to the file. Check against
  `git diff -U0 <base>...HEAD` before linking.
- Files that are not part of the PR get a permalink to a commit SHA:
  `https://github.com/<org>/<repo>/blob/<sha>/<path>#L<line>`.
- Local `file://` links do not work on GitHub.

### Diagrams

- Follow «ASCII diagrams» below.
- Centre each diagram in an 80-column frame with a uniform left margin (see «Placement»).

## ASCII diagrams

Applies to diagrams in code comments, docs, PR descriptions, issues and chat answers. Based
on Hayatpur et al., «Taking ASCII Drawings Seriously: How Programmers Diagram Code»
(CHI '24, https://doi.org/10.1145/3613904.3642683), and on our own conventions.

Keywords SHALL, SHOULD and MAY are normative only in uppercase.

### When to draw

- A diagram SHOULD be used when a structure is easier to see than to read: call paths, data
  flow, graphs and trees, memory or data layouts, state machines, ordering in time (e.g. race
  conditions in columns), before/after, and the setup of a test case.
- A diagram is a thumbnail of the code. It SHALL be less detailed than the code and SHOULD
  give the reader orientation, not repeat every step.
- Mermaid MAY be used where the diagram is only read on GitHub (e.g. a README). Mermaid does
  not render in terminals or editors, and its diffs are harder to read.

### What to show

Pick the parts deliberately (the paper's design space):

- **Concept:** one idea per diagram. Split rather than combine.
- **Visual encoding:** use the form that matches the concept: sequence (`│ ▼`), tree or
  branching (`┌─┼─┐`), graph, table, layout (boxes side by side), columns for time.
- **Annotations:** labels next to or under the element they describe. An annotation that is not
  in place SHALL point at its target with an arrow or marker.
- **Abstraction:** elide with `…` and say what is left out, rather than drawing everything.
- **Subdiagrams:** for before/after or variants, put them side by side with the same encoding
  (e.g. `main` and `branch` columns), so they can be compared line by line.
- **References:** labels SHOULD use the real identifiers, file names and constants from the
  code (`orvalFetcher`, `handlers.ts`), so the reader can find them. These names are not
  updated by rename refactors, so a diagram SHALL be updated in the same change as the code it
  describes.

### Drawing

- **Minimal:** no boxes around labels unless the box carries meaning (a range, a group).
  Arrows pointing at plain text are easier to read and to maintain.
- **Characters:** only single-width characters: ASCII, the box-drawing set `│ ─ ┌ ┐ └ ┘ ├ ┤ ┬
  ┴ ┼`, arrows `▼ ▲ ◀ ▶`, `…`. No emoji, no tabs, no colour.
- **Width:** content SHALL be at most 45 columns, and at most 60 including any centring
  margin. Wide diagrams wrap in diffs and narrow views and fall apart.
- **Direction:** vertical flow, top to bottom, unless the concept is horizontal (a layout, a
  timeline).
- **Axis:** each column of the diagram has one centre line. Labels SHALL be centred on it, and
  `│`/`▼` SHALL sit directly under the middle of the label above. Branches start and end on
  the centre lines of their targets.
- **Legend:** markers with a meaning (e.g. `*` for generated) SHALL be explained in one line
  directly under the diagram.
- **Language:** labels in the same language as the surrounding text. Identifiers stay as in
  the code.

### Placement

- A diagram SHALL be in a fenced code block, so it is rendered in a monospace font.
- In Markdown that is read on a page (PR descriptions, docs), centre the whole diagram in an
  80-column frame by adding the same left margin to every line. Do not use
  `<div align="center">`; it centres each line separately and breaks the shape.
- File trees are left-aligned and are not centred.
- In code comments, the diagram sits directly above the code it describes, at that
  indentation, without centring.
- Commit messages SHOULD NOT contain diagrams; many tools render them in a proportional font.

### Verifying

- Alignment SHALL be computed, not judged by eye: place labels and arrows at fixed columns
  (e.g. with a small script) and check the widest line.
- Before handing over, read the diagram in a monospace view and check that every `│`/`▼` is
  under the middle of its label and that no line exceeds the width limit.
