---
name: lint
description: "Helsesjekk av Obsidian-vaulten: finner ulenkede omtaler, ødelagte lenker, aliaser som ikke er lenket riktig, manglende frontmatter og foreldreløse notater, og foreslår rettinger. [modell: Sonnet]"
disable-model-invocation: true
allowed-tools: Read, Edit, Write, AskUserQuestion, Agent, Glob, Grep, Bash(python3 ~/.claude/skills/lint/scripts/*), Bash(date:*), Bash(ls:*), Bash(wc:*)
---

# Lint

> *lint* — vault-vedlikehold. Ingen ny kunnskap, bare konsistens. Gjør ulenkede omtaler og fet-fallback om til `[[lenker]]` der noten finnes, foreslår aliaser, og rydder opp i motsetninger.

`/hade` slår opp begreper med `lint.py --oppslag`. `lint` tilfører ingenting, den justerer det som er der så vaulten forblir en graf og ikke en samling notater.

Formatreglene står i [../hade/obsidian-format.md](../hade/obsidian-format.md). Les dem først.

## Kjerneprinsipper

1. **Aldri skriv ny prosa.** Lint endrer representasjon (`X` → `[[X]]`), legger til alias eller flagger. Aldri nye seksjoner, eksempler eller forklaringer.
2. **Idempotent.** Gjentatte kjøringer gir samme resultat. Er en lenke satt, finnes den ikke som ulenket lenger.
3. **Trygg-først.** I tvil: rapporter heller enn å endre. En lenke som ikke skulle vært der, støyer i backlinks og må fjernes for hånd.
4. **Ingen automatisk redigering.** `lint.py` leser bare. Du gjør rettingene med Edit, etter at brukeren har godkjent dem, gruppert per kategori.
5. **Én lenke per begrep per kulepunkt.** Lenk første forekomst i hvert kulepunkt, ikke flere i samme kulepunkt. Forskjellige kulepunkter lenkes hver for seg. Ikke lenk sammensetninger på fragmentet (`arkitekturvalg`) og ikke fete overskrifter.
6. **Kildenotater er beskyttet.** Notater med `lint: skip` i frontmatter skannes ikke. Sett det på kildenotater (`bok`, `artikkel`, `presentasjon`) som er gjenfortelling av eksterne kilder, der høy lenketetthet blir støy. Nevnes de eksplisitt med `--filer`, skannes de likevel.

## Hva lint rører aldri

- Frontmatter (properties), unntatt å legge til `aliases` etter godkjenning.
- Kodeblokker og inline-kode.
- Ordrette sitater (`>`-blokker).
- URL-er, markdown-lenker `[tekst](url)` og GitHub-issue-titler.
- Eksisterende `[[lenker]]`, tagger og ID-er på kulepunkter (`^id`).
- Notater med `skjermet: true`: lenk aldri *til* dem fra prosa, og skann dem ikke.
- Selvreferanser.

## Fremgangsmåte

### 1. Kjør rapporten

```bash
python3 ~/.claude/skills/lint/scripts/lint.py                    # hele vaulten
python3 ~/.claude/skills/lint/scripts/lint.py --filer "Daily/2026-11-11 Wed.md" _wiki/Begreper/Testing.md
python3 ~/.claude/skills/lint/scripts/lint.py --kategori ulenket  # én kategori
```

Rapporten har åtte kategorier:

| Kategori | Betyr | Typisk retting |
|---|---|---|
| `ødelagt-lenke` | `[[X]]` peker på en note som ikke finnes | Rett skrivefeil, lag noten, eller gjør lenken om til `**X**` |
| `alias-lenke` | `[[alias]]` der alias bare finnes i frontmatter. Obsidian lenker ikke via alias | Bytt til `[[Notatnavn\|alias]]` |
| `ulenket` | Notenavn eller alias står som vanlig tekst | `[[Notatnavn]]` eller `[[Notatnavn\|form]]`, én per kulepunkt |
| `fet-skygger-note` | `**X**` der det nå finnes en note X | Bytt til `[[X]]` |
| `foreldreløs` | Ingen andre notater lenker hit | Lenk fra et relevant sted, eller la stå. Nye notater og tagg-lignende notater er ikke feil |
| `mangler-type` | Note i `_wiki/Begreper/`, `_wiki/Kilder/` eller `_wiki/Personer/` uten `type:` | Foreslå type fra lista i [../hade/obsidian-format.md](../hade/obsidian-format.md) |
| `alias-kollisjon` | Et alias er likt et annet notatnavn eller alias | Fjern eller presiser det ene aliaset |
| `pipe-i-tabell` | `[[A\|B]]` i en tabellrad uten escape | Skriv `[[A\\|B]]` |

Siste linje er `### TOTALER: N`. Første kjøring på en vault som ikke har vært gjennom lint gir mange forslag.

### 2. Vurder per treff

Skript-treffene er kandidater, ikke fasit. Vurder hver:

- **Ulenket:** er dette en omtale av begrepet, eller et vanlig ord som tilfeldigvis er likt (`test`, `review`, `Go`)? Er det en omtale, lenk. Er det tvetydig, spør.
- **Norsk form:** i norsk prosa foretrekkes norsk alias: `[[Kompleksitet|kompleksitet]]` framfor `[[complexity]]`. I engelske sitater brukes engelsk kanonisk navn. Bland ikke inni samme setning. Behold engelsk når aliaset er en anglisisme uten god norsk form (`deep module`, `walking skeleton`).
- **Foreldreløs:** de fleste er ikke feil. Nevn dem, men foreslå bare lenking der det finnes en naturlig kilde.
- **Mange treff på samme form** (for eksempel «KI» fem ganger i prosa mens noten heter «AI»): foreslå `aliases: [KI]` på noten. Alias legges til først etter godkjenning.

### 3. Vis og bekreft

Vis forslagene gruppert per kategori, med fil:linje, før og etter. Spør om hva som skal rettes. Ved mange treff: godkjenn en kategori om gangen. Ikke skriv før brukeren har bekreftet.

### 4. Rett og kontrollér

Rett med Edit, én fil om gangen, uten å røre noe utenfor treffet. Kjør `lint.py --filer <fil>` på de rettede filene til de er rene (idempotens). Les en rettet fil på nytt og sjekk at innholdet er intakt.

### 5. Logg

Retter brukeren noe du foreslo, eller avviser et forslag, loggfør det i `<vault>/.logs/lint-log.md` (opprett med overskriften `# Lint-logg` hvis den mangler). Bruk samme innslagsformat som [../hade/feedback-loop.md](../hade/feedback-loop.md): slå opp tema først, løft telleren hvis det finnes. Tilbakevendende falske positiver (ord som ikke skal lenkes) kan legges i `lint: skip` på notatet de gjelder, eller som en note-spesifikk regel her.

## Når skanningen bør delegeres

Full vault-lint over mange hundre notater kan fylle konteksten. Er `TOTALER` over ca. 150, vurder en `Explore`-subagent som grupperer treffene per kategori og fil. Vurderingen i steg 2 og rettingene hører uansett hjemme i hovedagenten.

## Vedlikehold av konvensjoner

Oppdager du en feilklasse som går igjen, skal regelen inn i [../hade/obsidian-format.md](../hade/obsidian-format.md) eller [../hade/language-pass.md](../hade/language-pass.md), ikke i en lokal kopi.
