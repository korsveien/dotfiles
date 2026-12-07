#!/usr/bin/env python3
# build-datatermliste-cache: henter Språkrådets datatermliste (~86 IT-oppslag med
# definisjon/kommentar) og skriver en lokal engelsk→bokmål-cache.
#
# Komplementær til avløserord-cachen: begge er Språkrådet (offisiell norm), men
# datatermlista er SMAL og IT-spesifikk med definisjon. I vektingen ligger den
# rett under Fagord IT-kategori (jf. language-pass.md «Kilder ved nye begreper»).
#
# Hele tabellen ligger statisk i sidens HTML, men med INVERTERT struktur mot
# avløserord: her er bokmål i første <strong> og engelsk i <em>:
#   <tr><td>bokmål: <strong>BM</strong> ... engelsk: <em>EN[, EN2]</em> ...</td></tr>
# Vi parser en→bm (splittér <em> på komma for flere engelske former per rad).
#
# sprakradet.no er i sandkasse-allowlisten; kjør likevel sandkassen av ved behov.
# Regenerer sjelden (lista endres sjelden).
#
# Bruk:  python3 build-datatermliste-cache.py            # henter + skriver
#        python3 build-datatermliste-cache.py --dry       # henter + rapporterer

import sys, os, re, json, html, subprocess

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "cache", "datatermliste-cache.json")
URL = ("https://sprakradet.no/godt-og-korrekt-sprak/"
       "ordlister-og-ordboker/datatermar/")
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
    return re.sub(r'\s+', ' ', html.unescape(re.sub(r'<[^>]+>', ' ', s))).strip()

def build(h):
    rows = re.findall(r'<tr[^>]*>(.*?)</tr>', h, re.S)
    d = {}
    for r in rows:
        bm_m = re.search(r'bokmål:\s*<strong>(.*?)</strong>', r, re.S)
        en_m = re.search(r'engelsk:\s*<em>(.*?)</em>', r, re.S)
        if not (bm_m and en_m):
            continue
        bm = clean(bm_m.group(1))
        if not bm:
            continue
        for en in clean(en_m.group(1)).split(','):
            en = en.strip().lower()
            if en:
                d.setdefault(en, {'bm': bm})     # første form vinner ved duplikat
    return d

def main():
    dry = '--dry' in sys.argv
    h, code = fetch()
    if code != '200':                   # skill nett-/bot-feil fra strukturendring
        print(f"FEIL: HTTP {code} fra sprakradet.no — ikke en strukturendring. "
              "Sjekk User-Agent (403 = bot-filter) eller nett/sandkasse.", file=sys.stderr)
        sys.exit(1)
    if 'bokmål:' not in h:              # kanari: sidens rad-format
        print("FEIL: forventet 'bokmål:'-struktur mangler — siden kan ha endret seg", file=sys.stderr)
        sys.exit(1)
    d = build(h)
    if len(d) < 40:
        print(f"FEIL: kun {len(d)} oppslag parset — HTML-strukturen kan ha endret seg", file=sys.stderr)
        sys.exit(1)
    print(f"Parset {len(d)} datatermer (en→bm).")
    if dry:
        print("(--dry: skriver ikke)")
        return
    with open(OUT, 'w', encoding='utf-8') as f:
        json.dump(d, f, ensure_ascii=False, indent=0, sort_keys=True)
    print(f"Skrev {os.path.relpath(OUT)}")

if __name__ == '__main__':
    main()
