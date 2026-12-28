#!/usr/bin/env python3
"""Conservative docs-only tier: four known, regular static files, no renames."""
import argparse
import hashlib
import json
import posixpath
import re
import subprocess
import sys
from html import unescape
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import unquote, urlsplit

READMES = frozenset({"README.md", "README.en.md"})
PAGES = frozenset({"site/index.html", "site/en/index.html"})
DOC_PATHS = READMES | PAGES
# The reviewed one-time HTML insertion slots depend on this exact showcase
# DOM, JS and CSS. Any future active/base redesign is unknown and must use
# full Mac CI until deliberately reviewed and pinned in a new policy PR.
REVIEWED_SITE = {
    "site/index.html": "c733204f8d7cbd66e4156a54f4ad3e1d8ec44b926c213e325b1a8603f18b3cd5",
    "site/en/index.html": "a0831c5ed67ad0fe3f8a11162d78d24052060ef07da6bb6e8c379c8ab1375e83",
    "site/assets/showcase.js": "8dfcd84bd8329d44c65b48aa943732aebacd4db856b87377fa048ea920e92ce5",
    "site/assets/showcase.css": "156011ec26ec0b068445575a021c540cde3c403c0e2ab3d54cc6f943ab8fa8bd",
}

# Only simple static body elements may be added or changed in the fast tier.
# Everything else (including scripts, style, media, forms, SVG, metadata)
# must retain its exact serialized active surface and order.
STATIC = frozenset({"a", "p", "section", "h2", "h3", "div", "span", "ul",
                    "ol", "li", "strong", "em", "b", "i", "code", "pre",
                    "blockquote", "br", "small"})
STATIC_ATTRS = frozenset({"class", "id", "title", "lang", "href"})
VOID = frozenset({"area", "base", "br", "col", "embed", "hr", "img", "input",
                  "link", "meta", "param", "source", "track", "wbr"})


def git(*args):
    return subprocess.check_output(["git", *args], stderr=subprocess.PIPE)


def merge_base(base):
    return git("merge-base", base, "HEAD").decode("ascii").strip()


def diff_entries(base, tip="HEAD"):
    # No rename detection: both sides of a move appear as D/A and are full tier.
    raw = git("diff", "--raw", "-z", "--no-renames", base, tip, "--")
    parts = raw.split(b"\0")
    if parts[-1] != b"" or (len(parts) - 1) % 2:
        raise ValueError("unexpected raw diff format")
    pairs = []
    for i in range(0, len(parts) - 1, 2):
        meta = parts[i].decode("ascii").split()
        if len(meta) != 5:
            raise ValueError("unexpected raw diff entry")
        pairs.append((meta[0], meta[1], meta[4], parts[i + 1].decode("utf-8")))
    return pairs


def safe_href(value):
    if not value or re.search(r"[\x00-\x20\x7f\\]", value):
        return False
    if re.search(r"%(?![0-9A-Fa-f]{2})", value):
        return False
    # Reject ambiguous encodings rather than guessing browsers' URL parser.
    # Decode twice for nested escapes and HTML entities; normalize ignored
    # controls only for protocol inspection (not lookup of actual paths).
    candidate = value
    seen = set()
    for _ in range(4):
        if candidate in seen:
            return True
        seen.add(candidate)
        clean = re.sub(r"[\x00-\x20\x7f]", "", candidate)
        if clean.startswith("//") or "\\" in clean:
            return False
        try:
            parsed = urlsplit(clean)
            if parsed.scheme.lower() not in ("", "http", "https"):
                return False
            if parsed.scheme and (not parsed.hostname or parsed.username is not None or parsed.password is not None):
                return False
            _ = parsed.port  # raises ValueError for a malformed explicit port
            if parsed.netloc and not parsed.scheme:
                return False
        except ValueError:
            return False
        candidate = unescape(unquote(candidate, errors="strict"))
    # Repeated/nested transformation is deliberately out of the fast tier.
    return False


def changed_lines(base, path):
    """Parse zero-context hunks by counts, never strip +++/--- within a hunk."""
    patch = git("diff", "--no-ext-diff", "--no-textconv", "--no-color",
                "--unified=0", base, "HEAD", "--", path).decode("utf-8")
    old = new = 0
    seen = False
    for line in patch.splitlines():
        if old or new:
            if line.startswith("-") and old:
                old -= 1
                yield "-", line[1:]
            elif line.startswith("+") and new:
                new -= 1
                yield "+", line[1:]
            else:
                raise ValueError("unexpected hunk body")
            continue
        if line.startswith("@@ "):
            m = re.fullmatch(r"@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@(?:.*)", line)
            if not m:
                raise ValueError("unexpected hunk header")
            old = int(m.group(2) if m.group(2) is not None else 1)
            new = int(m.group(4) if m.group(4) is not None else 1)
            seen = True
            continue
        if seen or not line.startswith(("diff --git ", "index ", "--- a/", "+++ b/")):
            # Including a no-newline marker after a hunk, binary, or unknown diff.
            raise ValueError("unexpected diff metadata")
    if old or new or not seen:
        raise ValueError("incomplete or missing hunk")


def markdown_safe_patch(base, path):
    for _, body in changed_lines(base, path):
        if "![" in body or re.search(r"[<>]|(?:^\s*(?:```|~~~))|^\s*\[[^]]+\]:", unescape(body)):
            return False
        links = re.findall(r"\]\(([^\s)]+)\)", body)
        if body.count("](") != len(links) or any(not safe_href(url) for url in links):
            return False
    return True


# Do not generalize “static HTML” to arbitrary DOM changes. Showcase.js uses
# exact existing element IDs, classes and child order. Only two additive
# noninteractive text fragments, at documented positions, may use the tier.
CTA = '    <div class="cta">\n'
DOWNLOAD = '  <section class="download" id="download">\n'
META = re.compile(r'    <p class="meta">([^<>\r\n]+)</p>\n$')
LEAD = re.compile(r'    <p class="lead">[^<>\r\n]+</p>\n$')
SECTION_START = '  <section class="feature" id="use-cases">\n'
SECTION_PATTERN = re.compile(
    r'  <section class="feature" id="use-cases">\n'
    r'    <p class="num">([^<>\r\n]+)</p>\n'
    r'    <h2>([^<>\r\n]+)</h2>\n'
    r'    <p class="sub">([^<>\r\n]+)</p>\n'
    r'    <p class="sub">([^\r\n]+)</p>\n'
    r'  </section>\n\n$')
ANCHOR = re.compile(r'<a href="([^"<>]+)"(?: lang="(?:en|zh-Hans)")?>([^<>\r\n]+)</a>')
GH_PATHS = frozenset({"/blackkcold/newshot", "/blackkcold/newshot/",
                     "/blackkcold/newshot/blob/main/README.md",
                     "/blackkcold/newshot/blob/main/README.en.md",
                     "/blackkcold/newshot/blob/main/Docs/PRIVACY.md"})


def safe_section_links(value):
    links = value.split(" · ")
    if not 1 <= len(links) <= 6:
        return False
    for link in links:
        m = ANCHOR.fullmatch(link)
        if not m or not safe_href(m.group(1)):
            return False
        url = urlsplit(m.group(1))
        if url.scheme != "https" or url.netloc != "github.com" or url.path not in GH_PATHS or url.query:
            return False
    return True


def html_additive_only(before, after):
    """Strip only the permitted inserts and require the original bytes back."""
    if before == after:
        return False
    candidate = after
    if before.count(CTA) != 1 or candidate.count(CTA) != 1:
        return False
    left, right = candidate.split(CTA)
    old_left, _ = before.split(CTA)
    added = META.search(left)
    if added and LEAD.search(old_left) and LEAD.search(left[:added.start()]):
        candidate = left[:added.start()] + CTA + right
    if before.count(DOWNLOAD) != 1 or candidate.count(DOWNLOAD) != 1:
        return False
    left, right = candidate.split(DOWNLOAD)
    if SECTION_START not in before and candidate.count(SECTION_START) == 1:
        sec = SECTION_PATTERN.search(left)
        if sec and safe_section_links(sec.group(4)):
            candidate = left[:sec.start()] + DOWNLOAD + right
    # All existing markup, IDs, classes, text, unknown and interactive
    # elements, nesting and order are byte-for-byte unchanged.
    return candidate == before


def verified_merge(base, head, merge):
    """Require exact pull_request checkout, recorded commit parents, and both diffs."""
    if not all(re.fullmatch(r"[0-9a-f]{40}", x or "") for x in (base, head, merge)):
        return False
    try:
        if git("rev-parse", "HEAD").decode().strip() != merge:
            return False
        if git("show", "-s", "--format=%P", merge).decode().split() != [base, head]:
            return False
        common = git("merge-base", base, head).decode().strip()
        for start, end in ((base, merge), (common, head)):
            entries = diff_entries(start, end)
            if not entries or any((old,new,status)!=(":100644","100644","M") or path not in DOC_PATHS
                                  for old,new,status,path in entries):
                return False
        return True
    except (OSError, ValueError, subprocess.CalledProcessError, UnicodeError):
        return False


class Page(HTMLParser):
    def __init__(self, text):
        super().__init__(convert_charrefs=True)
        self.protected = []
        self.active = []
        self.ids = set()
        self.links = []
        self.jsonld = []
        self.scripts = []
        self.tag_counts = {}
        self.canonical = []
        self.alternates = []
        self.stack = []
        self.errors = []
        self.feed(text)
        self.close()
        if self.active or self.stack:
            self.errors.append("unclosed HTML tag")

    def _start(self, tag, attrs):
        if tag not in VOID:
            self.stack.append(tag)
        self.tag_counts[tag] = self.tag_counts.get(tag, 0) + 1
        d = dict(attrs)
        if len(d) != len(attrs):
            self.errors.append("duplicate HTML attribute")
        if "id" in d:
            if d["id"] in self.ids:
                self.errors.append("duplicate HTML id: " + str(d["id"]))
            self.ids.add(d["id"])
        for key in ("href", "src", "poster"):
            if key in d and d[key] is not None:
                self.links.append(d[key])
        if tag == "link":
            if d.get("rel") == "canonical":
                self.canonical.append(d.get("href"))
            if d.get("rel") == "alternate":
                self.alternates.append((d.get("hreflang"), d.get("href")))
        if tag == "script":
            if d.get("src"):
                self.scripts.append(d["src"])
            elif d.get("type") == "application/ld+json":
                self.jsonld.append([])
        safe = tag in STATIC and all(
            k in STATIC_ATTRS and (k != "href" or (tag == "a" and safe_href(v)))
            and v is not None for k, v in attrs
        )
        # Protect all non-allowlisted start tags and their attributes,
        # plus data inside script/style. Record protected ends unconditionally
        # for tag names outside the allowlist.
        if not safe:
            self.protected.append(("start", self.get_starttag_text()))
        if tag in ("script", "style"):
            self.active.append((tag, tag == "script" and d.get("type") == "application/ld+json" and not d.get("src")))

    def handle_starttag(self, tag, attrs):
        self._start(tag, attrs)

    def handle_startendtag(self, tag, attrs):
        self._start(tag, attrs)
        if tag not in VOID:
            self.handle_endtag(tag)

    def handle_endtag(self, tag):
        if not self.stack or self.stack[-1] != tag:
            self.errors.append("unbalanced HTML tag: " + tag)
        else:
            self.stack.pop()
        if tag not in STATIC:
            self.protected.append(("end", tag))
        if tag in ("script", "style"):
            if not self.active or self.active[-1][0] != tag:
                self.errors.append("unbalanced active HTML tag")
            else:
                self.active.pop()

    def handle_data(self, data):
        if self.active:
            self.protected.append(("active-data", data))
            if self.active[-1][1]:
                self.jsonld[-1].append(data)

    def handle_decl(self, decl):
        self.protected.append(("declaration", decl))

    def unknown_decl(self, decl):
        self.protected.append(("unknown-declaration", decl))

    def handle_pi(self, data):
        self.protected.append(("processing-instruction", data))


def classify(base, head=None, merge=None):
    try:
        if (head is not None or merge is not None) and not verified_merge(base, head, merge):
            return False, "unverified pull-request checkout (full tier)"
        common = merge_base(base)
        entries = diff_entries(common)
        if not entries:
            return False, "empty diff is not a verified documentation change"
        if any(path in PAGES for _, _, _, path in entries):
            if any(hashlib.sha256(git("show", f"{common}:{path}")).hexdigest() != digest
                   for path, digest in REVIEWED_SITE.items()):
                return False, "base showcase revision not reviewed (full tier)"
        for old, new, status, path in entries:
            if (old, new, status) != (":100644", "100644", "M") or path not in DOC_PATHS:
                return False, "unknown path, type, or change operation (full tier)"
            before = git("show", f"{common}:{path}").decode("utf-8", errors="strict")
            after = git("show", f"HEAD:{path}").decode("utf-8", errors="strict")
            if "\0" in before or "\0" in after:
                return False, "binary docs content (full tier)"
            if path in READMES and not markdown_safe_patch(common, path):
                return False, "Markdown active or unfamiliar link syntax (full tier)"
            if path in PAGES:
                a, b = Page(before), Page(after)
                if a.errors or b.errors or a.protected != b.protected or not html_additive_only(before, after):
                    return False, "HTML differs beyond exact noninteractive additive slots (full tier)"
        return True, "verified static docs-only diff"
    except (OSError, ValueError, subprocess.CalledProcessError, UnicodeError):
        return False, "cannot prove docs-only diff (full tier)"


def slug(heading):
    return re.sub(r"[^\w\- ]", "", heading.lower(), flags=re.UNICODE).replace(" ", "-")


def markdown_anchors(text):
    return {slug(m.group(1).strip()) for m in re.finditer(r"^#{1,6}\s+(.+?)\s*$", text, re.M)}


def tree_path(path):
    p = Path(path)
    if p.is_absolute() or ".." in p.parts:
        raise ValueError(f"unsafe local link: {path}")
    if p.is_dir():
        p = p / "index.html"
    if not p.is_file():
        raise ValueError(f"missing local link: {path}")
    if not p.resolve().is_relative_to(Path.cwd().resolve()):
        raise ValueError(f"link escapes checkout: {path}")
    if p.is_symlink():
        raise ValueError(f"local link is symlink: {path}")
    return p


def inspect_page(path):
    p = Page(Path(path).read_text(encoding="utf-8"))
    for tag in ("html", "head", "body", "title", "h1"):
        if p.tag_counts.get(tag) != 1:
            raise ValueError(f"{path}: expected exactly one {tag}")
    if p.errors:
        raise ValueError(f"{path}: {p.errors[0]}")
    suffix = "en/" if path.startswith("site/en/") else ""
    canonical = "https://blackkcold.github.io/newshot/" + suffix
    if p.canonical != [canonical]:
        raise ValueError(f"{path}: wrong canonical")
    expected = {("zh-Hans", "https://blackkcold.github.io/newshot/"),
                ("en", "https://blackkcold.github.io/newshot/en/"),
                ("x-default", "https://blackkcold.github.io/newshot/")}
    if set(p.alternates) != expected or len(p.alternates) != len(expected):
        raise ValueError(f"{path}: reciprocal language alternatives missing")
    if not p.jsonld:
        raise ValueError(f"{path}: missing JSON-LD")
    for data in p.jsonld:
        json.loads("".join(data))
    for src in p.scripts:
        u = urlsplit(src)
        if u.scheme or u.netloc:
            raise ValueError(f"{path}: external script not accepted by static build")
        tree_path(posixpath.normpath(posixpath.join(posixpath.dirname(path), unquote(u.path))))
    return p


def test_link(value, path, anchors):
    url = urlsplit(value)
    if not safe_href(value):
        raise ValueError(f"{path}: malformed, ambiguous, or unsafe URL: {value}")
    if not url.netloc and not url.scheme:
        if not url.path:
            if url.fragment and unquote(url.fragment) not in anchors:
                raise ValueError(f"{path}: missing anchor #{url.fragment}")
            return
        target = posixpath.normpath(posixpath.join(posixpath.dirname(path), unquote(url.path)))
    elif url.netloc == "blackkcold.github.io" and url.path.startswith("/newshot/"):
        target = posixpath.join("site", unquote(url.path.removeprefix("/newshot/")))
    elif url.netloc == "github.com" and (url.path == "/blackkcold/newshot" or url.path.startswith("/blackkcold/newshot/")):
        tail = url.path.removeprefix("/blackkcold/newshot").strip("/")
        if tail.startswith("blob/main/"):
            target = unquote(tail.removeprefix("blob/main/"))
        elif tail == "":
            target = "README.md"
        else:
            return  # Releases/downloads verified independently on publication.
    else:
        return
    if path in PAGES and not url.scheme and not url.netloc and not target.startswith("site/") and target != "site":
        raise ValueError(f"{path}: page link outside published site")
    target_file = tree_path(target)
    if url.fragment and target.endswith(".md"):
        other = markdown_anchors(target_file.read_text(encoding="utf-8"))
        if unquote(url.fragment) not in other:
            raise ValueError(f"{path}: missing Markdown anchor {value}")
    elif url.fragment and target_file.suffix == ".html":
        other = Page(target_file.read_text(encoding="utf-8"))
        if unquote(url.fragment) not in other.ids:
            raise ValueError(f"{path}: missing HTML anchor {value}")


def added_markdown_links(base, path):
    # Use the same strict hunk parser as the tier decision.
    for side, line in changed_lines(merge_base(base), path):
        if side == "+":
            yield from re.findall(r"\]\(([^\s)]+)\)", line)

def check(mode, base, head=None, merge=None):
    docs, reason = classify(base, head, merge)
    if not docs:
        raise ValueError("docs tier verdict mismatch: " + reason)
    if mode == "lint":
        git("diff", "--check", merge_base(base), "HEAD", "--")
        for path in DOC_PATHS:
            Path(path).read_text(encoding="utf-8")
        return
    if mode == "build":
        for path in PAGES:
            p = inspect_page(path)
            for link in p.links:
                url = urlsplit(link)
                if not url.scheme and not url.netloc and url.path:
                    target = posixpath.normpath(posixpath.join(posixpath.dirname(path), unquote(url.path)))
                    if target != "site" and not target.startswith("site/"):
                        raise ValueError(f"{path}: static reference escapes published site")
                    tree_path(target)
        return
    if mode == "app-tests":
        for path in PAGES:
            p = inspect_page(path)
            for link in p.links:
                test_link(link, path, p.ids)
        changed = {p for _, _, _, p in diff_entries(merge_base(base))}
        for path in READMES & changed:
            anchors = markdown_anchors(Path(path).read_text(encoding="utf-8"))
            for link in added_markdown_links(base, path):
                test_link(link, path, anchors)
        return
    raise ValueError("unknown check mode")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", choices=["classify", "lint", "build", "app-tests"])
    parser.add_argument("--base", required=True)
    parser.add_argument("--head")
    parser.add_argument("--merge")
    args = parser.parse_args()
    if args.mode == "classify":
        docs, reason = classify(args.base, args.head, args.merge)
        print("false" if docs else "true")
        print(reason, file=sys.stderr)
    else:
        check(args.mode, args.base, args.head, args.merge)
        print("document validation passed: " + args.mode)


if __name__ == "__main__":
    main()
