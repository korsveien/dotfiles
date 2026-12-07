#!/usr/bin/env python3
# sprakrad-check: anglisisme-sjekk i to lag med ulik toleranse.
#
#   TABELL (hard) = enkeltord fra anglisisme-tabellen i ../language-pass.md.
#                   Kuratert, lav falsk-positiv-rate. Flagges alltid.
#   resten (myk)  = slå opp ukjente engelsk-aktige ord mot Språkrådets lister,
#                   Fagord og Bokmålsordboka, og cache svaret i
#                   ../cache/sprakrad-cache.json. Bare forslag.
#
# Oppslagslistene (../cache/*.json) bygges med build-*-cache.py i samme mappe.
#
# Cachen starter tom og bygger seg selv: hvert oppslag skrives tilbake, så et ord
# slås opp live kun ÉN gang. Degraderer stille uten nett (bruker bare cache).
#
# Måling (2026-06-23) viste at brede Språkråd-lister flagger legitim tech-prosa
# (design/server/bug/feedback). Derfor: (a) tett engelsk-signal-heuristikk som
# pre-filter, (b) allowlist av etablerte tech-termer som ALDRI foreslås, (c)
# alt er MYKE forslag — aldri hardt flagg.
#
# Bruk:  python3 sprakrad-check.py <fil.md>
#        python3 sprakrad-check.py --measure <fil.md ...>   # tørrkjør, ingen nett

import sys, os, re, json, subprocess, urllib.parse, html, functools

CACHE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "cache", "sprakrad-cache.json")
# Fagord-cache: hele termlista hentet offline av build-fagord-cache.py. Slås opp
# FØR live-nett — komplett og deterministisk for de ~1500 fagtermene den dekker.
FAGORD = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "cache", "fagord-cache.json")
# Språkrådet avløserord (build-avloserord-cache.py): HØYEST VEKTET — offisiell
# norm-kilde, importord→BM. (IKT)-flagg markerer IT-relevante oppslag.
AVLOSER = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "cache", "avloserord-cache.json")
# Språkrådet datatermliste (build-datatermliste-cache.py): smal, IT-spesifikk
# norm-kilde med definisjon. Også kuratert Språkrådet → slipper is_candidate.
DATATERM = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "cache", "datatermliste-cache.json")
# Anglisismeordboka-cache (build-anglisisme-cache.py): MARKØR «registrert engelsk
# lånord» + rå OCR-kontekst, IKKE en avløser. Komplementær: dekker etablerte
# lånord (bug, feedback, design, review) boka fra 2010 har.
ANGLISISME = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "cache", "anglisisme-cache.json")
MAX_LOOKUPS = 8          # nettbudsjett per kjøring — hooken skal aldri henge
TIMEOUT = 3              # sek per oppslag

# Ord write-lint allerede flagger mekanisk (%anglicism). Hoppes over her så de
# ikke dobbeltrapporteres — det mekaniske laget eier de kuraterte ordene.
WRITELINT_OWNED = set("""
 fix space pattern guidance merit misser revertes mitigering caveat konflatering
 refaktoring veggtid editorial ratio staleness prosafisere prosafiseres
""".split())

# Etablerte tech-termer som ALDRI foreslås (fra language-pass.md «Behold engelsk
# for» + målingens legitime treff). Disse hoppes over selv om de er anglisismer.
ALLOWLIST = set("""
 workaround anti-pattern antipattern retro pain-point callee caller deep module
 walking skeleton happy path fallback passthrough toggle guard remount
 design server bug feedback team interface backlog default case chat live
 software support feature header layout link prompt reset restart scanner
 commit merge rebase branch pull push deploy review release patch hotfix
 frontend backend api rest json string array cache thread debug log
 component render hook props state mock stub fixture wiki repo
""".split())

PRONOUN = set("jeg meg deg seg han hun den det vi de oss dere".split())

# Engelsk-signal: KUN trekk som er sjeldne i norsk. Måling 2026-06-23 viste at
# -ing/-tion/-ment/-ness fanger massevis av norske ord (anbefaling, behandling)
# og dermed er verdiløse — droppet. Beholder bare konsonantklynger og bokstaver
# som norsk nesten aldri bruker. Code-identifikatorer (config, query, script)
# slipper fortsatt gjennom, men de cacher stille som «unknown»/«ok» og er få.
SIG_SUBSTR = ('ck','sh','th','wh','tch','oo','ee','ew','ph')

def is_candidate(w):
    if len(w) < 4 or not w.isascii() or not w.isalpha():
        return False                       # æøå/tall/kort → norsk eller irrelevant
    if w in ALLOWLIST or w in PRONOUN or w in WRITELINT_OWNED:
        return False
    # 'w','x','z','q','c' midt i ordet er sterke engelsk-signaler i norsk prosa
    # (norsk har dem nesten bare i lånord). 'c' unntatt foran 'k' (norsk «-sjekk»
    # skrives ikke slik, men «click» osv. fanges). Krev signal — ellers norsk.
    if any(c in w for c in 'wxqz'):
        return True
    if 'c' in w and 'ck' not in w:
        return True
    if any(s in w for s in SIG_SUBSTR):
        return True
    return False

def strip_noise(text):
    """Fjerner det som ikke er prosa: frontmatter, kode, felter, sitater, lenker,
    kommentarer og blokk-ID-er."""
    text = re.sub(r'\A---\n.*?\n---\n', '', text, flags=re.S)   # YAML-frontmatter
    text = re.sub(r'%%.*?%%', ' ', text, flags=re.S)            # Obsidian-kommentarer
    out = []
    in_code = False
    for line in text.splitlines():
        if re.match(r'\s*(?:-\s*)?```', line):
            in_code = not in_code; continue
        if in_code: continue
        if re.match(r'\s*[\w-]+::', line): continue        # inline-felt som linjestart
        if re.match(r'\s*>\s', line): continue             # blockquote
        line = re.sub(r'`[^`]+`', ' ', line)               # inline-kode
        line = re.sub(r'\[[\w-]+::[^\]]*\]', ' ', line)    # [felt:: verdi]
        line = re.sub(r'\[[^\]]*\]\([^)]*\)', ' ', line)   # markdown-lenke (tekst+url)
        line = re.sub(r'!?\[\[[^\]]+\]\]', ' ', line)      # wikilenke og embed
        line = re.sub(r'(?<!\w)\^[\w-]+\s*$', ' ', line)   # blokk-ID på slutten
        line = re.sub(r'https?://\S+', ' ', line)
        out.append(line)
    return "\n".join(out)


LANGUAGE_PASS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "language-pass.md")

def load_table():
    """Enkeltord fra anglisisme-tabellen i language-pass.md → norsk form.
    Rader med forklaringer, prefiks eller flere ord hoppes over."""
    table = {}
    try:
        with open(LANGUAGE_PASS, encoding='utf-8') as f:
            lines = f.read().splitlines()
    except Exception:
        return table
    started = False
    for line in lines:
        if line.startswith('## Anglisismer'):
            started = True; continue
        if started and line.startswith('## '):
            break
        if not started or not line.startswith('|'):
            continue
        cells = [c.strip() for c in line.strip().strip('|').split('|')]
        if len(cells) < 2:
            continue
        en = cells[0]
        if re.fullmatch(r'[a-zæøå][a-zæøå-]{2,}', en):
            table[en] = cells[1]
    return table

def load_cache():
    try:
        with open(CACHE, encoding='utf-8') as f: return json.load(f)
    except Exception:
        return {}

def load_json(path):
    try:
        with open(path, encoding='utf-8') as f: return json.load(f)
    except Exception:
        return {}

def load_fagord():
    """en_lower → {'nb':..., 'field':...}. Tom dict hvis cachen mangler."""
    try:
        with open(FAGORD, encoding='utf-8') as f: return json.load(f)
    except Exception:
        return {}

def save_cache(c):
    try:
        with open(CACHE, 'w', encoding='utf-8') as f:
            json.dump(c, f, ensure_ascii=False, indent=0, sort_keys=True)
    except Exception:
        pass

def get_json(url):
    # curl framfor urllib: ord.uib.no har et sertifikat urllib avviser
    # (Missing Authority Key Identifier), curl godtar det. curl er dessuten
    # allerede tilgjengelig og whitelistet i dette miljøet.
    out = subprocess.run(["curl", "-sL", "--max-time", str(TIMEOUT),
                          "-A", "Mozilla/5.0", url],
                         capture_output=True, text=True, timeout=TIMEOUT + 2)
    return json.loads(out.stdout)

def lookup(word, fagord):
    """Returner dict: {'verdict': 'ok'|'anglicism'|'unknown', 'norsk': <form|None>}.
       'ok' = finnes i bokmål (la stå). 'anglicism' = ikke i bokmål, Fagord har form.

       Kildevekting (jf. language-pass.md «Kilder ved nye begreper»): i IT-prosa
       vinner IT-fagkilden over allmenn-ordboka — at et ord finnes i Bokmålsordboka
       betyr bare at det er *gyldig* norsk, ikke *riktig fagterm*. Derfor sjekkes den
       lokale Fagord-cachen FØRST; et treff der er en fagterm-anglisisme uansett hva
       Bokmålsordboka sier. Aldri-koblet-til-nett trinn (0) er dessuten gratis."""
    # 0) Lokal Fagord-cache (offline, komplett) — vinner over Bokmålsordboka.
    hit = fagord.get(word)
    if hit and hit.get('nb'):
        return {'verdict': 'anglicism', 'norsk': hit['nb']}
    # 1) Bokmålsordboka: finnes ordet som norsk?
    try:
        d = get_json("https://ord.uib.no/api/articles?w=%s&dict=bm&scope=ei"
                     % urllib.parse.quote(word))
        if d.get('meta', {}).get('bm', {}).get('total', 0) > 0:
            return {'verdict': 'ok', 'norsk': None}
    except Exception:
        return None                                  # nett nede → ikke cache
    # 2) ikke norsk, ikke i cachen → Fagord live for norsk fagterm (fallback)
    try:
        d = get_json("https://fagord.no/api/termliste/s%%C3%%B8k?q=%s"
                     % urllib.parse.quote(word))
        for it in (d if isinstance(d, list) else []):
            if (it.get('en','').lower() == word) and it.get('nb'):
                return {'verdict': 'anglicism', 'norsk': it['nb']}
    except Exception:
        pass
    return {'verdict': 'unknown', 'norsk': None}     # ikke norsk, ingen kjent form

@functools.lru_cache(maxsize=None)
def phrase_re(k):
    return re.compile(r'(?<![\w-])' + re.escape(k) + r'(?![\w-])', re.I)

def main():
    measure = '--measure' in sys.argv
    files = [a for a in sys.argv[1:] if not a.startswith('--')]
    cache = load_cache()
    fagord = load_fagord()
    avloser = load_json(AVLOSER)         # Språkrådet avløserord: importord → {bm, ikt}
    dataterm = load_json(DATATERM)       # Språkrådet datatermliste: en → {bm}
    anglisisme = load_json(ANGLISISME)   # Anglisismeordboka: {verdict, kontekst}

    # Fler-ords/bindestrek-oppslag som per-ord-regexen ALDRI når (den splitter på
    # ikke-bokstav): Språkrådet-fraser («access code»→«tilgangskode») + Fagord-fraser
    # («anti-corruption layer»→«isolasjonslag»). Matches som hele fraser mot ren
    # prosa, lengste først. Språkrådet vinner ved kollisjon (høyest vektet). Disse er
    # spesifikke nok til lav falsk-positiv-rate; enkeltord beholder is_candidate-gaten.
    # Bygges i STIGENDE presedens (senere overskriver tidligere ved samme nøkkel),
    # så sluttprioriteten matcher enkeltord-vektingen: datatermliste > avløserord >
    # Fagord (big data→massedata fra dataterm, ikke stordata fra avløserord).
    phrases = {}
    for k, v in fagord.items():
        if (' ' in k or '-' in k) and v.get('nb'):
            phrases[k] = v['nb']
    for k, v in avloser.items():
        if (' ' in k or '-' in k) and v.get('bm'):
            phrases[k] = v['bm']
    for k, v in dataterm.items():        # høyest presedens ved kollisjon
        if (' ' in k or '-' in k) and v.get('bm'):
            phrases[k] = v['bm']
    phrase_keys = sorted(phrases, key=len, reverse=True)

    table = load_table()
    suggestions, hard, candidates, lookups = [], [], set(), 0
    for fp in files:
        try:
            text = open(fp, encoding='utf-8').read()
        except Exception:
            continue
        if not measure:
            prose = strip_noise(text)
            folded = prose.lower()
            for k in phrase_keys:
                if k.lower() in folded and phrase_re(k).search(prose):
                    suggestions.append((k, phrases[k]))
        for w in re.findall(r'[A-Za-zÆØÅæøå]+', strip_noise(text)):
            wl = w.lower()
            if measure:
                if is_candidate(wl): candidates.add(wl)
                continue
            if wl in ALLOWLIST:               # bevisst «behold engelsk» — respekteres av ALLE kilder
                continue
            if wl in table:                   # hard: kuratert tabell i language-pass.md
                hard.append((wl, table[wl])); continue
            # Kildevekting (lokale cacher først — gratis, deterministiske, bærer
            # oppslaget så utgående nett-kall stagnerer over tid). Begge Språkråd-
            # listene er KURATERT norm og slipper is_candidate-gaten («abort»/«adde»
            # mangler engelsk-signal men er ekte importord):
            #   1) Språkrådet datatermliste — IT-spesifikk, høyest vektet: der de to
            #      norm-listene er uenige gir den den riktige FAGformen for IT-prosa
            #      (big data→massedata, gadget→miniprogram), ikke allmennformen.
            dth = dataterm.get(wl)
            if dth and dth.get('bm'):
                suggestions.append((wl, dth['bm'])); continue
            #   2) Språkrådet avløserord — bredere norm-liste (allment + forbruker-IT).
            avh = avloser.get(wl)
            if avh and avh.get('bm'):
                suggestions.append((wl, avh['bm'])); continue
            # Fagord + Anglisismeordboka er BREDE (alle fagfelt / OCR) og gir
            # kontekst-falske-positiver på vanlige ord uten engelsk-signal («mot»→
            # EU-kontroll (Jus), «port»→portere). Derfor beholder de is_candidate-
            # gaten — den skiller engelsk-aktige ord fra norsk løpetekst.
            if not is_candidate(wl):
                continue
            candidates.add(wl)
            #   3) Fagord — IT-fagterm-avløser
            fhit = fagord.get(wl)
            if fhit and fhit.get('nb'):
                suggestions.append((wl, fhit['nb'])); continue
            #   4) Anglisismeordboka — markør «registrert lånord» + rå kontekst
            ahit = anglisisme.get(wl)
            if ahit and ahit.get('verdict') == 'found':
                suggestions.append((wl, "registrert lånord (Anglisismeordboka): "
                                        + ahit.get('kontekst', ''))); continue
            #   5) live-oppslag (Bokmålsordboka + Fagord live) — dyrt, budsjettert
            v = cache.get(wl)
            if v is None and lookups < MAX_LOOKUPS:
                v = lookup(wl, fagord); lookups += 1
                if v is not None:
                    cache[wl] = v
            if v and v.get('verdict') == 'anglicism':
                suggestions.append((wl, v['norsk']))
    if measure:
        print("kandidater (engelsk-aktige, ikke i allowlist): %d" % len(candidates))
        for c in sorted(candidates): print("  ", c)
        return
    save_cache(cache)
    seen = set()
    for wl, norsk in hard:
        if wl in seen: continue
        seen.add(wl)
        print("  %-16s → bytt til: %s   [tabell]" % (wl, norsk))
    for wl, norsk in suggestions:
        if wl in seen: continue
        seen.add(wl)
        print("  %-16s → vurder norsk form: %s" % (wl, norsk))

if __name__ == '__main__':
    main()
