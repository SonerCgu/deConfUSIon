# deConfUSIon

deConfUSIon is a desktop toolbox for analysing reconstructed functional ultrasound (fUSI) recordings. It runs in MATLAB or Python and works with single 2D slices, sequential step-motor acquisitions and volumetric 3D probes.

## What you can do

- Open supported power Doppler MAT recordings, fUSI-BIDS/NIfTI time series and reconstructed Iconeus One files. Keep the scanner metadata and BIDS sidecars with the recording so Studio can read timing and acquisition information.
- Review images and time courses, run quality control, and compare the raw recording with processed stages. Frame rejection, motion correction, filtering and other preprocessing tools are available from Studio.
- Measure signal changes and regional time courses. Use masks and registered atlas labels to define regions, then export maps, traces and figures or continue to connectivity and group analysis.

## Install and launch

Clone this repository or download and extract the complete ZIP. Run the commands from the repository root.

### MATLAB

Open the repository folder in MATLAB. Windows with R2023b is the reference environment. Some analyses use additional MATLAB toolboxes.

```matlab
addpath(fullfile(pwd, 'matlab'), '-begin')
deConfUSIon
```

[MATLAB setup and manuals](matlab/README.md)

### Python

Install desktop Python 3.9 or later with Tk. On Windows, double-click **Start deConfUSIon for Python.cmd** in the `python` folder, or run this in PowerShell. The first launch installs dependencies in a virtual environment.

```powershell
& ".\python\Start deConfUSIon for Python.cmd"
```

On macOS or Linux, start from a graphical desktop session.

```sh
python3 -m venv .venv
.venv/bin/python -m pip install ./python
.venv/bin/python -m depyconfusion
```

[Python setup and manuals](python/README.md) · [One-page Python quick start](python/docs/Quick-start.pdf)

## Open a recording

In Studio, select **Load fUSI Data**. Check the detected acquisition type, image dimensions and timing. Choose an analysis folder, run **Full QC**, and open the **Time-Course Viewer**. The Studio log shows where the results were saved. Each edition writes QC under its own `QC/MATLAB` or `QC/Python` folder.

For BIDS, preserve the dataset directory structure and its JSON and TSV files. The [format notes and worked examples](docs/Recording-examples.md) document tested layouts and a recording you can try. For atlas workflows, full LightSuite fitting runs in MATLAB. Python can import registered labels and native LightSuite exports.
