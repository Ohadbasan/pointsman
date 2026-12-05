#!/bin/bash
# Poll every ~5 ms for test-Chrome processes; print each new pid+args once.
declare -A seen; end=$((SECONDS+$1))
while [ $SECONDS -lt $end ]; do
  while read -r pid rest; do [ -z "${seen[$pid]}" ] && { seen[$pid]=1; echo "$(date +%T) $pid $rest"; }; done < <(ps -axww -o pid=,ppid=,args= | grep "CfT.app/Contents/MacOS" | grep -v grep)
  sleep 0.005
done
