# Page format

`DIR/spec.json` describes the page. The build stops with a message if something is wrong.

```json
{
  "title": "Retry a request after a temporary failure",
  "desc": "One or two sentences: what was wrong and what this diff does.",
  "top": "map",
  "map": [
    {"text": "New order", "col": "1", "row": "1"},
    {"area": "send", "col": "2", "row": "1", "from": "left"},
    {"area": "save", "col": "3", "row": "1", "from": "left"}
  ],
  "areas": [
    {
      "id": "send",
      "tile": "Send request",
      "old": "stops at the first failure",
      "new": "tries again once",
      "heading": "A temporary failure no longer stops the order",
      "line": "One sentence of at most 25 words.",
      "picture": "<div class='bx g'>...</div>",
      "code": [
        {"say": "Only a temporary failure is tried again.", "file": "src/send.py", "lines": "12-18, 24-26"}
      ]
    }
  ],
  "rest": [
    {"label": "Tests", "files": ["tests/*"]}
  ]
}
```

## Areas

- `tile`, `old` and `new` are the text in the top section. Use a few words for each. Omit `old` when there was no earlier version.
- `lines` uses the index numbers from the `lines` command, not file line numbers. A gap between two ranges shows as `...`.
- `open` at the top level is optional. It names the area and mode to open first, such as `"send:code"`. Remove it from the final page.

## Top section

`map` places tiles on a grid. Each item has an `area` id, or a `text` for a start or end point that cannot be selected. Every area must be on the map. A rule that covers several steps, such as a time limit, is not a step. Put it on its own row across those steps, without an arrow.

- `col` and `row` are a number or a span, such as `"2-4"`. Use at most five columns.
- `from` draws an incoming arrow on that side: `left`, `right`, `top` or `bottom`. Use a list for more than one.
- On a phone, the tiles stack in list order and the `text` points are hidden. A tile with `from` gets a down arrow above it. Use `phone` to replace it, such as `"or"`, or `""` for none.

`table` shows "When this happens, before, now". Set `group` on each area to put a small heading above related rows. Write `tile` as the situation, such as "The key is wrong".

`screens` shows one screenshot for each area, in page order. Set `thumb` on each area to an image file in `DIR`. Set `"top_note"` to say what the screenshots show. Use `"new": "removed"` for a deleted part.

## Rest

Each item gives a label to lines that the page leaves out. `files` uses shell patterns on the complete path. The first match counts. Lines that match nothing are counted as "Other changes".

## Pictures

`picture` is an HTML fragment. To show a screenshot, put the file in `DIR` and use its name in `src`. The build puts it into the page. Scripts and remote files are not allowed. Put quotes around two or more classes: `class="bx g"`. Use `<br>` for a new line.

| Class | Use |
|---|---|
| `ba` | Two columns, for before and after. Put an `h3` in each. Add `old` to the before column |
| `bx` | A box. Add `g` for good, `r` for bad, `y` for caution. Put detail in `small` |
| `dn` | An arrow between boxes: `<div class=dn>↓ fails</div>` |
| `tg` | Small boxes on one line |
| `tb` | A table. Use `s` for an old value |
| `bar` | A bar of parts. Set `style="flex:3"` on each part, with `g`, `r`, `y` or no class |
| `shot` | A frame around a screenshot |
| `cap` | A small heading, such as `<h3 class=cap>Example: 12 runs</h3>` |
| `mono`, `mut`, `add`, `del`, `warn` | Code, quiet, green, red and amber text |

Inline `svg` is allowed for a chart or a scale. Give it a `viewBox` and an `aria-label`. Escape `<` and `&` in text.
