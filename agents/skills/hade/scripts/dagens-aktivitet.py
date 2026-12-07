#!/usr/bin/env python3
"""Samler dagens aktivitet på tvers av repoer og Claude-økter.

To seksjoner på stdout:
  1. Commits fra ~/dotfiles og alle repoer under ~/git og ~/worktree
     (egne commits, alle brancher)
  2. Claude-økter som var aktive den dagen (~/.claude/projects/*/*.jsonl)

Bruk:
    dagens-aktivitet.py [--dato ÅÅÅÅ-MM-DD] [--root STI ...] [--ekskluder STI ...]

Vaulten fra ~/.claude/obsidian-vault.conf er utelatt som default.
"""

import argparse
import json
import subprocess
import sys
from datetime import date, datetime, timedelta
from pathlib import Path

HOME = Path.home()
CONF = HOME / ".claude" / "obsidian-vault.conf"
DEFAULT_ROOTS = [HOME / "dotfiles", HOME / "git", HOME / "worktree"]
MAX_PROMPT = 160


def vault_path() -> Path:
    try:
        return Path(CONF.read_text().strip().splitlines()[0]).expanduser()
    except (OSError, IndexError):
        sys.exit(f"FEIL: finner ikke vault-sti i {CONF}")


def under(path: Path, parents: list[Path]) -> bool:
    return any(p == path or p in path.parents for p in parents)


def git(repo: Path, *args: str) -> str:
    try:
        r = subprocess.run(
            ["git", "-C", str(repo), *args],
            capture_output=True, text=True, timeout=20,
        )
    except (OSError, subprocess.TimeoutExpired):
        return ""
    return r.stdout.strip() if r.returncode == 0 else ""


def find_repos(roots: list[Path], exclude: list[Path]) -> list[Path]:
    """Rotmappene selv, og repoer og worktrees opptil to nivåer under dem."""
    found = []
    for root in roots:
        if not root.is_dir():
            continue
        for depth_glob in (".git", "*/.git", "*/*/.git"):
            for g in root.glob(depth_glob):
                repo = g.parent
                if not under(repo, exclude):
                    found.append(repo)
    return sorted(set(found))


def section_git(day: str, roots: list[Path], exclude: list[Path]) -> None:
    print(f"## 1. Commits fra alle repoer ({day})")
    d0 = datetime.strptime(day, "%Y-%m-%d")
    since = d0.strftime("%Y-%m-%d 00:00")
    until = (d0 + timedelta(days=1)).strftime("%Y-%m-%d 00:00")
    seen: set[tuple[str, str]] = set()
    any_found = False
    repos = find_repos(roots, exclude)
    for repo in repos:
        email = git(repo, "config", "user.email")
        if not email:
            continue
        out = git(
            repo, "log", "--all", f"--since={since}", f"--until={until}",
            f"--author={email}", "--date=format:%H:%M",
            "--format=%h\t%ad\t%s", "--no-merges",
        )
        if not out:
            continue
        remote = git(repo, "remote", "get-url", "origin")
        name = remote.rstrip("/").removesuffix(".git").split("/")[-1] if remote else repo.name
        lines = []
        for ln in out.splitlines():
            h, t, subj = ln.split("\t", 2)
            key = (name, h)
            if key in seen:  # samme commit fra flere worktrees
                continue
            seen.add(key)
            lines.append(f"  - {t} {h} {subj}")
        if lines:
            any_found = True
            branch = git(repo, "rev-parse", "--abbrev-ref", "HEAD")
            print(f"- **{name}** ({repo}, branch {branch})")
            print("\n".join(sorted(lines)))
    if not any_found:
        print(f"(ingen commits funnet i {len(repos)} repoer)")
    print()


def first_user_text(content) -> str:
    if isinstance(content, str):
        text = content
    elif isinstance(content, list):
        text = " ".join(
            b.get("text", "") for b in content
            if isinstance(b, dict) and b.get("type") == "text"
        )
    else:
        return ""
    text = text.strip()
    if text.startswith("<") or not text:  # system-reminder, kommandoer o.l.
        return ""
    return " ".join(text.split())


def section_sessions(day: str) -> None:
    print(f"## 2. Claude-økter ({day})")
    base = HOME / ".claude" / "projects"
    d0 = datetime.strptime(day, "%Y-%m-%d").astimezone()
    d1 = d0 + timedelta(days=1)
    rows = []
    for f in base.glob("*/*.jsonl"):
        try:
            mt = datetime.fromtimestamp(f.stat().st_mtime).astimezone()
        except OSError:
            continue
        if mt < d0:  # sist endret før dagen startet
            continue
        cwd, first, last, prompts, n = "", None, None, [], 0
        try:
            with f.open() as fh:
                for line in fh:
                    try:
                        d = json.loads(line)
                    except ValueError:
                        continue
                    ts = d.get("timestamp")
                    if not ts:
                        continue
                    t = datetime.fromisoformat(ts.replace("Z", "+00:00")).astimezone()
                    if not (d0 <= t < d1):
                        continue
                    first = first or t
                    last = t
                    cwd = cwd or d.get("cwd", "")
                    if d.get("type") == "user" and not d.get("isSidechain"):
                        txt = first_user_text(d.get("message", {}).get("content"))
                        if txt:
                            n += 1
                            if len(prompts) < 2:
                                prompts.append(txt[:MAX_PROMPT])
        except OSError:
            continue
        if first:
            rows.append((first, last, cwd, n, prompts, f))
    if not rows:
        print("(ingen økter)")
        return
    for first, last, cwd, n, prompts, f in sorted(rows):
        print(f"- {first:%H:%M}–{last:%H:%M} · {cwd or '?'} · {n} prompter")
        for p in prompts:
            print(f"  - «{p}»")
        print(f"  - fil: {f}")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--dato", default=date.today().isoformat())
    ap.add_argument("--root", action="append", type=Path)
    ap.add_argument("--ekskluder", action="append", type=Path)
    a = ap.parse_args()
    roots = [p.expanduser() for p in (a.root or DEFAULT_ROOTS)]
    vault = vault_path()
    exclude = [p.expanduser() for p in (a.ekskluder or [vault])]
    print(f"# Aktivitet {a.dato}  (vault: {vault})\n")
    section_git(a.dato, roots, exclude)
    section_sessions(a.dato)


if __name__ == "__main__":
    main()
