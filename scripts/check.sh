#!/usr/bin/env bash
# Runs every check on the current files and prints one line per check.
#
#   scripts/check.sh             docs, analyze, kit, all tests, Linux debug build
#   scripts/check.sh --no-build  the same without the build
#
# Works on a copy in ~/.cache, so it never touches this checkout's build/ and
# can run while the app is being built here. Uncommitted files are included.
# Exits non-zero if any check fails; full logs are kept next to the copy.
set -uo pipefail

build=1
case "${1:-}" in
  '') ;;
  --no-build) build=0 ;;
  *) sed -n '2,9p' "$0"; exit 2 ;;
esac

root=$(cd "$(dirname "$0")/.." && pwd)
kit=$(cd "$root/../Smart-VCS-Kit" && pwd) || exit 1
work="${XDG_CACHE_HOME:-$HOME/.cache}/smart-git-client-check/$(basename "$root")"
logs="$work/logs"
mkdir -p "$work/app" "$work/kit" "$logs"
exec 9>"$work/lock"
flock -n 9 || { echo "Another check of this checkout is running."; exit 1; }

# The app finds the kit at ../Smart-VCS-Kit, so both are copied side by side.
ln -sfn kit "$work/Smart-VCS-Kit"
copy() {
  rsync -a --delete --exclude=/.git --exclude=/build --exclude=.dart_tool \
    --exclude=/dist --exclude=/.tooling --exclude=/.idea \
    --exclude=.flutter-plugins-dependencies --exclude=/linux/flutter/ephemeral \
    "$1/" "$2/"
}
copy "$root" "$work/app" && copy "$kit" "$work/kit" || exit 1
for d in kit app; do
  (cd "$work/$d" && { flutter pub get --offline || flutter pub get; }) \
    >"$logs/pub-$d.log" 2>&1 ||
    { echo "FAIL  pub get ($d)"; tail -n 20 "$logs/pub-$d.log"; exit 1; }
done

# run <name> <dir> <command...>: logs the output and records the exit code.
run() {
  local name=$1 dir=$2; shift 2
  (cd "$dir" && "$@") >"$logs/$name.log" 2>&1
  echo $? >"$logs/$name.exit"
}

# Every file named in the docs agents rely on must exist.
check_docs() {
  local bad=0 p
  for p in $(grep -ohE '`(lib|test|scripts|docs)/[A-Za-z0-9_./-]+`' \
      AGENTS.md docs/CODEMAP.md docs/UI_DECISIONS.md | tr -d '`' | sort -u); do
    [ -e "$p" ] || [ -e "../kit/$p" ] || { echo "Missing: $p"; bad=1; }
  done
  return $bad
}

names=(docs analyze kit-analyze kit-test test)
[ $build = 1 ] && names+=(build)
for n in "${names[@]}"; do rm -f "$logs/$n.exit"; done

run docs "$work/app" check_docs
run analyze "$work/app" dart analyze lib test &
{ run kit-analyze "$work/kit" dart analyze lib test
  run kit-test "$work/kit" flutter test -r failures-only; } &
# Tests and build share build/, so they run one after the other.
{ run test "$work/app" flutter test -r failures-only
  [ $build = 1 ] && run build "$work/app" flutter build linux --debug; } &
wait

failed=0
for n in "${names[@]}"; do
  if [ "$(cat "$logs/$n.exit" 2>/dev/null)" = 0 ]; then
    echo "PASS  $n  $(grep -av '^\s*$' "$logs/$n.log" | tail -n 1 | cut -c1-100)"
  else
    failed=1
    echo "FAIL  $n  (full log: $logs/$n.log)"
    grep -av '^\s*$' "$logs/$n.log" | head -n 40 | cut -c1-200
  fi
done
exit $failed
