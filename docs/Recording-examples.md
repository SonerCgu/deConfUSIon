# Recording examples

## Try a recording

1. Copy the [synthetic example recording](../matlab/tests/fixtures/synthetic_scan1.mat) into a writable study folder, for example `Study/RawData/Mouse01/`.
2. Click **Load fUSI Data**, choose the MAT file and confirm the detected 3D acquisition, **80 volumes** and **500 ms** sampling interval. Confirm the proposed analysis folder.
3. Run **Full QC** on the raw recording. Open the **Time-Course Viewer** and inspect the short global intensity spike. **Frame Rejection** with the default 3-sigma global-signal threshold flags **frame 31** in this example. The example is simulated and the spike was inserted deliberately.
4. Open the analysis folder shown in the Studio log. Compare a dark plot and its white counterpart. Reopen Studio and use the dataset picker to inspect a saved processing stage.

## Public recordings verified in both editions

Select the reconstructed recording with **Load fUSI Data**. For BIDS, retain the original directory layout, dataset description, JSON sidecars and event tables. These complete runs from the [ConfUSIus collection](https://registry.opendata.aws/confusius/) were tested with MATLAB R2023b and Python. Every imported frame was checked against its source.

| Dataset (release 1.0.0) | Recording | Studio spatial dimensions | Volumes | TR |
| --- | --- | --- | ---: | ---: |
| Nunez-Elizalde 2022 | CR022, 20201011, spontaneous, slice04 · BIDS NIfTI gzip | 114 × 80 × 1 | 745 | 0.3 s |
| Khallaf 2026 | 6036, Air, olfactory, run-3 · BIDS NIfTI | 40 × 102 × 92 | 55 | 6 s |
| Khallaf 2026 | Air_6036_925_4Dscan_2.scan · Iconeus One | 92 × 102 × 40 | 55 | 6 s |

The native Iconeus reader supports the tested reconstructed HDF5 layout with one block per pose, parallel regularly spaced planes and acquired timestamps. It assembles the acquired planes without interpolation. BIDS NIfTI retains the distributed voxel order. The scanner source and registered BIDS image have different orientations. The collection lists the original study citations and dataset licenses.

## Find the results

For the example above, both editions propose `Study/AnalysedData/Mouse01/synthetic_scan1/`. The load dialog lets you choose another destination. Keep the raw file and its scanner metadata together.

```text
synthetic_scan1/
  QC/
    MATLAB/  or  Python/
      RecordingQC/<dataset>/dark/ and white/
      FrameRejection/<run>/dark/ and white/
      Scrubbing/<run>/dark/ and white/
  Preprocessing/
  PSC/
  Visualization/
```

Recording and preprocessing QC save themed PNGs. Frame rejection and scrubbing also save a PDF in each theme and a CSV of individual frame decisions in the run folder. The project keeps processed recordings separately as MATLAB MAT or Python NPZ files. The [Python guide](../python/README.md) documents how to exchange recordings, regions and atlas exports between editions.
