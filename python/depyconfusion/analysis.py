import numpy as np
from scipy import stats, ndimage as ndi
from sklearn.decomposition import FastICA
from sklearn.utils.extmath import randomized_svd
from .processing import windows,finite_mean


def glm(scan,onsets,durations,baseline,drift="polynomial",order=1,period=180,edges=(),nuisance=None,
        keep=None,mask=None,custom_task=None,contrast=None):
    """Joint OLS, per-slice acquisition clock, [start,end) task and baseline."""
    a=scan.image
    n=a.shape[-1]
    onsets=np.atleast_1d(onsets).astype(float)
    duration=np.broadcast_to(np.asarray(durations,float),onsets.shape)
    if np.any(duration<=0) or not np.isfinite(np.r_[onsets,duration]).all():
        raise ValueError("Check onset times and positive durations.")
    keep=np.ones(n,bool) if keep is None else np.asarray(keep,bool)
    if keep.shape!=(n,) or not 0<=order<=3 or period<=0:
        raise ValueError("Invalid censor vector or drift parameters.")
    out=a.copy()
    maps={}
    designs=[]
    for z in range(a.shape[2]):
        t=scan.clock(z)
        if n<4:
            raise ValueError("GLM needs at least four acquired time samples.")
        u=(t-t[0])/(t[-1]-t[0])
        if drift=="dct":
            d=[np.cos(np.pi*j*u) for j in range(1,1+int(2*(t[-1]-t[0])/period))]
        elif drift=="polynomial":
            d=[(2*u-1)**j for j in range(1,order+1)]
        else:
            d=[]
        if custom_task is not None:
            task=np.asarray(custom_task,float).reshape(n,-1)
        elif len(edges):
            if len(edges)<2 or np.any(np.diff(edges)<=0):
                raise ValueError("FIR bin edges must increase.")
            task=np.column_stack([((t[:,None]>=onsets+lo)&(t[:,None]<onsets+hi)).sum(1)
                                  for lo,hi in zip(edges,edges[1:])])
        else:
            task=(((t[:,None]>=onsets)&(t[:,None]<onsets+duration)).sum(1))[:,None]
        custom=np.zeros((n,0)) if nuisance is None else np.asarray(nuisance,dtype=float).reshape(n,-1)
        X=np.column_stack([np.ones(n),*d,task,custom])
        fit=X[keep]
        if not np.isfinite(X).all() or len(fit)<=X.shape[1] or np.linalg.matrix_rank(fit)<X.shape[1] or np.linalg.cond(fit)>=1e10:
            raise ValueError(f"Unidentifiable design on slice {z+1}. Check event times, empty FIR bins and nuisance columns.")
        base=(t>=baseline[0])&(t<baseline[1])&keep
        if base.sum()<2:
            raise ValueError(f"GLM baseline needs two retained frames on slice {z+1}.")
        plane=a[:,:,z,:]
        valid=np.isfinite(plane[...,keep]).all(-1)
        if mask is not None:
            valid &= mask[:,:,z]
        if not valid.any():
            raise ValueError(f"No valid traces on slice {z+1}.")
        tasks=np.arange(1+len(d),1+len(d)+task.shape[1])
        removed=[*range(1,1+len(d)),*range(tasks[-1]+1,X.shape[1])]
        inverse=np.linalg.pinv(fit)
        y=plane[valid].T
        beta=inverse@y[keep]
        nuisance_fit=X[:,removed]@beta[removed]
        out[:,:,z,:][valid]=(y-nuisance_fit+nuisance_fit[base].mean(0)).T
        residual=y[keep]-fit@beta
        sse=np.sum(residual**2,axis=0)
        values={"R squared":1-sse/np.maximum(np.finfo(float).eps,((y[keep]-y[keep].mean(0))**2).sum(0))}
        values.update({f"Task {i+1} beta":beta[j] for i,j in enumerate(tasks)})
        if contrast is not None:
            c=np.asarray(contrast,float).ravel()
            if len(c)==len(tasks):
                full=np.zeros(len(beta))
                full[tasks]=c
                c=full
            if len(c)!=len(beta) or not np.isfinite(c).all() or not c.any():
                raise ValueError("Contrast weights must match task or all design columns.")
            df=len(fit)-len(beta)
            se=np.sqrt(((c@inverse)**2).sum()*sse/df)
            with np.errstate(divide="ignore",invalid="ignore"):
                statistic=c@beta/se
            values.update({"Contrast effect":c@beta,"Contrast t":statistic,
                           "Contrast p (iid OLS)":2*stats.t.sf(abs(statistic),df)})
        for key,v in values.items():
            maps.setdefault(key,np.full(a.shape[:3],np.nan,np.float32))[:,:,z][valid]=v
        designs.append(X)
    info=dict(operation="Task GLM",onsets=onsets.tolist(),durations=duration.tolist(),baseline=list(baseline),
              drift=drift,order=order,period=period,FIR_edges=list(edges),kept=np.flatnonzero(keep).tolist())
    return scan.derive(out,info),maps,designs


def components(scan,method,count,remove=(),scope="All slices",z=0,center=True,review_only=False,
               auto_count=False,progress=None):
    """Spatial maps, time courses and selected component subtraction."""
    if count<1 or any(i<1 or i>count for i in remove):
        raise ValueError("Use component IDs between 1 and the number computed.")
    if scan.slice_time is not None and scope=="All slices":
        raise ValueError("Choose per-slice components for sequential motor data.")
    scopes=[slice(None)] if scope=="All slices" else (
        [slice(k,k+1) for k in range(scan.image.shape[2])] if scope=="Each slice" else [slice(z,z+1)])
    out=None if review_only else scan.image.copy()
    review=[]
    for index,sl in enumerate(scopes):
        if progress:
            progress(index/len(scopes) if len(scopes)>1 else None,
                     f"Fitting {method} components" if len(scopes)==1 else f"Fitting {method}: slice {index+1} of {len(scopes)}")
        block=scan.image[:,:,sl,:]
        good=np.isfinite(block).all(-1)&(np.std(block,axis=-1)>0)
        raw=block[good]
        limit=min(raw.shape)
        if auto_count and not limit and scope=="Each slice":
            review.append((sl,None,None,None))
            continue
        n=min(count,limit) if auto_count else count
        if n<1 or n>limit:
            raise ValueError("Too many components for the available finite voxel traces.")
        x=raw-raw.mean(1,keepdims=True) if center else raw
        if method=="ICA":
            estimator=FastICA(n_components=n,random_state=42,whiten="unit-variance",max_iter=1000)
            spatial=estimator.fit_transform(x)
            traces=estimator.mixing_.T
            energy=np.sum(spatial**2,axis=0)*np.sum(traces**2,axis=1)
        else:
            u,s,traces=randomized_svd(x,n_components=n,random_state=42,n_iter=6)
            spatial=u*s
            energy=s**2
        ids=np.asarray(remove,int)-1
        if len(ids) and out is not None:
            out[:,:,sl,:][good]=raw-spatial[:,ids]@traces[ids]
        weights=np.full((*good.shape,n),np.nan,dtype="f")
        weights[good]=spatial
        review.append((sl,weights,traces,100*energy/max(np.sum(x*x),1e-20)))
    if auto_count:
        available=[item[2].shape[0] for item in review if item[2] is not None]
        if not available:
            raise ValueError("No varying finite voxel traces are available for this recording.")
        n=min(available)
        review=[(sl,weights[...,:n],traces[:n],energy[:n]) if weights is not None else (
            sl,np.full((*scan.image[:,:,sl,0].shape,n),np.nan,dtype="f"),
            np.full((n,len(scan.time)),np.nan),np.full(n,np.nan)) for sl,weights,traces,energy in review]
    return (None if out is None else scan.derive(
        out,dict(components=method,count=count,removed=list(remove),scope=scope,center=center))),review


def apply_components(scan,method,review,remove,scope,center):
    """Subtract the reviewed basis without fitting a different set of components."""
    review_count=review[0][2].shape[0]
    ids=np.asarray(remove,int)-1
    if not len(ids) or np.any((ids<0)|(ids>=review_count)):
        raise ValueError("Select one or more valid components.")
    out=scan.image.copy()
    for sl,weights,traces,_ in review:
        block=out[:,:,sl,:]
        for y in range(len(block)):
            valid=np.isfinite(weights[y]).all(axis=-1)
            block[y][valid]-=weights[y][valid][:,ids]@traces[ids]
    return scan.derive(out,dict(components=method,count=review_count,removed=list(remove),scope=scope,center=center))



def fc(traces):
    x=np.asarray(traces,float)
    if x.ndim!=2:
        raise ValueError("Expected time × regions.")
    good=np.isfinite(x).all(0)&(np.ptp(x,axis=0)>0)
    matrix=np.full((x.shape[1],x.shape[1]),np.nan)
    if good.any():
        centered=x[:,good]-x[:,good].mean(0)
        centered/=np.linalg.norm(centered,axis=0)
        matrix[np.ix_(good,good)]=np.clip(centered.T@centered,-1,1)
        idx=np.flatnonzero(good)
        matrix[idx,idx]=1
    return matrix


def seed_map(scan,roi):
    if not scan.uniform():
        raise ValueError("Resample to uniform timing before seed connectivity.")
    zs=np.flatnonzero(roi.any(axis=(0,1)))
    if not len(zs):
        raise ValueError("Seed ROI is empty.")
    if scan.slice_time is not None and len(zs)>1:
        raise ValueError("Resample sequential slices onto a shared clock first.")
    seed=np.nanmean(scan.image[roi],axis=0).astype(float)
    seed-=seed.mean()
    norm=np.linalg.norm(seed)
    if not np.isfinite(norm) or norm==0:
        raise ValueError("Seed trace must be finite and vary over time.")
    result=np.full(scan.image.shape[:3],np.nan,np.float32)
    for z in (zs if scan.slice_time is not None else range(scan.image.shape[2])):
        y=scan.image[:,:,z].astype(float)
        y-=y.mean(axis=-1,keepdims=True)
        den=np.linalg.norm(y,axis=-1)*norm
        np.divide(y@seed,den,out=result[:,:,z],where=den>0)
    return np.clip(result,-1,1)


def signal_map(scan,start,end):
    return np.stack([finite_mean(scan.image[:,:,z,sl],-1) for z,sl in enumerate(windows(scan,start,end))],axis=2)


def rank_regions(scan,labels,start,end,metric,direction,split_sides=True,coverage=.75,midline=None,excluded=()):
    if scan.units!="PSC":
        raise ValueError("Calculate PSC before ranking signal change.")
    if scan.slice_time is not None:
        raise ValueError("Resample motor slices to a shared clock before pooling regions across slices.")
    if labels.shape!=scan.image.shape[:3] or not .75<=coverage<=1:
        raise ValueError("Check the registered label grid and coverage (0.75 to 1).")
    sl=(scan.time>=start)&(scan.time<=end)
    if sl.sum()<2 or start<scan.time[0] or end>scan.time[-1]:
        raise ValueError("Ranking needs two acquired frames and a signal interval within the recording.")
    usable=np.isfinite(scan.image[...,sl]).all(-1)
    left=np.arange(labels.shape[1])[None,:,None] < (labels.shape[1]/2 if midline is None else midline)
    sides={"image left":left,"image right":~left} if split_sides else {"combined":True}
    rows=[]
    for side,area in sides.items():
        for label in np.unique(labels):
            if label<=0 or label in excluded:
                continue
            region=(labels==label)&area
            count=region.sum()
            mask=region&usable
            if not count or mask.sum()/count<coverage:
                continue
            trace=np.mean(scan.image[mask],axis=0,dtype=float)
            vals=trace[sl]
            if metric=="Mean":
                value=vals.mean()
            elif direction=="Decrease":
                value=vals.min()
            elif direction=="Absolute":
                value=vals[np.argmax(abs(vals))]
            else:
                value=vals.max()
            score=-value if direction=="Decrease" else abs(value) if direction=="Absolute" else value
            rows.append(dict(label=int(label),side=side,voxels=int(mask.sum()),coverage=float(mask.sum()/count),
                             value=float(value),score=float(score),trace=trace))
    return sorted(rows,key=lambda r:(-r["score"],r["label"]))


def auto_square(scan,start,end,width,z,direction="Increase",side="Both"):
    if scan.units!="PSC":
        raise ValueError("Calculate PSC first.")
    m=signal_map(scan,start,end)[:,:,z]
    plane=peak_square(m,width,direction,side)
    roi=np.zeros(scan.image.shape[:3],bool)
    roi[:,:,z]=plane
    return roi


def peak_square(m,width,direction="Increase",side="Both"):
    if width<1 or width>min(m.shape):
        raise ValueError("Invalid square width.")
    from scipy.signal import correlate2d
    kernel=np.ones((width,width))
    counts=correlate2d(np.isfinite(m),kernel,mode="valid")
    mean=correlate2d(np.nan_to_num(m),kernel,mode="valid")/width**2
    valid=counts==width**2
    x=np.arange(mean.shape[1])
    if side=="Image left":
        valid &= x+width<=m.shape[1]//2
    if side=="Image right":
        valid &= x>=m.shape[1]//2
    if not valid.any():
        raise ValueError("No complete finite ROI in the search area.")
    score={"Increase":mean,"Decrease":-mean,"Absolute":abs(mean)}[direction]
    y,x=np.unravel_index(np.argmax(np.where(valid,score,-np.inf)),score.shape)
    roi=np.zeros(m.shape,bool)
    roi[y:y+width,x:x+width]=True
    return roi
