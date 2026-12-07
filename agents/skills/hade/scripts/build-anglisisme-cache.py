#!/usr/bin/env python3
# build-anglisisme-cache: bygger en lokal oppslags-cache mot Anglisismeordboka
# (Kunnskapsforlaget 2010, digitalisert på nb.no). Rolle KOMPLEMENTÆR til Fagord:
#
#   Fagord              = en→nb AVLØSER for IT-fagtermer (bruk denne norske formen)
#   Anglisismeordboka   = MARKØR «dette er et registrert engelsk lånord» + rå
#                         OCR-kontekst (uttale/bøying/avløser-kommentar). Boka fra
#                         2010 dekker ETABLERTE lånord (bug, feedback, timing,
#                         review, design, server, trigger…), ikke ferske software-
#                         ord (deploy, commit, toggle). OCR-en er upålitelig, så vi
#                         trekker IKKE ut en ren avløser — vi flagger mykt + viser
#                         konteksten, og lar mennesket vurdere.
#
# Kilde: nb.no eksponerer ingen full-tekst-dump, kun et IIIF contentsearch-API som
# gir OCR-tekst med before/after-kontekst per treff. Et ord er et registrert
# OPPSLAGSORD (ikke bare nevnt i brødtekst) når `after` STARTER med uttale i
# klammer + ordklasse: `[uttale] subst.` / `el variant [uttale] verb`. Den strenge
# signaturen forkaster «tjeneste»/«helg» (norske ord nevnt i definisjonstekst).
#
# Cachen lagrer BÅDE treff og bom (verdict found|absent), så et ord aldri søkes to
# ganger — målet er at utgående kall stagnerer og de lokale cachene bærer oppslaget.
# Inkrementell: leser eksisterende cache, søker kun ord som mangler. Nett-budsjett
# per kjøring så den kan kjøres gjentatt til seed-lista er tømt.
#
# Kjøres MANUELT, sandkassen av (api.nb.no krever nett; tilgang fra Norge).
#
# Bruk:  python3 build-anglisisme-cache.py <seed-ordliste.txt> [--budget N]
#        python3 build-anglisisme-cache.py --stats     # vis cache-status

import sys, os, re, json, subprocess, time

HERE = os.path.dirname(os.path.abspath(__file__))
CACHE = os.path.join(HERE, "..", "cache", "anglisisme-cache.json")
BOOK = "URN:NBN:no-nb_digibok_2010072903005"
URL = "https://api.nb.no/catalog/v1/contentsearch/%s/search?q=%s"
TIMEOUT = 10
DEFAULT_BUDGET = 60          # utgående kall per kjøring — kjør flere ganger ved behov

POS = r'(subst|adj|adv|verb|interj|pron|prep|konj)\b'
# Oppslagsord-signatur: after STARTER med (evt. «el variant») [uttale] + ordklasse.
HEADWORD = re.compile(r'^\s*(el\s+\S+\s*)?\[[^\]]*\]\s*' + POS, re.I)

def load():
    try:
        with open(CACHE, encoding='utf-8') as f: return json.load(f)
    except Exception:
        return {}

def save(c):
    with open(CACHE, 'w', encoding='utf-8') as f:
        json.dump(c, f, ensure_ascii=False, indent=0, sort_keys=True)

def search(word):
    """Returner (found, kontekst|None). None-retur (ikke tuppel) = nettfeil, ikke cache."""
    import urllib.parse
    try:
        out = subprocess.run(
            ["curl", "-sL", "--max-time", str(TIMEOUT), "-A", "Mozilla/5.0",
             URL % (BOOK, urllib.parse.quote(word))],
            capture_output=True, text=True, timeout=TIMEOUT + 3)
        d = json.loads(out.stdout)
    except Exception:
        return None
    hits = d.get('hits', []) if isinstance(d, dict) else []
    for h in hits:
        after = h.get('after', '')
        if not HEADWORD.search(after):
            continue
        # `match` må være NØYAKTIG søkeordet (trimmet, uten tegnsetting) — ellers
        # matchet vi et sammensatt oppslagsord som bare INNEHOLDER ordet som ledd
        # («body-guard» for «guard», «dream-team» for «team»). Delstreng-treff på
        # et annet lemma er en falsk positiv.
        m = re.sub(r'[^a-zæøåA-ZÆØÅ-]', '', h.get('match', '')).lower()
        if m != word.lower():
            continue
        # rå OCR-kontekst rundt oppslagsordet — for menneskelig vurdering
        ctx = (h.get('match', '') + after)[:120].strip()
        return (True, re.sub(r'\s+', ' ', ctx))
    return (False, None)

def main():
    if '--stats' in sys.argv:
        c = load()
        found = sum(1 for v in c.values() if v.get('verdict') == 'found')
        print(f"anglisisme-cache: {len(c)} ord ({found} registrert, {len(c)-found} fraværende)")
        return
    budget = DEFAULT_BUDGET
    argv = sys.argv[1:]
    args = []
    i = 0
    while i < len(argv):
        if argv[i] == '--budget':
            budget = int(argv[i + 1]); i += 2; continue
        if argv[i].startswith('--'):
            i += 1; continue
        args.append(argv[i]); i += 1
    if not args:
        print("Bruk: build-anglisisme-cache.py <seed-ordliste.txt> [--budget N]", file=sys.stderr)
        sys.exit(1)

    seed = []
    for fp in args:
        with open(fp, encoding='utf-8') as f:
            seed += [w.strip().lower() for w in f if w.strip()]
    cache = load()
    todo = [w for w in dict.fromkeys(seed) if w not in cache]   # dedup, hopp over kjente
    print(f"seed: {len(seed)}, ukjente i cache: {len(todo)}, budsjett: {budget}")

    done = neterr = 0
    for w in todo:
        if done >= budget:
            print(f"budsjett nådd — {len(todo)-done} ord gjenstår, kjør igjen"); break
        res = search(w)
        if res is None:
            neterr += 1
            if neterr >= 5:
                print("gjentatte nettfeil — avbryter (nett nede?)"); break
            continue
        found, ctx = res
        cache[w] = {'verdict': 'found', 'kontekst': ctx} if found else {'verdict': 'absent'}
        done += 1
        time.sleep(0.25)                                        # snill mot API-et

    save(cache)
    fnd = sum(1 for v in cache.values() if v.get('verdict') == 'found')
    print(f"skrev {os.path.relpath(CACHE)}: {len(cache)} ord ({fnd} registrert), "
          f"{done} nye oppslag denne kjøringen")

if __name__ == '__main__':
    main()
