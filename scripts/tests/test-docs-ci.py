"""Adversarial synthetic git-tree cases for the NewShot static docs-only tier."""
import importlib.util
import hashlib
import os
import subprocess
import sys
import tempfile
import textwrap
import unittest
from pathlib import Path

sys.dont_write_bytecode = True
MODULE = Path(__file__).resolve().parents[1] / "check-docs-ci.py"
spec = importlib.util.spec_from_file_location("check_docs_ci", MODULE)
checker = importlib.util.module_from_spec(spec)
spec.loader.exec_module(checker)
HTML = """<!doctype html><html><head><title>NewShot</title>
<script src="assets/showcase.js"></script></head>
<body>
  <section class="hero">
    <p class="lead">Original</p>
    <div class="cta">
      <a href="#features">Link</a>
    </div>
  </section>
  <div id="menuHolder"><p class="menu-hit">real</p></div>
  <section id="features">hello</section>

  <section class="download" id="download">
    <p>Download</p>
  </section>
</body></html>
"""
META_INSERT = '    <p class="meta">NewShot offline first</p>\n'
SECTION_INSERT = """  <section class="feature" id="use-cases">
    <p class="num">04 — Use cases</p>
    <h2>Use it.</h2>
    <p class="sub">Capture and annotate.</p>
    <p class="sub"><a href="https://github.com/blackkcold/newshot">Guide</a> · <a href="https://github.com/blackkcold/newshot/blob/main/README.en.md" lang="en">English</a></p>
  </section>

"""
WORKFLOW = MODULE.parents[1] / ".github/workflows/ci.yml"
WORKFLOW_TEXT = WORKFLOW.read_text(encoding="utf-8")
GUARD_SCRIPT = textwrap.dedent(WORKFLOW_TEXT.split("<<'PY_GUARD'\n", 1)[1].split("\n          PY_GUARD", 1)[0])
LANE_SCRIPT = textwrap.dedent(WORKFLOW_TEXT.split('      - name: Classify exact merge (unknown means full CI)', 1)[1].split('        run: |\n', 1)[1].split('      - name: Test candidate classifier (full tier only)', 1)[0])
AGGREGATE_SCRIPT = textwrap.dedent(WORKFLOW_TEXT.split('      - name: Require every shard to pass', 1)[1].split('        run: |\n', 1)[1])



class TestDocsTier(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.oldcwd = os.getcwd()
        os.chdir(self.tmp.name)
        self.git("init", "-q")
        self.git("config", "user.name", "Synthetic tests")
        self.git("config", "user.email", "synthetic@example.invalid")
        self.git("config", "core.filemode", "true")
        self.write("README.md", "# Hello\n")
        self.write("README.en.md", "# Hello\n")
        self.write("site/index.html", HTML)
        self.write("site/en/index.html", HTML)
        self.write("site/assets/showcase.js", "console.log('old');\n")
        self.write("site/assets/showcase.css", "body { margin: 0; }\n")
        self.write("Docs/anything.md", "# Hello\n")
        self.write("App/Example.swift", "let x = 1\n")
        self.write(".github/workflows/ci.yml", "name: CI\n")
        self.base = self.commit()
        self.production_pins = checker.REVIEWED_SITE
        checker.REVIEWED_SITE = {path: hashlib.sha256(Path(path).read_bytes()).hexdigest()
                                 for path in checker.REVIEWED_SITE}

    def tearDown(self):
        checker.REVIEWED_SITE = self.production_pins
        os.chdir(self.oldcwd)
        self.tmp.cleanup()

    @staticmethod
    def git(*args):
        return subprocess.check_output(["git", *args], stderr=subprocess.PIPE).decode().strip()

    @staticmethod
    def write(path, value):
        p = Path(path)
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(value, encoding="utf-8")

    def commit(self):
        self.git("add", "-A")
        self.git("commit", "-qm", "Synthetic")
        return self.git("rev-parse", "HEAD")

    def check(self, expected, reason=None):
        self.commit()
        docs, message = checker.classify(self.base)
        self.assertEqual(docs, expected, message)
        if reason:
            self.assertIn(reason, message)

    def test_known_readme(self):
        self.write("README.md", "# Hello World\n")
        self.check(True)

    def test_bilingual_static_html(self):
        safe = HTML.replace(checker.CTA, META_INSERT + checker.CTA).replace(checker.DOWNLOAD, SECTION_INSERT + checker.DOWNLOAD)
        for path in ("site/index.html", "site/en/index.html"):
            self.write(path, safe)
        self.check(True)

    def test_existing_text_change_is_full(self):
        self.write("site/index.html", HTML.replace("Original", "Changed"))
        self.check(False)

    def test_menu_holder_rename(self):
        self.write("site/index.html", HTML.replace('id="menuHolder"', 'id="menuHolder-renamed"'))
        self.check(False)

    def test_menu_hit_injection(self):
        self.write("site/index.html", HTML.replace('<p class="menu-hit">real</p>',
                   '<p class="menu-hit">real</p><p class="menu-hit">fake</p>'))
        self.check(False)

    def test_benign_markup_wrong_position(self):
        self.write("site/index.html", HTML.replace("</body>", META_INSERT + "</body>"))
        self.check(False)

    def test_new_section_wrong_class(self):
        self.write("site/index.html", HTML.replace(checker.DOWNLOAD,
                   SECTION_INSERT.replace('class="sub"', 'class="menu-hit"') + checker.DOWNLOAD))
        self.check(False)

    def test_new_section_external_anchor(self):
        self.write("site/index.html", HTML.replace(checker.DOWNLOAD,
                   SECTION_INSERT.replace('https://github.com/blackkcold/newshot"', 'https://elsewhere.invalid/"') + checker.DOWNLOAD))
        self.check(False)

    def test_markdown_diff_prefix_plus_script(self):
        self.write("README.md", "# Hello\n+++<script>alert(1)</script>\n")
        self.check(False)

    def test_markdown_diff_prefix_minus_script(self):
        self.write("README.md", "# Hello\n---<script>alert(1)</script>\n")
        self.check(False)

    def test_existing_base_js_changed_before_docs_pr(self):
        self.write("site/assets/showcase.js", "document.querySelectorAll('.feature');\n")
        self.base = self.commit()
        self.write("site/index.html", HTML.replace(checker.CTA, META_INSERT + checker.CTA))
        self.check(False, "base showcase revision not reviewed")

    def test_existing_base_css_changed_before_docs_pr(self):
        self.write("site/assets/showcase.css", ".feature { display:none; }\n")
        self.base = self.commit()
        self.write("site/index.html", HTML.replace(checker.CTA, META_INSERT + checker.CTA))
        self.check(False, "base showcase revision not reviewed")

    def test_existing_base_html_changed_before_docs_pr(self):
        changed = HTML.replace("Original", "New baseline with unknown behavior")
        self.write("site/index.html", changed)
        self.base = self.commit()
        self.write("site/index.html", changed.replace(checker.CTA, META_INSERT + checker.CTA))
        self.check(False, "base showcase revision not reviewed")

    def test_markdown_external_image_rejected(self):
        self.write("README.md", "# Hello\n![track](https://external.invalid/pixel.png)\n")
        self.check(False)

    def test_unknown_markdown(self):
        self.write("Docs/anything.md", "# Changed\n")
        self.check(False)

    def test_rename(self):
        Path("README.md").rename("Migrated.md")
        self.check(False)

    def test_delete_add(self):
        Path("README.md").unlink()
        self.write("README.unknown.md", "# Hello\n")
        self.check(False)

    def test_executable_mode(self):
        Path("README.md").chmod(0o755)
        self.check(False)

    def test_symlink_typechange(self):
        Path("README.md").unlink()
        Path("README.md").symlink_to("README.en.md")
        self.check(False)

    def test_script_source(self):
        self.write("site/index.html", HTML.replace("assets/showcase.js", "evil.js"))
        self.check(False)

    def test_script_inline(self):
        self.write("site/index.html", HTML.replace("</body>", "<script>alert(1)</script></body>"))
        self.check(False)

    def test_style_changed(self):
        self.write("site/index.html", HTML.replace("</head>", "<style>body{display:none}</style></head>"))
        self.check(False)

    def test_event_handler(self):
        self.write("site/index.html", HTML.replace("<p class=\"lead\">", "<p class=\"lead\" onclick=\"alert(1)\">"))
        self.check(False)

    def test_dangerous_href(self):
        self.write("site/index.html", HTML.replace("#features", "jav&#x09;ascript:alert(1)"))
        self.check(False)

    def test_encoded_scheme(self):
        self.write("site/index.html", HTML.replace("#features", "java%2573cript%253Aalert(1)"))
        self.check(False)

    def test_protocol_relative(self):
        self.write("site/index.html", HTML.replace("#features", "//external.invalid/path"))
        self.check(False)

    def test_invalid_link(self):
        self.write("site/index.html", HTML.replace("#features", "https://host.invalid:bad/path"))
        self.check(False)

    def test_markdown_script(self):
        self.write("README.md", "# Hello\n<script src=\"https://external.invalid/a.js\"></script>\n")
        self.check(False)

    def test_markdown_encoded_url(self):
        self.write("README.md", "# Hello\n[link](java%73cript%3Aalert)\n")
        self.check(False)

    def test_markdown_reference_definition(self):
        self.write("README.md", "# Hello\n[link]: java%73cript%3Aalert\n")
        self.check(False)

    def test_markdown_unknown_link_syntax(self):
        self.write("README.md", "# Hello\n[link](my doc.md)\n")
        self.check(False)

    def test_markdown_normal_https_link(self):
        self.write("README.md", "# Hello\n[link](https://example.invalid/path?q=1)\n")
        self.check(True)

    def test_iframe(self):
        self.write("site/index.html", HTML.replace("</body>", "<iframe src=\"https://example.invalid/\"></iframe></body>"))
        self.check(False)

    def test_build_code_mixed(self):
        self.write("README.md", "# Changed\n")
        self.write("App/Example.swift", "let x = 2\n")
        self.check(False)

    def test_workflow(self):
        self.write(".github/workflows/ci.yml", "name: changed\n")
        self.check(False)

    def test_js(self):
        self.write("site/assets/showcase.js", "console.log('new');\n")
        self.check(False)

    def test_bad_utf8(self):
        Path("README.md").write_bytes(b"\xff")
        self.check(False)

    def test_broken_structure(self):
        self.write("site/index.html", HTML.replace("</p>", ""))
        self.check(False)

    def test_duplicate_ids(self):
        self.write("site/index.html", HTML.replace("</body>", "<p id=\"features\">dup</p></body>"))
        self.check(False)

    def test_empty(self):
        self.assertFalse(checker.classify(self.base)[0])

    def test_invalid_base(self):
        self.assertFalse(checker.classify("missing")[0])

    def test_bad_link_is_rejected(self):
        with self.assertRaises(ValueError):
            checker.test_link("missing.md", "README.md", set())
        with self.assertRaises(ValueError):
            checker.test_link("#missing", "README.md", {"hello"})

    def test_local_anchor_is_accepted(self):
        checker.test_link("#hello", "README.md", {"hello"})


    def synthetic_merge(self, base):
        head = self.commit()
        tree = self.git("rev-parse", "HEAD^{tree}")
        merge = self.git("commit-tree", tree, "-p", base, "-p", head, "-m", "Synthetic merge")
        self.git("checkout", "-q", "--detach", merge)
        return head, merge

    def guard(self, base, head, merge):
        return subprocess.check_output([sys.executable, "-I", "-", base, head, merge],
                                       input=GUARD_SCRIPT.encode()).decode().strip()

    def lane(self, base, head, merge):
        output = Path(self.tmp.name) / "guard-output"
        env = dict(os.environ, EVENT="pull_request", BASE=base, PR_HEAD=head, MERGE=merge,
                   RUNNER_TEMP=self.tmp.name, GITHUB_OUTPUT=str(output))
        subprocess.run(["bash", "-c", LANE_SCRIPT], env=env, check=True,
                       stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        return output.read_text().strip()

    def test_exact_merge_and_inline_guard(self):
        self.write("README.md", "# Hello\nNew text.\n")
        head, merge = self.synthetic_merge(self.base)
        self.assertTrue(checker.verified_merge(self.base, head, merge))
        self.assertTrue(checker.classify(self.base, head, merge)[0])
        self.assertEqual(self.guard(self.base, head, merge), "eligible")

    def test_checkout_or_fork_head_mismatch(self):
        self.write("README.md", "# Hello\nNew text.\n")
        head, merge = self.synthetic_merge(self.base)
        for args in ((self.base, self.base, merge), (self.base, head, head),
                     (self.base, "0"*40, merge), (self.base, "", merge)):
            self.assertFalse(checker.verified_merge(*args))
            self.assertEqual(self.guard(*args), "full")

    def test_missing_base_checker_bootstrap_full(self):
        self.write("README.md", "# Hello\nNew text.\n")
        head, merge = self.synthetic_merge(self.base)
        self.assertEqual(self.guard(self.base, head, merge), "eligible")
        self.assertEqual(self.lane(self.base, head, merge), "code=true")

    def test_self_changed_classifier_full_no_execution(self):
        self.write("scripts/check-docs-ci.py", "raise RuntimeError('candidate code must not classify')\n")
        self.write("README.md", "# Hello\nNew text.\n")
        head, merge = self.synthetic_merge(self.base)
        self.assertEqual(self.guard(self.base, head, merge), "full")
        self.assertEqual(self.lane(self.base, head, merge), "code=true")

    def test_self_changed_test_code_full(self):
        self.write("scripts/tests/test-docs-ci.py", "raise RuntimeError('candidate tests must not classify')\n")
        self.write("README.md", "# Hello\nNew text.\n")
        head, merge = self.synthetic_merge(self.base)
        self.assertEqual(self.guard(self.base, head, merge), "full")
        self.assertEqual(self.lane(self.base, head, merge), "code=true")

    def test_changed_workflow_full(self):
        self.write(".github/workflows/ci.yml", "name: changed\n")
        self.write("README.md", "# Hello\nNew text.\n")
        head, merge = self.synthetic_merge(self.base)
        self.assertEqual(self.guard(self.base, head, merge), "full")
        self.assertEqual(self.lane(self.base, head, merge), "code=true")

    def test_trusted_base_loaded_for_fast_tier(self):
        # Use real candidate checker as trusted base source in a synthetic repo.
        # This synthetic base test fixture avoids recursion into this test suite.
        self.write("scripts/check-docs-ci.py", MODULE.read_text(encoding="utf-8"))
        self.write("scripts/tests/test-docs-ci.py", "print('trusted base fixture test')\n")
        self.write(".github/workflows/ci.yml", WORKFLOW_TEXT)
        base = self.commit()
        self.write("README.md", "# Hello\nNew text.\n")
        head, merge = self.synthetic_merge(base)
        self.assertEqual(self.guard(base, head, merge), "eligible")
        self.assertEqual(self.lane(base, head, merge), "code=false")

    def test_aggregate_unknown_or_missing_output_never_green(self):
        for changes, code, packages, want in (
            ("success", "", "skipped", False),
            ("success", "maybe", "success", False),
            ("failure", "false", "skipped", False),
            ("success", "true", "cancelled", False),
            ("success", "true", "success", True),
            ("success", "false", "skipped", True),
            ("success", "false", "success", False),
        ):
            env = dict(os.environ, CHANGES=changes, CODE=code, PACKAGES=packages)
            result = subprocess.run(["bash", "-c", AGGREGATE_SCRIPT], env=env,
                                    stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            self.assertEqual(result.returncode == 0, want, (changes,code,packages,result.stderr))


if __name__ == "__main__":
    unittest.main()
