#!/bin/bash
# Wait for a GitHub runner to calm down after booting a simulator and building.
# With a load near 200 the app stopped answering for up to 19 seconds, and a
# long press then arrived as a tap. Gives up waiting after six minutes.
sudo -n mdutil -a -i off > /dev/null 2>&1
for try in $(seq 1 36); do
  load=$(sysctl -n vm.loadavg | awk '{print int($2)}')
  [ "$load" -lt 12 ] && break
  sleep 10
done
echo "SETTLED after $((try * 10 - 10)) s, load $(sysctl -n vm.loadavg)"
