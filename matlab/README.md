# deConfUSIon · MATLAB

**A MATLAB graphical toolbox for functional ultrasound imaging analysis.**

Load reconstructed Doppler movies, inspect quality, apply justified processing,
review atlas alignment and extract regional time courses, functional
connectivity and group summaries. Supported workflows include single 2D
planes, sequential 2D probe recordings with a step motor and volumetric 3D
probe data.

## Manuals

| Guide | PDF | Editable Word |
|---|---|---|
| Practical user manual | [Read](docs/deConfUSIon_User_Manual.pdf) | [Download](docs/deConfUSIon_User_Manual.docx) |
| Complete user handbook | [Read](docs/deConfUSIon_User_Handbook.pdf) | [Download](docs/deConfUSIon_User_Handbook.docx) |

Start with the practical manual for installation and everyday use. The full
handbook adds mathematical explanations, detailed GUI examples, QC plots,
literature and the script/function reference.

The December 2026 edition adds installation from the combined repository and a guide to BIDS import and QC output. Both MATLAB guides are available
in the following languages; the English edition is the reference for GUI
labels and technical interpretation.

| Language | Practical manual | Complete handbook |
|---|---|---|
| English | [PDF](docs/deConfUSIon_User_Manual.pdf) / [Word](docs/deConfUSIon_User_Manual.docx) | [PDF](docs/deConfUSIon_User_Handbook.pdf) / [Word](docs/deConfUSIon_User_Handbook.docx) |
| Deutsch | [PDF](docs/deConfUSIon_User_Manual_de.pdf) / [Word](docs/deConfUSIon_User_Manual_de.docx) | [PDF](docs/deConfUSIon_User_Handbook_de.pdf) / [Word](docs/deConfUSIon_User_Handbook_de.docx) |
| Español | [PDF](docs/deConfUSIon_User_Manual_es.pdf) / [Word](docs/deConfUSIon_User_Manual_es.docx) | [PDF](docs/deConfUSIon_User_Handbook_es.pdf) / [Word](docs/deConfUSIon_User_Handbook_es.docx) |
| Français | [PDF](docs/deConfUSIon_User_Manual_fr.pdf) / [Word](docs/deConfUSIon_User_Manual_fr.docx) | [PDF](docs/deConfUSIon_User_Handbook_fr.pdf) / [Word](docs/deConfUSIon_User_Handbook_fr.docx) |
| Русский | [PDF](docs/deConfUSIon_User_Manual_ru.pdf) / [Word](docs/deConfUSIon_User_Manual_ru.docx) | [PDF](docs/deConfUSIon_User_Handbook_ru.pdf) / [Word](docs/deConfUSIon_User_Handbook_ru.docx) |
| 简体中文 | [PDF](docs/deConfUSIon_User_Manual_zh.pdf) / [Word](docs/deConfUSIon_User_Manual_zh.docx) | [PDF](docs/deConfUSIon_User_Handbook_zh.pdf) / [Word](docs/deConfUSIon_User_Handbook_zh.docx) |

See the [shared recording examples](../docs/Recording-examples.md) for a first run and input format notes.

The [7 November analysis additions](docs/Analysis_Controls_2026-11-07.md)
document source-timed task GLMs, filled-outline masks, PCA inspection,
source-time scrubbing and ROI time-unit controls added after these manuals.

## Installation

Download or clone the repository. From the repository root in MATLAB, run

~~~matlab
addpath(fullfile(pwd, 'matlab'), '-begin')
deConfUSIon
~~~

If MATLAB is already in the `matlab/` folder, run `deConfUSIon` directly.
The manuals were written when the MATLAB toolbox occupied the repository root.
Use the `matlab/` folder as the toolbox directory for those examples.

To set a shared recording directory, define the environment variable
`DECONFUSION_RAW_ROOT` or use MATLAB's `setpref('deConfUSIon','rawRoot',folder)`.
Without a configured root the chooser uses the last loaded folder or the current directory.

The documented reference environment is **Windows with MATLAB R2023b**.
Individual operations require their corresponding MATLAB products, including
Image Processing Toolbox for registration and Signal Processing Toolbox for
the relevant filter families. Consult the handbook and the actual
missing-function message for operation-specific requirements.

### BIDS interchange and group statistics

The **BIDS** menu supports opt-in fUSI-BIDS import/export targeting BEP040 draft
v0.0.13, preserving existing MAT analyses. See the [BIDS guide and compatibility
test checklist](docs/fUSI_BIDS.md) for timing, geometry, chunks, events and export
limits.

Group Analysis adds rank tests, repeated-measures tests, a **Factor / dose
model** window for treatment x dose ANOVA/mixed models, corrected pairwise
comparisons and **Test help** with equations, assumptions and PACAP examples.
See the [statistics guide and test checklist](docs/Group_Statistics.md).
The [paired-injection workflow](docs/Paired_Injection_Model.md) adds a
target-minus-control mixed model for repeated bilateral injection scans,
with injection order, PACAP dose and an auditable technical-QC table.
Advanced statistical methods require Statistics and Machine Learning Toolbox;
the existing base-MATLAB t-tests remain available.

### Linux and macOS

The same source supports native MATLAB on Linux and macOS. Use R2023b or
newer for the current 3D workflows, with the MATLAB products required by each
operation. A graphical desktop and supported graphics driver are needed for
the interactive viewers. The validated reference remains Windows R2023b;
native Linux/macOS end-to-end validation is pending.

Use the actual mounted data path, such as `/Volumes/fUS/...` on macOS or
`/mnt/fUS/...` on Linux. Windows drive letters do not identify Unix mounts.
Opening a dataset remembers its project root so saved project-relative paths
can be resolved on the new mount. Native ITK-SNAP/Greedy installations are
optional for the external registration workflow; MATLAB registration remains
available with Image Processing Toolbox.

| Export | Windows | macOS | Linux |
|---|---|---|---|
| Movies and paper companions | MP4, unchanged | MP4 | Motion JPEG AVI |
| MAT, TXT, CSV, PNG | Native MATLAB | Native MATLAB | Native MATLAB |
| PPTX | Existing Report Generator / PowerPoint routes | MATLAB Report Generator | MATLAB Report Generator |
| XLSX | Existing export and optional Excel formatting | MATLAB export; no Excel COM styling | MATLAB export; no Excel COM styling |

Linux movie export uses MATLAB's native AVI writer because the MPEG-4 writer
is supported on Windows and macOS. Frame selection, timing and analysis
values are preserved. See the [MathWorks VideoWriter reference](https://www.mathworks.com/help/matlab/ref/videowriter.html).
Live acquisition still depends on the operating systems supported by the
scanner and vendor hardware drivers.

Avoid `addpath(genpath(...))` and keep backup checkouts off the active MATLAB
path. Use `which deConfUSIon -all` to inspect competing versions. After updating
files, reopen affected GUIs so their callbacks use the new source.

## What must stay together

| Location | Purpose |
|---|---|
| Scripts in `matlab/` | Public launchers, Studio assembly and main GUIs |
| `lib/` | Essential runtime helpers for loading, processing, displays, regions and exports |
| `atlas_tools/` and `allen_brain_atlas.mat` | Atlas resources and registration support |
| `acquisition/` | Supported acquisition and stimulation tools |
| `theme_icons/` and `Icon.png` | GUI icons and branding |
| `docs/` | The two current guides, each as PDF and Word |

`lib` is required. Keep `fusi_studio_GUI.m` and `fusi_studio_callback.m` with
`run_fusi_studio.m` in `matlab/`. `Contents.m` files are MATLAB help
indexes and can remain with their modules.

## Start an analysis

Choose **Load fUSI Data**, review the acquisition and timing, then confirm the analysis folder. Run **Full QC** on the raw stage before selecting preprocessing, signal change mapping, registration or regional analysis.

The [MATLAB workflow reference](docs/Analysis-workflows.md) covers SCM, atlas alignment, group analysis and worked processing presets.
