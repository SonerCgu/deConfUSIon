# deConfUSIon · Python

A native Python desktop toolbox for reconstructed functional ultrasound recordings. See the [MATLAB toolbox](../matlab/README.md) for the corresponding MATLAB workflows.

## Python user guides

| Language | User manual | Workflow handbook |
| --- | --- | --- |
| English | [PDF](docs/deConfUSIon_Python_User_Manual.pdf) · [Word](docs/deConfUSIon_Python_User_Manual.docx) | [PDF](docs/deConfUSIon_Python_User_Handbook.pdf) · [Word](docs/deConfUSIon_Python_User_Handbook.docx) |
| Deutsch | [PDF](docs/deConfUSIon_Python_User_Manual_de.pdf) · [Word](docs/deConfUSIon_Python_User_Manual_de.docx) | [PDF](docs/deConfUSIon_Python_User_Handbook_de.pdf) · [Word](docs/deConfUSIon_Python_User_Handbook_de.docx) |
| Español | [PDF](docs/deConfUSIon_Python_User_Manual_es.pdf) · [Word](docs/deConfUSIon_Python_User_Manual_es.docx) | [PDF](docs/deConfUSIon_Python_User_Handbook_es.pdf) · [Word](docs/deConfUSIon_Python_User_Handbook_es.docx) |
| Français | [PDF](docs/deConfUSIon_Python_User_Manual_fr.pdf) · [Word](docs/deConfUSIon_Python_User_Manual_fr.docx) | [PDF](docs/deConfUSIon_Python_User_Handbook_fr.pdf) · [Word](docs/deConfUSIon_Python_User_Handbook_fr.docx) |
| Русский | [PDF](docs/deConfUSIon_Python_User_Manual_ru.pdf) · [Word](docs/deConfUSIon_Python_User_Manual_ru.docx) | [PDF](docs/deConfUSIon_Python_User_Handbook_ru.pdf) · [Word](docs/deConfUSIon_Python_User_Handbook_ru.docx) |
| 简体中文 | [PDF](docs/deConfUSIon_Python_User_Manual_zh.pdf) · [Word](docs/deConfUSIon_Python_User_Manual_zh.docx) | [PDF](docs/deConfUSIon_Python_User_Handbook_zh.pdf) · [Word](docs/deConfUSIon_Python_User_Handbook_zh.docx) |

## Start on Windows

From this `python/` folder, double-click **Start deConfUSIon for Python.cmd**. The first run creates a virtual environment and installs the listed dependencies. Install desktop Python 3.9 or newer with Tk and make it available through the Windows Python launcher or PATH. The first launch needs internet access to install the packages.

To install into another environment, run `python -m pip install .` from this folder. The package includes the atlas, Studio palettes, icons and quick-start PDF. Launch with `python -m depyconfusion` or `deconfusion-python`. The earlier `depyconfusion` command and Windows launchers also work.

Open a file from PowerShell with an optional fallback TR in seconds.

~~~powershell
& ".\Start deConfUSIon for Python.cmd" "C:\data\recording.mat" --tr 0.32
~~~

The [one-page guide](docs/Quick-start.pdf) walks through opening a scan, reviewing timing and saving a result. For a file-backed first run, open the [shared synthetic recording](../matlab/tests/fixtures/synthetic_scan1.mat). It has 80 volumes at 500 ms and a deliberate spike at frame 31. Copy it into a writable study folder before opening it. Studio starts maximized on the numbered workflow dashboard. **Recording → Load demo** lets you try any of the three modes without a data file.

![Python Studio dashboard with a synthetic recording](docs/Studio.png)

## Start on macOS or Linux

From the repository root in a graphical desktop session, create a virtual environment and install the local package. Use a Python build with Tk support.

~~~sh
python3 -m venv .venv
.venv/bin/python -m pip install ./python
.venv/bin/python -m depyconfusion
~~~

## Open a recording

1. Choose **Load fUSI Data** in section 1. The picker starts in the last recording directory or the working directory. To use a shared raw-data root, set the optional environment variable `DECONFUSION_RAW_ROOT`.
2. The loading window shows file reads, Doppler preview generation and folder discovery. The MATLAB and NIfTI readers report measured progress. An unmetered stage shows a moving bar. Cancel keeps the active dataset.
3. **Load dataset options** shows the acquisition mode, dimensions, TR in milliseconds and its source. For a paired lab scan-information TXT, it also shows the scanner setting. Acquired timestamps take precedence over a nominal rate. When an interval is absent, confirm the probe default (320 ms for single-plane or step-motor, 480 ms for matrix) or choose **Custom interval**. A clock override on a timestamped MAT records the original times in metadata. BIDS and slice-specific acquisition clocks are preserved.
4. Confirm the analysis folder or use **Choose parent**. For example, `Study\RawData\MPI_Data\Mouse01\run.mat` maps to `Study\AnalysedData\MPI_Data\Mouse01\run`. Existing flat result folders are reused when the nested location has no saved datasets. BIDS working results go beside the source dataset.
5. Inspect the active recording and log on **Studio**, then choose **5. Visualization → Time-Course Viewer**, or click the recording preview. Both dataset selectors include saved stages from the analysis folder and load them on selection. The dataset picker shows the abbreviated animal and scan label with the file date. **Browse all** rescans saved stages and lets you search dataset names and file paths without loading the image arrays. **Export recording** starts in Preprocessing or PSC, and figures and movies start in Visualization. **Save session** keeps the active stage and its regions and maps in an NPZ.

## Viewer, Video and SCM tabs

Opening a recording returns you to Studio. The current tab stays selected when you switch or process a stage. In **5. Visualization**, open the **Time-Course Viewer**, **SCM GUI** or **Video GUI**. Use the tab strip or the **Tabs** menu to switch tools. Close a tool with its ×, middle-click or Ctrl+W. The viewer follows the active dataset. Each SCM and Video tab has a right-side control panel and keeps its source dataset, baseline, slice and display settings when you work elsewhere. Playback pauses when you leave a tab.

- **Time-Course Viewer** shows raw intensity, per-frame normalization and percent signal change. Scroll down over the image for higher slice numbers and up for lower slice numbers. Left/Right also browse slices. Scrub or click the time course to seek. Play/Pause, Space, Replay, Speed and Loop control playback. Live ROI preview follows the mouse. In hover mode, left-click to keep a region and right-click to remove the nearest one. Use **Hover ROI** to enable or disable click-to-mark. Trace filter and despike presets and the recording-wide Imregdemons settings are editable inline. Brightness, contrast, gamma, histogram equalization and the gray/hot colormaps affect the display. The default viewer PSC baseline is the first 1,000 acquired frames per slice, or all frames for shorter scans. Apply an explicit window in seconds to override it.
- **SCM GUI** computes signal change directly from raw or preprocessed power and saves the map in that dataset's map list. Set baseline and response windows under **Overlay** using a range such as `30-60`. Valid edits recompute after a short pause. **Compute SCM** refreshes immediately. Hover mode previews without touching the marked ROIs. Each marked ROI and its trace share a stable color. **Automatic analysis** opens a search window with target and control sides, painted search masks, square ROI size, time and slice ranges, plateau duration and atlas restrictions. Fixed ROI protocols are also available. With a recording project open, TXT exports go to `ROI`; images, time courses, PowerPoint snapshots and SCM bundles go to the corresponding `SCM` subfolders. For a PSC input, the map is rebased using `100 × (response − baseline) / (100 + baseline)`. **Save signed map** exports the complete native-grid NPY volume. **Save figure** exports the visible slice, color scale and trace. The stored map retains signed values when the overlay displays positive changes only.
- **Video GUI** computes voxelwise PSC frames from the baseline as needed. A PSC input plays directly. Set the baseline under **Overlay**. Adjust the underlay, sign, range, threshold, alpha ramp and opacity. **Draw mask** opens a mask editor for the Video tab's source recording, and **Open 3D Model** opens a frame-linked native anatomy and PSC surface with three orthogonal views when a volume is available. **Save MP4** uses this tab's source, displayed slice, overlay settings and playback rate.
- Both tools start with the MATLAB baseline of 30–240 s when it fits. SCM uses a response of 840–900 s when available. For shorter acquisitions, the tab shows fallback windows that cover acquired samples. Confirm those windows for your experiment. The separate Compute PSC command is available for creating a persistent processing stage.

## Review and save

- **Mask Editor** has a separate native-grid editor. Left-drag adds and right-drag erases. **Auto Mask** opens an editable rectangle for the underlay or ellipse for the overlay. **Brain outline** fits a boundary from local Doppler contrast. **Refine outline** starts from the current mask or detected contour and gives you handles to edit it. You can also paint, draw freehand, fill, smooth, copy a slice or undo. Use a mask in Studio or save either target or both in a MATLAB-compatible bundle.
  For an automatic overlay, select **Overlay / signal** and click **Auto Mask** for an ellipse, or click **Brain outline** to fit the image. Preview the result and apply it to the current slice or all slices. Use **Refine outline** to adjust the boundary by hand.
- **SAVE QUEUE** shows verified or failed stage and session writes. **EXPORT LOG** writes the visible Studio log. **PUB READY** writes the MATLAB-compatible readiness marker with an optional note.
- **PCA / ICA** opens a paged grid of component traces with a spatial weight preview. Click components to select them, then choose **Apply & Close** to subtract the reviewed basis. **Drift compensation** opens a before/after review before applying the correction. Filtering, Temporal Interpolation and Drift Compensation open setup popups. PCA / ICA starts with a two-button choice and opens the component review, where you can recompute with a different slice scope. Standardized analysis shows the selected steps and editable settings together.
- **Full QC** displays 12 diagnostics. **Specific QC** lets you pick modules. Both save PNGs under `QC/Python/RecordingQC/<dataset>/{dark,white}` in the animal’s project. The QC tab lets you switch appearance or export manually. Preprocessing reports use `QC/Python/<operation>/<run>/{dark,white}`. Frame Rejection and Scrubbing also save PDFs and a CSV of flagged volumes. Studio logs the report folder. Processed recordings are saved under `Preprocessing`.
- Import native LightSuite regions in Studio or from **Underlay** in SCM and Video. Those tools can display atlas boundaries and open a rotatable native surface in a separate tab. Use **Functional connectivity** with registered labels and no hand-marked ROIs to calculate atlas-region FC on a common clock.

**Registration to Atlas** opens a choice between established registration and **LightSuite (beta)**. MATLAB LightSuite is the default choice when MATLAB is on PATH. Studio finds the paired `matlab/` folder in this repository. For a separately installed Python package, point `DECONFUSION_MATLAB_ROOT` at the folder containing `deConfUSIon_LightSuite.m`. Python can import native LightSuite exports or use native landmark fitting and alignment refinement.

Section 9 mirrors the MATLAB Studio's reserved Velocity Analysis section. Its two launchers are disabled. Reconstructed Doppler power alone does not provide a measured velocity map.

## Recording conventions

| Acquisition | Open or reconstruct | Time and geometry |
| --- | --- | --- |
| Single 2D plane | Open a MAT or NPY movie in Y × X × time, or a 4D singleton-slice NIfTI. | Internal shape Y × X × 1 × time. |
| Sequential 2D step motor | Open the continuous single-plane movie and choose **Continuous step motor**, or choose **Split motor files** for a directory of numbered MAT blocks. | Set slice count, dwell frames, initial baseline and symmetric trimming. Choose raw, additive block matching or scalar PSC. Continuous input preserves per-plane source times. Split files use block order and TR when a global acquisition clock is unavailable. |
| 3D probe | Open a Y × X × Z × time movie, NIfTI, or supported Theo flattened MAT recording with md.size. | All slices of an acquired volume share a clock. NIfTI X and Y are exchanged on import and export. Use **Reorient spatial axes** for nonstandard singleton planes or axis orders. |

MAT import supports classic files, v7.3 HDF5, nested movie fields and manual variable selection through **Recording → Open with import options**. Paired scanner logs can identify a continuous step-motor scan and prefill the slice count and dwell frames in reconstruction. The ordinary NIfTI picker requests a 4D series when a spatial summary is selected. Open with import options also supports a known single-slice X × Y × time NIfTI. For NPY, confirm the actual TR in the review. The Python API requires an explicit fallback when the file has no timing. Time fields take seconds unless metadata specifies another recognized unit. For a reconstructed motor MAT missing per-slice timestamps, the saved time/TR is the only available clock.

Continuous motor reconstruction drops a final incomplete cycle and records the discarded frame count. Split reconstruction checks missing and duplicate blocks and unequal lengths. For sequential acquisitions, resampling creates a common clock over the intersection of acquired times. Linear interpolation across a motor dwell gap is a modeling choice. Native sessions retain slice-specific timestamps. In the main window, **Save session** saves the active dataset, ROIs, masks, maps, atlas data and processing history. Select and save other dataset stages separately if you need them later.

## Analysis coverage

| Studio area | Python controls |
| --- | --- |
| QC and preprocessing | Global signal, DVARS, frame intervals, sigma rejection, MAD despiking, scrubbing with explicit frame IDs, interpolation or removal, Butterworth/Chebyshev I and II/elliptic/FFT filters, sliding means and block means/medians |
| Drift and decomposition | Global or slice-scoped PCA, ICA and centered/uncentered SVD, component review and subtraction, polynomial/anchor/baseline/robust/spline/DCT drift, reference ROI, CompCor, injection GLM, vehicle subtraction and the PACAP early-protected/delayed response model |
| Task modeling | Source-time boxcar or FIR basis, polynomial or cosine drift, custom nuisance CSV, censoring, baseline-preserving nuisance removal, task beta, R-squared and optional iid OLS contrasts |
| Signal change | Inclusive internal baseline, external aligned reference, integer interpolation, normalized low-pass, disk suppression and spatial Gaussian smoothing. Nonpositive baseline voxels stay NaN. Windows for task GLM use a right-open interval. |
| Maps and regions | Time-window SCM, polygon, ellipse and rectangle masks, automatic square searches, atlas-region ranking by mean or peak and image side, registered label segmentation, event-aligned traces, CSV and MATLAB-compatible SCM trace TXT |
| Motion and atlas | Subpixel translation, SimpleITK demons, coronal AP assignment, 3D landmark affine, rigid/affine/B-spline refinement, bundled Allen histology, vascular and label arrays, native LightSuite atlas export import, B-mode panel mapping |
| Visualization | Slice and frame playback, native and B-mode blend, adjustable display range, orthogonal views, rotatable surface mesh, coronal plates, PNG/PDF/SVG snapshots and MP4 slice movies |
| Connectivity | Seed maps, regional Pearson matrices, sliding-window matrices, pairwise matrix difference, matched-label Fisher-z group averaging |
| Group analysis | Build animal-level measurements from Python CSV or MATLAB SCM TXT. Paired, independent, one-sample and rank tests, ANOVA, repeated and mixed designs, paired injection models, dose titration, multiple-comparison options and group map averaging. |
| Workflow and interchange | A–J workflow sequences, editable processing recipe, MAT/NIfTI/NPZ export, single-recording fUSI-BIDS draft subset, CSV statistics and figure export |

For group CSV, use **animal, group, value**, with **scan** for equal scan weighting. **dose** identifies the second factor. Paired injections additionally use **role** (Target/Control) and **injection**. Use explicit doses such as **10 pM** or **2 nM** for titration. Paired tests match animal IDs. Each file in group map averaging represents one animal on the same anatomical grid.

For group map and FC inference, use a CSV manifest with **animal, group, file** and one summary per animal and group. Map inputs are aligned native NPY arrays. FC inputs are labelled, symmetric Pearson CSV matrices in a common region order. The group FC test uses Fisher-transformed off-diagonal edges and adjusts the unique upper-triangle comparisons. Paired injection regression and mixed models support categorical or numeric order, categorical or log dose, and an optional interaction. Statsmodels supplies the mixed-model inference.

For landmark registration, provide a CSV with **native_y,native_x,native_z,atlas_ap,atlas_dv,atlas_lr**. All six columns are 1-based. Use at least four anatomically corresponding noncoplanar points. Inspect the alignment preview before accepting. A native LightSuite import expects the region MAT for the chosen fit stage and optionally its native mask and background files.

## Python API

~~~python
from depyconfusion import load, psc, save
from depyconfusion.analysis import signal_map

scan = load("recording.mat", fallback_tr=0.32)
change = psc(scan, start=0, end=5)
response = signal_map(change, start=10, end=17)
save("signal-change.npz", change)
~~~

## Validation and remaining differences

The MATLAB reference fixture was generated locally with R2023b from the working source using a deterministic 6 × 7 × 3 × 80 power movie. It includes a zero-baseline voxel and an injected spike. The regression suite checks inclusive-baseline PSC with 2× interpolation, MAD despiking, GLM nuisance correction/task coefficients and defined/undefined Pearson correlations. The PSC maximum absolute difference in this fixture was 0.000024 percentage points. The despiked and GLM-corrected single-precision movies matched exactly. A separate R2023b comparison on a 14 × 11 × 3 × 80 power movie found maximum absolute differences of 0.000008 percentage points for the direct SCM and 0.000018 percentage points for a Video GUI PSC frame. A separate real flattened grating recording matched MATLAB's reconstructed shape, TR and compared voxel samples. A local resting-state NIfTI and an actual MATLAB-generated v7.3 structure were also opened.

~~~powershell
.\.venv\Scripts\python.exe -m unittest discover -s tests -v
~~~

The desktop tests exercise all three acquisition modes through PSC, SCM, drawing an ROI, session save and reopen. Tab tests cover loading without opening a viewer, the native mouse wheel, play/pause, independent datasets, direct raw-to-SCM and raw-to-video calculations, and encoded MP4 playback. Other tests cover split and continuous motor reconstruction, timing, filtering, baseline restoration, atlas sampling, interchange and group pairing.

The PACAP estimator was also compared with R2023b on the reference movie. The corrected movie differed by at most 0.000008 input units and the compared amplitude maps by under 0.000001 percentage points. A separate real-recording GUI check exported a regional CSV, SCM PNG and MP4, and loaded a native LightSuite region export. These checks cover specific inputs and settings.

**Coverage is partial for the full MATLAB toolbox.** The registration optimizers, ICA/PCA solvers and statistical engines use Python libraries. Their outputs require dataset-specific comparison. The A–J sequences expose native Python implementations and interactive review steps. Additional differences include:

- LightSuite exported native regions and underlays can be reused. Full LightSuite project fitting, histology reconstruction, implant tracing and external ITK-SNAP project management remain MATLAB workflows.
- The Python map, segmentation and group windows implement core workflows. The full multi-scan candidate/ensemble editor, mixed-model technical audit, all group post-hoc designs, MATLAB project restoration and publication layout controls have additional MATLAB-only functionality.
- BIDS interchange handles one run/chunk at a time. Export creates a new single-recording dataset. The complete MATLAB adapter's dataset validation, accumulated-run exports and event editing are outside this implementation. Provide real physical geometry for MAT-derived BIDS exports.
- The volume and movie viewers implement native slice, surface and plate views. The full atlas movie compositor, PPTX/manuscript figure generation, scanner control and TTL/acquisition integration are outside this port.
- The GUI keeps datasets in memory. Peak memory depends on scan dimensions and operation, especially decomposition, group averaging and nonlinear registration. Real-session qualification of every advanced option is still pending.
