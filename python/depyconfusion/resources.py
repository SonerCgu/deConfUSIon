import os
from pathlib import Path
import sys


def resource(relative):
    checkout=Path(__file__).resolve().parents[1]/relative
    if checkout.is_file():
        return checkout
    installed=Path(sys.prefix)/"share"/"depyconfusion"/relative
    if not installed.is_file():
        raise FileNotFoundError(f"Missing deConfUSIon for Python resource: {relative}")
    return installed


def matlab_toolbox():
    """Find the paired MATLAB toolbox in a checkout or via an installed user's override."""
    configured=os.environ.get("DECONFUSION_MATLAB_ROOT")
    checkout=Path(__file__).resolve().parents[2]
    candidates=(Path(configured).expanduser(),) if configured else (
        checkout/"matlab", checkout/"deConfUSIon", Path.cwd()/"matlab")
    for candidate in candidates:
        if all((candidate/name).is_file() for name in ("deConfUSIon_setup.m","deConfUSIon_LightSuite.m")):
            return candidate.resolve()
    raise ValueError("Set DECONFUSION_MATLAB_ROOT to the folder containing deConfUSIon_LightSuite.m and deConfUSIon_setup.m.")
