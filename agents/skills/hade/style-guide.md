# Stilguide for hade

Formatet for lenker, ID-er og frontmatter står i [obsidian-format.md](obsidian-format.md). Grensene for ord og kulepunkter står i [SKILL.md](SKILL.md). Her står den redaksjonelle stilen.

## Stikkordsform

- Formatet er `<tema>: <resultat>`. Temaet er en lenke, et repo, et issue eller en kommando.
- Ingen verb i fortid og ingen punktum. «**tmux-resurrect**: økter overlever omstart», ikke «Satte opp tmux-resurrect, så økter overlever en omstart.»
- Ett kulepunkt per tråd. Ingen underpunkter.
- Beskriv sluttilstanden eller det som er lært, ikke stegene dit.
- Ingen antall commits, linjer eller filer. Commit-meldingene står i git.

Eksempler:

```markdown
- **tmux-resurrect**: økter overlever omstart
- [[Feature toggle]]: kill switch-bryter i **app-repo#123**
- `/lint`: tolv ødelagte lenker rettet
- **Outlook**: auto mode blokkerer nøkkelringen
```

## Lenker og noter

- Lag en liste over hvert substantiv, konseptord, teknologinavn og egennavn i kulepunktene, også vanlige fagord som `backend`, `rebase` og `branch`. Slå dem opp i ett kall med `lint.py --oppslag`. Bruk `[[Navn]]` hvis noten finnes, `**Navn**` ellers.
- Anta aldri at en note ikke finnes. Sjekk.
- Har noten et alias som er den naturlige formen, bruk `[[Notatnavn|alias]]`.
- **Personnavn:** sjekk `aliases:` på notatene i `_wiki/Personer/`. Dagsnotatene bruker ofte kortform.
- Skills skrives som kommandoen i backticks: `/lint`.
- `**fet**` bare for navn uten egen note, aldri for ettertrykk.

## GitHub-issues og PR-er

Skriv issue og PR som `**repo#nummer**`, for eksempel `**app-repo#123**`. Det holder kulepunktet kort.

## Tone

- Ingen ros-adjektiver og ingen vurderinger av arbeidet («ryddig», «solid»).
- Ikke bokfør etterspillet av en review-fiks, som renaming eller formatering.
