# Forbedringsloop

Skillen lærer av rettinger. Loggen er `<vault>/.logs/hade-log.md`. Mangler fila, opprett den med overskriften `# Hade-logg` første gang brukeren retter noe.

## Før skriving

Les loggen hvis den finnes. Temaene med høyest teller er feilene som oftest kommer igjen. Sjekk kulepunktene mot dem.

## Etter hver retting

Retter brukeren noe i kulepunktene etter at de er skrevet, gjør dette uten at brukeren ber om det:

1. Slå opp i loggen: `Grep "theme::"` og les kandidatene. Har feilklassen allerede et tema?
2. **Ja:** lag ikke et nytt innslag. Øk `regredert::` med 1 og legg dagens dato til `datoer::`.
3. **Nei:** lag et nytt innslag med malen under.
4. Har et tema regredert tre ganger, skriv en fast regel i `style-guide.md`, `checklist.md` eller `language-pass.md`. Flytt da temaet til en linje i seksjonen «Innarbeidet» nederst i loggen.

Avfei aldri en retting som «allerede dekket» uten å slå opp i loggen først.

## Mal for innslag

```markdown
## theme:: kort-slug-for-feilklassen
regredert:: 1
datoer:: 2026-12-07
- Hva ble rettet: …
- Hvorfor det var feil: …
- Hva jeg gjør neste gang: …
```

## Innarbeidet

Temaer som er flyttet til en fast regel, én linje hver.
