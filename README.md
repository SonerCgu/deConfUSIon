# deConfUSIon

Functional ultrasound (fUSI) analysis tools for single-slice 2D, step-motor 2D and 3D probe recordings.

| Toolbox | Start | Documentation |
| --- | --- | --- |
| **deConfUSIon for MATLAB** | In MATLAB, open the repository root and run the commands below. | [MATLAB setup and manuals](matlab/README.md) |
| **deConfUSIon for Python** | On Windows, double-click **Start deConfUSIon for Python.cmd** in the Python folder. | [Python setup](python/README.md) · [One-page guide](python/docs/Quick-start.pdf) |

~~~matlab
addpath(fullfile(pwd, 'matlab'), '-begin')
deConfUSIon
~~~

For Python, you can also install from the repository root and launch it from an environment with Tk.

~~~sh
python -m pip install ./python
python -m depyconfusion
~~~

## Repository layout

~~~text
matlab/   MATLAB launchers, analysis modules, atlas resources, documentation and tests
python/   Python package, desktop launchers, assets, documentation and tests
~~~

Each toolbox keeps its own resources and can be launched directly from its folder. The Python Studio can also open the MATLAB LightSuite workspace through the paired `matlab/` folder. See the [Python setup](python/README.md) and [MATLAB LightSuite documentation](matlab/lib/lightsuite/README.md).

Keep recordings, analysis outputs and the optional `deConfUSIon_ExternalTools` directory outside the repository.
