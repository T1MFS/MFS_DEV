# A1C estimates

The Evaluate stats panel estimates A1C from average sensor glucose. Two published relations exist and they give different numbers from the same average, so the method is a setting (toolbar menu > Stats limits). The default is GMI.

| Method | Formula (average in mg/dl) | Source |
|---|---|---|
| **GMI**, glucose management indicator | A1C % = 3.31 + 0.02392 × average | Bergenstal RM, et al. "Glucose Management Indicator (GMI): A New Term for Estimating A1C From Continuous Glucose Monitoring." *Diabetes Care* 2018;41(11):2275-2280. Fitted to CGM data. |
| **ADAG**, estimated average glucose | A1C % = (average + 46.7) / 28.7 | Nathan DM, et al. "Translating the A1C Assay Into Estimated Average Glucose Values." *Diabetes Care* 2008;31(8):1473-1478. The eAG = 28.7 × A1C − 46.7 relation from the A1C-Derived Average Glucose study, inverted. |

Example: they agree near 154 mg/dl (both 7.0 %) and diverge away from it. At 200 mg/dl ADAG gives 8.6 % and GMI 8.1 %.

Both are population estimates. An individual's lab A1C can differ by a percent or more (red cell lifespan, glycation rate), so neither replaces a lab result. The formulas are from memory of the papers and should be checked against them before anyone relies on the exact constants.
