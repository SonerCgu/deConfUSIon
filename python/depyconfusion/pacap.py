"""Early protected response and delayed nuisance model from the MATLAB estimator."""
import numpy as np
from scipy.ndimage import uniform_filter1d


def _basis(cols,prior):
    if not cols:
        return np.empty((len(prior),0))
    x=np.column_stack(cols)
    x=x-prior@np.linalg.lstsq(prior,x,rcond=None)[0]
    x=x[:,np.std(x,axis=0)>np.sqrt(np.finfo(float).eps)]
    q,r=np.linalg.qr(x)
    tol=max(x.shape)*np.spacing(max(1.,np.linalg.norm(r)))
    return q[:,abs(np.diag(r))>tol]


def estimate(scan,baseline,injection,delayed,strictness=1,remove=True,artifacts=True):
    if scan.units!="power" or strictness not in range(4) or delayed<=injection:
        raise ValueError("Use absolute power, increasing injection/delay times and strictness 0–3.")
    presets=([240,480],[90,180,360],[45,90,180,360],[30,60,120,240,480])
    output=scan.image.copy()
    maps={k:np.full(scan.image.shape[:3],np.nan,np.float32) for k in ("Early amplitude (%)","Delayed amplitude (%)","Early / delayed")}
    for z in range(scan.image.shape[2]):
        t=scan.clock(z)
        base=(t>=baseline[0])&(t<=baseline[1])
        if base.sum()<3 or not t[0]<=injection<t[-1]:
            raise ValueError("A three-sample baseline and an acquired injection time are required.")
        dt=np.maximum(0,t-injection)
        length=max(scan.tr,delayed-injection)
        earlywin=(t>=injection)&(t<=delayed)
        width=max(1,int(np.floor(15/scan.tr+.5)))
        window=uniform_filter1d(earlywin.astype(float),width,mode="constant")/uniform_filter1d(np.ones(len(t)),width,mode="constant")
        d=np.ones((len(t),1))
        if strictness:
            u=np.linspace(-1,1,len(t))
            d=np.column_stack([d,u/u.std(ddof=1)])
        tau=max(scan.tr,length/4)
        early=_basis([(dt/tau)**2*np.exp(-dt/tau)*window,window,np.minimum(1,dt/max(scan.tr,length/2))*window],d)
        dtlate=np.maximum(0,t-delayed)
        latecols=[1-np.exp(-dtlate/tau) for tau in presets[strictness]]
        if strictness>=1:
            latecols.append(dtlate/max(scan.tr,dtlate.max()))
        if strictness==3:
            latecols.append((t>=delayed).astype(float))
        late=_basis(latecols,np.column_stack([d,early]))
        pre=np.column_stack([d,early,late])
        artcols=[(t>=injection)&(t<injection+5),*(np.exp(-dt/tau)*(t>=injection) for tau in (5,20))] if artifacts else []
        art=_basis(artcols,pre)
        X=np.column_stack([pre,art])
        plane=scan.image[:,:,z]
        ref=np.mean(plane[...,base],-1)
        good=np.isfinite(plane).all(-1)&(abs(ref)>np.finfo(float).eps)
        if not good.any():
            continue
        y=(100*(plane[good]/ref[good,None]-1)).T.astype(float)
        b=np.linalg.lstsq(X,y,rcond=None)[0]
        ne=d.shape[1]+early.shape[1]
        nl=ne+late.shape[1]
        ep=early@b[d.shape[1]:ne]
        lp=late@b[ne:nl]
        nuisance=d[:,1:]@b[1:d.shape[1]]+art@b[nl:]
        if remove:
            nuisance+=(.75,1,1.15,1.30)[strictness]*lp
        output[:,:,z][good]=(1+(y-nuisance).T/100)*ref[good,None]
        ea=ep[earlywin].max(0)-np.median(ep[base],0)
        la=lp[t>=delayed].max(0)-np.median(lp[base],0) if np.any(t>=delayed) else np.zeros_like(ea)
        for key,val in zip(maps,(ea,la,ea/np.maximum(np.finfo(float).eps,abs(la)))):
            maps[key][:,:,z][good]=val
    return scan.derive(output,dict(model="PACAP early protected",baseline=list(baseline),injection=injection,
                                  delayed=delayed,strictness=strictness,remove_delayed=remove,artifacts=artifacts)),maps
