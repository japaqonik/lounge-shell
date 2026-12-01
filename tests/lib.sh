# shellcheck shell=bash
# Minimal assertion helpers shared by the test scripts (no external framework).

T_PASS=0
T_FAIL=0
T_NAME=""

if [ -t 1 ]; then
    C_OK=$'\e[32m'; C_FAIL=$'\e[31m'; C_DIM=$'\e[2m'; C_OFF=$'\e[0m'
else
    C_OK=""; C_FAIL=""; C_DIM=""; C_OFF=""
fi

section() { T_NAME="$1"; echo "${C_DIM}== $1${C_OFF}"; }

pass() { T_PASS=$((T_PASS + 1)); echo "  ${C_OK}ok${C_OFF}   $1"; }
fail() { T_FAIL=$((T_FAIL + 1)); echo "  ${C_FAIL}FAIL${C_OFF} $1"; [ -n "${2:-}" ] && echo "       $2"; return 0; }

# assert_eq <expected> <actual> <message>
assert_eq() {
    if [ "$1" = "$2" ]; then pass "$3"; else fail "$3" "expected '$1', got '$2'"; fi
}

# assert_match <regex> <actual> <message>
assert_match() {
    if [[ "$2" =~ $1 ]]; then pass "$3"; else fail "$3" "'$2' does not match /$1/"; fi
}

# assert_true <message> <command...>
assert_true() {
    local msg="$1"; shift
    if "$@"; then pass "$msg"; else fail "$msg" "command failed: $*"; fi
}

# wait_for <timeout-seconds> <command...>  — poll every 0.1 s
wait_for() {
    local t="$1"; shift
    local steps; steps=$(awk -v t="$t" 'BEGIN { printf "%d", t * 10 }')
    for _ in $(seq 1 "$steps"); do
        if "$@"; then return 0; fi
        sleep 0.1
    done
    "$@"
}

summary() {
    echo
    if [ "$T_FAIL" -eq 0 ]; then
        echo "${C_OK}PASS${C_OFF} $T_PASS checks"
        return 0
    fi
    echo "${C_FAIL}FAIL${C_OFF} $T_FAIL of $((T_PASS + T_FAIL)) checks failed"
    return 1
}
