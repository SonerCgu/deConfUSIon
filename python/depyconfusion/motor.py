"""Step-motor reconstruction. Keep sequential acquisitions on individual clocks."""
from pathlib import Path
import re
import numpy as np
from .io import load, _mat_fields, _scalar
from .model import Scan


def _finish(blocks, bases, clocks, tr, name, correction, threshold, info):
    if correction not in ("Raw","Additive","Scalar PSC"):
        raise ValueError("Unknown block correction.")
    result, refs, spikes = [], [], []
    for group, base in zip(blocks,bases):
        ref = np.median(np.nanmean(base,axis=(0,1)))
        refs.append(float(ref))
        pieces = []
        for block in group:
            if correction == "Additive":
                block = block - (np.median(np.nanmean(block,axis=(0,1)))-ref)
            elif correction == "Scalar PSC":
                denom = ref if np.isfinite(ref) and abs(ref)>=1e-6 else 1e-6
                block = (block-denom)*(100/denom)
            pieces.append(block)
        plane = np.concatenate(pieces,axis=-1)
        bad = np.zeros(plane.shape[-1],bool)
        if threshold>0:
            trace = np.nanmean(plane,axis=(0,1))
            median = np.array([np.median(trace[max(0,k-3):k+4]) for k in range(len(trace))])
            for signal in [trace-median,np.diff(trace,prepend=trace[0])]:
                centered = signal-np.median(signal)
                scale = 1.4826*np.median(abs(centered)) or np.std(signal,ddof=1)
                bad |= (scale>0) & (abs(centered)>threshold*scale)
            for k in np.flatnonzero(bad):
                neighbors = [i for i in range(max(0,k-2),min(len(trace),k+3)) if not bad[i]]
                if not neighbors:
                    neighbors = [i for i in (k-1,k+1) if 0<=i<len(trace)]
                if neighbors:
                    plane[...,k] = np.median(plane[...,neighbors],axis=-1)
        spikes.append(np.flatnonzero(bad).tolist())
        result.append(plane)
    image = np.stack(result,axis=2)
    info.update(TR=float(tr),correction=correction,baseline_scalar=refs,spike_frames_zero_based=spikes)
    return Scan(image,np.arange(image.shape[-1])*tr,"Step motor",name,
                "PSC" if correction=="Scalar PSC" else "power",info=info,slice_time=clocks)


def continuous(scan,slices,block,baseline=0,trim=0,correction="Raw",threshold=0):
    if scan.image.shape[2]!=1 or scan.units!="power":
        raise ValueError("Select one continuous, single-plane power movie.")
    if min(slices,block)<1 or min(trim,baseline,threshold)<0 or block<=2*trim or (baseline and baseline<=2*trim):
        raise ValueError("Slice count and block length must be positive with frames left after trimming both ends.")
    a = scan.image[:,:,0]
    offset = slices*baseline
    cycles,remainder = divmod(a.shape[-1]-offset,slices*block)
    if cycles<1:
        raise ValueError("No complete motor cycle after the baseline.")
    blocks,bases,clocks = [],[],[]
    for z in range(slices):
        intervals = [slice(offset+(c*slices+z)*block+trim,offset+(c*slices+z+1)*block-trim) for c in range(cycles)]
        group = [a[...,i] for i in intervals]
        blocks.append(group)
        bases.append(a[...,z*baseline+trim:(z+1)*baseline-trim] if baseline else group[0])
        clocks.append(np.concatenate([scan.time[i] for i in intervals]))
    info = dict(scan.info, motor="continuous",slices=slices,block_frames=block,baseline_frames=baseline,
                trim=trim,cycles=cycles,trailing_frames_discarded=remainder)
    return _finish(blocks,bases,clocks,scan.tr,scan.name,correction,threshold,info)


def split(folder,tr=None,baseline=0,trim=0,correction="Raw",threshold=0):
    if min(baseline,trim,threshold)<0:
        raise ValueError("Baseline count, trim and threshold must be nonnegative.")
    files = sorted(Path(folder).glob("*.mat"))
    entries = {}
    for p in files:
        sm = re.search(r"(?:slice|(?:^|[_-])s)[_\- ]*(\d+)",p.stem,re.I)
        tm = re.search(r"(?:time|(?:^|[_-])t)[_\- ]*(\d+)",p.stem,re.I)
        fields = _mat_fields(p) if not sm or not tm else {}
        s = int(sm[1]) if sm else _scalar(fields,"sliceIndex slice motorSlice slice_id")
        k = int(tm[1]) if tm else _scalar(fields,"timeIndex tIndex blockIndex time_id cycleIndex")
        if s is None or k is None:
            raise ValueError("Missing slice/time ID in "+p.name)
        if (s,k) in entries:
            raise ValueError("Duplicate slice/time block: "+p.name)
        entries[s,k]=p
    slices = sorted(set(s for s,_ in entries))
    if not slices or slices!=list(range(1,len(slices)+1)):
        raise ValueError("Expected contiguous slice IDs starting with 1.")
    ids = sorted(k for s,k in entries if s==1)
    if baseline>=len(ids) or set(entries)!={(s,k) for k in ids for s in slices}:
        raise ValueError("Missing motor blocks or no data after baseline exclusion.")
    groups = [[] for _ in slices]
    bases = [[] for _ in slices]
    clocks = [[] for _ in slices]
    elapsed = 0
    origins=[]
    dt = None
    for j,k in enumerate(ids):
        length=None
        for z,s in enumerate(slices):
            scan=load(entries[s,k],tr,allow_plane=True)
            if scan.units!="power":
                raise ValueError("Split reconstruction expects absolute-power input blocks.")
            n=scan.image.shape[-1]
            if scan.image.shape[2]!=1 or n<=2*trim or (length is not None and length!=n):
                raise ValueError("Mismatched or empty motor blocks at "+str(entries[s,k]))
            if dt is not None and not np.isclose(dt,scan.tr):
                raise ValueError("Inconsistent motor block TR.")
            dt,length=scan.tr,n
            idx=slice(trim,n-trim)
            block=scan.image[:,:,0,idx]
            (bases if j<baseline else groups)[z].append(block)
            if j>=baseline:
                origin=scan.info.get("global_frame_start")
                origins.append(origin is not None)
                start=(origin-1)*dt if origin is not None else elapsed*dt
                clocks[z].append(start+scan.time[idx]-scan.time[0])
            elapsed+=n
    base=[np.concatenate(b,axis=-1) if b else g[0] for b,g in zip(bases,groups)]
    info=dict(source=str(Path(folder)),motor="split",clock_source="nominal sequential block schedule",
              block_ids=ids,baseline_blocks=baseline,trim=trim)
    if any(origins):
        if not all(origins):
            raise ValueError("Only some blocks have global frame indices. Resolve their clock before reconstruction.")
        info["clock_source"]="recorded global frame indices"
    return _finish(groups,base,[np.concatenate(c) for c in clocks],dt,Path(folder).name,correction,threshold,info)
