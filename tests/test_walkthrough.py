from __future__ import annotations

import contextlib
from html.parser import HTMLParser
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "skills/walkthrough/scripts"))
import walkthrough


class WalkthroughTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.repo, self.out = Path(temporary.name, "shop"), Path(temporary.name, "out")
        self.repo.mkdir()
        self.git("init", "-q", "-b", "master")
        (self.repo / "send.py").write_text("def send():\n    post()\n    return 1\n")
        (self.repo / "sql.txt").write_text("-- old comment\nkeep\n")
        self.git("add", "--all")
        self.git("-c", "user.name=Test", "-c", "user.email=test@example.invalid", "commit", "-qm", "Start")
        (self.repo / "send.py").write_text("def send():\n    retry(post)  # </script>\n    return 1\n")
        (self.repo / "sql.txt").write_text("keep\n")
        (self.repo / "tests").mkdir()
        (self.repo / "tests/new test.py").write_text("one\ntwo\n")
        self.addCleanup(os.chdir, os.getcwd())
        os.chdir(self.repo)

    def git(self, *arguments):
        subprocess.run(["git", *arguments], cwd=self.repo, check=True, capture_output=True)

    def call(self, *arguments):
        output, errors = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(output), contextlib.redirect_stderr(errors):
            code = walkthrough.main([str(a) for a in arguments])
        return code, output.getvalue(), errors.getvalue()

    def spec(self, *build_args, **changes):
        area = {
            "id": "send", "tile": "Send", "new": "tries again", "heading": "Send tries again", "line": "It retries.",
            "picture": "<div class=bx>retry</div>",
            "code": [{"say": "It retries.", "file": "send.py", "lines": "0-2"}],
        }
        area.update(changes.pop("area", {}))
        spec = {"title": "Retry", "desc": "Retry.", "top": "table", "areas": [area],
                "rest": [{"label": "Tests", "files": ["tests/*"]}], **changes}
        (self.out / "spec.json").write_text(json.dumps(spec))
        return self.call("build", self.out, *build_args)

    def page(self):
        text = (self.out / "index.html").read_text()
        line = next(line for line in text.splitlines() if line.startswith("const D="))
        return text, json.loads(line[len("const D="):-1])

    def test_worktree_page_copies_lines_and_counts_the_rest(self):
        code, output, _ = self.call("diff", "worktree", "--out", self.out)
        self.assertEqual(code, 0)
        self.assertIn("+2 -0\ttests/new test.py", output)
        # A removed line that starts with "-- " looks like a file header.
        self.assertIn("+0 -1\tsql.txt", output)
        self.assertEqual(self.spec()[0], 0)
        text, data = self.page()
        self.assertEqual((data["repo"], data["shown"], data["total"]), ("shop", 2, 5))
        self.assertEqual(data["rest"], [["Tests", 2], ["Other changes", 1]])
        self.assertEqual(data["areas"][0]["code"][0]["lines"][2], ["+", None, 2, "    retry(post)  # </script>"])
        self.assertEqual(text.count("</script>"), 1)

    def test_range_does_not_include_uncommitted_changes(self):
        self.git("add", "send.py")
        self.git("-c", "user.name=Test", "-c", "user.email=test@example.invalid", "commit", "-qm", "Change")
        _, output, _ = self.call("diff", "HEAD~1..HEAD", "--out", self.out)
        self.assertEqual(output, "+1 -1\tsend.py\n")

    def test_build_rejects_wrong_input(self):
        self.call("diff", "worktree", "--out", self.out)
        excerpt = {"say": "x", "file": "send.py"}
        for changes, message in (
            ({"area": {"code": [{**excerpt, "lines": "0-99"}]}}, "outside"),
            ({"area": {"code": [{**excerpt, "lines": "0"}]}}, "no changed line"),
            ({"area": {"code": [{**excerpt, "file": "no.py", "lines": "0"}]}}, "not in the diff"),
            ({"area": {"picture": "<script>1</script>"}}, "scripts"),
            ({"area": {"picture": "<img src=//example.invalid/a.png>"}}, "remote"),
            ({"area": {"picture": "<img src=../a.png>"}}, "is not in"),
            ({"area": {"picture": "<div class=bx g>ok</div>"}}, "put quotes"),
            ({"top": "map", "map": [{"text": "Start", "col": 1, "row": 1}]}, "each area"),
            ({"top": "map", "map": [{"text": "Start", "col": 1, "row": 1}, {"area": "send", "col": "1-2", "row": 1}]}, "same position"),
            ({"top": "screens"}, "missing field 'thumb'"),
        ):
            with self.subTest(message):
                code, _, errors = self.spec(**changes)
                self.assertEqual(code, 1)
                self.assertIn(message, errors)
        self.assertFalse((self.out / "index.html").exists())

    def test_map_gives_narrow_columns_to_end_points(self):
        self.call("diff", "worktree", "--out", self.out)
        code, _, errors = self.spec(top="map", map=[
            {"text": "Order", "col": 1, "row": 1}, {"area": "send", "col": "2-3", "row": 1, "from": "left"}])
        self.assertEqual((code, errors), (0, ""))
        self.assertEqual(self.page()[1]["map"]["columns"], "78px minmax(0,1fr) minmax(0,1fr)")

    def test_static_build_has_no_scripts_and_renders_all_areas(self):
        self.call("diff", "worktree", "--out", self.out)
        areas = [
            {
                "id": "send", "tile": "Send", "old": "stops", "new": "tries again", "group": "Network",
                "heading": "Send tries again", "line": "It retries.",
                "picture": "<div class=bx>retry picture</div>",
                "code": [{"say": "It retries.", "file": "send.py", "lines": "0-2"}],
            },
            {
                "id": "sql", "tile": "SQL", "new": "drops old comment", "group": "Cleanup",
                "heading": "Old SQL comment removed", "line": "The comment is gone.",
                "picture": "<div class=bx>sql picture</div>",
                "code": [{"say": "Drops the comment.", "file": "sql.txt", "lines": "0-1"}],
            },
        ]
        code, output, errors = self.spec("--static", areas=areas, open="sql:code")
        self.assertEqual((code, errors), (0, ""))
        self.assertIn("Shows 3 of 5 changed lines.", output)
        html = (self.out / "index.html").read_text(encoding="utf-8")

        class Collector(HTMLParser):
            def __init__(self):
                super().__init__()
                self.tags = []

            def handle_starttag(self, tag, attrs):
                self.tags.append((tag, dict(attrs)))

        parser = Collector()
        parser.feed(html)
        parser.close()
        tag_names = [tag for tag, _ in parser.tags]
        self.assertNotIn("script", tag_names)
        self.assertNotIn("<script", html.lower())
        self.assertNotIn("</script>", html.lower())
        self.assertIn("<title>Retry uncommitted changes</title>", html)
        self.assertIn('href="#area-send"', html)
        self.assertIn('href="#area-sql"', html)
        self.assertIn('id="area-send"', html)
        self.assertIn('id="area-sql"', html)
        self.assertIn("retry picture", html)
        self.assertIn("sql picture", html)
        self.assertIn("retry(post)", html)
        self.assertIn("# &lt;/script&gt;", html)
        self.assertIn("Drops the comment.", html)
        self.assertIn("<details class=cd>", html)
        self.assertIn("<details class=cd open>", html)
        self.assertIn("This walkthrough shows 3 of 5 changed lines. See what it leaves out", html)

    def test_static_build_supports_map_screens_and_collapsed_deletions(self):
        # Create a file with 12 removed lines to exercise native <details> folding.
        (self.repo / "big.txt").write_text("".join(f"old {i}\n" for i in range(12)))
        self.git("add", "big.txt")
        self.git("-c", "user.name=Test", "-c", "user.email=test@example.invalid", "commit", "-qm", "Big")
        (self.repo / "big.txt").write_text("keep\n")
        self.call("diff", "worktree", "--out", self.out)

        code, _, errors = self.spec(
            "--static",
            top="map",
            map=[{"text": "Start", "col": 1, "row": 1}, {"area": "send", "col": "2-3", "row": 1, "from": "left"}],
            area={"code": [{"say": "Removes old lines.", "file": "big.txt", "lines": "0-12"}]},
        )
        self.assertEqual((code, errors), (0, ""))
        html = (self.out / "index.html").read_text(encoding="utf-8")
        self.assertNotIn("<script", html.lower())
        self.assertIn("grid-template-columns:78px minmax(0,1fr) minmax(0,1fr)", html)
        self.assertIn("<details class=mr><summary class=more>Show 8 more removed lines</summary>", html)

        # Also check screens top section with an embedded thumbnail.
        (self.out / "thumb.png").write_bytes(b"\x89PNG\r\n\x1a\n")
        code, _, errors = self.spec("--static", top="screens", area={"thumb": "thumb.png"})
        self.assertEqual((code, errors), (0, ""))
        html = (self.out / "index.html").read_text(encoding="utf-8")
        self.assertNotIn("<script", html.lower())
        self.assertIn("data:image/png;base64,", html)

        # Default build still works and produces the JS-driven page.
        code, _, errors = self.spec()
        self.assertEqual((code, errors), (0, ""))
        text, data = self.page()
        self.assertEqual(text.count("<script>"), 1)
        self.assertEqual(data["title"], "Retry")


if __name__ == "__main__":
    unittest.main()
