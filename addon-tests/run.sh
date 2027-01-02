#!/usr/bin/env bash
# Runs every addon test against the addons in addons/. Run from the repo root:  bash addon-tests/run.sh
# Uses texlua if you have it, else lua5.3 / lua (set LUA= to choose). Fails if any test fails.
cd "$(dirname "$0")/.." || exit 1
LUA=${LUA:-$(command -v texlua || command -v lua5.3 || command -v lua)}
[ -n "$LUA" ] || { echo "No Lua found: install lua5.3 (or set LUA=)"; exit 1; }
status=0
for t in chat/core_tests chat/feature_tests chat/notes_tests chat/reload_tests \
         chat/v13_tests chat/v14_tests chat/senses_tests mobstats/ms_tests gear/gear_tests gear/bags_tests range/rc_tests range/control_tests leveling/leveling_tests leveling/plates_tests professions/professions_tests leveling/route_tests leveling/guide_tests leveling/goals_tests leveling/sources_tests leveling/learn_tests toc_tests synced_tests parts_tests style/style_tests; do
  out=$("$LUA" "addon-tests/$t.lua" 2>&1); code=$?
  if [ $code -ne 0 ] || grep -q "FAIL" <<<"$out"; then
    echo "FAILED: $t"; grep -E "FAIL|error|traceback" <<<"$out" | head -20; status=1
  else
    n=$(grep -c '^PASS' <<<"$out"); [ "$n" = 0 ] && n=$(grep -oE '[0-9]+ passed' <<<"$out" | tail -1 | grep -oE '[0-9]+')
    echo "ok: $t (${n:-?} checks)"
  fi
done
exit $status
