---
name: hade
description: "Oppsummerer arbeidsdagen i stikkord under `## Oppsummering` i dagens notat i Obsidian, med commits fra alle repoer og dagens Claude-økter."
disable-model-invocation: true
allowed-tools: Read, Edit, Write, Glob, Grep, Bash(python3 ~/.claude/skills/hade/scripts/*), Bash(python3 ~/.claude/skills/lint/scripts/*), Bash(LC_ALL=C date:*), Bash(date:*), Bash(git -C:*), Bash(gh pr list:*), Bash(gh pr view:*), Bash(wc:*), Bash(ls:*)
---

# hade

Skillen oppsummerer arbeidsdagen i dagens notat i Obsidian. Den skriver ett kulepunkt per tråd under `## Oppsummering`, i stikkordsform. Skillen skriver rett til notatet uten å be om bekreftelse, og viser etterpå hva den skrev.

Skillen er global. Den virker uansett hvor Claude er startet, og ser aktivitet fra alle repoer og økter.

Formatreglene står i [obsidian-format.md](obsidian-format.md), stilreglene i [style-guide.md](style-guide.md) og språkvasken i [language-pass.md](language-pass.md). Les dem først. Les også loggen, se [feedback-loop.md](feedback-loop.md).

## Grenser

- Høyst **10 ord** per kulepunkt. Endre tallet her for å endre grensen.
- Høyst **8 kulepunkter** per kjøring. Har dagen flere tråder, velg de viktigste.
- `[[Notatnavn]]`, `[[Notatnavn|alias]]` og `**Navn**` teller med ordene som vises.
- I `[[ÅÅÅÅ-MM-DD ddd#^id|frase]]` teller bare `frase`. Lenkemålet og ID-en teller ikke.

## Fremgangsmåte

1. **Finn dagens notat.**

   ```bash
   LC_ALL=C date +'%Y-%m-%d %a'
   ```

   Output er navnet på notatet, for eksempel `2026-12-07 Mon`. Notatet er `<vault>/Daily/<navn>.md`. Vaulten står på første linje i `~/.claude/obsidian-vault.conf`.

2. **Samle aktiviteten.**

   ```bash
   python3 ~/.claude/skills/hade/scripts/dagens-aktivitet.py
   ```

   Scriptet skriver to seksjoner: egne commits i `~/dotfiles` og i alle repoer under `~/git` og `~/worktree`, og Claude-øktene som var aktive i dag. `--dato ÅÅÅÅ-MM-DD` gir en annen dag.

   Hent PR-er for hvert repo med commits i dag:

   ```bash
   gh pr list --author @me --state all --search "updated:>=ÅÅÅÅ-MM-DD" --repo <org/repo>
   ```

   Aktiviteten er grunnlag, ikke ferdig tekst. Forklarer ikke de første promptene hva en økt handlet om, les øktfila. Stien står i outputen. Hopp over økten som kjører `/hade`.

3. **Les dagens notat.** Ta med det brukeren har skrevet under `## Notater`, og oppgaver som er krysset av under `## Oppgaver` eller `## Dagens gjøremål`. Møter under `## Agenda` blir ikke egne tråder. Les også det som står under `## Oppsummering` fra før.

4. **Grupper aktiviteten i tråder.** En tråd er ett repo, ett issue eller ett tema. Flere økter om samme sak er én tråd.
   - Står tråden allerede under `## Oppsummering`, hopp over den.
   - Forstår du ikke en tråd etter å ha lest øktfila, utelat den. Nevn den i svaret til brukeren.

5. **Skriv kulepunktene.** Følg [style-guide.md](style-guide.md):
   - Formatet er `<tema>: <resultat>`. Uten tema holder `<resultat>` alene.
   - Stikkord: ingen verb i fortid og ingen punktum.
   - Beskriv sluttilstanden, ikke veien dit.
   - Bekrefter eller motsier tråden noe fra en tidligere dag, kan kulepunktet lenke til kulepunktet i det eldre dagsnotatet: `[[ÅÅÅÅ-MM-DD ddd#^id|frase]]`. Mangler kulepunktet ID, legg til en, se [obsidian-format.md](obsidian-format.md). Lenk bare når referansen gir noe.

6. **Slå opp lenker.** Lag en liste over hvert begrep, verktøy og egennavn i kulepunktene, og slå dem opp i ett kall:

   ```bash
   python3 ~/.claude/skills/lint/scripts/lint.py --oppslag testing frontend Claude arkitektur
   ```

   Hver linje gir `begrep → notatnavn [aliaser]` eller `INGEN`. Finnes noten, skriv `[[Notatnavn]]` eller `[[Notatnavn|alias]]`. `INGEN` gir `**Navn**`. Tell ordene på nytt etter lenkene.

7. **Skriv til notatet.**
   - Mangler notatet, opprett det med innholdet i `<vault>/_maler/Daily.md`.
   - Mangler `## Oppsummering`, legg overskriften til nederst i notatet.
   - Legg kulepunktene til nederst under `## Oppsummering`, i rekkefølgen trådene skjedde.
   - Endre ikke annen tekst. Brukeren har skrevet resten av notatet.

8. **Språkvask og kontroll.**

   ```bash
   python3 ~/.claude/skills/hade/scripts/sprakrad-check.py "<vault>/Daily/<navn>.md"
   ```

   Rett treff i kulepunktene du skrev, se [language-pass.md](language-pass.md). Rør ikke treff i brukerens tekst. Les notatet på nytt og gå gjennom [checklist.md](checklist.md).

9. **Svar brukeren.** Vis kulepunktene du skrev, og nevn trådene du utelot. Skriv lenken til notatet som `file://`-lenke, med mellomrom i filnavnet som `%20`.

10. **Etter hver retting, oppdater loggen.** Retter brukeren noe etter at notatet er skrevet, følg [feedback-loop.md](feedback-loop.md).

## Notater som er skjermet

Notater med `skjermet: true` i frontmatter, for eksempel samtaler med kunder eller personalsaker, skal ikke gjengis i oppsummeringen. Et kulepunkt kan nevne arbeidet, men ikke innholdet i den skjermede noten. Er du i tvil, utelat tråden.
