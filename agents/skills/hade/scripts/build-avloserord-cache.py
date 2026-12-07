#!/usr/bin/env python3
# build-avloserord-cache: henter Språkrådets offisielle avløserord-liste
# («På godt norsk – avløserord») og skriver en lokal importord→bokmål-cache.
#
# HØYEST VEKTET kilde i språkvasken: Språkrådet er den autoritative norm-kilden for
# norske avløserord. Vektrekkefølge (jf. language-pass.md «Kilder ved nye begreper»):
#   1. Språkrådet avløserord (denne)   — offisiell norm, importord→BM
#   2. Fagord                          — IT-fagtermer
#   3. Anglisismeordboka               — markør «registrert lånord» + kontekst
#   4. Bokmålsordboka                  — kun «er ordet gyldig norsk?»
#
# Hele tabellen ligger statisk i sidens HTML (ingen JS/API trengs): rader på formen
# <tr><td><strong>IMPORTORD</strong></td><td>NN-avløser</td><td>BM-avløser</td></tr>.
# (IKT)-prefiks i avløser-cellen markerer IT-relevante oppslag — bevares som flagg.
#
# sprakradet.no er i sandkasse-allowlisten, men kjør likevel med sandkassen av ved
# behov. Regenerer sjelden (lista endres sjelden).
#
# Bruk:  python3 build-avloserord-cache.py            # henter + skriver
#        python3 build-avloserord-cache.py --dry       # henter + rapporterer

import sys, os, re, json, html, subprocess

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "cache", "avloserord-cache.json")
URL = ("https://sprakradet.no/godt-og-korrekt-sprak/"
       "ordlister-og-ordboker/pa-godt-norsk-avloserord/")
UA = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 Chrome/120 Safari/537.36"
TIMEOUT = 20

def fetch():
    # -A er PÅKREVD: sprakradet.no svarer 403 på forespørsler uten browser-lignende
    # User-Agent, og curls standard (`curl/8.x`) blir avvist. Uten flagget får vi et
    # 103-bytes 403-svar som kanariet under tolker som strukturendring.
    out = subprocess.run(["curl", "-sL", "--max-time", str(TIMEOUT),
                          "-A", UA, "-w", "\n%{http_code}", URL],
                         capture_output=True, text=True, timeout=TIMEOUT + 5)
    body, _, code = out.stdout.rpartition("\n")
    return body, code.strip()

def clean(s):
    s = re.sub(r'<[^>]+>', ' ', s)          # strip tags (f.eks. <a> i «jf. key account manager»)
    return re.sub(r'\s+', ' ', html.unescape(s)).strip()

def build(h):
    rows = re.findall(
        r'<tr>\s*<td>\s*<strong>(.*?)</strong>\s*</td>\s*<td>(.*?)</td>\s*<td>(.*?)</td>\s*</tr>',
        h, re.S)
    d = {}
    for imp, nn, bm in rows:
        imp = clean(imp).lower()
        bm = clean(bm)
        if not imp or not bm:
            continue
        ikt = '(IKT)' in bm or '(IKT)' in clean(nn)
        # dropp (IKT)-prefikset fra selve avløser-teksten, behold som flagg
        bm_clean = re.sub(r'^\(IKT\)\s*', '', bm)
        d[imp] = {'bm': bm_clean, 'ikt': ikt}
    return d

def main():
    dry = '--dry' in sys.argv
    h, code = fetch()
    if code != '200':                   # skill nett-/bot-feil fra strukturendring
        print(f"FEIL: HTTP {code} fra sprakradet.no — ikke en strukturendring. "
              "Sjekk User-Agent (403 = bot-filter) eller nett/sandkasse.", file=sys.stderr)
        sys.exit(1)
    if 'krøllalfa' not in h:            # kanari: kjent første-oppføring (@→krøllalfa)
        print("FEIL: forventet innhold mangler — siden kan ha endret struktur", file=sys.stderr)
        sys.exit(1)
    d = build(h)
    if len(d) < 100:
        print(f"FEIL: kun {len(d)} oppslag parset — HTML-strukturen kan ha endret seg", file=sys.stderr)
        sys.exit(1)
    ikt = sum(1 for v in d.values() if v['ikt'])
    print(f"Parset {len(d)} avløserord ({ikt} med (IKT)-markør).")
    if dry:
        print("(--dry: skriver ikke)")
        return
    with open(OUT, 'w', encoding='utf-8') as f:
        json.dump(d, f, ensure_ascii=False, indent=0, sort_keys=True)
    print(f"Skrev {os.path.relpath(OUT)}")

if __name__ == '__main__':
    main()
