# Analysis controls added on 7 November 2026

These controls extend the existing MATLAB workflows. The tested environment
is MATLAB R2023b on Windows. Choose processing from the experiment and review
its effects on the response, rather than selecting a method from its name.

## Task GLM and drift

Studio's drift dialog now foregrounds polynomial detrending, a joint task
GLM, CompCor and DCT. Specialized legacy models remain available through the
advanced list; the existing pharmacological GLM has not been replaced.

Choose **Task GLM** to enter onset/duration times in seconds, boxcar or FIR
basis, polynomial/DCT/no drift and optional nuisance columns. Actual sample
times are used when matching metadata exist; otherwise the dialog identifies
the scalar-TR clock and allows a one-column timestamp CSV. A nuisance CSV
needs one finite row per observation. Preview reports design rank, residual
degrees of freedom, conditioning and task/nuisance correlations. A valid
design does not establish that physiology and nuisance are separable.

```matlab
opts = struct('onsetsSec',[180 240 300], 'durationsSec',40, ...
    'taskBasis','fir', 'firEdgesSec',0:5:60, ...
    'drift','dct', 'cutoffSec',180, 'baselineSec',[0 180]);
% timeSeconds: one strictly increasing actual timestamp per image.
[adjusted, report] = fusiGLM(I, timeSeconds, opts, exportPath);
```

The function accepts voxel-by-time or spatial-by-time arrays, an optional
spatial mask, custom task design and an explicit `keepSamples` fit mask.
It jointly fits an intercept, drift, task and nuisance columns. The adjusted
movie removes baseline-centred drift/custom nuisance only, retaining task
contributions and input units. Exports include a MAT report, design CSV and
QC PNG under `Preprocessing/Task_GLM`. No serial-noise prewhitening is
performed. The GUI produces no p-value map; optional function contrasts are
uncorrected iid-OLS quantities and are not validated fUSI significance maps.

`fusiGLMDesign` exposes design construction and validation for scripts.
`fusiGLMTimeFromData` returns matching explicit/source clocks without
resizing a mismatched timestamp vector.

## Filled outlines in Mask Editor

Select the underlay or overlay target, then **Draw outline**. Edit the
brain-shaped geometric guide or draw a filled freehand boundary. Choose
current/all slices and replace/add/erase. All slices copies one native XY
outline; it does not segment anatomy independently. Review every affected
plane and save the masks explicitly. Cancel changes nothing. Overlay
restrictions are retained. The existing painting and geometric controls
remain available.

The guide is not an atlas label or anatomical prediction. Filled-outline
interaction requires Image Processing Toolbox ROI functions
`drawpolygon`/`drawfreehand` (MATLAB R2018b+); older releases receive an
actionable message and can use the existing controls. The backend
`fusiDrawnMaskVolume` rasterizes vertices at native voxel centres without
resampling the image. Vertices, scope and mode are recorded in editor info.

## ROI seconds, minutes and hours

The ROI settings header in Group Analysis has a **Seconds / Minutes / Hours**
selector. It converts existing window entries, preview limits, ticks and
plotted traces. Calculations and compatible regional exports retain canonical
minutes; changing units does not change physical windows or endpoints.
Maximum plateau uses a complete window and is an exploratory per-animal
maximum; fixed interval mean does not search for a maximum.

## Scrubbing, registration and component inspection

`scrubbing` accepts `cfg.timeSeconds`, `cfg.mask` and `cfg.thresholdMAD`.
DVARS begins with NaN because the first transition is undefined. Its
threshold is median DVARS plus the specified multiplier of **raw** MAD
(default 2.5); a Gaussian-consistent multiplier must be supplied explicitly.
Interpolation uses actual retained timestamps. End flags are clamped to the
nearest retained frame rather than extrapolated. Saved indices distinguish
replacement from acquired observations; sample count is preserved unless a
separate trimming choice is made.

`imregdemons_preprocess` now accepts `nsub=1`, allowing registration without
another temporal reduction. Fractional/nonpositive block lengths are rejected.

`pca_denoise` accepts `opts.computeOnly=true` and
`opts.captureComponents=true`. The former preserves the input movie; the
latter records the first two spatial maps and singular-value-scaled temporal
scores, with a consistent sign convention. Removal remains explicit and can
attenuate real responses. Existing default calls retain their prior behaviour.

## Validation

`tests/testTaskGLM.m` checks known task/drift recovery, FIR on irregular times,
censoring, masks, invalid designs and contrasts against `fitlm`.
`tests/testRevisionV8Controls.m` checks drawn-mask scope/restrictions,
source-time scrubbing, time conversions/plots, registration at `nsub=1` and
PCA compute-only preservation. Native integration checks additionally open
the actual dialogs, apply all-slice scope, preview a full task design and
round-trip group windows through all three time units. Existing group and
paired-model regression suites are retained.
