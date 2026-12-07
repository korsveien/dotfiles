# Obsidian-format for hade og lint

Denne fila er den felles kilden for hvordan `/hade` og `/lint` skriver i vaulten. Vaulten ligger der `~/.claude/obsidian-vault.conf` peker, på første linje i fila. Les stien derfra, ikke anta den.

## Mapper

| Mappe | Innhold |
|---|---|
| `Daily/` | Dagsnotater, `ÅÅÅÅ-MM-DD ddd.md`, for eksempel `2026-12-07 Mon.md`. Her skriver `/hade`. |
| `Møter/` | Møtenotater, `ÅÅÅÅ-MM-DD <tittel>.md` |
| `Oppgaver/` | Én fil per oppgave, lenket fra dagsnotatet |
| `_wiki/Begreper/` | Begreper, mønstre, systemer, team og alt annet som ikke er person eller kilde |
| `_wiki/Personer/` | Personer |
| `_wiki/Kilder/` | Bøker, artikler, presentasjoner og nyhetsbrev |
| `_wiki/Tråder/` | Oppsummeringer av Claude Code-tråder |
| `_maler/` | Maler |
| `_raw/` | Originalfiler. `_raw/confluence/` kommer fra Confluence og skal ikke endres for hånd. |
| `_vedlegg/` | PDF-er og andre filer |
| `.logs/` | Skjult for Obsidian. Loggene til skillene, `hade-log.md` og `lint-log.md`. |

Notatnavn er unike i hele vaulten, så lenker skrives uten mappe: `[[Begrep]]`, ikke `[[_wiki/Begreper/Begrep]]`.

## Dagsnotater

Fila heter `Daily/ÅÅÅÅ-MM-DD ddd.md`. Ukedagen er engelsk forkortelse fra `LC_ALL=C date +%a`. Mangler dagens fil, opprett den med innholdet i `_maler/Daily.md`.

Notatet har overskrifter fra malen: `## Agenda`, `## Notater` og `## Oppsummering`. Eldre notater kan også ha `## Oppgaver` eller `## Dagens gjøremål`. Under overskriftene står flate kulepunkter. Underpunkter er rykket inn med én tabulator.

Brukeren har skrevet notatet. Legg bare til nye kulepunkter, og endre ikke annen tekst.

## ID på et kulepunkt og referanser

- **ID på et kulepunkt:** `^kort-id` sist på linja, med mellomrom foran. ID-en inneholder bare `a-z`, `0-9` og `-`. Generer med `python3 -c "import secrets,string;print(''.join(secrets.choice(string.ascii_lowercase+string.digits) for _ in range(6)))"`. Har kulepunktet underpunkter, står ID-en på linja til kulepunktet selv.
- **Vise et kulepunkt fra en eldre dag:** `![[2026-11-05 Thu#^a1b2c3]]` på egen linje.
- **Lenke til et kulepunkt midt i teksten:** `[[2026-11-05 Thu#^a1b2c3|frasen som bærer påstanden]]`.
- **Endre aldri teksten i et kulepunkt du refererer til.** Legg bare til ID-en.

## Lenker og aliaser

- Lenker er `[[Notatnavn]]`. Notatnavnet er filnavnet uten `.md`.
- **Aliaser ligger i frontmatter** som liste: `aliases: [KI, kunstig intelligens]`. Obsidian lenker ikke automatisk via alias. Skriv derfor `[[AI|KI]]` når du vil vise en annen form enn filnavnet.
- **Bøyde former:** `[[bestilling|bestillingene]]` samler lenken på hele ordet. Bruk pipe-formen for bøyning og for norsk form i norsk tekst.
- **I markdown-tabeller** må pipen escapes: `[[AI\|KI]]`.
- **Lenk til overskrift:** `[[Notat#Overskrift]]`. Til et kulepunkt: `[[Notat#^id]]`.
- **Én lenke per begrep per kulepunkt.** Lenk første forekomst i hvert kulepunkt. Lenk ikke sammensetninger på fragmentet (`arkitekturvalg` lenkes ikke til `[[arkitektur]]`) og ikke fete overskrifter.
- **Finnes ikke noten, skriv `**Navn**`** i stedet for en rød lenke.
- **Lenk aldri en note til seg selv.**
- Språket i lenketeksten følger teksten rundt: norsk form i norsk tekst (`[[Kompleksitet|kompleksitet]]`), engelsk kanonisk form i engelske sitater.

Slå opp begreper med `python3 ~/.claude/skills/lint/scripts/lint.py --oppslag begrep1 begrep2 ...`. Det gir kanonisk notatnavn og aliaser for hvert begrep i ett kall, eller `INGEN`.

## Frontmatter (properties)

YAML øverst i notatet, mellom `---`-linjer. Malene i `_maler/` gir feltene for hver notattype.

- **Lenker i frontmatter må stå i anførselstegn:** `forfatter: "[[Ola Nordmann]]"`.
- **`type` er en vanlig tekstverdi, ikke en lenke.** Verdier: `begrep`, `mønster`, `prinsipp`, `praksis`, `programvare`, `metrikk`, `team`, `organisasjon`, `repo`, `person`, `forfatter`, `bok`, `artikkel`, `presentasjon`, `nyhetsbrev`, `oversikt`. Et notat kan ha flere: `type: [mønster, begrep]`.
- Dato er `ÅÅÅÅ-MM-DD`.
- Skriv aldri egne property-navn med mellomrom eller store bokstaver.

## Tagger

`/hade` skriver ingen tagger. Andre tagger i vaulten er inline `#tagg` sist i kulepunktet, eller `tags:` i frontmatter. Bruk små bokstaver og bindestrek, aldri mellomrom.

## Fet, kursiv og kode

- `**fet**` for navn som ikke har egen note: klassenavn, repo, egennavn. Aldri fet for ettertrykk.
- `` `kode` `` for kommandoer, filnavn, identifikatorer og skills (`/lint`).
- `#` rett etter en bokstav i vanlig tekst, som `C#`, escapes: `C\#`.

## Redigering

Rediger med Edit-verktøyet, ikke med sed eller perl. Behold linjeskiftet på slutten av fila. Les fila på nytt etter skriving, og sjekk at innholdet står der og at innrykket er tabulator.
