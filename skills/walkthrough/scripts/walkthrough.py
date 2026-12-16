#!/usr/bin/env python3
"""Save a diff, print it with index numbers, and build a walkthrough page."""

from __future__ import annotations

import argparse
import base64
from fnmatch import fnmatchcase
import json
import mimetypes
from pathlib import Path
import re
import subprocess
import sys

TEMPLATE = Path(__file__).resolve().parents[1] / "assets" / "page.html"
GIT = ["git", "-c", "core.quotepath=off", "diff", "--no-ext-diff", "--no-textconv", "--no-color",
       "-M", "--src-prefix=a/", "--dst-prefix=b/"]
SIDES = {"left", "right", "top", "bottom"}
ARROWS = {"left": "→", "right": "←", "top": "↓", "bottom": "↑"}
KEYS = set(
    "for in if elif else not and or try except finally continue break raise return class def import from "
    "with as lambda yield pass async await const let var function new typeof export default extends switch "
    "case while do done then fi esac catch throw interface type enum struct func fn impl pub use match mut "
    "go defer select package public private protected static void final".split()
)
VALUES = re.compile(r"^(true|false|null|undefined|None|True|False|nil)$")
HASH_LANG = re.compile(r"(\.(py|pyi|sh|bash|zsh|rb|ya?ml|toml|tf|r|pl)|Dockerfile|Makefile)$", re.I)
SLASH_LANG = re.compile(r"\.([cm]?[jt]sx?|go|rs|java|kts?|c|cc|cpp|h|hpp|cs|swift|php|scala|dart|s?css|less)$", re.I)
DATA_LANG = re.compile(r"\.(json|ya?ml|toml|s?css|less)$", re.I)


class WalkthroughError(Exception):
    pass


def run(command, ok=(0,)):
    try:
        result = subprocess.run(command, capture_output=True)
    except FileNotFoundError as error:
        raise WalkthroughError(f"{command[0]} is not installed") from error
    if result.returncode not in ok:
        raise WalkthroughError(result.stderr.decode(errors="replace").strip() or f"{command[0]} failed")
    return result.stdout.decode("utf-8", errors="replace")


def read_diff(target):
    """Return (diff text, repository name, label, URL) for a worktree, a Git range or a pull request."""
    if target.isdigit() or re.match(r"https://[^/]+/[^/]+/[^/]+/pull/\d+", target):
        info = json.loads(run(["gh", "pr", "view", target, "--json", "number,url"]))
        return run(["gh", "pr", "diff", target, "--color", "never"]), info["url"].split("/")[4], f"#{info['number']}", info["url"]
    root = run(["git", "rev-parse", "--show-toplevel"]).rstrip("\n")
    repo = Path(root).name
    if target != "worktree":
        if target.startswith("-"):
            raise WalkthroughError(f"not a Git range: {target}")
        return run([*GIT, target, "--"]), repo, target, ""
    text = run([*GIT[:1], "-C", root, *GIT[1:], "HEAD", "--"])
    names = run(["git", "-C", root, "ls-files", "--others", "--exclude-standard", "-z"])
    for name in filter(None, names.split("\0")):
        # Git exits with 1 when the two files differ.
        text += run([*GIT[:1], "-C", root, *GIT[1:], "--no-index", "--", "/dev/null", name], ok=(0, 1))
    return text, repo, "uncommitted changes", ""


def parse(text):
    """Return {path: {"was": old path, "lines": [[sign, old number, new number, text]]}}."""
    files, current, old_left, new_left = {}, None, 0, 0
    # Split only at \n. Other separators can be part of a source line.
    for line in text.split("\n"):
        if current is not None and (old_left or new_left):
            sign = line[:1] or " "
            if sign == "\\":
                continue
            current["lines"].append([sign, old if sign != "+" else None, new if sign != "-" else None, line[1:].rstrip("\r")])
            if sign != "+":
                old, old_left = old + 1, old_left - 1
            if sign != "-":
                new, new_left = new + 1, new_left - 1
        elif line.startswith("diff --git "):
            header = line[len("diff --git "):].strip('"')
            path = re.split(r'"? "?b/', header)[-1]
            current = files.setdefault(path, {"was": "", "lines": []})
        elif current is not None and line.startswith("rename from "):
            current["was"] = line[len("rename from "):]
        elif current is not None and (match := re.match(r"@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@", line)):
            old, new = int(match[1]), int(match[3])
            old_left, new_left = int(match[2] or 1), int(match[4] or 1)
    return files


def changed(lines):
    return sum(line[0] != " " for line in lines)


def signs(lines, sign):
    return sum(line[0] == sign for line in lines)


def ranges(value, size, where):
    """Turn "12-18, 24" into lists of indexes."""
    result = []
    for part in str(value).split(","):
        match = re.fullmatch(r"\s*(\d+)(?:\s*-\s*(\d+))?\s*", part)
        if not match:
            raise WalkthroughError(f"{where}: cannot read lines {value!r}")
        start, end = int(match[1]), int(match[2] or match[1])
        if start > end or end >= size:
            raise WalkthroughError(f"{where}: lines {part.strip()} are outside 0-{size - 1}")
        result.append(range(start, end + 1))
    return result


def excerpt(item, files, shown, where):
    path = item["file"]
    if path not in files:
        raise WalkthroughError(f"{where}: {path} is not in the diff")
    source, lines, used = files[path]["lines"], [], set()
    for number, part in enumerate(ranges(item["lines"], len(source), where)):
        if number:
            lines.append(["~", None, None, ""])
        for index in part:
            lines.append(source[index])
            if source[index][0] != " ":
                used.add((path, index))
    if not used:
        raise WalkthroughError(f"{where}: {path} {item['lines']} has no changed line")
    shown |= used
    indent = min((len(line[3]) - len(line[3].lstrip()) for line in lines if line[3].strip()), default=0)
    return {"say": item["say"], "file": path, "was": files[path]["was"],
            "lines": [[*line[:3], line[3][indent:]] for line in lines]}, used


def embed(folder, name, where):
    path = folder / name
    if Path(name).name != name or not path.is_file():
        raise WalkthroughError(f"{where}: image {name} is not in {folder}")
    kind = mimetypes.guess_type(name)[0] or ""
    if not kind.startswith("image/"):
        raise WalkthroughError(f"{where}: {name} is not an image")
    return f"data:{kind};base64,{base64.b64encode(path.read_bytes()).decode()}"


def picture(html, folder, where):
    if re.search(r"<\s*(script|iframe|link|object|embed)\b|\son\w+\s*=|javascript:|url\(", html, re.I):
        raise WalkthroughError(f"{where}: a picture cannot contain scripts or remote files")
    if re.search(r"\b(?:src|href)\s*=\s*[\"']?\s*(?:https?:)?//", html, re.I):
        raise WalkthroughError(f"{where}: a picture cannot load remote files")
    # Without quotes, HTML keeps only the first class and the color is lost.
    if re.search(r"<[^<>]*\bclass\s*=\s*[^\s\"'>]+\s+[\w-]+(?=[\s>])", html):
        raise WalkthroughError(f'{where}: put quotes around two or more classes, such as class="bx g"')
    return re.sub(r"""(\bsrc\s*=\s*)(?:"([^"]+)"|'([^']+)'|([^\s>"']+))""",
                  lambda m: f'{m[1]}"{embed(folder, m[2] or m[3] or m[4], where)}"', html)


def place(value, limit, where):
    match = re.fullmatch(r"(\d+)(?:-(\d+))?", str(value))
    start, end = (int(match[1]), int(match[2] or match[1])) if match else (0, 0)
    if not 1 <= start <= end <= limit:
        raise WalkthroughError(f"{where}: position {value!r} is not between 1 and {limit}")
    return start, end + 1


def build_map(items, areas):
    nodes, used = [], []
    for item in items:
        where = f"map item {item.get('area') or item.get('text')}"
        if ("area" in item) == ("text" in item):
            raise WalkthroughError(f"{where}: use either area or text")
        sides = item.get("from", [])
        sides = [sides] if isinstance(sides, str) else sides
        if set(sides) - SIDES:
            raise WalkthroughError(f"{where}: from must be left, right, top or bottom")
        if "area" in item:
            used.append(item["area"])
        nodes.append({"area": item.get("area"), "text": item.get("text"), "from": sides,
                      "phone": item.get("phone", "↓" if sides else ""),
                      "col": place(item["col"], 5, where), "row": place(item["row"], 9, where)})
    if sorted(used) != sorted(area["id"] for area in areas):
        raise WalkthroughError("the map must contain each area exactly once")
    cells = [(col, row) for node in nodes for col in range(*node["col"]) for row in range(*node["row"])]
    if len(cells) != len(set(cells)):
        raise WalkthroughError("two map items use the same position")
    # A column that has only start and end points can be narrow.
    count = max(node["col"][1] for node in nodes) - 1
    wide = {col for node in nodes if node["area"] for col in range(*node["col"])}
    spans = " ".join("minmax(0,1fr)" if col in wide else "78px" for col in range(1, count + 1))
    return {"columns": spans, "nodes": nodes}


def left_out(files, shown, rules):
    counts = [0] * len(rules)
    other = 0
    for path, file in files.items():
        hidden = changed(file["lines"]) - sum(name == path for name, _ in shown)
        for number, rule in enumerate(rules):
            if any(fnmatchcase(path, pattern) for pattern in rule["files"]):
                counts[number] += hidden
                break
        else:
            other += hidden
    table = [[rule["label"], count] for rule, count in zip(rules, counts)] + [["Other changes", other]]
    return [row for row in table if row[1]]


def esc(value):
    return str(value).replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace('"', "&quot;")


def highlight(text, filename):
    is_hash = bool(HASH_LANG.search(filename))
    is_slash = bool(SLASH_LANG.search(filename))
    is_data = bool(DATA_LANG.search(filename))
    if not is_hash and not is_slash and not is_data:
        return esc(text)
    comment = r"(?<!\S)#.*$" if is_hash else r"(?<![:\w])//.*$|/\*.*?(?:\*/|$)" if is_slash else r"(?!)"
    pattern = re.compile(
        f"({comment})|(\"\"\"|'''|\"(?:[^\"\\\\]|\\\\.)*\"|'(?:[^'\\\\]|\\\\.)*'|`(?:[^`\\\\]|\\\\.)*`)"
        r"|([A-Za-z_$][\w$-]*)|(\b\d+(?:\.\d+)?\b)|([&<>\"])"
    )

    def replace(match):
        comment_hit, string_hit, word_hit, number_hit, _ = match.groups()
        if comment_hit:
            return f"<span class=c>{esc(comment_hit)}</span>"
        if string_hit:
            return f"<span class=s>{esc(string_hit)}</span>"
        if number_hit:
            return f"<span class=n>{number_hit}</span>"
        if word_hit:
            if VALUES.match(word_hit):
                return f"<span class=n>{word_hit}</span>"
            if word_hit in KEYS and not is_data:
                return f"<span class=k>{word_hit}</span>"
            return word_hit
        return esc(match.group(0))

    return pattern.sub(replace, text)


def render_diff(item):
    def row(line):
        if line[0] == "~":
            return "<div class=gap>...</div>"
        kind = "p" if line[0] == "+" else "m" if line[0] == "-" else ""
        num = line[2] if line[2] is not None else line[1]
        return f'<div class="ln {kind}"><span class=no>{num}</span><span>{line[0]}</span><span class=tx>{highlight(line[3], item["file"])}</span></div>'

    was = f" (was {esc(item['was'])})" if item["was"] else ""
    parts = [f'<div class=df><div class="fn mono">{esc(item["file"])}{was}</div>']
    lines = item["lines"]
    i = 0
    while i < len(lines):
        j = i
        while j < len(lines) and lines[j][0] == lines[i][0]:
            j += 1
        run = [row(line) for line in lines[i:j]]
        if lines[i][0] == "-" and len(run) > 10:
            parts.append("".join(run[:4]))
            parts.append(
                f"<details class=mr><summary class=more>Show {len(run) - 4} more removed lines</summary>"
                f"{''.join(run[4:])}</details>"
            )
        else:
            parts.append("".join(run))
        i = j
    parts.append("</div>")
    return "".join(parts)


def render_static(data):
    def tile_text(area):
        old = f"<s>{esc(area['old'])}</s>" if area["old"] else ""
        return f"<b>{esc(area['tile'])}</b>{old}<i>{esc(area['new'])}</i>"

    def count(add, delete):
        return f"<span class=add>+{add}</span> <span class=del>\u2212{delete}</span>"

    by_id = {area["id"]: area for area in data["areas"]}
    if data["top"] == "map":
        items = []
        for node in data["map"]["nodes"]:
            at = f'style="grid-column:{node["col"][0]}/{node["col"][1]};grid-row:{node["row"][0]}/{node["row"][1]}"'
            arrows = "".join(f'<span class="ar {side}" aria-hidden=true>{ARROWS[side]}</span>' for side in node["from"])
            if node["area"]:
                tall = "tall" if node["row"][1] - node["row"][0] > 1 else ""
                items.append(
                    f'<a class="nd {tall}" href="#area-{node["area"]}" {at}>'
                    f'{arrows}<span class="ar top phone" aria-hidden=true>{esc(node["phone"])}</span>'
                    f'{tile_text(by_id[node["area"]])}</a>'
                )
            else:
                items.append(f'<div class="nd end" {at}>{arrows}{esc(node["text"])}</div>')
        top_html = f'<div class=map style="grid-template-columns:{data["map"]["columns"]}">{"".join(items)}</div>'
    elif data["top"] == "screens":
        items = [
            f'<a class=nd href="#area-{area["id"]}">'
            f'<span class="th {"gone" if area["new"] == "removed" else ""}"><img alt="" src="{area["thumb"]}"></span>'
            f'<span class=tx1>{tile_text(area)}</span></a>'
            for area in data["areas"]
        ]
        top_html = f'<div class=scr>{"".join(items)}</div>'
    else:
        group = ""
        items = []
        for area in data["areas"]:
            if area["group"] and area["group"] != group:
                items.append(f'<div class=g>{esc(area["group"])}</div>')
            group = area["group"]
            items.append(
                f'<a href="#area-{area["id"]}"><b>{esc(area["tile"])}</b>'
                f'<s>{esc(area["old"])}</s><i>{esc(area["new"])}</i></a>'
            )
        top_html = (
            '<div class=cs><div class=h><span>When this happens</span><span>Before</span><span>Now</span></div>'
            f'{"".join(items)}</div>'
        )

    sections = []
    for area in data["areas"]:
        code_html = "".join(f'<div class=ch><p>{esc(item["say"])}</p>{render_diff(item)}</div>' for item in area["code"])
        open_attr = " open" if data["mode"] == "code" and area["id"] == data["open"] else ""
        sections.append(
            f'<section class=pn id="area-{area["id"]}">'
            f'<div class=tp><h2>{esc(area["heading"])}</h2></div>'
            f'<p class=ls>{esc(area["line"])}</p>'
            f'<div class=pic>{area["picture"]}</div>'
            f'<details class=cd{open_attr}><summary>Code <span class=mono>{count(area["add"], area["del"])}</span></summary>'
            f'{code_html}</details></section>'
        )

    label = (
        f'<a href="{esc(data["url"])}" target=_blank rel=noopener>{esc(data["label"])}</a>'
        if data["url"] else f'<span>{esc(data["label"])}</span>'
    )
    files_word = "file" if data["files"] == 1 else "files"
    header = (
        f'<header class=hd><h1>{esc(data["title"])} {label}</h1><p>{esc(data["desc"])}</p>'
        f'<div class=st><span>{esc(data["repo"])}</span><span>{data["files"]} {files_word}</span>'
        f'<span>{count(data["add"], data["del"])}</span></div></header>'
    )
    note = f'<p class=note>{esc(data["note"])}</p>' if data["note"] else ""
    rest_hint = " See what it leaves out" if data["rest"] else ""
    rest_rows = "".join(f"<tr><td>{row[1]}<td>{esc(row[0])}" for row in data["rest"])
    footer = (
        f"<details class=ft><summary>This walkthrough shows {data['shown']} of {data['total']} changed lines.{rest_hint}</summary>"
        f"<table>{rest_rows}</table></details>"
    )
    body = header + note + top_html + "".join(sections) + footer
    template = TEMPLATE.read_text(encoding="utf-8")
    head = template.split("<script>", 1)[0]
    head = head.replace("<title>Walkthrough</title>", f"<title>{esc(data['title'])} {esc(data['label'])}</title>", 1)
    head = head.replace('<main id="w"></main>', f'<main id="w">{body}</main>', 1)
    return head + "</body>\n</html>\n"


def build(folder, static=False):
    """Build index.html from diff.patch, source.json and spec.json."""
    spec = json.loads((folder / "spec.json").read_text(encoding="utf-8"))
    source = json.loads((folder / "source.json").read_text(encoding="utf-8"))
    files = parse((folder / "diff.patch").read_bytes().decode("utf-8"))
    if "\u2014" in json.dumps(spec, ensure_ascii=False):
        raise WalkthroughError("replace the em dash character in spec.json")
    if spec["top"] not in ("map", "table", "screens"):
        raise WalkthroughError("top must be map, table or screens")
    ids = [area["id"] for area in spec["areas"]]
    if not ids or len(ids) != len(set(ids)) or not all(re.fullmatch(r"[a-z][a-z0-9-]*", name) for name in ids):
        raise WalkthroughError("each area needs its own id of lowercase letters, digits and hyphens")
    shown, areas = set(), []
    for area in spec["areas"]:
        where, used, code = f"area {area['id']}", set(), []
        for item in area["code"]:
            part, lines = excerpt(item, files, shown, where)
            code.append(part)
            used |= lines
        picked = [files[path]["lines"][index] for path, index in used]
        areas.append({
            **{key: area[key] for key in ("id", "tile", "new", "heading", "line")},
            "old": area.get("old", ""), "group": area.get("group", ""), "code": code,
            "picture": picture(area["picture"], folder, where),
            "thumb": embed(folder, area["thumb"], where) if spec["top"] == "screens" else "",
            "add": signs(picked, "+"), "del": signs(picked, "-"),
        })
    first, _, mode = spec.get("open", ids[0]).partition(":")
    if first not in ids or mode not in ("", "picture", "code"):
        raise WalkthroughError("open must be an area id, optionally with :picture or :code")
    every = [line for file in files.values() for line in file["lines"]]
    data = {
        **source, "title": spec["title"], "desc": spec["desc"], "top": spec["top"], "note": spec.get("top_note", ""),
        "map": build_map(spec["map"], areas) if spec["top"] == "map" else None,
        "areas": areas, "open": first, "mode": mode or "picture", "files": len(files),
        "add": signs(every, "+"), "del": signs(every, "-"), "shown": len(shown), "total": changed(every),
        "rest": left_out(files, shown, spec.get("rest", [])),
    }
    page = folder / "index.html"
    if static:
        page.write_text(render_static(data), encoding="utf-8")
    else:
        # "<" never appears in the data, so a code line cannot close the script element.
        text = json.dumps(data, ensure_ascii=False).replace("<", "\\u003c").replace("\u2028", "\\u2028").replace("\u2029", "\\u2029")
        page.write_text(TEMPLATE.read_text(encoding="utf-8").replace("/*DATA*/null", text, 1), encoding="utf-8")
    return page, data


def main(arguments=None):
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    diff = commands.add_parser("diff", help="save a diff and list its files")
    diff.add_argument("target", help="worktree, a Git range, or a pull request number or URL")
    diff.add_argument("--out", type=Path, required=True)
    lines = commands.add_parser("lines", help="print the diff of some files with index numbers")
    lines.add_argument("folder", type=Path)
    lines.add_argument("files", nargs="+")
    build_cmd = commands.add_parser("build", help="build index.html from spec.json")
    build_cmd.add_argument("folder", type=Path)
    build_cmd.add_argument("--static", action="store_true", help="build a zero-JS HTML page for GitHub PR artifacts")
    args = parser.parse_args(arguments)
    try:
        if args.command == "diff":
            text, repo, label, url = read_diff(args.target)
            files = parse(text)
            if not files:
                raise WalkthroughError("the diff is empty")
            args.out.mkdir(parents=True, exist_ok=True)
            (args.out / "diff.patch").write_bytes(text.encode("utf-8"))
            (args.out / "source.json").write_text(json.dumps({"repo": repo, "label": label, "url": url}), encoding="utf-8")
            for path, file in files.items():
                print(f"+{signs(file['lines'], '+')} -{signs(file['lines'], '-')}\t{path}")
        elif args.command == "lines":
            files = parse((args.folder / "diff.patch").read_bytes().decode("utf-8"))
            for path in args.files:
                if path not in files:
                    raise WalkthroughError(f"{path} is not in the diff")
                print(f"== {path}")
                for index, (sign, old, new, text) in enumerate(files[path]["lines"]):
                    print(f"{index:>5} {sign} {new or old:>5}  {text}")
        else:
            page, data = build(args.folder, static=args.static)
            print(f"{page.resolve()}\nShows {data['shown']} of {data['total']} changed lines.")
            for label, count in data["rest"]:
                print(f"Leaves out {count}: {label}")
    except KeyError as error:
        print(f"walkthrough: missing field {error}", file=sys.stderr)
        return 1
    except (WalkthroughError, OSError, ValueError) as error:
        print(f"walkthrough: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
