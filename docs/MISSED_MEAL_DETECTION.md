# Missed meal detection (to do)

Not started. It needs research and design first. The Evaluate stats on late meal dosing depend on it, so those stats are deferred too.

**Why:** a dose is "late" only relative to when the meal began. Logged meal times are only as good as what the user types, so the start of a meal also has to be detected from the data. The same detector can warn about a meal that was never logged or dosed for.

**Inputs available:** corrected glucose (sensor plus fingersticks), logged meals (`FoodEntry.mealTime`), delivered boluses (`actions.insulinDoses`), prediction models (Descartes1, Oref0, Oref1).

## Ideas

1. **Rise detector (simplest).** Flag a meal when glucose rises more than X mg/dl over 15 minutes and keeps rising, with no bolus in the preceding hour. X is set in the toolbar.
2. **Prediction residual.** Compare actual glucose with what a model predicted from known insulin and food. A sustained positive gap means carbs nobody announced. oref's UAM (unannounced meal) curve is built on the same idea.
3. **Late dose.** For each bolus, find the nearest detected rise onset. Delay is bolus time minus onset; a bolus after the rise began counts as late. For a logged meal the logged meal time is the start.

## Questions to settle

- Thresholds and the quiet period after a bolus, so insulin-driven corrections and compression lows do not trigger it.
- Behaviour when the data has gaps (see `ChartGaps`, 30 minutes).
- Detected versus logged meals: matching window and how they are shown.
- Alerting: whether a missed meal alerts, and how that fits the safety alert rules.
- Validation: how to test against recorded days before trusting it.

## Stats that will use it

Count and percentage of meals dosed late, average delay, and missed (never dosed) meals, on the Evaluate stats panel.
