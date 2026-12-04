"""Baseline-preserving estimates for fUSI drift and reference nuisance models."""
import numpy as np
from scipy.interpolate import interp1d
from scipy.ndimage import uniform_filter1d
from sklearn.utils.extmath import randomized_svd

METHODS=("Polynomial","Anchor","Baseline only","Robust polynomial","Robust spline","DCT",
         "Reference ROI","CompCor","Injection GLM","Vehicle subtraction")


def _weighted_basis(X,y,weights,iterations):
    for _ in range(iterations):
        sw=np.sqrt(weights)
        coeff=np.linalg.lstsq(X*sw[:,None],y*sw,rcond=None)[0]
        residual=y-X@coeff
        scale=1.4826*np.median(abs(residual-np.median(residual)))
        if scale<=0:
            break
        u=residual/(4.685*scale)
        weights=np.where(abs(u)<1,(1-u**2)**2,0)
        if not weights.any():
            return np.ones(len(y))
    return weights


def compensate(scan,method,baseline,tail,order=1,period=180,iterations=5,restore="Baseline",
               reference=None,components=3,noise="High variance",injection=0,duration=60,vehicle=None):
    if method not in METHODS or not 0<=order<=3 or min(period,iterations,components,duration)<=0:
        raise ValueError("Check drift model parameters.")
    if vehicle is not None and (vehicle.image.shape[:3]!=scan.image.shape[:3] or not np.allclose(vehicle.affine,scan.affine)):
        raise ValueError("Vehicle input must be aligned on the same spatial grid.")
    out=scan.image.copy()
    # Joint models pool all voxels only for a common acquisition clock.
    planes=[slice(None)] if scan.slice_time is None else [slice(k,k+1) for k in range(out.shape[2])]
    for sl in planes:
        t=scan.clock(sl.start or 0)
        base=(t>=baseline[0])&(t<=baseline[1])
        if base.sum()<2:
            raise ValueError("At least two baseline observations are required.")
        block=out[:,:,sl,:]
        valid=np.isfinite(block).all(-1)
        if not valid.any():
            raise ValueError("No complete traces.")
        y=block[valid].T.astype(float)
        u=2*(t-t[0])/np.ptp(t)-1
        X=np.polynomial.polynomial.polyvander(u,order)
        weights=np.ones(len(t))
        removed=None
        if method=="Baseline only":
            weights=base.astype(float)
        elif method=="Anchor":
            weights=(base|((t>=tail[0])&(t<=tail[1]))).astype(float)
        elif method=="DCT":
            count=min(len(t)-1,int(2*np.ptp(t)/period)+1)
            phase=np.pi*(2*np.arange(len(t))+1)/(2*len(t))
            X=np.column_stack([np.ones(len(t)),np.cos(phase[:,None]*np.arange(1,count+1))])
            removed=np.arange(1,X.shape[1])
        elif method=="Robust spline":
            knots=np.r_[np.arange(t[0],t[-1],period),t[-1]]
            X=np.column_stack([np.interp(t,knots,v) for v in np.eye(len(knots))])
        elif method in ("Reference ROI","CompCor"):
            if method=="Reference ROI" or noise=="Selected ROI":
                if reference is None:
                    raise ValueError("Select a reference ROI in the Trace selector.")
                idx=np.flatnonzero(reference[:,:,sl][valid])
            else:
                sd=y.std(axis=0)
                usable=np.flatnonzero(sd>0)
                n=min(len(usable),max(20,round(.05*len(usable))))
                order_sd=usable[np.argsort(sd[usable])]
                idx=order_sd[-n:] if noise=="High variance" else order_sd[:n]
            if len(idx)<2:
                raise ValueError("Too few reference voxels.")
            ref=y[:,idx]
            if method=="CompCor":
                ref=ref-ref.mean(0)
                scale=ref.std(0)
                good=scale>np.sqrt(np.finfo(float).eps)
                if components>min(len(t),good.sum()):
                    raise ValueError("Too few variable noise voxels for the selected component count.")
                ref=randomized_svd(ref[:,good]/scale[good],n_components=components,random_state=42)[0]
            else:
                ref=ref.mean(1)
            X=np.column_stack([np.ones(len(t)),ref])
            removed=np.arange(1,X.shape[1])
        elif method=="Injection GLM":
            dt=np.maximum(0,t-injection)
            tau=max(scan.tr,duration/4)
            gamma=(dt/tau)**2*np.exp(-dt/tau)
            box=((t>=injection)&(t<=injection+duration)).astype(float)
            box=uniform_filter1d(box,max(1,round(duration/8/scan.tr)),mode="nearest")
            removed=np.arange(1,min(1,order)+1)
            X=np.column_stack([X[:,:min(1,order)+1],gamma,box])
        if method.startswith("Robust"):
            weights=_weighted_basis(X,y.mean(1),weights,iterations)
        if method=="Vehicle subtraction":
            if vehicle is None or vehicle.units!="power" or scan.units!="power":
                raise ValueError("Choose matched absolute-power vehicle and treatment scans.")
            vt=vehicle.clock(sl.start or 0)
            vb=(vt>=baseline[0])&(vt<=baseline[1])
            if not vb.any():
                raise ValueError("Vehicle recording has no baseline samples inside the window.")
            vy=vehicle.image[:,:,sl,:][valid].T
            vref=vy[vb].mean(0)
            frac=np.divide(vy-vref,vref,out=np.zeros_like(vy),where=vref!=0)
            trend=interp1d(vt,frac,axis=0,fill_value="extrapolate")(t)*y[base].mean(0)
        else:
            sw=np.sqrt(weights)[:,None]
            if np.linalg.matrix_rank(X*sw)<X.shape[1]:
                raise ValueError("Rank-deficient drift model. Adjust windows, predictor count or response timing.")
            coeff=np.linalg.lstsq(X*sw,y*sw,rcond=None)[0]
            trend=X@coeff if removed is None else X[:,removed]@coeff[removed]
        if restore=="Baseline":
            trend-=trend[base].mean(0)
        elif restore=="Run mean":
            trend-=trend.mean(0)
        block[valid]=(y-trend).T
    return scan.derive(out,dict(drift=method,baseline=list(baseline),tail=list(tail),order=order,
                                period=period,iterations=iterations,restore=restore,noise=noise,components=components,
                                injection=injection,duration=duration,vehicle=vehicle.name if vehicle else None))
