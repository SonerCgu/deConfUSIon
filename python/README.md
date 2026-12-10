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

## Start on macOS or Linux

From the repository root in a graphical desktop session, create a virtual environment and install the local package. Use a Python build with Tk support.

~~~sh
python3 -m venv .venv
.venv/bin/python -m pip install ./python
.venv/bin/python -m depyconfusion
~~~

## Open a recording

Choose **Load fUSI Data** in Studio. Review the acquisition mode, dimensions and sampling interval, then confirm where to save the results. Run **Full QC** and open the **Time-Course Viewer** to check the recording. Keep the JSON sidecars and event tables with a BIDS acquisition.

The [Python workflow reference](docs/Analysis-workflows.md) covers the viewer, preprocessing, signal-change maps, exports, the Python API and edition-specific differences. See the [shared recording examples](../docs/Recording-examples.md) for a guided first run and tested input layouts.
