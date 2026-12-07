# Språkvask

Språkvask for kulepunktene som `/hade` skriver. Reglene gjelder ord, ikke setningsbygning, fordi kulepunktene står i stikkordsform. Legg nye anglisismer til her.

## Anglisismer

| Engelsk / låneord | Norsk |
|---|---|
| fix | fiks |
| space | mellomrom |
| pattern-matching | mønstergjenkjenning |
| guidance | retningslinje |
| fan-out | gjennomgang (eller skriv om) |
| source | kilde- (kildefil, kildeside) |
| parafrasere | omskrive |
| quote-blokk | sitatblokk |
| merit | holder vann |
| re- som prefiks | omskriv («rederiveres» → «utledes på nytt») |
| drifte (gli/bevege seg) | drive |
| håndrulle (om kode) | gjenta / lage selv / skrive for hånd |
| trass i (at) | til tross for (at) |
| pass (en runde) | vask / gjennomgang / runde |
| editorial | redaksjonell |
| kursivere(s) | fremheve(s) / utheve(s) |
| regrediere | brytes igjen / gi en regresjon |
| false positives | falske positiver |
| best praksis | beste praksis |
| misser | overser |
| test-coverage | testdekning |
| reflex-X | uten ettertanke / refleksivt |
| revertes | rulles tilbake / reverseres |
| edge-cases | grensetilfeller |
| mitigering | tiltak |
| catch (substantiv) | funn |
| ratio | forholdet mellom |
| caveat | forbehold |
| konflatering | sammenblanding |
| refaktoring | refaktorering |
| veggtid | tid / faktisk tid / klokketid |
| ingeste / ingestet | legge inn / ta inn / innlemme (skillen heter `/ingest`, handlingen beskrives på norsk) |
| staleness | utdatert / foreldet |
| spot-checke | stikkprøvekontrollere |
| brief (verb) | instruere / gi beskjed |
| prosafisere | skrive om til prosa |
| -issue (i betydningen problem) | -feil / -problem (GitHub-`issue` som egennavn beholdes) |
| persister (om lagring) | varig lagring. Norsk `persistere` betyr «fortsette med» |
| foreldet | utdatert (ordet er selv datert og byråkratisk) |
| stave ut (spell out) | si rett ut / presisere / slå fast |
| gate (om mekanisk sjekk) | vern / sperre. Norsk `gate` betyr street |
| probet / proben | søket / målingen |

**«drifte»** er korrekt norsk i betydningen *operere/vedlikeholde* («drifte et system»), og «i drift» betyr operativt. Endre bare når det betyr *gli fra hverandre* (kan byttes med «gli»): da «drive» (verb) eller «avvik»/«utglidning» (substantiv).

**Falske venner.** Ord som finnes på norsk, men brukes i engelsk betydning. De er farligst fordi de ser norske ut. Sjekk at ordets *norske* betydning er den du mener.

**Svesismer og danismer.** «nåbar» er svensk, ikke norsk: skriv «tilgjengelig» eller «som kan nås». Mistanke-signal er et uvanlig avledet adjektiv på «-bar» som føles norsk. Slå opp i Bokmålsordboka.

**«alt» vs. «allerede».** «alt» er *everything*, «allerede» er *already*. «feilen var alt rettet» skal være «allerede rettet».

## Mekanisk sjekk

`python3 ~/.claude/skills/hade/scripts/sprakrad-check.py <fil.md>` leser fila og skriver forslag. Kjør den på dagens notat etter skriving, og vurder bare treff i kulepunktene `/hade` skrev.

- **`[tabell]`** er enkeltord fra tabellen over. Bytt dem, med mindre ordet står i en sammenheng der det er riktig.
- **Øvrige linjer** er forslag fra Språkrådets datatermliste og avløserord, Fagord, Anglisismeordboka og (for ukjente ord, maks 8 per kjøring) Bokmålsordboka. De er bare forslag. Vurder mot «Behold engelsk for» under.

Skriptet hopper over frontmatter, kode, `[[lenker]]`, `[felt:: verdi]`, sitatlinjer, `%% … %%` og ID-er på kulepunkter. Ord i `ALLOWLIST` i skriptet flagges aldri. Legg nye «behold engelsk»-termer der.

Tabellsjekken leser rader med ett enkeltord i første kolonne. Rader med parentes, prefiks eller flere ord leses ikke og må fanges ved gjennomlesing.

Oppslagslistene ligger i `~/.claude/skills/hade/cache/` og oppdateres manuelt med `build-fagord-cache.py`, `build-avloserord-cache.py`, `build-datatermliste-cache.py` og `build-anglisisme-cache.py <ordliste.txt>` i `scripts/`. De krever nettilgang. Kjør dem ikke oftere enn nødvendig.

## Kilder ved nye begreper

Når du mynter en norsk form, eller bruker en du ikke har verifisert, slå opp i stedet for å gjette. Den innarbeidede formen er farligst, fordi den føles riktig. Rekkefølge, første treff vinner:

1. [Språkrådets datatermliste](https://sprakradet.no/godt-og-korrekt-sprak/ordlister-og-ordboker/datatermar/): offisiell norm og IT-spesifikk.
2. [Språkrådets avløserord](https://sprakradet.no/godt-og-korrekt-sprak/ordlister-og-ordboker/pa-godt-norsk-avloserord/): finnes det en sanksjonert norsk form? Dekker ikke utviklerjargong.
3. [Fagord termliste](https://fagord.no/termliste): bredest på IT. Live-oppslag: `https://fagord.no/api/termliste/søk?q=<term>`.
4. [Anglisismeordboka](https://www.nb.no/items/URN:NBN:no-nb_digibok_2010072903005): markør for registrerte lånord, svakest for moderne software-ord.
5. [Bokmålsordboka](https://ordbokene.no/): bekrefter bare at ordet er godkjent norsk, ikke at det er riktig IT-term. Er ordet oppført, skal det stå.

Sjekk også at ordet du vil bytte ut faktisk er en anglisisme: `adressere` er korrekt bokmål.

## Behold engelsk for

- Tekniske egennavn (`react/no-unstable-nested-components`).
- Etablerte termer uten god norsk variant: «anti-pattern», «workaround», «retro», «pain-point», «deep module», «walking skeleton».

## Andre språkregler

Tvilstilfeller utenfor lista: [Språkrådets rettskriving og grammatikk](https://sprakradet.no/godt-og-korrekt-sprak/rettskriving-og-grammatikk/).

- **Liten forbokstav etter kolon.** Kulepunktene står i stikkordsform: «**tmux-resurrect**: økter overlever omstart».
- **Ingen oppdiktede ord.** Høres det teknisk ut men er ikke et reelt norsk ord, bruk en ordinær formulering.
- **Særskriving:** norske sammensetninger skrives i ett. «testdata», «brukergrensesnitt». Les høyt: ett trykk er ett ord. Engelske flerordstermer beholdes («walking skeleton»).
- **Mistanke-test for «-ering»:** er ordet bygget ved å bytte «-ation» til «-ering», sjekk at det er reelt norsk.
- **Kalkeringer:** sammensatte ord oversatt ledd for ledd (veggtid ← wall-clock time) gir ikke mening uten engelsk fagkontekst. Finnes det et etablert norsk uttrykk, eller holder et enklere ord?
- **Vage lokasjonsord** («mappen», «appen», «teamet») kan ofte strammes inn med en lenke til noten.
- **Lenkespråk følger teksten rundt:** norsk form i norsk tekst (`[[Arkitektur|arkitektur]]`), engelsk kanonisk form i engelske sitater. Bland aldri språk i samme kulepunkt.
