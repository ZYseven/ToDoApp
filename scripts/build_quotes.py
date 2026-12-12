#!/usr/bin/env python3
"""从 hitokoto-osc/sentences-bundle 构建每日一句离线句库。

只取 PRD 指定的三类：文学(d) / 诗词(i) / 哲学(k)。
输出 app/assets/quotes/quotes.json，字段：
    id, content, source, author, category

用法：
    python scripts/build_quotes.py [--repo <本地克隆路径>] [--out <输出路径>]

不带 --repo 时直接从 GitHub 拉取原始 JSON。
"""

from __future__ import annotations

import argparse
import json
import pathlib
import sys
import urllib.request

RAW_BASE = "https://raw.githubusercontent.com/hitokoto-osc/sentences-bundle/master"
LICENSE_URL = f"{RAW_BASE}/LICENSE"

# bundle 分类键 -> 我们的 category
CATEGORIES = {
    "d": "literature",
    "i": "poetry",
    "k": "philosophy",
}

MIN_LEN = 6
MAX_LEN = 64


def fetch(path: str, repo: pathlib.Path | None) -> str:
    if repo is not None:
        return (repo / path).read_text(encoding="utf-8")
    url = f"{RAW_BASE}/{path}"
    with urllib.request.urlopen(url, timeout=60) as resp:
        return resp.read().decode("utf-8")


def build(repo: pathlib.Path | None) -> list[dict]:
    seen: set[str] = set()
    rows: list[dict] = []
    for key, category in CATEGORIES.items():
        raw = fetch(f"sentences/{key}.json", repo)
        items = json.loads(raw)
        kept = 0
        for item in items:
            content = (item.get("hitokoto") or "").strip()
            if not content or len(content) < MIN_LEN or len(content) > MAX_LEN:
                continue
            # 去掉换行与多余空白，避免在窄屏上折成多行
            content = " ".join(content.split())
            if content in seen:
                continue
            seen.add(content)
            rows.append(
                {
                    "content": content,
                    "source": (item.get("from") or "").strip(),
                    "author": (item.get("from_who") or "").strip(),
                    "category": category,
                }
            )
            kept += 1
        print(f"  {key} -> {category}: 保留 {kept} / {len(items)}", file=sys.stderr)

    # 固定顺序：分类内保持原始顺序，整体按分类排序，保证构建结果可复现
    order = {"literature": 0, "poetry": 1, "philosophy": 2}
    rows.sort(key=lambda r: order[r["category"]])

    for index, row in enumerate(rows, start=1):
        row["id"] = index
    # 字段顺序：id 在前
    return [
        {
            "id": r["id"],
            "content": r["content"],
            "source": r["source"],
            "author": r["author"],
            "category": r["category"],
        }
        for r in rows
    ]


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--repo", type=pathlib.Path, default=None)
    parser.add_argument(
        "--out",
        type=pathlib.Path,
        default=pathlib.Path("app/assets/quotes/quotes.json"),
    )
    parser.add_argument(
        "--license-out",
        type=pathlib.Path,
        default=pathlib.Path("app/assets/quotes/LICENSE-sentences-bundle"),
    )
    args = parser.parse_args()

    print("构建句库…", file=sys.stderr)
    rows = build(args.repo)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(
        json.dumps(rows, ensure_ascii=False, separators=(",", ":")),
        encoding="utf-8",
    )
    print(f"写入 {args.out}（{len(rows)} 条）", file=sys.stderr)

    try:
        license_text = fetch("LICENSE", args.repo)
        args.license_out.write_text(license_text, encoding="utf-8")
        print(f"写入 {args.license_out}", file=sys.stderr)
    except Exception as exc:  # noqa: BLE001
        print(f"警告：未能写入许可证文件：{exc}", file=sys.stderr)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
