#!/usr/bin/env bash
# Static checks: bash syntax, shellcheck (optional), qmllint (optional), rc.xml.
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=tests/lib.sh
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 1

# Shell scripts, and Python helpers (by shebang) checked separately.
mapfile -t ALL < <(
    { ls deploy/pi/bin/* deploy/scripts/*.sh deploy/pi/build-quickshell.sh tests/*.sh tests/tours/*.sh tests/fake-*; } 2>/dev/null
)
SCRIPTS=() PYTHON=()
for f in "${ALL[@]}"; do
    if head -1 "$f" | grep -q python; then PYTHON+=("$f"); else SCRIPTS+=("$f"); fi
done

section "bash -n"
for f in "${SCRIPTS[@]}"; do
    if out=$(bash -n "$f" 2>&1); then pass "$f"; else fail "$f" "$out"; fi
done

section "python"
for f in "${PYTHON[@]}"; do
    if out=$(python3 -c 'import ast, sys; ast.parse(open(sys.argv[1]).read(), sys.argv[1])' "$f" 2>&1); then pass "$f"; else fail "$f" "$out"; fi
done

section "shellcheck"
if command -v shellcheck >/dev/null; then
    for f in "${SCRIPTS[@]}"; do
        if out=$(shellcheck -x -S warning "$f" 2>&1); then pass "$f"; else fail "$f" "$out"; fi
    done
else
    echo "  (shellcheck not installed — skipped)"
fi

section "qmllint"
if command -v qmllint >/dev/null; then
    # Quickshell types resolve through the installed modules; the config dir
    # itself is the `qs` module, which qmllint cannot resolve without
    # Quickshell's generated qmldir — so only real syntax errors fail.
    for f in shell/*.qml shell/components/*.qml; do
        out=$(qmllint -I /usr/lib/qt6/qml "$f" 2>&1)
        if grep -qE "Error: .*(Expected|Unexpected|Syntax|Unterminated)" <<<"$out"; then
            fail "$f" "$(grep -E 'Error' <<<"$out" | head -5)"
        else
            pass "$f"
        fi
    done
else
    echo "  (qmllint not installed — skipped)"
fi

section "xml"
if command -v xmllint >/dev/null; then
    if out=$(xmllint --noout deploy/pi/labwc/rc.xml 2>&1); then pass "rc.xml"; else fail "rc.xml" "$out"; fi
elif command -v python3 >/dev/null; then
    if out=$(python3 -c 'import sys, xml.dom.minidom as m; m.parse(sys.argv[1])' deploy/pi/labwc/rc.xml 2>&1); then
        pass "rc.xml"; else fail "rc.xml" "$out"; fi
fi

section "repo hygiene"
if git ls-files --error-unmatch deploy/pi.env >/dev/null 2>&1; then
    fail "deploy/pi.env must not be committed"
else
    pass "deploy/pi.env not tracked"
fi

summary
