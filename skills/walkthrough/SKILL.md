---
name: walkthrough
description: Explain one diff as a short visual page with key areas, pictures and the exact code behind them. Use when the Chef asks for a walkthrough of a pull request, a branch or uncommitted changes.
---

# Walk through a diff

Make one page that lets the Chef understand one diff without reading every line. The goal is understanding. This is not a review, so do not hunt for bugs.

The page has three levels:

1. The top section shows the few areas that matter, in plain English.
2. Selecting an area shows one sentence and a picture.
3. The `Code` switch shows only the relevant diff lines, each excerpt with one sentence.

The footer counts the changed lines that the page leaves out.

## 1. Get the diff

Use the diff that the Chef names. If the Chef names none, use the uncommitted changes. If there are none, use the current branch against its base (`base...HEAD`). If the Chef asks for "latest changes" on a clean branch with multiple commits, state the exact commit range you chose up front (defaulting to the full branch `base...HEAD` unless the conversation clearly scopes to the last commit). Always say which diff you used.

Make a temporary directory outside the repository. Run the script from inside the repository. `SKILL_DIR` is the directory of this file.

```bash
python3 SKILL_DIR/scripts/walkthrough.py diff worktree --out DIR
python3 SKILL_DIR/scripts/walkthrough.py diff main...HEAD --out DIR
python3 SKILL_DIR/scripts/walkthrough.py diff https://github.com/owner/repo/pull/12 --out DIR
python3 SKILL_DIR/scripts/walkthrough.py lines DIR path/to/file
```

`diff` saves a copy of the diff and lists the files. `lines` prints a file's diff with the index numbers that the page uses. A pull request needs `gh`. If GitHub refuses a very large diff, fetch the commits and use a Git range.

## 2. Understand the change

Read the code, not only the description. Read the complete functions around the important lines, and the old behavior. For a pull request, read the files at its head commit. Do not check out another branch in the Chef's worktree.

A description can be older than the last commit. If it does not agree with the code, follow the code and tell the Chef.

Choose three to seven areas. An area is something that now behaves differently, not a file. Leave out tests, generated files, formatting and repeated edits, unless they are the point of the change. For a tiny diff, say that a walkthrough is not needed and explain it in chat.

## 3. Choose the top section

| The diff changes | `top` |
|---|---|
| Steps in one process | `map` |
| A page that people see | `screens` |
| Several separate behaviors, or none of the above | `table` |

If more than one fits, use the one that covers the main purpose. Do not draw a map for changes that have no flow. `screens` needs screenshots from before and after the change. If the app cannot run, use `table`.

## 4. Write and build the page

Read [the page format](references/spec.md), write `DIR/spec.json`, then run:

```bash
python3 SKILL_DIR/scripts/walkthrough.py build DIR
```

Rules for the content:

- Write short, plain sentences. Explain a project term when you first use it.
- Say what happened before and what happens now.
- If a claim has a limit, put the limit on the page next to the claim, not only in the reply.
- Use plain words in the top section and the pictures. Keep function names and arguments for the code view.
- Make each picture show the behavior: an example input, the steps, the result. Do not repeat the sentence in boxes.
- Use a small example with actual values. Run the code to get its result when that is cheap and safe. Label an invented example as an example.
- Keep each code excerpt short. Choose the lines that make the sentence true.
- Never type code lines into the page. Give index numbers, and the script copies the lines.
- Never include a secret or personal data, also when the diff contains it.
- Keep the supplied dark style, also when a host tool suggests its own theme. Do not edit `index.html`. Do not add cards, icons, gradients, badges or summary statistics.

## 5. Check and show it

Look at the page at desktop and phone width. Open each area in both modes. Correct text that is cut off, arrows that point the wrong way, and sentences that the code does not support.

- In T3 Code, use `html_preview` at width 728 and 375. Then call `html_render` with the path of `DIR/index.html` and the height from the preview. `html_preview` shows only the first area. To check the others, set `"open"` in the spec and build again, or use an available headless browser.
- In other hosts, give the Chef the absolute path of `DIR/index.html`.

Do not write files into the repository. Do not publish the page or comment on the pull request unless the Chef asks.

In the reply, do not repeat the page. Say only:

- which diff you used, if the Chef did not name one;
- where the description and the code do not agree;
- claims on the page that you did not check;
- a surprising behavior that the Chef should know about.

## 6. Publish as a GitHub PR artifact

When publishing to a GitHub pull request's Artifacts tab (only when the Chef asks or approves), build a zero-JS page with `--static` because GitHub's `embedded_html` sandbox does not run inline scripts:

```bash
python3 SKILL_DIR/scripts/walkthrough.py build DIR --static
python3 -c 'import json, pathlib, sys; print(json.dumps({"body": pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"), "type": "embedded_html", "commit_oid": sys.argv[2]}))' DIR/index.html "$HEAD_SHA" \
  | gh api -X PUT "/repos/{owner}/{repo}/pulls/{pr_number}/artifacts/walkthrough.html" --input -
```

If an existing `walkthrough.html` artifact has a different `type`, GitHub returns HTTP 409. Delete it first, then run the `PUT` again:

```bash
gh api -X DELETE "/repos/{owner}/{repo}/pulls/{pr_number}/artifacts/walkthrough.html"
```
