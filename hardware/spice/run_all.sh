#!/usr/bin/env bash
# Re-run every simulation and regenerate plots + results table.
# Needs: ngspice (>= 36), python3 with numpy + matplotlib.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p out
for d in 01_input_stage 02_output_stage 03_bias_psrr 04_passthrough 05_powerup 06_plugin_pop; do
  echo "== $d"
  ngspice -b "$d.cir" > "out/$d.log" 2>&1 || { echo "ngspice failed, see out/$d.log"; exit 1; }
  grep -i "error" "out/$d.log" && { echo "errors in out/$d.log"; exit 1; } || true
done
python3 plot_results.py
# raw transient dumps are ~25 MB; drop them unless KEEP_RAW=1 (plots/results keep everything needed)
if [ "${KEEP_RAW:-0}" != "1" ]; then rm -f out/*_tran_*.txt out/02_step.txt out/03_ripple_tran.txt out/05_powerup_*.txt out/06_plugin_*.txt; fi
echo "done: see out/*.png, out/results.md (raw waveforms: KEEP_RAW=1 bash run_all.sh)"
