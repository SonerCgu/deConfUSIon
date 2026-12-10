"""Image interchange, metadata discovery, and atomic native session files."""
import json
import os
import re
from pathlib import Path
import tempfile
import zipfile
from functools import lru_cache
import h5py
import nibabel as nib
import numpy as np
from scipy import io as sio
from .model import Scan


def _report(progress, fraction, stage):
    if progress is not None:
        progress(fraction,stage)


class _ProgressReader:
    """Track forward progress even when a reader seeks backwards to inspect a tag."""
    def __init__(self, stream, size, progress, stage):
        self.stream,self.size,self.progress=stream,size,progress
        self.stage=stage
        self.reported=-1

    def read(self, size=-1):
        data=self.stream.read(size)
        percent=int(100*self.stream.tell()/max(1,self.size))
        if percent>self.reported:
            self.reported=percent
            _report(self.progress,.04+.72*min(percent,100)/100,self.stage)
        return data

    def __getattr__(self,name):
        return getattr(self.stream,name)


def _mat_fields(path,progress=None):
    if not h5py.is_hdf5(path):
        with open(path,"rb") as stream:
            reader=_ProgressReader(stream,Path(path).stat().st_size,progress,"Reading MATLAB variables") if progress else stream
            data=sio.loadmat(reader,struct_as_record=False)
        def walk(v, prefix):
            if isinstance(v, np.ndarray) and v.dtype == object and v.size == 1:
                yield from walk(v.flat[0], prefix)
            elif hasattr(v, "_fieldnames"):
                for key in v._fieldnames:
                    yield from walk(getattr(v, key), prefix+"."+key)
            else:
                yield prefix, v
        return dict(pair for k,v in data.items() if not k.startswith("__") for pair in walk(v,k))
    fields = {}
    with h5py.File(path) as f:
        def read(node, key, depth):
            if depth > 12:
                return
            if isinstance(node, h5py.Group):
                for name, child in node.items():
                    if not name.startswith("#"):
                        read(child, (key+"."+name).strip("."), depth+1)
            elif h5py.check_dtype(ref=node.dtype):
                if node.size == 1:
                    ref = node[()].flat[0]
                    if ref:
                        read(f[ref],key,depth+1)
            elif node.attrs.get("MATLAB_class") == b"char":
                fields[key] = "".join(chr(c) for c in node[()].ravel() if c)
            elif node.dtype.kind in "fiub":
                # Defer large arrays until the movie variable has been selected.
                fields[key] = (node.name, node.shape[::-1]) if node.ndim >= 3 else node[()].T
        read(f,"",0)
    return fields


def saved_label(path):
    """Read display metadata only. MATLAB can shorten the physical file name."""
    try:
        stat=path.stat()
        return _saved_label(path,stat.st_size,stat.st_mtime_ns)
    except (OSError,ValueError,TypeError,KeyError,IndexError,sio.matlab.MatReadError):
        return path.stem


@lru_cache(maxsize=1024)
def _saved_label(path,size,mtime):
    keys=("displayNameShort","HUMOR_fullDisplayName","displayNameFull","preprocDisplayName")
    if path.suffix.casefold()==".npz":
        with np.load(path,allow_pickle=False) as archive:
            return str(archive["dataset_label"].item()) if "dataset_label" in archive else path.stem
    if path.suffix.casefold()!=".mat":
        return path.stem
    if h5py.is_hdf5(path):
        with h5py.File(path) as f:
            for scope in ("","newData/","data/"):
                for key in keys:
                    node=f.get(scope+key)
                    if not isinstance(node,h5py.Dataset):
                        continue
                    if node.size==1 and h5py.check_dtype(ref=node.dtype):
                        ref=node[()].flat[0]
                        node=f[ref] if ref else None
                    if isinstance(node,h5py.Dataset) and node.size<=4096 and node.attrs.get("MATLAB_class")==b"char":
                        value="".join(chr(int(c)) for c in node[()].ravel() if c).strip()
                        if value:
                            return value
    else:
        metadata=sio.loadmat(path,variable_names=keys,squeeze_me=True)
        for key in keys:
            val=metadata.get(key)
            if isinstance(val,str) and val.strip():
                return val.strip()
    return path.stem


def _field(fields, keys, default=None):
    for k in keys.split():
        for name,value in fields.items():
            if name.lower().split(".")[-1] == k.lower():
                return value
    return default


def _shape(v):
    return v[1] if isinstance(v,tuple) else np.shape(v)


def _matching(fields,keys):
    for key in keys.lower().split():
        for name,value in fields.items():
            if name.split(".")[-1].lower()==key:
                yield name,value


def _value(path, v, progress=None):
    if isinstance(v,tuple):
        with h5py.File(path) as f:
            ds=f[v[0]]
            if not progress:
                return ds[()].T
            out=np.empty(ds.shape,dtype=ds.dtype)
            step=max(1,(16*1024**2)//max(1,out[0].nbytes))
            for start in range(0,len(ds),step):
                end=min(start+step,len(ds))
                ds.read_direct(out,np.s_[start:end],np.s_[start:end])
                _report(progress,.04+.72*end/len(ds),"Reading "+ds.name)
            return out.T
    return np.asarray(v)


def mat_image(path, variable=None,allow_plane=False,progress=None):
    fields = _mat_fields(path,progress)
    preference = "newdata.i data.i i iqr img image psc volume doppler data".split()
    def score(key):
        n = key.lower()
        rank = next((i for i,k in enumerate(preference) if k in (n,n.split(".")[-1])), len(preference))
        return rank, -int(np.prod(_shape(fields[key])))
    dims=(2,3,4) if allow_plane else (3,4)
    movies = sorted([k for k,v in fields.items() if len(_shape(v)) in dims and (len(_shape(v))!=2 or min(_shape(v))>1) and
                     (isinstance(v,tuple) or np.asarray(v).dtype.kind in "fiu")], key=score)
    if variable:
        if variable not in fields:
            raise ValueError("Movie variable missing: "+variable)
        key = variable
    elif movies:
        key = movies[0]
    else:
        raise ValueError("No real reconstructed time series found in the MAT file.")
    a = _value(path,fields[key],progress)
    if allow_plane and a.ndim==2:
        a=a[:,:,None]
    size = fields.get("md.size",fields.get("md.imageSize"))
    if size is not None and np.size(size)>=3:
        dv,ap,lr = map(int,np.ravel(size)[:3])
        if a.ndim == 3 and a.shape[:2] == (dv,ap*lr):
            a = a.reshape(dv,lr,ap,-1,order="F")
        elif a.ndim == 4 and a.shape[:3] == (dv,ap,lr):
            a = a.swapaxes(1,2)
    return a, fields, key


def _scalar(fields, keys):
    val = _field(fields,keys)
    if val is not None and not isinstance(val,tuple) and np.size(val)==1:
        try:
            n = float(np.ravel(val)[0])
            return n if np.isfinite(n) and n>0 else None
        except (ValueError,TypeError):
            return None


def sidecar(path):
    return path.with_name(path.name.removesuffix(".gz").removesuffix(".nii")+".json")


def scanner_log(path):
    """Read the paired Scan information TXT produced by the lab scanner."""
    companion=path.with_suffix(".txt")
    if not companion.is_file():
        return {}
    with companion.open(encoding="utf-8-sig",errors="replace") as f:
        lines=f.read(65536).splitlines()
    if not lines or lines[0].strip().casefold()!="scan information":
        return {}
    sections={"":{}}
    section=""
    for line in lines[1:]:
        line=line.strip()
        if line.startswith("[") and line.endswith("]"):
            section=line[1:-1].casefold()
            sections.setdefault(section,{})
        elif ":" in line:
            key,value=line.split(":",1)
            sections[section][key.strip().casefold()]=value.strip()
    recorded=sections[""].get("mat file")
    if recorded and re.split(r"[\\/]",recorded)[-1].casefold()!=path.name.casefold():
        return {}
    acquisition=sections.get("acquisition",{})
    motor=sections.get("step motor",{})
    if not acquisition and not motor:
        return {}
    return {"file":companion.name,"acquisition":acquisition,"step_motor":motor}


def load(path, fallback_tr=None, variable=None, mode=None,allow_plane=False,progress=None,probe_default=False):
    path = Path(path)
    info = {"source":str(path.resolve())}
    units, affine, clock, tr, slice_clock = "power", np.eye(4), None, None, None
    clock_source=None
    acquisition_source="Manual recording interpretation" if mode else "Image dimensions"
    _report(progress,.01,"Inspecting "+path.name)
    if path.suffix.lower() == ".npz":
        _report(progress,None,"Reading saved movie and acquisition clock")
        with np.load(path,allow_pickle=False) as f:
            meta = json.loads(str(f["metadata"]))
            if progress:
                with zipfile.ZipFile(path) as archive,archive.open("image.npy") as member:
                    image=np.lib.format.read_array(_ProgressReader(member,archive.getinfo("image.npy").file_size,progress,
                                                                   "Reading saved dataset"),allow_pickle=False)
                _report(progress,.79,"Restoring the saved acquisition clock")
            else:
                image=f["image"]
            return Scan(image,f["time"],meta["mode"],meta["name"],meta["units"],f["affine"],
                        meta["info"], f["slice_time"] if "slice_time" in f else None,
                        f["power_underlay"] if "power_underlay" in f else None)
    if path.suffix.lower() == ".mat":
        a, fields, key = mat_image(path,variable,allow_plane,progress)
        _report(progress,.79,"Checking acquisition metadata")
        info["variable"] = key
        log=scanner_log(path)
        if log:
            info["scanner_log"]=log
        for keys,convert in [
                ("TR dt deltaT TR_sec TRs tr_s repetitionTime repetition_time temporalResolution framePeriod frameDuration volumePeriod samplingInterval acquisitionPeriod",float),
                ("TRms TR_ms repetitionTimeMs framePeriodMs frameDurationMs volumePeriodMs samplingIntervalMs",lambda x:x/1000),
                ("Fs samplingRate sampleRate sampling_rate frameRate frameRateHz fps volumeRate",lambda x:1/x)]:
            for field,value in _matching(fields,keys):
                valid=_scalar({field:value},field.split(".")[-1])
                if valid:
                    tr,clock_source=convert(valid),field
                    break
            if tr is not None:
                break
        if log:
            acq=log["acquisition"]
            for name,mult in (("tr (s)",1),("tr (ms)",.001),("frame rate (hz)",None)):
                try:
                    value=float(acq[name])
                except (KeyError,ValueError):
                    continue
                if np.isfinite(value) and value>0:
                    nominal=1/value if mult is None else value*mult
                    info["scanner_tr"]=nominal
                    if tr is None:
                        tr,clock_source=nominal,log["file"]+" · "+name
                    break
        if tr is not None:
            info.update(nominal_tr=tr,nominal_tr_source=clock_source)
        for field,v in _matching(fields,"tsec timeSeconds sourceTimeSeconds timestamps time t"):
            if isinstance(v,tuple) or np.asarray(v).dtype.kind not in "iuf" or np.size(v)!=a.shape[-1] or np.size(v)<2:
                continue
            candidate=np.ravel(v).astype(float)
            if not np.isfinite(candidate).all() or np.any(np.diff(candidate)<=0):
                continue
            scale = _scalar(fields,"timestampScaleToSeconds") or 1
            label = str(np.squeeze(_field(fields,"timeUnits timestampUnits timeUnit timestampUnit",""))).lower()
            scales={"ms":.001,"millisecond":.001,"milliseconds":.001,"us":1e-6,"microsecond":1e-6,
                    "microseconds":1e-6,"min":60.,"minute":60.,"minutes":60.}
            if label and label not in scales and label not in ("s","sec","second","seconds"):
                raise ValueError("Unknown timestamp unit: "+label)
            scale = scales.get(label,scale)
            clock = candidate if field.split(".")[-1].lower() in ("tsec","timeseconds","sourcetimeseconds") else (candidate-candidate[0])*scale
            clock_source=field+" (acquired timestamps)"
            break
        units = "PSC" if "psc" in key.lower() or _scalar(fields,"inputIsPSC") else "power"
        indicators={"stepmotor","motorinfo","motor","motormeta","motorreconstruction","framesperplane","nplanes","numplanes","zaber"}
        motor_meta=any(indicators.intersection(k.lower().split(".")) for k in fields)
        state=log.get("step_motor",{}).get("enabled","").casefold()
        if mode is None and state in ("on","true","yes","1"):
            mode,acquisition_source="Step motor",log["file"]+" · Step Motor enabled"
        elif mode is None and (_scalar(fields,"isStepMotor") or (motor_meta and state not in ("off","false","no","0"))):
            mode,acquisition_source="Step motor","MAT motor metadata"
        for name,value in _matching(fields,"probeTypeUserConfirmed probeTypeAutoDetected probeType probeName probeModel acquisitionType Direction voxelSize voxelSizeUm voxelSizeUnit voxelSizeUnits spatialUnits SpaceUnits imageDim imageSize imageType origen origin"):
            if isinstance(value,tuple):
                continue
            data=np.asarray(value)
            if data.size<=12 and data.dtype.kind in "USfiu":
                info.setdefault("acquisition_metadata",{})[name]=data.squeeze().tolist()
                label=str(data.squeeze()).lower()
                if mode is None and data.dtype.kind in "US":
                    if any(s in label for s in ("step motor","stepmotor","step-motor","zaber")):
                        mode,acquisition_source="Step motor",name
                    elif any(s in label for s in ("matrix","3d","3-d","volumetric")):
                        mode,acquisition_source="3D probe",name
        origin=_scalar(fields,"globalFrameStart globalStartFrame firstGlobalFrame")
        if origin is not None:
            info["global_frame_start"]=int(origin)
        slice_clock = _field(fields,"slice_time")
        affine = _field(fields,"depyAffine",affine)
    elif path.suffix.lower() == ".scan":
        from .iconeus import read_scan
        a, clock, slice_clock, spacing, poses, affine = read_scan(path, progress)
        info["spatial_unit"] = "mm"
        mode = mode or ("Single slice" if a.shape[2] == 1 else "3D probe")
        info["acquisition_metadata"] = {"voxelSizeUm": list(spacing)}
        info["iconeus_probe_to_lab_voxel_matrices_m"] = poses
        info["source_volume_onsets_sec"] = clock.tolist()
        slice_clock = slice_clock - clock[0]
        clock = clock - clock[0]
        clock_source = "Iconeus acquisition timestamps"
        acquisition_source = "Iconeus reconstructed scan"
    elif path.name.lower().endswith((".nii",".nii.gz")):
        _report(progress,.03,"Inspecting NIfTI header")
        img = nib.load(str(path),keep_file_open=True)
        if (len(img.shape)==3 and mode!="Single slice") or (len(img.shape)==4 and img.shape[-1]<2):
            raise AmbiguousNifti("Select the original time series. This NIfTI has no separate time dimension with multiple frames.")
        if len(img.shape)==4:
            data=np.empty(img.shape,dtype=np.float32,order="F")
            count=img.shape[-1]
            stride=max(1,(8*1024**2)//max(1,data[...,0].nbytes))
            for start in range(0,count,stride):
                end=min(start+stride,count)
                data[...,start:end]=np.asanyarray(img.dataobj[...,start:end],dtype=np.float32)
                _report(progress,.04+.72*end/count,"Reading NIfTI volumes")
        else:
            data=img.get_fdata(dtype=np.float32)
        a = data.swapaxes(0,1)
        affine = img.affine
        info["geometry"] = "NIfTI"
        info["source_affine"]=affine.tolist()
        for field in ("qform","sform"):
            transform,code=getattr(img,"get_"+field)(coded=True)
            info[field]=None if transform is None else transform.tolist()
            info[field+"_code"]=int(code)
        spatial, unit = img.header.get_xyzt_units()
        info["spatial_unit"] = spatial
        info["native_spacing_xyz"] = list(map(float,img.header.get_zooms()[:3]))
        if a.ndim == 4 and unit in ("sec","msec","usec"):
            tr = img.header.get_zooms()[3]*{"sec":1,"msec":.001,"usec":1e-6}[unit]
            clock_source="NIfTI pixdim[4] ("+unit+")"
        from .bids import inherited
        suffix=path.name.split("_")[-1].split(".")[0]
        chain=inherited(path,suffix,".json") if suffix in ("pwd","timeseries") else []
        info["bids_clock_locked"]=bool(suffix in ("pwd","timeseries") and path.parent.name in ("fusi","angio") and
                                       any((p/"dataset_description.json").is_file() for p in path.parents))
        if not chain and sidecar(path).exists():
            chain=[sidecar(path)]
        if chain:
            meta={}
            for f in chain:
                meta.update(json.loads(f.read_text(encoding="utf-8-sig")))
            if "VolumeTiming" in meta and "RepetitionTime" in meta:
                raise ValueError("Both VolumeTiming and RepetitionTime appear in the sidecars.")
            if tr and "RepetitionTime" in meta and not np.isclose(tr,meta["RepetitionTime"],rtol=1e-5):
                raise ValueError("NIfTI header TR and sidecar RepetitionTime disagree.")
            tr = meta.get("RepetitionTime",tr)
            clock_source=next((k+" (JSON sidecar)" for k in ("VolumeTiming","FrameTimesStart","RepetitionTime") if k in meta),clock_source)
            clock = meta.get("VolumeTiming",meta.get("FrameTimesStart"))
            slice_clock = meta.get("DepySliceTiming")
            if info["bids_clock_locked"] and "VolumeTiming" in meta and clock is not None and slice_clock is None:
                info["source_volume_onsets_sec"] = clock
                clock = np.asarray(clock, dtype=float) - clock[0]
            mode = mode or meta.get("DepyMode")
            if meta.get("DepyMode"):
                acquisition_source="DepyMode (JSON sidecar)"
            elif mode is None and meta.get("ProbeType"):
                probe=str(meta["ProbeType"]).lower()
                if any(term in probe for term in ("matrix","3d","volume")):
                    mode,acquisition_source="3D probe","ProbeType (JSON sidecar)"
                elif any(term in probe for term in ("motor","zaber")):
                    mode,acquisition_source="Step motor","ProbeType (JSON sidecar)"
            units = meta.get("DepyUnits","PSC" if meta.get("DeconfusionSignalType")=="PercentSignalChange" else "power")
            info["sidecar"] = meta
            info["derived"] = bool(meta.get("DepyProcessingHistory") or "derivatives" in path.parts or units=="PSC")
            events=inherited(path,"events",".tsv")
            if events:
                info["events_tsv"]=events[-1].read_text(encoding="utf-8-sig")
    elif path.suffix.lower()==".npy":
        a = np.load(path,allow_pickle=False,mmap_mode="r")
    else:
        raise ValueError("Choose MAT, NIfTI, Iconeus .scan, NPY or a deConfUSIon Python session (.npz).")
    if a.ndim not in (3,4):
        raise ValueError("The selected array must have three or four dimensions.")
    mode=mode or ("Single slice" if a.ndim==3 or a.shape[2]==1 else "3D probe")
    if mode=="Step motor" and a.ndim==3 and not allow_plane:
        info["motor_layout"]="continuous single plane"
    if clock is None:
        if info.get("bids_clock_locked") and tr is None:
            raise ValueError("This BIDS recording has no acquisition clock. Check VolumeTiming, RepetitionTime and the NIfTI header time units.")
        if tr is None and fallback_tr is None and probe_default:
            fallback_tr=.480 if mode=="3D probe" else .320
            clock_source="Probe default (confirm)"
        if tr is None and fallback_tr is None:
            raise MissingTiming("Enter the acquired frame interval (TR) in seconds.")
        tr = float(tr if tr is not None else fallback_tr)
        if not np.isfinite(tr) or tr <= 0:
            raise ValueError("TR must be a positive number.")
        clock = np.arange(a.shape[-1])*tr
    info["TR"] = float(np.median(np.diff(clock))) if len(clock)>1 else float(tr or fallback_tr or 1)
    if len(clock)>1:
        info["sample_span_seconds"]=float(clock[-1]-clock[0])
    info.update(timing_source=clock_source or "User-supplied TR",acquisition_source=acquisition_source,
                acquired_clock=bool(slice_clock is not None or "timestamps" in (clock_source or "") or
                                    "JSON sidecar" in (clock_source or "") or (info.get("bids_clock_locked") and clock_source)))
    _report(progress,.84,"Preparing native voxel grid")
    return Scan(a,clock,mode,
                path.name,units,affine,info,slice_clock)


class MissingTiming(ValueError):
    pass


class AmbiguousNifti(ValueError):
    pass


def preview(scan,progress):
    """Reduce bounded time blocks so previewing a long motor scan needs one full movie in memory."""
    data=scan.image
    counts=np.zeros(data.shape[:3],dtype=np.int64)
    sums=np.zeros(data.shape[:3],dtype=np.float64)
    traces=np.full(data.shape[2:],np.nan,dtype=np.float32)
    stride=max(1,(32*1024**2)//max(1,int(np.prod(counts.shape))*data.itemsize))
    for start in range(0,data.shape[-1],stride):
        end=min(start+stride,data.shape[-1])
        block=data[...,start:end]
        valid=np.isfinite(block)
        sums+=np.sum(block,axis=-1,dtype=np.float64,where=valid)
        counts+=valid.sum(axis=-1)
        n=valid.sum(axis=(0,1))
        total=np.sum(block,axis=(0,1),dtype=np.float64,where=valid)
        np.divide(total,n,where=n>0,out=traces[:,start:end])
        progress(.85+.12*end/data.shape[-1],"Building Doppler preview and time courses")
    mean=np.full(counts.shape,np.nan,dtype=np.float32)
    np.divide(sums,counts,where=counts>0,out=mean)
    return mean,traces


def save(path, scan, extras=None, *, progress=None):
    path = Path(path)
    meta = dict(name=scan.name,mode=scan.mode,units=scan.units,info=scan.info)
    arrays = dict(image=scan.image,time=scan.time,affine=scan.affine,metadata=json.dumps(meta))
    if scan.slice_time is not None:
        arrays["slice_time"] = scan.slice_time
    if scan.power_underlay is not None:
        arrays["power_underlay"]=scan.power_underlay
    arrays.update(extras or {})
    path.parent.mkdir(parents=True,exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent,delete=False,suffix=".npz") as tmp:
        name = tmp.name
    try:
        from zipfile import ZipFile
        if progress:
            progress(None,"Writing the processed recording")
        np.savez(name,**arrays)
        if progress:
            progress(None,"Verifying the saved recording")
        with ZipFile(name) as archive:
            damaged=archive.testzip()
            if damaged or set(archive.namelist())!={key+".npy" for key in arrays}:
                raise OSError(f"Failed verification of {path.name}: {damaged or 'archive entries differ'}")
        os.replace(name,path)
    finally:
        Path(name).unlink(missing_ok=True)


def export(path, scan):
    path = Path(path)
    if path.suffix==".npz":
        return save(path,scan)
    if path.suffix==".mat":
        values = dict(I=scan.image if scan.image.shape[2]>1 else scan.image[:,:,0,:],
                      TR=scan.tr,tsec=scan.time,inputIsPSC=scan.units=="PSC",
                      isStepMotor=scan.mode=="Step motor",depyAffine=scan.affine)
        if scan.slice_time is not None:
            values["slice_time"]=scan.slice_time
        sio.savemat(path,values)
    elif path.name.endswith((".nii",".nii.gz")):
        img = nib.Nifti1Image(scan.image.swapaxes(0,1),scan.affine)
        if "source_affine" in scan.info and np.allclose(scan.affine,scan.info["source_affine"]):
            for field in ("qform","sform"):
                getattr(img,"set_"+field)(scan.info[field],code=scan.info[field+"_code"])
        img.header.set_xyzt_units(scan.info.get("spatial_unit","unknown"),"sec")
        img.header.set_zooms((*img.header.get_zooms()[:3],scan.tr))
        nib.save(img,str(path))
        meta=dict(scan.info.get("sidecar",{}))
        meta.update(DepyUnits=scan.units,DepyMode=scan.mode)
        for k in ("RepetitionTime","VolumeTiming","FrameTimesStart","DepySliceTiming"):
            meta.pop(k,None)
        if scan.uniform() and scan.time[0]==0:
            meta["RepetitionTime"]=scan.tr
        else:
            meta["VolumeTiming"]=scan.time.tolist()
        if scan.slice_time is not None:
            meta["DepySliceTiming"]=scan.slice_time.tolist()
        sidecar(path).write_text(json.dumps(meta,indent=2),encoding="utf-8")
    else:
        raise ValueError("Choose a .mat, .npz, .nii or .nii.gz filename.")
