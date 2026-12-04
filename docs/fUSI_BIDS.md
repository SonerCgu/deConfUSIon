# fUSI-BIDS interchange (BEP040 draft 0.0.13)

This adapter targets the **v0.0.13 proposal supplied with this change**, alongside
BIDS 1.11.2 common principles. BEP040 is still a proposal; this is not a claim
that the current public BIDS validator accepts the extension. Acquisition
metadata and geometry still need to be supplied by the experimenter.

## What changed

- Studio has a **BIDS** menu: Open dataset, Inspect metadata/events, Export selected
  dataset, Resample to uniform timing, and this guide.
- Functional `sub-..._task-..._pwd.nii[.gz]` files inside `fusi/` are recognized as
  ultrasound, including single-plane and volumetric recordings. They are not
  assigned fMRI probe defaults. Standard MAT and ordinary NIfTI imports retain
  their previous loader paths.
- Entities, dataset description, participant row, inherited acquisition JSON,
  unknown JSON fields, original NIfTI header and event tables are retained in
  `data.bids`. JSON inheritance follows root-to-file overrides; ambiguous multiple
  applicable files at one level are rejected. Event tables use the lowest
  applicable TSV; their column descriptions follow JSON inheritance.
- Acquired `RepetitionTime` (seconds) or `VolumeTiming` is validated and retained.
  Header/sidecar disagreement, conflicting timing fields, invalid slice timing
  and missing chunk trigger delays are rejected. Timing is not silently replaced
  by a probe default or the loading dialog's TR control.
- Separate `chunk-` files remain separate physical probe positions. They are
  listed as such and never concatenated into an invented dense volume.
- A new BIDS import defaults to a sibling `<dataset>_deConfUSIon/` analysis tree,
  outside the source BIDS dataset. Existing compatible analysis folders still
  take priority. Existing files are not migrated or renamed.
- Export is explicit. It creates a new BIDS tree, or adds a new scan to a tree
  previously exported by this adapter. Existing scan identities are never
  overwritten. Source MAT/NIfTI files and old results are not rewritten.
- Raw reconstructed power Doppler and processed derivatives are distinguished.
  An analysed result cannot be forced into raw export. Processing settings and
  the ordered processing label are recorded in derivative JSON.
- Export stages files, re-reads them and checks all physical single-precision
  voxel values before publishing them. Both original qform and sform are
  preserved on an unchanged grid. New grids require an explicit measured affine.

## Everyday use

Restart Studio after updating the code (`deConfUSIon_setup; deConfUSIon`).
Use **BIDS > Open fUSI-BIDS dataset...**, choose the folder containing
`dataset_description.json`, then select a recording. The existing Load data
button also recognizes a directly selected BIDS NIfTI.

Use **Inspect metadata and events** to check probe, acquisition timing, infusion
events and descriptions. Event tables are preserved for interchange; this
version does **not** automatically replace SCM baseline/stimulus settings with
events, perform slice-time correction, or apply event synchronization.

An irregular acquisition can be loaded and inspected, but Studio analyses that
assume a scalar TR are gated. **Resample to uniform timing** creates a new MAT
derivative using linear interpolation without extrapolation. The original
samples remain available. The target interval must be no larger than the
shortest acquired interval: this operation does not implement anti-alias
filtering for downsampling. Interpolation does not create independent acquired
samples or restore information lost between observations.

## Export

Select the intended dataset in Studio, then **BIDS > Export selected dataset...**.

1. Enter subject/session/task/run/acquisition/proc/chunk identity. Labels omit
   their prefixes. `proc` describes on-device processing; analysis is represented
   as a derivative, not hidden in a raw filename.
2. Supply the known species and acquisition JSON. Unknown species is `n/a`;
   no species or scanner settings are guessed. Frequencies are in Hz; TR,
   VolumeTiming, SliceTiming and trigger delays are in seconds; clutter-window
   and power-Doppler integration metadata use the proposal's milliseconds.
3. Choose `PowerDoppler`, or explicitly choose `PercentSignalChange` for computed
   PSC. The selected signal values are exported without applying display gamma,
   contrast, background blending or another normalization.
4. Explicitly confirm an event time-origin shift, in seconds, if exporting
   original events through the GUI. Exported onset = original onset minus shift.
   Blank omits events. Do not enter zero for cropped/reordered data unless that
   mapping is correct. A mapped Events table can be supplied through the API.
5. For an unlocated or changed grid, supply a 4x4 transform. It maps zero-based
   **exported NIfTI [column,row,slice]** indices to scanner
   **[azimuth,elevation,axial] millimetres**. Array size alone is insufficient to
   determine position or orientation. Sheared grids cannot be encoded by qform;
   explicitly supplied new grids must be orthogonal. Spatially transformed data
   need their new geometry.
6. Choose an export root separate from your source. Raw and derivative exports
   have separate roots. A duplicate run/chunk/description fails without replacing
   the old run.

Saved derivative metadata includes `DeconfusionProcessing`,
`DeconfusionSource` and `DeconfusionSignalType`. PSC uses
`*_desc-preproc_timeseries.nii.gz`, an explicitly documented **application
convention for derivatives**, not a BEP040 raw suffix. Source RF/IQ/B-mode files
are not mislabeled as raw power Doppler. Static `angio/*_pwd.nii` is supported
by the read/export helpers, but the functional recording loader still requires
a time series. OME-Zarr and arbitrary third-party derivative conventions are
not implemented.

Recommended-field warnings are printed in MATLAB and retained in metadata.
They identify missing information; they do not fabricate it. There is no
automatic RF/IQ reconstruction, metadata extraction from scanner hardware,
nonrigid-transform encoding or official-validator certification.

## Script example

```matlab
deConfUSIon_setup
[data,meta] = loadFUSIData('E:/study/sub-01/fusi/sub-01_task-rest_pwd.nii.gz',[]);
b = data.bids;  % inherited metadata, events, transforms, entities, timing

options = struct('sub','01','task','rest','run','02','Species','mus musculus');
% If this is the unchanged imported grid, its original transforms are reused.
report = fusiBidsExport(data,meta,'E:/new_export',options);

% For a legacy MAT, supply measured geometry and known metadata explicitly:
% options.VoxelToScanner = measured_4_by_4_matrix_in_mm;
% options.Metadata = known_acquisition_metadata;
```

## What to test on your recordings

Use copies or a new output folder for the first review. These checks complement
automated tests; they are not a promise that all real scanner variants are covered.

| Check | Expected result |
|---|---|
| Reopen a previously analysed raw MAT and its latest PC1/imreg result | Same dataset list, processing labels, TR, frame count and ROI/PSC values as before; no migration |
| Switch animals, return to the first animal and choose an older/newer saved result | Existing results remain selectable; no BIDS conversion is triggered |
| Run a familiar SCM/ROI analysis on that legacy result | Same known values and saved files; check B-mode appearance/reset and atlas overlays as usual |
| Open a regular 2D and 3D BIDS recording | Correct orientation/slice count/voxel spacing, acquired TR and signal values; no fMRI defaults |
| Inspect inherited JSON and infusion events | Lowest-level overrides win, extra fields/columns and missing values are retained |
| Load two sparse chunks | Separate recordings/poses; no artificial slice stacking |
| Try conflicting TR/VolumeTiming, missing TaskName, or a header/JSON TR mismatch | Clear error; the previously loaded Studio dataset remains available |
| Load irregular VolumeTiming | Actual time vector retained; scalar-TR analyses refuse until explicit resampling |
| Resample, then switch back to raw | A new derivative exists; original frames/times are unchanged |
| Export to a fresh root and re-import | Same physical single-precision values and time points; inspect qform/sform against measured scanner geometry |
| Export the same identity again | Refused; first export remains unchanged |
| Export a PC1/imreg/PSC result | Derivative classification and processing history; never presented as raw power Doppler |

Automated tests:

```matlab
deConfUSIon_setup
results = runtests('tests/testFusiBids.m');
assertSuccess(results)
```

The tests use temporary synthetic data and assemble the actual Studio runtime
for an import check. Raw MAT, processed MAT and ordinary NIfTI outputs were also
compared field-for-field against the pre-change loader in MATLAB R2023b.

Reference: [BIDS common principles and inheritance](https://bids-specification.readthedocs.io/en/stable/common-principles.html).
The supplied BEP040 v0.0.13 PDF remains the pinned fUSI field definition. It
contains an older `AcquisitionDuration` reference in one timing description;
this adapter uses the explicitly renamed `FrameAcquisitionDuration` definition.
