#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Checks the format and common mistakes of our code, one language at a time or all.
# usage: tools/check.sh [--fix] [shell|c|python|web|workflows]...

set -euo pipefail
cd "$(dirname "$0")/.."
fix=
if [ "${1:-}" = --fix ]; then
	fix=1
	shift
fi
[ $# -gt 0 ] || set -- shell c python web workflows

files() { git ls-files -co --exclude-standard -- "$@" | grep -v '^third_party/'; }

check_shell() {
	# module/ runs in Android's shell, mksh. Not reported there: sourced files (1090, 1091),
	# variables used across files (2034, 2154), functions called indirectly (2317).
	files 'module/*.sh' | xargs shfmt ${fix:+-w} -d -ln mksh
	files 'module/*.sh' | xargs shellcheck -s ksh -e SC1090,SC1091,SC2034,SC2154,SC2317
	files 'kernel/*.sh' 'tools/*.sh' | xargs shfmt ${fix:+-w} -d -ln bash
	files 'kernel/*.sh' 'tools/*.sh' | xargs shellcheck -s bash
}

check_c() {
	files '*.c' '*.h' | xargs pipx run clang-format==23.1.8 \
		"$([ -n "$fix" ] && echo -i || echo --dry-run)" --Werror
}

check_python() {
	files '*.py' | xargs pipx run black==26.12.0 "$([ -n "$fix" ] && echo --quiet || echo --check)" -l 100
	files '*.py' | xargs pipx run ruff==0.17.8 check --line-length 100
}

check_web() {
	files 'module/webroot/*' | xargs npx --yes prettier@3.10.3 --print-width 100 \
		"$([ -n "$fix" ] && echo --write || echo --check)"
}

check_workflows() {
	actionlint
}

for language in "$@"; do
	echo "== $language"
	"check_$language"
done
