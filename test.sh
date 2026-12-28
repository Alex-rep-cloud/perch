#!/bin/zsh
# Functional parts run side by side, six at a time: many check short waits, which an overloaded Mac would stretch. Timing runs alone afterwards so nothing disturbs it.
cd "${0:A:h}"; B=./Perch.app/Contents/MacOS/perch; T=$(mktemp -d); rc=0
parts=(early finish phrases ui safety instant speaking claude feather box switch bridge agent follow ending sight drag ui+ safety+ claude+ feather+ sight+ drag+ keep keep+ kept kept+ pointask); jobs_=()
for p in $parts; do
  while (( ${#jobstates} >= 6 )); do sleep 0.1; done
  $B selftest $p > $T/$p 2>&1 &
  jobs_+=($!)
done
for i in {1..$#parts}; do
  wait ${jobs_[$i]} || rc=1
  echo "== ${parts[$i]}"; cat $T/${parts[$i]}
done
echo "== finishcode"; $B selftest finishcode || rc=1
echo "== bench"; $B selftest bench || rc=1
rm -r $T; exit $rc
