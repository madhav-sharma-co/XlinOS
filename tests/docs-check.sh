#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Documentation checks: every Markdown file has an SPDX header and every relative link resolves.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
fail=0
mapfile -t files < <(git ls-files '*.md' 2>/dev/null || find . -name '*.md' -not -path './.git/*' | sed 's|^\./||')
for f in "${files[@]}"; do
	head -n 5 "$f" | grep -q 'SPDX-License-Identifier' || { printf 'FAIL: %s has no SPDX-License-Identifier header\n' "$f" >&2; fail=1; }
	dir=$(dirname "$f")
	# [text](target) links; skip absolute URLs, mail links and pure anchors
	while IFS= read -r target; do
		target=${target%%#*}
		[[ -z "$target" ]] && continue
		[[ "$target" =~ ^([a-z]+:|//) ]] && continue
		if [[ ! -e "$dir/$target" ]]; then
			printf 'FAIL: %s links to missing file: %s\n' "$f" "$target" >&2; fail=1
		fi
	done < <(grep -oE '\]\([^)[:space:]]+\)' "$f" | sed -E 's/^\]\((.*)\)$/\1/' || true)
done
if [[ $fail -ne 0 ]]; then exit 1; fi
printf 'PASS: %d Markdown files have SPDX headers and resolvable relative links.\n' "${#files[@]}"
