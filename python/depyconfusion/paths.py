"""Recording and output paths shared by Studio and its analysis windows."""
import json
import os
import re
import tempfile
from dataclasses import dataclass
from pathlib import Path

STUDIO_DIRS = ("QC", "Preprocessing", "Visualization", "Registration", "Registration2D", "PSC")
RESULT_DIRS = ("Preprocessing", "P", "PSC", "PSC/P")


def recording_identity(name, path=None, info=None):
    """Recognize the lab's animal_scanN naming from metadata or the source."""
    info=info or {}
    fields={str(k).casefold().replace("_",""):v for k,v in info.items()}
    animal=next((str(fields[key]) for key in ("animalid","animal","subject","subjectid") if fields.get(key)), "")
    scan_id=next((str(fields[key]) for key in ("scanid","scannumber") if fields.get(key)), "")
    parts=[str(name)]
    if path:
        parts.extend(reversed(Path(path).parts))
    for part in parts:
        scan=re.search(r"(?i)(?:^|[_ -])(?:scan|run)[_ -]?0*(\d+)",part)
        pair=re.search(r"(?i)(?:^|[_ -])([a-z]*\d{3,6})[_ -]+(?:scan|run)[_ -]?0*(\d+)",part)
        if pair and not animal:
            animal=pair.group(1)
        if scan and not scan_id:
            scan_id=scan.group(1)
        if not animal:
            subject=re.search(r"(?i)(?:^|[_ -])(?:sub|animal|mouse)[_-]?([a-z0-9]+)(?=[_ .-]|$)",part)
            if subject:
                animal=subject.group(1)
    if not animal and scan_id and path:
        animal=next((part for part in reversed(Path(path).parts[:-1]) if re.fullmatch(r"[a-zA-Z]*\d{3,6}",part)),"")
    scan_id=re.sub(r"(?i)^(?:scan|run)[_ -]*","",scan_id)
    return animal,scan_id


def recording_start(last=None, raw=None):
    root=raw or os.environ.get("DECONFUSION_RAW_ROOT") or preferences().get("raw_root")
    preferred=(Path(root).expanduser()/"MPI_Data",Path(root).expanduser()) if root else ()
    for folder in (*preferred,last,Path.cwd()):
        if folder and Path(folder).is_dir():
            return Path(folder)
    return Path.home()


def existing_location(path, roots=()):
    """Rebase complete project-relative paths and recognize moved scan folders."""
    path=Path(path)
    if path.exists():
        return path
    parts=path.parts
    marker=next((i for i,p in enumerate(parts) if p.casefold() in ("rawdata","analyseddata")),None)
    if marker is None or marker<1:
        return path
    prefix=Path(*parts[:marker])
    roots={prefix,*[Path(r) for r in roots if r]}
    possibilities=set()
    for root in roots:
        if root.name.casefold()!=prefix.name.casefold():
            continue
        base=root/parts[marker]
        tail=parts[marker+1:]
        candidate=base.joinpath(*tail)
        if candidate.exists():
            possibilities.add(candidate)
        for i,part in enumerate(tail):
            match=re.match(r"(.+)_scan\d+(?:_|\.|$)",part,flags=re.I)
            if match and re.search(r"(?:^|_)\d{6,8}(?=_)",match[1]):
                moved=base.joinpath(*tail[:i],match[1],*tail[i:])
                if moved.exists():
                    possibilities.add(moved)
                break
    return possibilities.pop() if len(possibilities)==1 else path


def data_root(path):
    return next((d.parent for d in Path(path).parents if d.name.casefold() in ("rawdata","analyseddata")),None)


def results_in(folder):
    for sub in RESULT_DIRS:
        directory=folder/sub
        if directory.is_dir():
            for p in sorted(directory.iterdir()):
                if p.suffix.lower() in (".mat",".npz") and p.is_file() and p.stat().st_size:
                    yield p


@dataclass(frozen=True)
class Project:
    source: Path
    name: str
    folder: Path

    def prepare(self):
        for sub in STUDIO_DIRS:
            (self.folder/sub).mkdir(parents=True,exist_ok=True)


def project_for(path, saved_folder=None):
    source=Path(path).absolute()
    name=re.sub(r"_+","_",re.sub(r"[^\w-]+","_",re.sub(r"\.nii\.gz$","",source.name,flags=re.I)
                                    if source.name.lower().endswith(".nii.gz") else source.stem)).strip("_") or "item"
    if saved_folder and Path(saved_folder).is_dir():
        return Project(source,name,Path(saved_folder))
    folder=source.parent
    for parent in (folder,*folder.parents):
        if parent.name.casefold()=="analyseddata" or parent.name.casefold().endswith("_deconfusion"):
            relative=folder.relative_to(parent).parts
            for i,part in enumerate(relative):
                if part.casefold() in {s.lower() for s in (*STUDIO_DIRS,"P","Sessions","ROI","GroupAnalysis")}:
                    base=parent.joinpath(*relative[:i])
                    return Project(source,base.name,base)
            return Project(source,folder.name,folder)
    raw=next((p for p in folder.parents if p.name.lower()=="rawdata"),None)
    if folder.name.lower()=="rawdata":
        raw=folder
    root=raw.with_name("AnalysedData") if raw else folder/"AnalysedData"
    expected=root/(folder.relative_to(raw) if raw else Path())/name
    legacy=root/name
    if next(results_in(expected),None):
        return Project(source,name,expected)
    if expected!=legacy and next(results_in(legacy),None):
        return Project(source,name,legacy)
    if folder.name.casefold() in ("fusi","angio") and re.match(r"sub-.+_(pwd|timeseries)\.nii(\.gz)?$",source.name,re.I):
        bids=next((d for d in (folder,*folder.parents) if (d/"dataset_description.json").is_file()),None)
        if bids:
            subjects=[x for x in folder.relative_to(bids).parts if re.fullmatch(r"(sub|ses)-[A-Za-z0-9+]+",x)]
            if subjects:
                expected=bids.with_name(bids.name+"_deConfUSIon").joinpath(*subjects,name)
    return Project(source,name,expected)


def preferences_file():
    return Path(os.environ.get("LOCALAPPDATA") or Path.home()/".config")/"depyConfUSion"/"paths.json"


def preferences():
    try:
        data=json.loads(preferences_file().read_text(encoding="utf-8"))
        return data if isinstance(data,dict) else {}
    except (OSError,ValueError):
        return {}


def remember(**values):
    path=preferences_file()
    temp=None
    try:
        path.parent.mkdir(parents=True,exist_ok=True)
        with tempfile.NamedTemporaryFile(mode="w",dir=path.parent,encoding="utf-8",delete=False) as f:
            temp=Path(f.name)
            json.dump(dict(preferences(),**values),f)
        os.replace(temp,path)
    except OSError:
        pass
    finally:
        if temp:
            temp.unlink(missing_ok=True)
