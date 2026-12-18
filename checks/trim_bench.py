"""Optional token counts for trim_bench.lua. No model calls.

Install tiktoken in a temporary environment, then cache its public vocabulary:
    python -c "import tiktoken; tiktoken.get_encoding('o200k_base')"
    python checks/trim_bench.py
"""
import json
from pathlib import Path
import subprocess

import tiktoken
import tiktoken.load


def offline_only(_path):
    raise SystemExit("Cache the o200k_base vocabulary first. See the script header.")


def main():
    # A cold tiktoken cache can trigger a download. Keep the comparison offline.
    tiktoken.load.read_file = offline_only
    enc = tiktoken.get_encoding("o200k_base")
    output = subprocess.check_output(
        ["nvim", "--clean", "-i", "NONE", "-n", "--headless", "-l", "checks/trim_bench.lua", "--json"],
        cwd=Path(__file__).resolve().parents[1],
    )
    print("o200k_base · editable preview only · synthetic examples")
    for row in json.loads(output):
        old, new, total = row["old"], row["new"], row["count"]
        before = len(enc.encode_ordinary(old["text"]))
        after = len(enc.encode_ordinary(new["text"]))
        print(
            f"{row['name']:10} {before:5} → {after:5} tokens ({after / before - 1:+.1%})"
            f"    anchors {old['kept']}/{total} → {new['kept']}/{total}"
        )
        if new["missing"]:
            print("  Missing:", ", ".join(new["missing"]))


if __name__ == "__main__":
    main()
