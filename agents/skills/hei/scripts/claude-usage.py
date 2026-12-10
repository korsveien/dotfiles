#!/usr/bin/env python3
"""Sum the Claude Code tokens and the cost for one day.

The default day is the previous workday. On a Monday, it is the Friday before.

The script reads the session logs in ~/.claude/projects/ and counts each API
response one time. It calculates the cost with the list prices of Anthropic.
The prices on Amazon Bedrock can be different, so the cost is an estimate.
It gets the USD/NOK rate for the day from Norges Bank.
"""

import argparse
import json
import sys
import urllib.error
import urllib.request
from collections import defaultdict
from datetime import date, datetime, timedelta
from pathlib import Path

PROJECTS = Path.home() / ".claude" / "projects"

# USD for each million tokens: input, output, cache read.
# Source: the claude-api skill (cached 2026-11-03).
PRICES = {
    "claude-opus-5-5": (4.00, 20.00, 0.20),
    "claude-sonnet-5-5": (2.00, 10.00, 0.10),
}
# Cache writes cost a multiple of the input price.
CACHE_WRITE_5M = 1.25
CACHE_WRITE_1H = 2.0
# Fast mode on Claude Opus 5.5 costs two times the standard price.
FAST_MULTIPLIER = 2.0

NORGES_BANK = (
    "https://data.norges-bank.no/api/data/EXR/B.USD.NOK.SP"
    "?format=sdmx-json&locale=en&startPeriod={start}&endPeriod={end}"
)

# The names in `LC_ALL=C date +%a`, which the daily notes use.
DAY_NAMES = ("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun")

TOKEN_FIELDS = ("input", "output", "cache_write_5m", "cache_write_1h", "cache_read")


def previous_workday(today: date) -> date:
    """Return the last day from Monday to Friday before today."""
    day = today - timedelta(days=1)
    while day.weekday() >= 5:
        day -= timedelta(days=1)
    return day


def parse_args() -> argparse.Namespace:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument(
        "--date",
        default=previous_workday(date.today()).isoformat(),
        help="the local date, YYYY-MM-DD (default: the previous workday)",
    )
    ap.add_argument("--json", action="store_true", help="write JSON to stdout")
    return ap.parse_args()


def usage_tokens(usage: dict) -> dict[str, int]:
    cache = usage.get("cache_creation") or {}
    write_1h = cache.get("ephemeral_1h_input_tokens") or 0
    write_5m = cache.get("ephemeral_5m_input_tokens")
    if write_5m is None:
        # Old log lines have only the total for cache writes.
        write_5m = (usage.get("cache_creation_input_tokens") or 0) - write_1h
    return {
        "input": usage.get("input_tokens") or 0,
        "output": usage.get("output_tokens") or 0,
        "cache_write_5m": write_5m,
        "cache_write_1h": write_1h,
        "cache_read": usage.get("cache_read_input_tokens") or 0,
    }


def read_usage(day: date) -> dict[tuple[str, str], dict[str, int]]:
    """Return the tokens for each (model, speed) pair on the local date."""
    start = datetime(day.year, day.month, day.day).astimezone()
    end = start + timedelta(days=1)
    # The log has one line for each content block of a response, and a resumed
    # session copies the earlier responses to a new file. Keep one line for
    # each response: the line with the most tokens, because a few early lines
    # have zero usage.
    responses: dict[str, tuple[str, str, dict[str, int]]] = {}
    for path in PROJECTS.rglob("*.jsonl"):
        try:
            if datetime.fromtimestamp(path.stat().st_mtime).astimezone() < start:
                continue
            lines = path.open(errors="replace")
        except OSError as e:
            print(f"warning: cannot read {path}: {e}", file=sys.stderr)
            continue
        with lines:
            for line in lines:
                try:
                    entry = json.loads(line)
                except ValueError:
                    continue
                message = entry.get("message")
                if entry.get("type") != "assistant" or not isinstance(message, dict):
                    continue
                usage = message.get("usage")
                model = message.get("model")
                timestamp = entry.get("timestamp")
                if not usage or not timestamp or model == "<synthetic>":
                    continue
                t = datetime.fromisoformat(timestamp.replace("Z", "+00:00")).astimezone()
                if not start <= t < end:
                    continue
                key = message.get("id") or entry.get("requestId")
                if not key:
                    continue
                tokens = usage_tokens(usage)
                old = responses.get(key)
                if old is None or sum(tokens.values()) > sum(old[2].values()):
                    responses[key] = (model, usage.get("speed") or "standard", tokens)

    totals: dict[tuple[str, str], dict[str, int]] = defaultdict(
        lambda: dict.fromkeys(TOKEN_FIELDS, 0)
    )
    for model, speed, tokens in responses.values():
        row = totals[(model, speed)]
        for field, n in tokens.items():
            row[field] += n
    return dict(totals)


def cost_usd(model: str, speed: str, tokens: dict[str, int]) -> float | None:
    price = PRICES.get(model)
    if price is None:
        return None
    inp, out, read = price
    usd = (
        tokens["input"] * inp
        + tokens["output"] * out
        + tokens["cache_write_5m"] * inp * CACHE_WRITE_5M
        + tokens["cache_write_1h"] * inp * CACHE_WRITE_1H
        + tokens["cache_read"] * read
    ) / 1_000_000
    return usd * FAST_MULTIPLIER if speed == "fast" else usd


def usd_nok(day: date) -> tuple[float, str] | None:
    """Return the last rate on or before the date, and the date of the rate."""
    url = NORGES_BANK.format(start=(day - timedelta(days=10)).isoformat(), end=day.isoformat())
    try:
        with urllib.request.urlopen(url, timeout=15) as r:
            data = json.load(r)
        observations = data["data"]["dataSets"][0]["series"]["0:0:0:0"]["observations"]
        dates = data["data"]["structure"]["dimensions"]["observation"][0]["values"]
    except (urllib.error.URLError, OSError, ValueError, KeyError, IndexError) as e:
        print(f"warning: no USD/NOK rate from Norges Bank: {e}", file=sys.stderr)
        return None
    last = max(observations, key=int)
    return float(observations[last][0]), dates[int(last)]["id"]


def main() -> int:
    args = parse_args()
    try:
        day = date.fromisoformat(args.date)
    except ValueError:
        print(f"error: not a date: {args.date}", file=sys.stderr)
        return 2
    try:
        totals = read_usage(day)
        rate = usd_nok(day) if totals else None
    except KeyboardInterrupt:
        return 130

    models = []
    unpriced = []
    for (model, speed), tokens in sorted(totals.items()):
        usd = cost_usd(model, speed, tokens)
        if usd is None:
            unpriced.append(model)
        models.append({"model": model, "speed": speed, "tokens": tokens, "usd": usd})
    total_tokens = sum(sum(m["tokens"].values()) for m in models)
    total_usd = sum(m["usd"] or 0 for m in models)
    result = {
        "date": day.isoformat(),
        # The file name of the daily note, for example "2026-12-04 Fri".
        "note": f"{day.isoformat()} {DAY_NAMES[day.weekday()]}",
        "tokens": total_tokens,
        "tokens_without_cache_read": total_tokens - sum(m["tokens"]["cache_read"] for m in models),
        "usd": round(total_usd, 2),
        "usd_nok": rate[0] if rate else None,
        "rate_date": rate[1] if rate else None,
        "nok": round(total_usd * rate[0], 2) if rate else None,
        "unpriced_models": unpriced,
        "models": models,
    }

    if args.json:
        json.dump(result, sys.stdout, indent=2)
        print()
        return 0
    print(f"{result['date']}: {result['tokens']} tokens, {result['usd']:.2f} USD", end="")
    print(f", {result['nok']:.2f} NOK" if result["nok"] is not None else "")
    for m in models:
        usd = f"{m['usd']:.2f} USD" if m["usd"] is not None else "no price"
        print(f"  {m['model']} ({m['speed']}): {sum(m['tokens'].values())} tokens, {usd}")
    if unpriced:
        print(f"warning: no price for {', '.join(unpriced)}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
