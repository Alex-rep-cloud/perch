#!/bin/zsh
# Functional parts run side by side; timing runs alone afterwards so nothing disturbs it.
cd "${0:A:h}"; B=./Perch.app/Contents/MacOS/perch; T=$(mktemp -d); rc=0
parts=(early ui safety instant claude feather box switch bridge agent follow ui+ safety+ claude+ feather+); jobs_=()
for p in $parts; do
  $B selftest $p > $T/$p 2>&1 &
  jobs_+=($!)
done
for i in {1..$#parts}; do
  wait ${jobs_[$i]} || rc=1
  echo "== ${parts[$i]}"; cat $T/${parts[$i]}
done
echo "== bench"; $B selftest bench || rc=1
rm -r $T; exit $rc
