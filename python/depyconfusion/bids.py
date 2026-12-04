"""Single-recording fUSI-BIDS draft subset, matching the MATLAB export names."""
import json,re,tempfile
from pathlib import Path
import numpy as np
from . import io


def inherited(path,suffix,ext):
    path=Path(path)
    root=next((p for p in path.parents if (p/"dataset_description.json").exists()),None)
    if root is None:
        return []
    parts=set(path.name.split("_")[:-1])
    folders=[root,*[root.joinpath(*path.parent.relative_to(root).parts[:i+1]) for i in range(len(path.parent.relative_to(root).parts))]]
    found=[]
    for folder in folders:
        candidates=[]
        for f in folder.glob("*"+suffix+ext):
            stem=f.name[:-len(ext)].split("_")
            if stem[-1]==suffix and set(stem[:-1])<=parts:
                candidates.append(f)
        if len(candidates)>1:
            raise ValueError(f"Ambiguous {suffix} sidecar in {folder}.")
        found.extend(candidates)
    return found


def export(scan,dest,sub,ses,task,run,species,extra):
    dest=Path(dest)
    if dest.exists():
        raise ValueError("Choose a new dataset folder name for this export.")
    for name,val in [("subject",sub),("task",task),("session",ses),("run",run)]:
        if val or name in ("subject","task"):
            if not re.fullmatch(r"[A-Za-z0-9]+",val) or (name=="run" and not val.isdigit()):
                raise ValueError("Invalid BIDS "+name+" label.")
    if not np.isfinite(scan.image).all():
        raise ValueError("BIDS export requires finite image values.")
    if scan.slice_time is not None:
        raise ValueError("Export sequential motor timestamps as a native session, or resample to a shared clock first.")
    if scan.info.get("geometry")!="NIfTI" and "AffineXYZmm" not in extra:
        raise ValueError("Provide the measured NIfTI X,Y,Z affine using AffineXYZmm in the metadata JSON.")
    from dataclasses import replace
    affine=np.asarray(extra.pop("AffineXYZmm",scan.affine),float)
    if affine.shape!=(4,4) or np.linalg.matrix_rank(affine)<4:
        raise ValueError("Invalid spatial affine.")
    derivative=bool(scan.info.get("history") or scan.units=="PSC" or scan.info.get("derived"))
    normalized=replace(scan,affine=affine,info=dict(scan.info,spatial_unit="mm" if "spatial_unit" not in scan.info else scan.info["spatial_unit"]))
    entities=["sub-"+sub]+(["ses-"+ses] if ses else [])+["task-"+task]+(["run-"+run] if run else [])
    name="_".join(entities)
    suffix="timeseries" if scan.units=="PSC" else "pwd"
    if not scan.uniform() and not any(k in extra or k in scan.info.get("sidecar",{}) for k in ("SliceTiming","FrameAcquisitionDuration")):
        raise ValueError("Irregular timing needs measured SliceTiming or FrameAcquisitionDuration.")
    with tempfile.TemporaryDirectory(dir=dest.parent) as tmp:
        stage=Path(tmp)/"dataset"
        folder=stage/entities[0]
        if ses:
            folder=folder/("ses-"+ses)
        folder=folder/"fusi"
        folder.mkdir(parents=True)
        desc=dict(Name=dest.name,BIDSVersion="1.11.2",BEP040Version="0.0.13",DatasetType="derivative" if derivative else "raw",
                  GeneratedBy=[{"Name":"deConfUSIon-py","Version":"0.1.0"}])
        (stage/"dataset_description.json").write_text(json.dumps(desc,indent=2),encoding="utf-8")
        (stage/"participants.tsv").write_text(f"participant_id\tspecies\nsub-{sub}\t{species or 'n/a'}\n",encoding="utf-8")
        path=folder/(name+"_"+suffix+".nii.gz")
        io.export(path,normalized)
        meta=json.loads(io.sidecar(path).read_text())
        protected={"RepetitionTime","VolumeTiming","DepyMode","DepyUnits"}
        if protected&set(extra):
            raise ValueError("Timing and signal metadata come from the active recording.")
        meta.update(extra)
        meta.update(TaskName=task,DeconfusionSignalType="PercentSignalChange" if scan.units=="PSC" else "PowerDoppler",
                    DepyProcessingHistory=scan.info.get("history",[]))
        io.sidecar(path).write_text(json.dumps(meta,indent=2),encoding="utf-8")
        if not np.array_equal(io.load(path).image,scan.image):
            raise ValueError("Export read-back failed.")
        stage.rename(dest)
    return dest
