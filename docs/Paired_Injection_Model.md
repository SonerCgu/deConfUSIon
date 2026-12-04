# Paired injections: mixed model or paired-difference regression

This workflow is for **one injection per scan**, with a target/PACAP ROI and a
control ROI from that same scan. It uses all included scan pairs. **Auto** fits
a mixed model when animals contribute repeated scans, or an animal-level
paired-difference regression when there is one pair per animal. The mixed model
does not require the same number of injections in every animal.

## Open the workflow

1. Restart Group Analysis after updating deConfUSIon. Add and enable the ROI
   time-course rows for **all technically eligible injection scans**, including
   both target and control. The new window only receives enabled rows; it does
   not recover files or scans that were never loaded or were disabled upstream.
2. Choose a common response endpoint and time window in the existing ROI
   settings. Values are computed using the existing analysis code. For a primary
   analysis, use a scientifically justified fixed window rather than selecting
   the largest response or repeatedly changing windows to obtain significance.
3. Go to **Statistics / Export > Factor / dose model...** and select
   **Paired injections: mixed model / regression** from the method menu.
4. Select the correct treatment labels from **Group**, or choose **Condition**
   as the label source if that is where target/control is encoded. The target
   minus control direction is explicit; no pairing by row order is performed.

## Check the source rows and matching

The **Source ROI rows / matching** tab lists Animal, recording ID, treatment,
response and source file. Responses are fixed. Animal, recording and treatment
labels may be corrected in this statistical workspace without changing old
ROI files or the main Group Analysis table.

Matching uses **Animal + recording ID**, then the chosen target/control label.
Recognized scan/date/session labels are offered as editable recording IDs.
Missing identities must be filled in. Reused scan numbers from different
sessions need distinct recording IDs. Click **Match scans** after changing
matching metadata or the explicit averaging option.

**A scan filename such as `scan5` does not establish that it was injection 5.**
Injection order is entered separately. Keep it faithful to the exposure history
relevant to the experiment; account for sessions/time and earlier doses when
interpreting it. This preset does not separately model washout, cumulative dose,
anesthetic depth or other unrecorded history.

More than one source ROI row per animal/scan/side is rejected by default. If
those ROIs were deliberately intended to form one response, the explicit
averaging checkbox computes an arithmetic mean within that scan/side. It never
averages separate injections together. Missing or nonfinite side measurements
remain in the audit and cannot supply a complete paired difference.

## Enter order, dose and technical QC

In **Injection pairs / technical QC**, each row is one matched animal/scan:

- **Injection #**: actual positive integer exposure order.
- **PACAP dose**: concentration with units, for example `100 pM`, `1 nM` or
  `0.1 uM`. This is the PACAP concentration for the paired scan, not zero for
  the control side. Existing assigned target doses are offered when available.
- **Use**: include/exclude the whole scan pair. A technical reason is required
  when excluding a pair. A note may also be retained for an included pair.
- **Target, Control, Difference**: fixed values computed from the source rows.

Select multiple rows and use **Set selected pairs...** for a shared
dose or injection number. Blank entries in that dialog leave metadata unchanged.
Technical QC can legitimately exclude a scan, but criteria should be documented
and applied independently of the PACAP-control difference. A weak PACAP response
alone does not establish a technical failure. Selecting the largest effect
among otherwise valid injections is not corrected by a mixed model.

## Choose the model

The response for animal `i`, injection scan `j` is:

```text
D_ij = PACAP response_ij - control response_ij
D_ij = beta0 + injection effect + dose effect + u_animal + error_ij
```

Use the **Model** selector above the order/dose controls:

- **Auto by included pairs** (new-window default): if any included animal has
  repeated complete scan pairs, use the mixed model; otherwise use regression.
  The result and exported report state which structure was fitted.
- **Mixed (repeated scans/animal)**: `u_animal` is a random intercept linking
  repeated injection differences from the same animal. Fits use MATLAB
  `fitlme`, REML, reference coding and Satterthwaite degrees of freedom. At least
  two animals and some within-animal repeats are required.
- **Regression (one pair/animal)**: omit `u_animal` and fit independent animal
  differences using MATLAB `fitlm` with the same order/dose coding. Residual
  degrees of freedom are the number of animals minus the number of fitted
  coefficients. This mode refuses repeated animals.

Injection numbers 1, 2, 3 and 4 across **different animals** are not repeated
measurements. They can be predictors in the regression, but this estimates a
between-animal association with order. It cannot identify a within-animal
carry-over effect. With one pair per animal and no varying fitted predictors,
regression gives exactly the paired Student's t-test, including its selected
tail and confidence interval.

| Control | Interpretation |
|---|---|
| Order: categorical (default) | Separate effects for observed injection numbers; no straight-line trend assumption |
| Order: linear trend | One slope per additional injection; centered at the reference injection |
| Do not adjust for order | Deliberately omit order; this does not establish that history has no effect |
| Dose: categorical (default) | Separate effects for observed PACAP concentrations |
| Dose: log10 trend | One slope per tenfold concentration increase; assumes a linear relation to log10 dose |
| Do not adjust for dose | Deliberately omit dose; this does not establish dose equivalence |
| Order x dose interaction | Allow the dose association to change with order; requires an estimable, sufficiently populated design |

The reference-injection or reference-dose control is disabled when its
predictor is set to **Do not adjust**. Its displayed value then has no role in
the fitted model.

Constant predictors are reported as constant and have no fitted coefficient.
Other predictors are not automatically dropped to force a successful fit. If
each dose always occurs at one injection number, their separate effects may be
unidentifiable. The model refuses a rank-deficient design with an explanation.
Choosing a simpler model does not separate scientifically confounded effects.

## What the main p-value means

Choose a **reference injection number** and **reference PACAP dose** from the
included observations. The main estimate, confidence interval and p-value ask:

> Is the model-estimated PACAP-minus-control difference at this reference
> injection and dose different from, greater than, or less than zero?

This is the fixed intercept after the chosen reference coding/centering. It is
**not an average treatment effect over every dose and injection**, and is not
the raw difference from one selected scan. All included pairs contribute to
estimating the model. The model describes an association conditional on its
assumptions; it does not by itself establish a causal order/dose effect.

The reference contrast supports two-sided or prespecified directional testing.
The **Order and dose effects** tab reports separate fixed-effect coefficient-
block F-tests on the paired differences. With an interaction, each main-effect
test is conditional on the other predictor at its reference; it is not a
marginal effect averaged over the other predictor. Those F-tests have no
left/right tail.
No automatic correction spans different reference choices, endpoints, ROIs or
the multiple omnibus effects. Set the primary question beforehand.

## Display the model p-value in ROI Preview

1. In **ROI Preview**, click **Paired model...**, or open this workflow from
   **Factor / dose model...**. Check matching, actual dose/order and technical QC.
2. Fit the model, then click **Use in ROI Preview**. This selects
   **Plot p-value: Fitted paired model** and applies the report's exact reference
   p-value, including its tail. The button is enabled only after a successful
   fit from a Group Analysis window with matching source data.
3. The bottom group or titration plot identifies **Mixed model reference** (or
   **Regression reference**), dose/order, direction, animal count and pair count.
   Its dots remain the raw inputs or descriptive animal/dose summaries; they
   are not model-adjusted means. The model uses the included pairs and their
   technical-QC exclusions. The reference p-value has no ordinary pooled-group
   bracket, and titration's pooled-category comparisons are suppressed while
   this source is selected.
4. Figure exports use the same model annotation. A Run result also retains
   `pairedModelReport` with the full model, original inputs, settings and audit.
   The ROI statistics Excel sheet identifies the model and reference contrast.
5. Select **Plot p-value: Quick test** to restore the existing group/titration
   tests without altering their settings. Applying a model does not replace
   the old quick-test selection or modify ROI source files.

Changing the applied model's settings or QC invalidates its plotted p-value.
Changes to source rows, measured responses, endpoint/normalization settings,
dose assignments or source-file timestamps also require a fresh fit and
**Use in ROI Preview**. A stale model shows a refit message, with no significance
stars or fallback quick-test p-value. Display-only changes such as colours,
smoothing and axis ranges do not change the fitted inference. Closing the model
window retains a valid applied result. A subject-list file does not save an
applied fit; use **Save setup...** and refit/apply when opening a new session.

## Assumptions and limits

- Different animals are independent; injections within an animal are related.
  More scans do not increase the independent animal count.
- Both models assume approximately normal conditional errors and a common
  residual variance. The mixed model additionally assumes normal random animal
  intercepts and a random-intercept covariance structure. Inspect residual and
  QQ plots. Random slopes, serial correlation and heterogeneous dose-specific
  variances are not fitted by this preset.
- Both modes require at least two independent animals and residual degrees of
  freedom. Only the mixed model requires repeated injections. A regression
  with seven animals and categorical injection numbers 1--4 already uses four
  coefficients before adding other predictors. Few animals limit model
  complexity and make small-sample inference uncertain.
- Missing/excluded data must be scientifically justifiable. The model retains
  reasons and omitted pair identities; it does not correct informative
  missingness or response-dependent selection.
- Injection number alone does not measure receptor adaptation, carry-over,
  elapsed time, prior dose or accumulated exposure. Relevant design limitations
  remain even when the numerical fit succeeds.
- Target and control are taken from the same scan with a comparable endpoint.
  This model does not fix anatomical side confounding or interference between
  the two infusion sites.

Technical QC and response-based selection may both have influenced earlier
choices. Record the technical reasons, and return to the full eligible scan set
where possible. Existing response-selected results remain exploratory.

## Save, load and export

**Save setup...** writes a new opt-in MAT file with pairing, inclusion notes,
order/dose metadata and model settings. It does not modify the ROI sources.
**Load setup...** matches source identities and checks endpoint/response values;
it restores metadata without copying old response values into the current data.
Reordered input rows are supported. Mismatched/ambiguous sources are refused.
Setup files are not silently overwritten.

New setups record the selected structure. Older paired-injection setups without
a structure field retain their original **mixed** setting when loaded. Direct
calls without `ModelStructure` also retain the original mixed-model default;
request `'auto'` or `'regression'` explicitly to use the new path. Existing
results are never silently refitted as regression.

Changing any analysis setting invalidates the old result and disables export
until the model is rerun. **Export report...** creates a new folder with:

- `statistics.mat`: complete numeric results/settings, source rows and pair audit.
- `statistics.json`: readable metadata; nonfinite numbers use JSON null.
- `model_effects.tsv`: main reference contrast, CI and full-precision p-value.
- `mixed_model_coefficients.tsv` / `mixed_model_covariates.tsv`: mixed-model
  coefficients with Satterthwaite inference and fixed-effect tests; or
  `regression_coefficients.tsv` / `regression_covariates.tsv` for the regression.
- `injection_pair_audit.tsv`: included/excluded/incomplete pairs and QC notes.
- `animal_cell_responses.tsv`: the included paired differences and metadata.
- `source_roi_rows.tsv`: loaded source measurements and matching labels.

One-sided CIs can have infinite bounds; MAT retains these exactly. Existing
raw data, ROI exports, saved analyses and older statistical defaults are not
rewritten. This feature requires **Statistics and Machine Learning Toolbox**;
the validated MATLAB reference is Windows R2023b.

## Test on your experiment

1. Load target/control ROI rows for several scans of two or more animals.
   Verify one pair per animal/scan; shuffle the source rows and check matching.
   **Auto** should report a mixed model if animals have repeated complete pairs.
2. Enter actual injection numbers and PACAP doses. Confirm that `scan5` has not
   automatically become injection 5.
3. Untick a technically bad scan, enter its reason, fit and verify it remains in
   the audit while the animal and included-pair counts change correctly.
4. Change the reference dose/order: the reported contrast label must change;
   its interpretation is a reference effect, not an all-dose mean.
5. Save setup, reopen the matching ROI analysis and reload it. Source response
   values must be unchanged. Export and inspect the audit/coefficients.
6. Reopen a previous paired/titration/group analysis and check its familiar
   metric, p-value, plotting and export workflow.
7. Load one pair per animal, select **Auto**, and omit order/dose predictors.
   The regression result must match the existing paired t-test with the same
   animals, endpoint and tail. If every dose is `100 pM`, categorical dose is
   reported as constant and does not add a coefficient. Explicit **Mixed** must
   explain why repeated scans are required.
8. Select **Do not adjust for order**: the reference-injection control must be
   disabled. Re-enable order adjustment and verify that the reference and
   interpretation become available again; changing settings clears old results.
9. Fit and **Use in ROI Preview**: compare its p-value to the Reference contrast
   tab, check the selected dose/order and tail on the plot, and export a figure.
   Switch to Quick test and back. Change a model setting or the ROI endpoint:
   the old model p-value must disappear until a current fit is applied again.

Automated checks:

```matlab
deConfUSIon_setup
results = runtests({'tests/testPairedInjectionModel.m', ...
                    'tests/testPairedInjectionRegression.m', ...
                    'tests/testPairedModelPreview.m', ...
                    'tests/testGroupStatistics.m'});
assertSuccess(results)
```

References: [MATLAB fitlme](https://www.mathworks.com/help/stats/fitlme.html),
[fitlm](https://www.mathworks.com/help/stats/fitlm.html),
[fixedEffects](https://www.mathworks.com/help/stats/linearmixedmodel.fixedeffects.html),
[NC3Rs technical exclusions and selection](https://nc3rs.org.uk/3rs-resources/driver-recommendations/experimental-groups-and-exclusions).
