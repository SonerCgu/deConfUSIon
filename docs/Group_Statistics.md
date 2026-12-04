# Animal-level group statistics

Restart Group Analysis after updating the code. Existing quick-test defaults
and previously saved results are retained. This change adds tests and a separate
factor-model workspace; it does not recompute old analyses automatically.

## Where to click

**Load List / Save List**, paired-injection **Load setup / Save setup**, and
statistics-report exports start in
`Z:\fUS\Project_PACAP_AVATAR_SC\Group_Analysis`. You can still select another
folder. If the shared drive is unavailable, an existing local browse folder or
the MATLAB working folder is used.

- **Statistics / Export > Test**: the existing t-tests and ordinary one-way ANOVA,
  plus Welch ANOVA, rank-sum, signed-rank, Kruskal-Wallis, repeated-measures ANOVA
  and Friedman. **Direction** selects a two-sided or prespecified one-sided
  alternative when applicable. Hover over the test for a short description.
  Quick tests compare the **Group** column. **Condition** labels are retained as
  row metadata; they do not automatically become a second factor. Multiple
  Condition labels produce a reminder that this test does not adjust for their
  effects. Use **Factor / dose model...** to model conditions or doses explicitly.
- **Test help**: readable explanations, equations, animal/PACAP examples,
  independence, distributions, pairing, sphericity and multiplicity.
- **Factor / dose model...**: treatment and dose factors, one-/two-factor models,
  repeated measurements, a mixed model, explicit averaging, diagnostics and a
  separate exportable report. These effects do not replace a single quick-test
  p-value on the existing group plot.
  Select **Paired injections: mixed model / regression** for target/control
  within the same scan. Auto uses a mixed model for repeated scans within
  animals and regression of the paired differences for one pair per animal.
  Its [dedicated guide](Paired_Injection_Model.md) covers dose/order metadata,
  technical-QC notes, matching, reference contrasts and repeated injections.
  After fitting, **Use in ROI Preview** applies the paired-model reference
  p-value to the bottom plot and figure exports. **Plot p-value** switches back
  to Quick test. The model label identifies its dose/order, tail and pair count;
  changing the model or endpoint requires a new fit and application.
- **ROI Preview > Titration > Comparisons...**: existing comparison selection now
  also accepts rank-sum/signed-rank tests and Benjamini-Hochberg FDR. Existing
  saved test/tail/correction choices keep their meanings. Existing first-use
  titration defaults remain Student, dose > aCSF, unadjusted; use two-sided tests
  and a prespecified correction when those better match the experiment.

## Select the experimental design

| Data | Suitable selection | What it tests |
|---|---|---|
| Different animals receiving PACAP or control | Welch t-test; Student if equal variance is justified | Difference of population means |
| Same animals receiving PACAP and control | Paired t-test | Mean within-animal difference |
| One group relative to a justified zero response | One-sample t-test | Mean response minus zero |
| Different animals at several doses | One-way ANOVA; Welch ANOVA for unequal variances | Whether any dose mean differs |
| Different animals in every treatment x dose cell | Two-way ANOVA | Treatment, dose, and treatment x dose interaction |
| Same animals at every dose | Repeated-measures ANOVA | Within-animal dose effect, GG-corrected p |
| Every animal at every A x B combination | Two-way repeated-measures ANOVA | Both within-animal factors and interaction |
| Different treatment groups; repeated doses/sessions within each animal | Mixed model: A between, B within | Fixed effects and interaction with an animal random intercept |
| Paired target/control in each scan; one or several injections per animal | Paired injections: mixed model / regression | Target-control difference at a reference dose/order; random animal intercept only for repeated scans |
| Two independent response distributions | Mann-Whitney U / rank-sum | Rank-based distribution difference |
| Symmetric paired differences, or symmetric one-group responses vs zero | Wilcoxon signed-rank | Signed-rank evidence of a shift |
| Several independent groups | Kruskal-Wallis | Rank-based distribution differences |
| Matched animals at every dose, rank analysis | Friedman | Within-animal rank differences |

The independent two-way ANOVA uses a full interaction and Type III sums of
squares. All factorial cells must contain at least two animal responses.
Factors are categorical, even if labels contain concentrations: this is not a
linear dose trend or EC50 fit. A treatment x dose design needs a meaningful
control cell at every dose level. A single vehicle pool cannot be copied into
several dose cells as if it supplied new independent animals.

**Paired Student's t-test** is the **Paired t-test (matched PairID / animal)**
entry. It is Student's one-sample t-test applied to within-pair differences;
Student's independent two-sample test is a different entry. The paired test
requires matching IDs, independent pairs and approximately normal differences,
and supports both two-sided and prespecified one-sided alternatives.

## PACAP versus control across doses: worked GUI setup

1. Enable the intended ROI time-course rows and choose one prespecified endpoint
   and time window. Assign correct **Animal IDs**, Groups and Conditions. Assign
   concentrations through the existing titration dose dialog when appropriate.
2. Open **Factor / dose model...**. A defaults to **Group**. For a two-factor
   model, set B to **Assigned dose** (or **Condition** if dose/session is encoded
   there). The table lets you inspect/edit factor labels in this report without
   changing the underlying recordings. A dropdown can filter to one A or B level.
3. Choose **Two-way ANOVA** only when every response comes from a different
   animal. For independent PACAP/control groups with repeated doses within each
   animal, choose **Mixed model: A between, B within**. If each animal received
   every treatment x dose combination, choose **Two-way repeated-measures ANOVA**.
4. Leave averaging off unless repeated scans/ROIs in the same Animal x A x B cell
   are deliberately to be summarized by an arithmetic mean. Duplicates otherwise
   produce an explanatory error. Animals, not scans, receive equal weight.
5. For PACAP-control comparisons at each dose, choose **A within each B**.
   Select Welch for different animals or paired/signed-rank for genuinely matched
   animals. Choose a correction, normally a prespecified family such as Holm
   across all requested doses, and the pairwise tail. These are explicit simple
   comparisons, not Tukey/Dunnett or model marginal-mean contrasts.
6. Click **Run model**. Inspect **Model effects**, **Pairwise comparisons** and
   **Audit and assumptions**, then the residual and QQ plots. An interaction asks
   whether the treatment difference changes with dose; a main effect averages
   over the other factor. Avoid interpreting one main effect without examining
   a large interaction.
7. **Export report...** saves a new folder with full MAT data, JSON settings,
   animal/cell responses, effect tables and requested pairwise results. Old
   reports and input analyses are not overwritten. Changing any setting clears
   the report and disables export until it is run again.

For one dose only, filter B to that dose and use a one-factor/two-group test.
For several PACAP doses plus a single vehicle category, a one-factor design
can be more appropriate than a treatment x dose grid. Set A to Assigned dose,
label the otherwise blank vehicle rows `Vehicle` in the editable A column, and
ignore B. Choose an independent or repeated-measures test according to Animal
IDs. Do not duplicate the vehicle observations across dose cells.
Level order follows the first included rows and is stated in the audit. A
right-sided test is **first minus second > 0**; in pairwise tables, it is
**Left minus Right > 0**. Reversing the order reverses the directional hypothesis.

## Equations and assumptions

For paired observations, first compute `d_i = PACAP_i - control_i`:

```text
paired/one-sample t = mean(d) / (SD(d) / sqrt(n))
Welch t = (mean(A)-mean(B)) / sqrt(sA^2/nA + sB^2/nB)
Student t uses a pooled variance, assuming the same population variance.
one-way F = between-group mean square / within-group mean square
two-way: y = mu + treatment + dose + treatment:dose + error
mixed:   y = mu + A + B + A:B + u_animal + error
```

`n` means independent animals. Frames, voxels, vessels and repeated ROIs do not
increase the number of independent animals. Check Animal IDs before trusting
pairing or independence. The model window rejects repeated animal IDs in
independent models. Complete paired/repeated analyses match by ID, never row
order, and report omitted incomplete animals. Quick paired tests can use a
custom PairID; the model window uses Animal IDs.

Parametric tests concern approximately normal errors/residuals; paired tests
concern the distribution of differences. Student/ordinary ANOVA additionally
assume comparable within-group variances. Repeated-measures ANOVA assumes an
appropriate within-animal error structure; primary p-values use
Greenhouse-Geisser correction, with uncorrected and Huynh-Feldt p-values retained.
A small dataset cannot establish normality from a nonsignificant normality test.
Inspect animal values, residual/QQ patterns, variance, missingness and study design.

Rank tests are not assumption-free. Rank-sum/Kruskal-Wallis test distributions;
a median-shift interpretation needs comparable shapes. Signed-rank assumes
symmetric differences (or symmetric one-group responses), rather than arbitrary
skew. Median differences are descriptive here; no rank-test effect CI is claimed.

The mixed-model preset uses REML, effects coding and Satterthwaite tests with a
random animal intercept and common residual variance. It does not fit random
slopes or arbitrary covariance structures. Every animal needs at least two B
levels, belongs to one A group, and every cell needs at least two animals.
Missing repeated observations are allowed when the remaining model is estimable;
missing-at-random assumptions still need scientific justification. Complete-case
RM analysis also can be biased by informative missingness.

## Tails, intervals and multiple comparisons

- Two-sided: evidence in either direction. Choose a one-sided alternative before
  seeing results; it is not a way to halve a disappointing two-sided p-value.
- T-test CIs use the chosen alternative. A one-sided interval has an infinite
  bound. CIs in pairwise tables are nominal pointwise intervals, not simultaneous
  family intervals. JSON encodes nonfinite numbers as null; MAT preserves them.
- Holm and Bonferroni control family-wise error. Benjamini-Hochberg controls FDR
  under its independence/positive-dependence assumptions; it is not interchangeable
  with family-wise control.
- Every requested comparison counts in the family, including an unavailable
  test. Hiding a graph label does not remove a selected comparison from the family.
- The selected pairwise family does not cover other ROIs, voxels, endpoint
  windows or the separate omnibus factor effects. Those require an analysis-wide
  plan. No new voxelwise or cluster-based inference was added by this feature.

The existing quick Student/Welch tests retain their old computation path and
can still be selected for legacy datasets. Repeated Animal IDs produce an
explicit independence warning. These tests do not automatically aggregate
repeated scans or change themselves into paired tests. Use the model window's
explicit independence/duplicate checks when the dataset contains repeated rows.
The older titration dialog preserves its existing warning-only treatment of
overlapping IDs for independent tests; the new model workspace rejects such
independent contrasts.

## MATLAB requirements

Validated reference: Windows, MATLAB R2023b. Existing t-tests, ordinary one-way
ANOVA and the new Welch ANOVA calculation use base MATLAB. Rank tests,
two-way ANOVA, repeated-measures ANOVA, paired-difference regression and mixed
models require **Statistics and Machine Learning Toolbox**. Missing methods produce an explanation; the selected
test is not silently replaced with another method.

## What to test on your data

| Check | Expected result |
|---|---|
| Reopen an old group analysis and run its usual Student/Welch test | Same metric values and test settings/results |
| Select paired PACAP/control and scramble row order | Matching by ID; unchanged p, effect and CI |
| Remove one paired observation | Incomplete ID reported; only complete pairs tested |
| Repeat one scan/ROI within an animal/cell in the model window | Error unless explicit averaging is checked; then one animal/cell value |
| Select independent ANOVA with the same animals at multiple doses | Independence error; choose repeated/mixed model |
| Independent animals in treatment x dose cells | Separate A, B and A:B rows, not one misleading p |
| Same animals across three doses | RM ANOVA reports GG p; Friedman available |
| Repeated doses in separate treatment groups, with one missing dose | Mixed model fits when estimable; no duplicate controls/imputation |
| Request PACAP-control tests at several doses | Full requested family, adjusted p-values and pair counts shown |
| Reverse level order or select another tail | Direction is stated; one-sided p changes consistently |
| Change a setting after Run | Old report cleared; export disabled until rerun |
| Export/reopen the new report MAT and TSVs | Same animal responses, settings, full p-values and effect rows |

Automated reference checks:

```matlab
deConfUSIon_setup
results = runtests('tests/testGroupStatistics.m');
assertSuccess(results)
```

Reference functions: [ttest2](https://www.mathworks.com/help/stats/ttest2.html),
[anovan](https://www.mathworks.com/help/stats/anovan.html),
[ranova](https://www.mathworks.com/help/stats/repeatedmeasuresmodel.ranova.html),
[fitlme](https://www.mathworks.com/help/stats/fitlme.html),
[signrank](https://www.mathworks.com/help/stats/signrank.html),
[ranksum](https://www.mathworks.com/help/stats/ranksum.html),
[Friedman](https://www.mathworks.com/help/stats/friedman.html).
