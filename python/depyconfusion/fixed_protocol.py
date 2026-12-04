"""MATLAB AutomaticSCM fixed target/control protocol on a native grid."""
import numpy as np


def protocol_rois(protocol,scan):
    def integers(key,length):
        numbers=np.asarray(protocol.get(key,[]),dtype=float)
        if numbers.size!=length or not np.isfinite(numbers).all() or np.any(numbers!=np.floor(numbers)):
            raise ValueError(f"{key} must contain {length} integer values.")
        return tuple(numbers.flatten().astype(int))
    if integers("referenceSizeYXZ",3)!=scan.image.shape[:3]:
        raise ValueError("The fixed protocol dimensions differ from this recording.")
    ny,nx=integers("roiSizeYX",2)
    if min(ny,nx)<1:
        raise ValueError("Fixed ROI width and height must be positive.")
    marks={}
    for name in ("Target","Control"):
        x,y,z=integers(name.lower()+"XYZ",3)
        left=x-1-(nx-1)//2
        top=y-1-(ny-1)//2
        if not (0<=left and left+nx<=scan.image.shape[1] and 0<=top and top+ny<=scan.image.shape[0]
                and 1<=z<=scan.image.shape[2]):
            raise ValueError(f"The complete {name.lower()} ROI must fit inside the native grid.")
        plane=np.zeros(scan.image.shape[:2],bool)
        plane[top:top+ny,left:left+nx]=True
        marks[z-1,name]=plane
    (a,am),(b,bm)=marks.items()
    if a[0]==b[0] and np.any(am&bm):
        raise ValueError("Protocol target and control ROIs overlap.")
    return marks


def protocol_curves(protocol,scan,relative,external_base=None):
    marks=protocol_rois(protocol,scan)
    external=protocol.get("baselineMode")=="external"
    baseline=np.asarray(protocol.get("baselineSec",[]),float)
    response=np.asarray(protocol.get("signalSec",[]),float)
    if external and external_base is None:
        raise ValueError("Choose and apply the protocol's external baseline source first.")
    if not external and (baseline.size!=2 or response.size!=2 or baseline.flat[-1]>=response.flat[0]):
        raise ValueError("The protocol baseline must precede the signal window.")
    def interval(t,bounds):
        if bounds.size!=2 or not np.isfinite(bounds).all():
            raise ValueError("The protocol windows must contain two finite times.")
        start,end=bounds.flatten()
        if start<t[0]-1e-8 or end>t[-1]+1e-8 or end<=start:
            raise ValueError("The completed protocol windows must lie within the acquisition clock.")
        sel=(t>=start-1e-8)&(t<=end+1e-8)
        if sel.sum()<2:
            raise ValueError("Each fixed protocol window needs at least two acquired samples.")
        return sel
    curves={}
    for (z,name),plane in marks.items():
        t=scan.clock(z)
        signal=interval(t,response)
        values=scan.image[:,:,z,:][plane]
        if external:
            base=external_base[:,:,z][plane]
        else:
            samples=values[:,interval(t,baseline)]
            valid=np.isfinite(samples)
            counts=valid.sum(-1)
            if np.any(counts<np.ceil(.8*samples.shape[1])):
                raise ValueError(f"{name} has invalid baseline coverage.")
            base=np.sum(samples,where=valid,axis=-1,dtype=float)/counts
        pct=relative(values,base[:,None],scan.units)
        if np.any(~np.isfinite(base)) or np.any(base<=0 if scan.units=="power" else 100+base<=np.sqrt(np.finfo("f").eps)):
            raise ValueError(f"{name} has invalid baseline voxels.")
        curve=np.mean(pct,axis=0,dtype=float)
        if np.isfinite(curve[signal]).sum()<np.ceil(.8*signal.sum()):
            raise ValueError(f"{name} has less than 80% signal-window coverage.")
        curves[z,name]=t,curve
    return marks,curves
