"""Named Studio workflow sequences derived from standardizedAnalysis.m."""
import numpy as np
from . import processing as pp,spatial,analysis

NAMES=("A · Standard fast","B · Standard slow","C · 2D awake","D · 2D anesthetized","E · 3D awake",
       "F · 3D anesthetized","G · Motor anesthetized","H · Awake fast injections",
       "I · Low-pass / reject / Imreg50","J · Reject / PC1–5 / Imreg50 / SCM")

STEPS={
    "A":["QC","Time course","SCM"],
    "B":["QC","Block demons","Time course","Video","Mask","Atlas","SCM","Segmentation","FC"],
    "C":["QC","Block demons","Time course","SCM","Mask"],
    "D":["QC","Time course","SCM","Mask","Atlas","Segmentation","FC"],
    "E":["PCA","Block demons","Mask","Time course","SCM"],
    "F":["QC","Time course","SCM","Mask","Atlas","Segmentation","FC"],
    "G":["Motor","QC","Block demons","Time course","SCM","Mask","Atlas","Segmentation","FC"],
    "H":["Reject","PCA","Block demons","SCM"],
    "I":["Low-pass","Reject","Block demons"],
    "J":["Reject","PCA","Block demons","SCM"],
}


def block_demons(scan,n,iterations=25,reducer="median",volume=None,progress=None):
    a=scan.image
    if n<1 or n>len(scan.time):
        raise ValueError("Block size must fit the recording.")
    end=len(scan.time)//n*n
    if progress:
        progress(.05,f"Averaging blocks of {n} frames")
    blocks=a[...,:end].reshape(*a.shape[:3],-1,n)
    clock=scan.time[:end].reshape(-1,n).mean(-1)
    ct=None if scan.slice_time is None else scan.slice_time[:,:end].reshape(a.shape[2],-1,n).mean(-1)
    reduce=np.nanmedian if reducer=="median" else np.nanmean
    reduced=scan.derive(reduce(blocks,-1),{f"block_{reducer}_frames":n,"trailing_frames":len(scan.time)-end},time=clock,slice_time=ct)
    reduced.info["TR"]=scan.tr*n
    if volume is None:
        volume=scan.mode=="3D probe"
    return spatial.motion(reduced,"Demons",min(10,len(clock)),iterations,volume,reference="median",progress=progress)
