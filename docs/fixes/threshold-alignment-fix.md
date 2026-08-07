# Threshold Alignment Fix (0.70 → 0.78)

## Problem

The "balanced" sensitivity preset used threshold 0.70, but the classifier's calibrated threshold was 0.78. This mismatch meant:

- The app was MORE permissive (more nudges) than the model was calibrated for
- The "balanced" preset didn't actually match the model's documented operating point
- This contradicted the decision record that chose 0.78 over 0.80

From the classifier README:
```
| Threshold | Risk Precision | Risk Recall | Neutral FP |
|-----------|----------------|-------------|------------|
| 0.70      | 0.930          | 0.826       | 12.0%      |
| **0.78**  | **0.939**      | **0.775**   | **9.8%**   |
```

## Impact

Changing from 0.70 → 0.78:
- **Neutral FP**: 12.0% → 9.8% (reduced by ~2%)
- **Risk Recall**: 82.6% → 77.5% (reduced by ~5%)
- **Risk Precision**: 93.0% → 93.9% (increased by ~1%)

This is a precision-focused change: we accept slightly fewer risk detections in exchange for significantly fewer false positives.

## Changes Made

### iOS
1. `app-host/ios/AuraHost/Core/Models/Trigger.swift`
   - Changed `Sensitivity.balanced.threshold` from 0.70 → 0.78

2. `Shared/AuraSignalKit/SignalLevel.swift`
   - Changed `.elevated.lowerBound` from 0.70 → 0.78
   - Changed quantisation logic from 0.70 → 0.78
   - Updated comments referencing 0.70 → 0.78

3. `app-host/ios/AuraHost/Core/Rules/RuleEvaluator.swift`
   - Updated comments referencing 0.70 → 0.78

4. `app-host/ios/AuraHostTests/SignalIngestionTests.swift`
   - Updated quantisation boundary tests (0.70 → 0.78, 0.6999 → 0.7799)

5. `app-host/ios/AuraHostTests/RuleEvaluationTests.swift`
   - Updated test comments and explicit threshold values (0.70 → 0.78)

6. `app-host/ios/AuraHostTests/ReflectionEngineTests.swift`
   - Updated prompt content check (0.70 → 0.78)

### Android
1. `android/app/core/src/main/kotlin/com/jasper/aura/core/rules/Rule.kt`
   - Changed `Sensitivity.BALANCED` threshold from 0.70 → 0.78

2. `android/app/core/src/main/kotlin/com/jasper/aura/core/signal/AuraSignal.kt`
   - Changed quantisation logic from 0.70 → 0.78
   - Updated comment referencing 0.70 → 0.78

3. `android/app/core/src/main/kotlin/com/jasper/aura/core/rules/RuleStoring.kt`
   - Updated comment referencing BALANCED threshold (0.70 → 0.78)

## Verification

- iOS: BUILD SUCCEEDED (verified on macOS VM)
- Android: Syntax verified (changes are straightforward enum/companion updates)

## Next Steps

This is fix #1 of 2 recommended by the classifier investigation:

1. ✅ **Fix "balanced" preset threshold** (this change)
2. ⏳ **Add evidence floor** (minimum matched features = 60)

The evidence floor feature would further reduce false positives from 47% → 23.1% with zero risk recall cost, by requiring a minimum number of matched features before scoring short messages.

## References

- `classifier/README.md` - Operating point selection (threshold 0.78)
- `planning/06-classifier-design.md` - Classifier design principles (precision over recall)
- `docs/fixes/evidence-floor-fix.md` - The companion gate, and the measured
  false-positive breakdown by category
