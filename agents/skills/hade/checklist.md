# Sjekkliste for hade

Gå gjennom punktene etter at kulepunktene er skrevet. Rett det som ikke stemmer.

## Innhold

- [ ] Er alle tråder fra commits, økter og dagens notat dekket, eller utelatt med grunn i svaret?
- [ ] Ett kulepunkt per tråd, høyst 8 kulepunkter i denne kjøringen?
- [ ] Ingen tråd som allerede sto under `## Oppsummering`?
- [ ] Beskriver kulepunktet sluttilstanden, ikke veien dit?
- [ ] Ingen antall linjer, filer eller commits?
- [ ] Ikke noe innhold fra en note med `skjermet: true`?

## Form

- [ ] Høyst 10 ord per kulepunkt, talt etter reglene i [SKILL.md](SKILL.md)?
- [ ] `<tema>: <resultat>`, uten verb i fortid og uten punktum?
- [ ] Ingen underpunkter og ingen tagger?

## Plassering

- [ ] Skrevet til dagens notat, `Daily/ÅÅÅÅ-MM-DD ddd.md`, ikke en eldre fil?
- [ ] Kulepunktene står nederst under `## Oppsummering`?
- [ ] Ingen annen tekst i notatet er endret?

## Lenker

- [ ] Alle begreper slått opp med `lint.py --oppslag`? `[[Navn]]` der noten finnes, `**Navn**` ellers.
- [ ] Én lenke per begrep per kulepunkt, ingen lenke til seg selv?
- [ ] Lenker til eldre dagsnotater bruker `[[ÅÅÅÅ-MM-DD ddd#^id|frase]]`, og kulepunktet der har faktisk ID-en?
- [ ] `#` i `C#` og `F#` escapet?

## Språk

- [ ] `sprakrad-check.py` kjørt, og treff i egne kulepunkter vurdert, se [language-pass.md](language-pass.md)?
