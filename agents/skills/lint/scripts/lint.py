#!/usr/bin/env python3
"""Helsesjekk av Obsidian-vaulten. Leser bare, skriver aldri.

Bruk:
    lint.py                       full rapport over hele vaulten
    lint.py --filer A.md B.md     bare disse filene (indeksen bygges fortsatt over hele vaulten)
    lint.py --kategori K [K...]   bare utvalgte kategorier (se KATEGORIER)
    lint.py --oppslag begrep ...  slå opp begreper: kanonisk notatnavn og aliaser, eller INGEN
    lint.py --json                maskinlesbar rapport

Vault-stien leses fra ~/.claude/obsidian-vault.conf.
Notater med `lint: skip` i frontmatter hoppes over i full skanning (kildenotater
beskyttes slik), men skannes når de nevnes eksplisitt med --filer. De kan alltid være lenkemål.
"""

import argparse
import json
import re
import sys
from collections import defaultdict
from pathlib import Path

CONF = Path.home() / ".claude" / "obsidian-vault.conf"
SKIP_DIRS = {"_vedlegg", "_maler", "_raw"}
WIKI_DIR = "_wiki"  # Begreper/, Kilder/ and Personer/ are inside this folder
KATEGORIER = [
    "ødelagt-lenke", "alias-lenke", "ulenket", "fet-skygger-note",
    "foreldreløs", "mangler-type", "alias-kollisjon", "pipe-i-tabell",
]
MIN_NAVN = 4  # korteste navn/alias som søkes etter i prosa
NAVN_CASE_SENSITIV_UNDER = 6  # korte navn og akronymer matches med eksakt casing

FM_RE = re.compile(r"\A---\n(.*?)\n---\n?", re.S)
LINK_RE = re.compile(r"!?\[\[([^\]\n]+?)\]\]")
CODE_FENCE_RE = re.compile(r"^(```|~~~)")
INLINE_CODE_RE = re.compile(r"`[^`\n]*`")
MDLINK_RE = re.compile(r"\[[^\]\n]*\]\([^)\n]*\)")
URL_RE = re.compile(r"https?://\S+")
TAG_RE = re.compile(r"(?<![\w/])#[\w/æøåÆØÅ-]+")
BOLD_RE = re.compile(r"\*\*([^*\n]+)\*\*")
BLOCKID_RE = re.compile(r"\s\^[a-z0-9-]+\s*$")


def vault_path() -> Path:
    try:
        return Path(CONF.read_text().strip().splitlines()[0]).expanduser()
    except (OSError, IndexError):
        sys.exit(f"FEIL: finner ikke vault-sti i {CONF}")


def parse_frontmatter(text: str) -> tuple[dict, str]:
    """Minimal YAML: `nøkkel: verdi`, `nøkkel: [a, b]` og blokklister. Returnerer (felt, resten)."""
    m = FM_RE.match(text)
    if not m:
        return {}, text
    fm: dict = {}
    key = None
    for ln in m.group(1).splitlines():
        if re.match(r"^\s+-\s+", ln) and key:
            fm.setdefault(key, [])
            if isinstance(fm[key], list):
                fm[key].append(ln.split("-", 1)[1].strip().strip("\"'"))
            continue
        km = re.match(r"^([\w-]+):\s*(.*)$", ln)
        if not km:
            continue
        key, val = km.group(1), km.group(2).strip()
        if val.startswith("[") and val.endswith("]"):
            fm[key] = [v.strip().strip("\"'") for v in val[1:-1].split(",") if v.strip()]
        elif val == "":
            fm[key] = []
        else:
            fm[key] = val.strip("\"'")
    return fm, text[m.end():]


def as_list(v) -> list[str]:
    if v is None:
        return []
    return v if isinstance(v, list) else [v]


class Note:
    def __init__(self, path: Path, root: Path):
        self.path = path
        self.rel = path.relative_to(root)
        self.name = path.stem
        text = path.read_text(errors="replace")
        self.fm, self.body = parse_frontmatter(text)
        self.fm_lines = text.count("\n") - self.body.count("\n")
        self.aliases = [a for a in as_list(self.fm.get("aliases") or self.fm.get("alias")) if a]
        self.types = as_list(self.fm.get("type"))
        self.skip = str(self.fm.get("lint", "")).lower() == "skip"
        self.shielded = str(self.fm.get("skjermet", "")).lower() == "true"


def load_vault(root: Path) -> dict[str, Note]:
    notes: dict[str, Note] = {}
    for p in sorted(root.rglob("*.md")):
        parts = p.relative_to(root).parts
        if any(x.startswith(".") for x in parts) or parts[0] in SKIP_DIRS:
            continue
        notes[p.stem] = Note(p, root)
    return notes


def build_lookup(notes: dict[str, Note]) -> dict[str, str]:
    lk: dict[str, str] = {}
    for n in notes.values():
        lk.setdefault(n.name.lower(), n.name)
    for n in notes.values():
        for a in n.aliases:
            lk.setdefault(a.lower(), n.name)
    return lk


def prose_lines(note: Note):
    """Gir (linjenr, tekst) for prosa, med kode, lenker, URL-er, tagger og blokk-ID-er maskert."""
    in_code = False
    for i, ln in enumerate(note.body.splitlines(), start=note.fm_lines + 1):
        if CODE_FENCE_RE.match(ln.strip()):
            in_code = not in_code
            continue
        if in_code or ln.lstrip().startswith(">"):
            continue
        s = INLINE_CODE_RE.sub(lambda m: " " * len(m.group()), ln)
        s = LINK_RE.sub(lambda m: " " * len(m.group()), s)
        s = MDLINK_RE.sub(lambda m: " " * len(m.group()), s)
        s = URL_RE.sub(lambda m: " " * len(m.group()), s)
        s = TAG_RE.sub(lambda m: " " * len(m.group()), s)
        s = BLOCKID_RE.sub("", s)
        if re.match(r"^\s*[\w-]+::", s):  # inline-felt
            continue
        yield i, s


def link_target(raw: str) -> str:
    t = raw.split("|", 1)[0].split("#", 1)[0].strip()
    return t.rsplit("/", 1)[-1]


def compile_terms(notes: dict[str, Note]):
    terms = []
    for n in notes.values():
        forms = {n.name, *n.aliases}
        for f in forms:
            if len(f) < MIN_NAVN or f.isdigit() or re.fullmatch(r"\d{4}-\d\d-\d\d", f):
                continue
            flags = 0 if len(f) < NAVN_CASE_SENSITIV_UNDER or f.isupper() else re.I
            rx = re.compile(r"(?<![\w\[/-])" + re.escape(f) + r"(?![\w\]-])", flags)
            terms.append((f, n.name, rx))
    terms.sort(key=lambda t: -len(t[0]))
    return terms


def scan(notes, targets, lookup, explicit=False):
    out: dict[str, list] = defaultdict(list)
    inbound: dict[str, int] = defaultdict(int)
    for n in notes.values():
        for m in LINK_RE.finditer(n.body):
            t = link_target(m.group(1))
            if t in notes and t != n.name:
                inbound[t] += 1
    terms = compile_terms(notes)
    for n in targets:
        if n.skip and not explicit:
            continue
        loc = lambda ln: f"{n.rel}:{ln}"
        # ødelagte lenker, alias-lenker, pipe i tabell
        for i, ln in enumerate(n.body.splitlines(), start=n.fm_lines + 1):
            for m in LINK_RE.finditer(ln):
                raw = m.group(1)
                t = link_target(raw)
                if not t:
                    continue
                if t not in notes and not (n.path.parent / t).exists():
                    if t.lower() in lookup and lookup[t.lower()] != t:
                        out["alias-lenke"].append(
                            f"{loc(i)}  [[{raw}]] → bruk [[{lookup[t.lower()]}|{t}]]")
                    elif "." not in t:  # vedlegg som bilder/pdf hoppes over
                        out["ødelagt-lenke"].append(f"{loc(i)}  [[{raw}]]")
                if ln.lstrip().startswith("|") and "|" in raw and "\\|" not in m.group(0):
                    out["pipe-i-tabell"].append(f"{loc(i)}  [[{raw}]] trenger \\|")
        # ulenket omtale: første treff per linje (blokk)
        own = {n.name.lower(), *(a.lower() for a in n.aliases)}
        for i, s in prose_lines(n):
            if not s.strip():
                continue
            already = {m.group(1).lower() for m in LINK_RE.finditer(n.body.splitlines()[i - n.fm_lines - 1])}
            used = set()
            for form, canon, rx in terms:
                if form.lower() in own or canon in used:
                    continue
                if canon.lower() in already or canon.lower() in {link_target(a) .lower() for a in already}:
                    continue
                m = rx.search(s)
                if m:
                    used.add(canon)
                    ctx = n.body.splitlines()[i - n.fm_lines - 1].strip()[:90]
                    out["ulenket"].append(f"{loc(i)}  «{m.group()}» → [[{canon}]]  | {ctx}")
            for m in BOLD_RE.finditer(s):
                c = lookup.get(m.group(1).strip().lower())
                if c and c != n.name:
                    out["fet-skygger-note"].append(f"{loc(i)}  **{m.group(1)}** → [[{c}]]")
        # struktur
        parts = n.rel.parts
        top = parts[1] if parts[0] == WIKI_DIR and len(parts) > 2 else parts[0]
        if top in {"Begreper", "Kilder", "Personer"} and not n.types:
            out["mangler-type"].append(f"{n.rel}")
        if top not in {"Daily", "Tråder"} and not n.name.startswith("_") and inbound[n.name] == 0:
            out["foreldreløs"].append(f"{n.rel}")
    # alias-kollisjoner (hele vaulten)
    seen: dict[str, str] = {}
    for n in notes.values():
        for a in n.aliases:
            k = a.lower()
            if k in notes and notes[k].name != n.name or (k in seen and seen[k] != n.name):
                other = notes[k].name if k in notes else seen[k]
                out["alias-kollisjon"].append(f"{n.rel}  alias «{a}» finnes også på/som [[{other}]]")
            seen.setdefault(k, n.name)
        if "|" in n.name or any("|" in a for a in n.aliases):
            out["alias-kollisjon"].append(f"{n.rel}  pipe i navn eller alias")
    return out


def oppslag(terms, notes, lookup):
    for t in terms:
        c = lookup.get(t.lower())
        if c is None:
            print(f"{t}\tINGEN")
            continue
        al = notes[c].aliases
        extra = f" [alias: {', '.join(al)}]" if al else ""
        shield = "  (SKJERMET: ikke lenk)" if notes[c].shielded else ""
        print(f"{t}\t{c}{extra}{shield}")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--filer", nargs="*")
    ap.add_argument("--kategori", nargs="*", choices=KATEGORIER)
    ap.add_argument("--oppslag", nargs="*")
    ap.add_argument("--json", action="store_true")
    a = ap.parse_args()

    root = vault_path()
    notes = load_vault(root)
    lookup = build_lookup(notes)

    if a.oppslag is not None:
        oppslag(a.oppslag, notes, lookup)
        return

    if a.filer:
        wanted = {Path(f).stem for f in a.filer}
        targets = [n for n in notes.values() if n.name in wanted]
    else:
        targets = list(notes.values())
    res = scan(notes, targets, lookup, explicit=bool(a.filer))
    cats = a.kategori or KATEGORIER
    if a.json:
        print(json.dumps({k: res.get(k, []) for k in cats}, ensure_ascii=False, indent=1))
        return
    total = 0
    print(f"# Lint ({len(notes)} notater, {len(targets)} skannet)\n")
    for k in cats:
        items = res.get(k, [])
        total += len(items)
        print(f"### {k}: {len(items)}")
        for it in items[:200]:
            print(f"- {it}")
        if len(items) > 200:
            print(f"- … {len(items) - 200} til (bruk --kategori {k} --filer …)")
        print()
    print(f"### TOTALER: {total}")


if __name__ == "__main__":
    main()
