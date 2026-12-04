#!/usr/bin/env bash
set -euo pipefail
export GRADEFLOW_COORDINATOR_PROJECT=demo-gradeflow-v2-staging
mkdir -p test-results
dart run tool/grading_period_coordinator.dart >test-results/classroom-coordinator.log 2>&1 &
coordinator_pid=$!
trap 'kill "$coordinator_pid" 2>/dev/null || true; wait "$coordinator_pid" 2>/dev/null || true' EXIT
ready=false
for attempt in $(seq 1 45); do
  if [[ "$(curl -sS --max-time 1 -o /dev/null -w '%{http_code}' http://127.0.0.1:8787/participation 2>/dev/null || true)" == 404 ]]; then
    ready=true
    break
  fi
  kill -0 "$coordinator_pid" 2>/dev/null || break
  sleep 1
done
if [[ "$ready" != true ]]; then
  cat test-results/classroom-coordinator.log
  exit 1
fi
node staging-tests/seed-browser-fixtures.mjs
npx playwright test "$@"
