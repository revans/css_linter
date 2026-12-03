#!/usr/bin/env bash
# Runs every Phase 0 spike. RUBY=/path/to/ruby spikes/run_all.sh   (defaults to `ruby` on PATH)
set -u
cd "$(dirname "$0")"
RUBY=${RUBY:-ruby}
status=0
for f in s_a_formatters.rb s_b_config.rb s_c_offsets.rb s_d_patterns.rb; do
  echo "================ $f"
  timeout 180 "$RUBY" "$f" || status=1
done
exit $status
