"""Slice-wise mask proposals on the native image grid."""
import numpy as np
from scipy import ndimage as ndi
from skimage.filters import threshold_otsu
from skimage.morphology import convex_hull_image

SHAPES = ("Brain outline", "Smoothed contour", "Convex hull")
ALL_SHAPES = (*SHAPES,"Anatomical","Rectangle","Ellipse")


def doppler_seed(plane,sensitivity=.4):
    """Clean an anatomical seed from an unmodified underlay image."""
    if not np.isfinite(sensitivity) or not .05<=sensitivity<=2.5:
        raise ValueError("Use anatomy sensitivity between 0.05 and 2.5.")
    finite = np.isfinite(plane)
    values = plane[finite]
    if not values.size or values.min() == values.max():
        return np.zeros(plane.shape, bool)
    lo, hi = np.percentile(values, [2, 99.5])
    if hi <= lo:
        lo, hi = values.min(), values.max()
    normalized = np.clip(np.where(finite, plane, lo)-lo, 0, hi-lo)/(hi-lo)
    binary = finite & (normalized > sensitivity * threshold_otsu(normalized[finite]))
    # Patch small gaps while keeping the main tissue connected.
    disk = np.fromfunction(lambda y, x: (y-2)**2+(x-2)**2 <= 4, (5, 5))
    padded = np.pad(binary, 2, mode="edge")
    closed = ndi.binary_closing(padded, structure=disk)[2:-2, 2:-2]
    labels, count = ndi.label(closed, structure=np.ones((3, 3)))
    if count:
        closed = labels == (1 + np.bincount(labels.ravel())[1:].argmax())
    return ndi.binary_fill_holes(closed) & finite


def fit_outline(seed, shape, margin=0, smoothing=0., restriction=None):
    """Fit a contour and apply a signed Euclidean margin in XY pixels."""
    if shape not in ALL_SHAPES:
        raise ValueError("Choose a supported automatic mask shape.")
    if not np.isfinite([margin, smoothing]).all() or abs(margin)>20 or not 0<=smoothing<=10:
        raise ValueError("Use a margin between -20 and 20 pixels and smoothing between 0 and 10 pixels.")
    mask = np.asarray(seed, dtype=bool)
    if not mask.any():
        return mask.copy()
    if shape == "Smoothed contour":
        mask = ndi.binary_fill_holes(mask)
    elif shape == "Convex hull":
        mask = convex_hull_image(mask)
    elif shape in ("Rectangle","Ellipse"):
        rows,cols=np.where(mask)
        y,x=np.ogrid[:mask.shape[0],:mask.shape[1]]
        bounds=(rows.min(),rows.max(),cols.min(),cols.max())
        a,b,c,d=bounds
        if shape=="Rectangle":
            mask=(y>=a)&(y<=b)&(x>=c)&(x<=d)
        else:
            mask=((y-(a+b)/2)/((b-a+1)/2))**2+((x-(c+d)/2)/((d-c+1)/2))**2<=1
    if smoothing:
        mask = ndi.gaussian_filter(mask.astype(float), smoothing, mode="constant", truncate=2.) >= .5
    if mask.any() and margin>0:
        mask = ndi.distance_transform_edt(~mask) <= margin
    elif mask.any() and margin<0:
        padded = np.pad(mask, 1)
        mask = ndi.distance_transform_edt(padded)[1:-1, 1:-1] > -margin
    if restriction is not None:
        mask = mask & restriction
    return mask


def doppler_envelope(volume,sensitivity=.4,spacing=None,restriction=None):
    """Match the MATLAB 3D Doppler proposal before fitting geometric bounds."""
    valid=np.isfinite(volume)
    raw=np.where(valid,volume,0).astype(float)
    shape=raw.shape
    empty=np.zeros(shape,bool)
    valid_slices=np.zeros(shape[2],bool)
    if not valid.any():
        return empty,valid_slices
    lo,hi=np.percentile(raw[valid],[2,99.5],method="hazen")
    span=hi-lo
    if span<=np.spacing(max(1,abs(lo),abs(hi))):
        return empty,valid_slices
    for z in range(shape[2]):
        plane=raw[:,:,z]
        med=np.median(plane,axis=1)
        trend=np.array([np.median(med[max(0,y-5):y+6]) for y in range(len(med))])
        rows=(med-trend>.15*span)&(med>lo+.5*span)
        ends=np.flatnonzero(np.diff(np.r_[False,rows,False]))
        for first,last in ends.reshape(-1,2):
            if last-first<=3:
                for y in range(first,last):
                    hot=plane[y]>trend[y]+.5*(med[y]-trend[y])
                    if hot.sum()>.7*shape[1]:
                        valid[y,hot,z]=False
    if not valid.any():
        return empty,valid_slices
    lo,hi=np.percentile(raw[valid],[2,99.5],method="hazen")
    span=hi-lo
    if span<=np.spacing(max(1,abs(lo),abs(hi))):
        return empty,valid_slices
    for z in range(shape[2]):
        values=raw[:,:,z][valid[:,:,z]]
        if values.size:
            a,b=np.percentile(values,[5,98],method="hazen")
            valid_slices[z]=b-a>.02*span and b>lo+.05*span
    support=valid&valid_slices
    if not support.any():
        return empty,valid_slices
    intensity=np.where(valid,np.clip((raw-lo)/span,0,1),0)
    envelope=np.log1p(9*intensity)/np.log(10)
    source_contrast=np.ptp(np.percentile(envelope[support],[5,95],method="hazen"))
    physical=spacing is not None and np.isfinite(spacing).all() and np.all(np.asarray(spacing)>0)
    sigmas=np.clip(180/np.asarray(spacing),.5,3) if physical else (1.5,1.5,.75)
    for axis,sigma in enumerate(sigmas):
        if shape[axis]>1:
            envelope=ndi.gaussian_filter1d(envelope,sigma,axis=axis,mode="nearest",radius=int(np.ceil(3*sigma)))
    for z in np.flatnonzero(valid_slices):
        values=envelope[:,:,z][valid[:,:,z]]
        valid_slices[z]=np.ptp(np.percentile(values,[5,95],method="hazen"))>=.05
    support=valid&valid_slices
    if not support.any():
        return empty,valid_slices
    values=envelope[support]
    contrast=np.ptp(np.percentile(values,[5,95],method="hazen"))
    if contrast<.05 or contrast/max(np.finfo(float).eps,source_contrast)<.2:
        return empty,valid_slices
    # graythresh uses a 256-level histogram in [0,1].
    histogram=np.bincount(np.floor(values*255+.5).astype(int),minlength=256)
    level=threshold_otsu(hist=(histogram,np.arange(256)/255))
    edge=np.zeros(shape[:2],bool)
    edge[[0,-1],:]=True
    edge[:,[0,-1]]=True
    values=envelope[support&edge[:,:,None]]
    center=np.median(values) if values.size else 0
    noise=center+2*np.median(abs(values-center)) if values.size else 0
    weak=max(.02,level*min(2.5,sensitivity),min(noise,.9*level))
    strong=max(weak,level*max(.85,min(1.3,sensitivity)))
    candidate=(envelope>weak)&support
    seed=(envelope>strong)&support
    ry,rx=np.clip(np.floor(180/np.asarray(spacing[:2])+.5),1,4).astype(int) if physical else (2,2)
    y,x=np.ogrid[-ry:ry+1,-rx:rx+1]
    disk=(y/ry)**2+(x/rx)**2<=1
    for z in np.flatnonzero(valid_slices):
        # MATLAB uses neutral padding for both parts of the closing.
        dilated=ndi.binary_dilation(candidate[:,:,z],disk)
        candidate[:,:,z]=ndi.binary_erosion(dilated,disk,border_value=1)&support[:,:,z]
    allowed=support if restriction is None else support&restriction
    labels,count=ndi.label(candidate&allowed,ndi.generate_binary_structure(3,2))
    hits=np.bincount(labels[seed&allowed],minlength=count+1)
    sizes=np.bincount(labels.ravel(),minlength=count+1)
    hits[0]=sizes[0]=0
    for k,obj in enumerate(ndi.find_objects(labels),1):
        if any(sl.stop-sl.start<min(size,extent) for sl,size,extent in zip(obj,shape,(4,3,3))):
            hits[k]=sizes[k]=0
    if not hits.max():
        return empty,valid_slices
    keep=(hits>=.1*hits.max())&(sizes>=.15*sizes.max())
    mask=keep[labels]
    for z in np.flatnonzero(valid_slices):
        mask[:,:,z]=ndi.binary_fill_holes(mask[:,:,z])&allowed[:,:,z]
    return mask,valid_slices


def slice_bounds(seed,valid):
    """Trim fractional tails and interpolate bounds inside continuous usable runs."""
    bounds=np.full((seed.shape[2],4),np.nan)
    for z in np.flatnonzero(valid):
        plane=seed[:,:,z]
        if not plane.any():
            continue
        coords=[]
        for profile in (plane.sum(0),plane.sum(1)):
            tail=.005*profile.sum()
            a=np.searchsorted(profile.cumsum(),tail,side="right")
            b=len(profile)-1-np.searchsorted(profile[::-1].cumsum(),tail,side="right")
            coords.extend((a,b))
        bounds[z]=coords
    edges=np.flatnonzero(np.diff(np.r_[False,valid,False]))
    for first,last in edges.reshape(-1,2):
        indexes=np.arange(first,last)
        known=indexes[np.isfinite(bounds[indexes,0])]
        if known.size:
            for column in range(4):
                bounds[indexes,column]=np.interp(indexes,known,bounds[known,column])
    return bounds


def geometric_mask(shape,bounds,outline,margin=0,restriction=None):
    if not np.isfinite(bounds).all():
        return np.zeros(shape,bool)
    x1,x2,y1,y2=np.floor(bounds+.5).astype(int)
    delta=min(-round(margin),(x2-x1)//2,(y2-y1)//2)
    x1,x2=np.clip([x1+delta,x2-delta],0,shape[1]-1)
    y1,y2=np.clip([y1+delta,y2-delta],0,shape[0]-1)
    y,x=np.ogrid[:shape[0],:shape[1]]
    if outline=="Rectangle":
        mask=(y>=y1)&(y<=y2)&(x>=x1)&(x<=x2)
    else:
        mask=((y-(y1+y2)/2)/((y2-y1+1)/2))**2+((x-(x1+x2)/2)/((x2-x1+1)/2))**2<=1
    return mask if restriction is None else mask&restriction



def refine_doppler_outline(plane,seed):
    """Refine the envelope within a three-pixel band using local Doppler contrast."""
    mask=np.asarray(seed,dtype=bool)
    valid=np.isfinite(plane)
    if not mask.any() or mask.all() or not valid.any():
        return mask.copy()
    lo,hi=np.percentile(plane[valid],[2,99.5],method="hazen")
    if hi<=lo:
        return mask.copy()
    intensity=np.clip((np.where(valid,plane,lo)-lo)/(hi-lo),0,1)
    intensity=np.log1p(9*intensity)/np.log(10)
    signal=ndi.gaussian_filter(intensity,1.,mode="nearest",radius=3)
    inward=ndi.distance_transform_edt(mask)
    outward=ndi.distance_transform_edt(~mask)
    foreground=(inward>=2)&valid
    background=(outward>=2)&valid
    if not foreground.any() or not background.any():
        return mask.copy()

    def blurred(a):
        return ndi.gaussian_filter(a,3.,mode="nearest",radius=9)
    def local_mean(region):
        weight=blurred(region.astype(float))
        return blurred(signal*region)/np.maximum(weight,1e-8),weight

    inside,inside_weight=local_mean(foreground)
    outside,outside_weight=local_mean(background)
    adjust=valid&((inward+outward)<=3)&(inside_weight>.025)&(outside_weight>.025)&(inside-outside>=.08)
    candidate=np.where(adjust,signal>=(inside+outside)/2,mask)&valid
    marker=foreground&candidate
    connected=ndi.binary_propagation(marker,np.ones((3,3),bool),mask=candidate)
    # Keep weak or thin lobes where the contrast did not support changing them.
    return ndi.binary_fill_holes(connected|(candidate&mask&~adjust))&valid


def editable_vertices(mask,max_points=32):
    """Return a compact editable perimeter from the largest enclosed component."""
    from skimage.measure import find_contours
    paths=find_contours(np.pad(mask,1).astype(float),.5,fully_connected="high")
    if not paths:
        return np.empty((0,2))
    contour=max(paths,key=len)[:,::-1]-1
    distance=np.r_[0,np.cumsum(np.linalg.norm(np.diff(contour,axis=0),axis=1))]
    count=min(max_points,max(4,round(distance[-1]/2)))
    steps=np.linspace(0,distance[-1],count,endpoint=False)
    return np.column_stack([np.interp(steps,distance,axis) for axis in contour.T])
