#!/usr/bin/env python3
# build-fagord-cache: henter HELE Fagord-termlista i ett kall og skriver en lokal
# en→nb-cache (`.claude/cache/fagord-cache.json`) som sprakrad-check.py slår opp i FØR
# live-oppslag. Motivasjon: dagens live-lookup er rate-begrenset (MAX_LOOKUPS=8 per
# kjøring) og treffer kun eksakt `en==word` per nett-kall — stykkevis og nettavhengig.
# Én lokal cache av hele lista gjør Fagord-oppslaget komplett og offline.
#
# Fagord er en Remix-app; /termliste.data returnerer HELE datasettet som en
# turbo-stream (referanse-deduplisert JSON-array). Formatet:
#   - Hele responsen er ett JSON-array `d`.
#   - En record er et objekt der BÅDE nøkler og verdier er indekser inn i `d`:
#     {"_102": 1005}  betyr  { d[102]: d[1005] }  =  {"id": <verdi>}.
#   - `d[6]` er data-objektet {terms: <idx>, subjects: <idx>}; `d[8]` (terms) er en
#     liste av indekser til term-records; `d[10]` (subjects) mapper field-id→navn.
#   - `field` på en record kan være en direkte streng ELLER en indeks til en
#     subject-record {id,name}. Sentinel -5 = undefined (hoppes over).
#
# Kjøres MANUELT/sjelden (som graf-indeksene), ikke i hooken. fagord.no krever nett
# utenfor sandkassen — kjør med sandkassen av.
#
# Bruk:  python3 build-fagord-cache.py            # henter + skriver cache
#        python3 build-fagord-cache.py --dry       # henter + rapporterer, skriver ikke

import sys, os, json, subprocess

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "cache", "fagord-cache.json")
URL = "https://fagord.no/termliste.data"
TIMEOUT = 25

def fetch():
    out = subprocess.run(
        ["curl", "-sL", "--max-time", str(TIMEOUT), "-A", "Mozilla/5.0", URL],
        capture_output=True, text=True, timeout=TIMEOUT + 5)
    return json.loads(out.stdout)

def build(d):
    """Returner {en_lower: nb} for HELE termlista (alle fagfelt)."""
    # subjects: field-id (indeks) → navn
    subjects = {}
    try:
        data_obj = d[6]
        keymap = {int(k[1:]): v for k, v in data_obj.items() if isinstance(k, str) and k.startswith("_")}
        # keymap: d[keyidx]=="subjects" → verdi er indeks til subjects-array
        for keyidx, validx in keymap.items():
            if d[keyidx] == "subjects":
                for si in d[validx]:
                    s = d[si]
                    dec = {d[int(k[1:])]: (d[v] if isinstance(v, int) else v)
                           for k, v in s.items() if isinstance(k, str) and k.startswith("_")}
                    subjects[si] = dec.get("name")
    except Exception:
        pass

    def keyset(v):
        return set(d[int(k[1:])] if isinstance(k, str) and k.startswith("_") else k for k in v)

    def field_of(v):
        for k, val in v.items():
            key = d[int(k[1:])] if isinstance(k, str) and k.startswith("_") else k
            if key == "field":
                if isinstance(val, int) and val in subjects:
                    return subjects[val]
                if isinstance(val, int) and 0 <= val < len(d):
                    x = d[val]
                    return x if isinstance(x, str) else None
                return val
        return None

    pairs, fields = {}, {}
    for v in d:
        if not isinstance(v, dict):
            continue
        if not ({"en", "nb"} <= keyset(v)):
            continue
        dec = {}
        for k, val in v.items():
            key = d[int(k[1:])] if isinstance(k, str) and k.startswith("_") else k
            dec[key] = d[val] if isinstance(val, int) and 0 <= val < len(d) else val
        en, nb = dec.get("en"), dec.get("nb")
        if isinstance(en, str) and isinstance(nb, str) and en.strip() and nb.strip():
            fld = field_of(v)
            pairs[en.lower()] = {"nb": nb, "field": fld if isinstance(fld, str) else None}
            fields[str(fld)] = fields.get(str(fld), 0) + 1
    return pairs, fields

def main():
    dry = "--dry" in sys.argv
    d = fetch()
    if not isinstance(d, list) or len(d) < 10:
        print("FEIL: uventet respons fra Fagord (ikke turbo-stream-array)", file=sys.stderr)
        sys.exit(1)
    pairs, fields = build(d)
    if not pairs:
        print("FEIL: 0 en→nb-par ekstrahert — formatet kan ha endret seg", file=sys.stderr)
        sys.exit(1)
    top = sorted(fields.items(), key=lambda x: -x[1])[:8]
    print(f"Ekstraherte {len(pairs)} en→nb-par. Topp fagfelt: " +
          ", ".join(f"{f}={n}" for f, n in top))
    if dry:
        print("(--dry: skriver ikke)")
        return
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(pairs, f, ensure_ascii=False, indent=0, sort_keys=True)
    print(f"Skrev {os.path.relpath(OUT)}")

if __name__ == "__main__":
    main()
