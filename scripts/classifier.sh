#!/usr/bin/env bash
# Regenerate the dataset, retrain, and check the quality gates.
#
# Everything here is reproducible: the dataset build is asserted deterministic
# across processes before anything is trained on it, because a metric computed
# from an irreproducible dataset is not a measurement.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_python
cd "$AURA_ROOT"

run "dataset manifest check" \
  bash -c 'cd classifier && python3 src/generate_dataset.py --check'

run "dataset determinism across processes" \
  python3 scripts/check_dataset_determinism.py

run "train + evaluate" \
  bash -c 'cd classifier && python3 src/train.py'

run "quality gates" \
  python3 scripts/check_quality_gates.py

run "parity golden file" \
  bash -c 'cd classifier && python3 -m unittest tests.test_golden_parity'

summary
