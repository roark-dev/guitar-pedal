#!/usr/bin/env python3
"""A very small structural checker for Swift sources, used because no Swift compiler is
available in the authoring environment. It does NOT replace `swift build`; it catches the
mistakes that are easy to make when writing Swift blind:

  * unbalanced (), [], {} — ignoring strings, comments and string interpolation nesting
  * `case` arms with associated values whose `let` binding count mismatch is not checked
    (too hard here) — but it flags `switch` without `default`/exhaustive is NOT checked
  * duplicate top-level type names across the package
  * `public` types referencing `internal`-looking helpers is NOT checked

Exit 1 if anything is found. Run: tools/swiftlint_lite.py <dir> [<dir>...]
"""
import os
import re
import sys


def strip_strings_and_comments(src: str) -> str:
    out = []
    i, n = 0, len(src)
    while i < n:
        c = src[i]
        if src.startswith("//", i):
            j = src.find("\n", i)
            i = n if j < 0 else j
            continue
        if src.startswith("/*", i):
            depth, i = 1, i + 2
            while i < n and depth:
                if src.startswith("/*", i):
                    depth += 1
                    i += 2
                elif src.startswith("*/", i):
                    depth -= 1
                    i += 2
                else:
                    i += 1
            continue
        if src.startswith('"""', i):
            j = src.find('"""', i + 3)
            i = n if j < 0 else j + 3
            out.append('""')
            continue
        if c == '"':
            # string literal with escapes and interpolation \( ... )
            i += 1
            while i < n and src[i] != '"':
                if src[i] == "\\":
                    if src.startswith("\\(", i):
                        depth, i = 1, i + 2
                        start = i
                        while i < n and depth:
                            if src[i] == "(":
                                depth += 1
                            elif src[i] == ")":
                                depth -= 1
                            elif src[i] == '"':
                                # nested string in interpolation: skip it
                                i += 1
                                while i < n and src[i] != '"':
                                    i += 2 if src[i] == "\\" else 1
                            i += 1
                        out.append("(" + strip_strings_and_comments(src[start:i - 1]) + ")")
                        continue
                    i += 2
                    continue
                i += 1
            i += 1
            out.append('""')
            continue
        out.append(c)
        i += 1
    return "".join(out)


def check_file(path: str, problems: list, type_names: dict):
    src = open(path, encoding="utf-8").read()
    code = strip_strings_and_comments(src)
    pairs = {")": "(", "]": "[", "}": "{"}
    stack = []
    line = 1
    for ch in code:
        if ch == "\n":
            line += 1
        elif ch in "([{":
            stack.append((ch, line))
        elif ch in ")]}":
            if not stack or stack[-1][0] != pairs[ch]:
                problems.append(f"{path}:{line}: unexpected '{ch}'")
                return
            stack.pop()
    for ch, ln in stack:
        problems.append(f"{path}:{ln}: unclosed '{ch}'")
    # top-level declarations only (nested types may legitimately share names)
    for m in re.finditer(r"^(?:public |internal |private |fileprivate |final |indirect |@\w+ )*(struct|enum|class|actor|protocol) (\w+)", code, re.M):
        name = m.group(2)
        type_names.setdefault(name, []).append(path)
    # common blind-writing slips
    for ln, text in enumerate(code.splitlines(), 1):
        if re.search(r"\bfunc \w+\([^)]*\)\s*->\s*$", text):
            problems.append(f"{path}:{ln}: dangling return arrow")
        if re.search(r"\bcase\s+\.\w+\s*\(\s*\)", text):
            problems.append(f"{path}:{ln}: empty associated value tuple in case pattern")


def main(dirs):
    problems, type_names = [], {}
    files = 0
    for d in dirs:
        for root, _, names in os.walk(d):
            for nme in names:
                if nme.endswith(".swift"):
                    files += 1
                    check_file(os.path.join(root, nme), problems, type_names)
    # duplicate top-level names only matter within one module; report nested dupes loosely
    for name, paths in type_names.items():
        if len(paths) > 1 and name not in ("Options", "State", "Step", "Action", "Fixture", "Effect", "Param", "Line"):
            problems.append(f"type '{name}' declared in several files: {paths}")
    print(f"checked {files} Swift files")
    for p in problems:
        print(" -", p)
    return 0 if not problems else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:] or ["."]))
