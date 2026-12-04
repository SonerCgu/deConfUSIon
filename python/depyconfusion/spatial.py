from functools import lru_cache
from .resources import resource
import numpy as np
from scipy import ndimage as ndi
from skimage.registration import phase_cross_correlation
from skimage.filters import threshold_otsu
from skimage.draw import polygon
import SimpleITK as sitk


def brain_mask(scan,percentile=0,fill=True):
    volume=np.nanmean(scan.image,axis=-1)
    mask=np.zeros(volume.shape,bool)
    for z in range(volume.shape[2]):
        plane=volume[:,:,z]
        finite=plane[np.isfinite(plane)]
        if len(finite)==0 or finite.max()==finite.min():
            continue
        level=np.percentile(finite,percentile) if percentile>0 else threshold_otsu(finite)
        region=np.isfinite(plane)&(plane>level)
        if fill:
            region=ndi.binary_fill_holes(region)
        labels,n=ndi.label(region)
        if n:
            mask[:,:,z]=labels==(1+np.bincount(labels.ravel())[1:].argmax())
    if not mask.any():
        raise ValueError("No tissue found at this threshold.")
    return mask


def drawn(shape,points,z,kind,all_slices=False):
    yy,xx=np.ogrid[:shape[0],:shape[1]]
    (x0,y0),(x1,y1)=points[:2]
    if kind=="Polygon":
        reg=np.zeros(shape[:2],bool)
        x,y=np.asarray(points).T
        rr,cc=polygon(y,x,shape[:2])
        reg[rr,cc]=True
    elif kind=="Ellipse":
        reg=((xx-(x0+x1)/2)/max(.5,abs(x1-x0)/2))**2+((yy-(y0+y1)/2)/max(.5,abs(y1-y0)/2))**2<=1
    else:
        reg=(xx>=min(x0,x1))&(xx<=max(x0,x1))&(yy>=min(y0,y1))&(yy<=max(y0,y1))
    out=np.zeros(shape,bool)
    if all_slices:
        out[:]=reg[:,:,None]
    else:
        out[:,:,z]=reg
    if not out.any():
        raise ValueError("ROI has no pixels.")
    return out


def _demons(fixed,moving,iterations):
    f=sitk.GetImageFromArray(fixed.astype("f"))
    m=sitk.GetImageFromArray(moving.astype("f"))
    solver=sitk.DemonsRegistrationFilter()
    solver.SetNumberOfIterations(iterations)
    solver.SetStandardDeviations(1)
    field=solver.Execute(f,m)
    trans=sitk.DisplacementFieldTransform(field)
    return sitk.GetArrayFromImage(sitk.Resample(m,f,trans,sitk.sitkLinear,0))


def motion(scan,method,ref_frames=5,iterations=25,volume=False,reference="mean",progress=None):
    if not 1<=ref_frames<=len(scan.time) or iterations<1:
        raise ValueError("Check reference frame count and iteration count.")
    if volume and scan.slice_time is not None:
        raise ValueError("Align sequential motor planes individually.")
    a=scan.image
    out=np.empty_like(a)
    shifts=[]
    planes=[None] if volume and a.shape[2]>1 else range(a.shape[2])
    frames=a.shape[-1]
    total=len(planes)*frames
    for plane,z in enumerate(planes):
        v=a if z is None else a[:,:,z]
        target=out if z is None else out[:,:,z]
        reducer=np.nanmedian if reference=="median" else np.nanmean
        fixed=np.nan_to_num(reducer(v[...,:ref_frames],axis=-1))
        row=[]
        for k in range(v.shape[-1]):
            current=plane*frames+k
            if progress and current%max(1,total//120)==0:
                progress(.12+.84*current/total,f"{method}: frame {current+1} of {total}")
            moving=np.nan_to_num(v[...,k])
            if not np.ptp(fixed) or not np.ptp(moving):
                target[...,k]=v[...,k]
                row.append([0.]*moving.ndim)
            elif method=="Demons":
                target[...,k]=_demons(fixed,moving,iterations)
            else:
                shift=phase_cross_correlation(fixed,moving,upsample_factor=10,normalization=None)[0]
                target[...,k]=ndi.shift(v[...,k],shift,order=1,mode="nearest")
                row.append(shift.tolist())
        shifts.append(row)
    return scan.derive(out,dict(motion=method,reference_frames=ref_frames,iterations=iterations,volume=volume,shifts=shifts))


@lru_cache(maxsize=1)
def atlas():
    path=resource("assets/allen_atlas.npz")
    with np.load(path,allow_pickle=False) as f:
        return {k:f[k] for k in f.files}


def coronal(shape,first,last,dx=0,dy=0,scale_x=1,scale_y=1,angle=0,flip=False,underlay="Histology"):
    """Map specified atlas coronal sections to native pixel coordinates."""
    a=atlas()
    if not 1<=first<=a["Regions"].shape[0] or not 1<=last<=a["Regions"].shape[0]:
        raise ValueError("Atlas AP indices are 1-based and must be within the atlas.")
    if min(scale_y,scale_x)<=0:
        raise ValueError("Scales must be positive.")
    labels=np.empty(shape,np.int32)
    background=np.empty(shape,"f")
    r=np.deg2rad(angle)
    rot=np.array([[np.cos(r),-np.sin(r)],[np.sin(r),np.cos(r)]])
    native_center=(np.array(shape[:2])-1)/2
    atlas_dim=np.array(a["Regions"].shape[1:])
    mat=np.diag((atlas_dim-1)/np.maximum(1,np.array(shape[:2])-1)/[scale_y,(-1 if flip else 1)*scale_x])@rot
    offset=(atlas_dim-1)/2-mat@(native_center+[dy,dx])
    for z,ap in enumerate(np.rint(np.linspace(first-1,last-1,shape[2])).astype(int)):
        labels[:,:,z]=ndi.affine_transform(a["Regions"][ap],mat,offset,shape[:2],order=0)
        background[:,:,z]=ndi.affine_transform(a[underlay][ap].astype("f"),mat,offset,shape[:2],order=1)
    return labels,background


def landmark_warp(shape,native,reference):
    """Fit native Y,X,Z to atlas AP,DV,LR using corresponding zero-based points."""
    n=np.asarray(native,float)
    r=np.asarray(reference,float)
    if n.shape!=r.shape or n.ndim!=2 or n.shape[1]!=3 or len(n)<4:
        raise ValueError("Use at least four matching native and atlas 3D landmarks.")
    design=np.column_stack([n,np.ones(len(n))])
    if np.linalg.matrix_rank(design)<4:
        raise ValueError("Landmarks must span a 3D volume.")
    beta=np.linalg.lstsq(design,r,rcond=None)[0]
    if np.linalg.matrix_rank(beta[:3])<3:
        raise ValueError("Degenerate atlas landmark geometry.")
    a=atlas()
    labels=ndi.affine_transform(a["Regions"],beta[:3].T,beta[3],shape,order=0)
    anatomy=ndi.affine_transform(a["Histology"].astype("f"),beta[:3].T,beta[3],shape,order=1)
    return labels,anatomy,beta
