"""Matched frame rejection QC for the MATLAB and Python toolboxes."""
from pathlib import Path
from tempfile import TemporaryDirectory
import numpy as np
from matplotlib.figure import Figure
from matplotlib.ticker import FixedLocator, FuncFormatter, NullLocator


def frame_signal(frames, axis=-1, indices=None):
    """Compute full-volume finite means in bounded time blocks."""
    if isinstance(frames,np.ndarray) and frames.flags.c_contiguous and axis in (-1,frames.ndim-1):
        length=frames.shape[-1] if indices is None else len(indices)
        sums=np.zeros(length)
        count=np.zeros(length,dtype=np.int64)
        rows=max(1,(32*1024**2)//(frames.dtype.itemsize*np.prod(frames.shape[1:])))
        for start in range(0,len(frames),rows):
            block=frames[start:start+rows].reshape(-1,frames.shape[-1])
            if indices is not None:
                block=block[:,indices]
            valid=np.isfinite(block)
            if valid.all():
                sums+=block.sum(0,dtype=float)
                count+=len(block)
            else:
                sums+=np.sum(block,axis=0,where=valid,dtype=float)
                count+=valid.sum(0)
        return np.divide(sums,count,out=np.full(length,np.nan),where=count>0),count

    total=frames.shape[axis]
    n=total if indices is None else len(indices)
    mean=np.empty(n)
    count=np.empty(n,dtype=np.int64)
    voxels=np.prod(frames.shape,dtype=np.int64)//total
    chunk=max(1,(32*1024**2)//(8*voxels))
    for lo in range(0,n,chunk):
        hi=min(n,lo+chunk)
        index=[slice(None)]*len(frames.shape)
        index[axis]=slice(lo,hi) if indices is None else indices[lo:hi]
        movie=np.moveaxis(frames[tuple(index)],axis,0).reshape(hi-lo,-1)
        valid=np.isfinite(movie)
        count[lo:hi]=valid.sum(1)
        mean[lo:hi]=np.sum(movie,axis=1,where=valid,dtype=float)/np.maximum(1,count[lo:hi])
    mean[count==0]=np.nan
    return mean,count


def frame_limits(values, sigma=3., direction="Both"):
    """Match MATLAB frame rejection. Estimate spread from intensities below the median."""
    g=np.asarray(values,dtype=float)
    finite=g[np.isfinite(g)]
    if not finite.size:
        g=np.ones_like(g)
        finite=g
    med=np.median(finite)
    eps=np.finfo(float).eps
    if not np.isfinite(med) or med==0:
        med=finite.mean()+eps
    norm=g/(med+eps)
    norm[~np.isfinite(norm)]=1
    lower=norm[norm<1.]
    spread=np.sqrt(np.mean(((lower if lower.size else norm)-1)**2))
    if not np.isfinite(spread) or spread<=0:
        spread=np.std(norm,ddof=1) if norm.size>1 else 0
    if not np.isfinite(spread) or spread<=0:
        spread=.02
    low,high=1-sigma*spread,1+sigma*spread
    direction=direction.lower()
    bad=((direction not in ("low","low only","lower"))&(norm>high))|(
        (direction not in ("high","high only","upper"))&(norm<low))
    return med,low,high,bad


def compare(clock,values,sigma=3.,direction="Both",after=None):
    """Compare global intensities against the original median and rejection limits."""
    t=np.asarray(clock,dtype=float)
    values=np.asarray(values,dtype=float)
    med,low,high,flagged=frame_limits(values,sigma,direction)
    if after is None:
        valid=np.isfinite(values)&~flagged
        if valid.sum()<2:
            raise ValueError("Keep at least two finite frames for QC interpolation.")
        frames=np.arange(t.size)
        after=np.where(flagged,np.interp(frames,frames[valid],values[valid]),values)
    scale=med+np.finfo(float).eps
    return np.column_stack((t-t[0],values/scale,np.asarray(after)/scale,flagged)),low,high


def save_comparison(folder,clock,values,sigma=3.,direction="Both",after=None,
                    method="Interpolate",*,flagged=None,detector=None):
    """Export a frame rejection report, or a scrubbing report with the actual flagged mask."""
    if flagged is None:
        data,low,high=compare(clock,values,sigma,direction,after)
        thresholds=(low,high)
        stem="before_after_frame_qc"
    else:
        t=np.asarray(clock,dtype=float)
        values=np.asarray(values,dtype=float)
        finite=values[np.isfinite(values)]
        if not finite.size:
            raise ValueError("Frame QC requires at least one finite volume mean.")
        median=np.median(finite)
        if median==0:
            median=finite.mean()+np.finfo(float).eps
        scale=median+np.finfo(float).eps
        data=np.column_stack((t-t[0],values/scale,np.asarray(after)/scale,flagged))
        thresholds=()
        stem="before_after_scrubbing_qc"
    folder=Path(folder)
    folder.parent.mkdir(parents=True,exist_ok=True)
    # Publish a report only after the PNGs, PDFs and CSV have all rendered.
    with TemporaryDirectory(prefix=".motion-qc-",dir=folder.parent) as temporary:
        staged=Path(temporary)/"report"
        _render_comparison(staged,data,thresholds,stem,method,detector)
        if folder.is_dir():
            for entry in staged.rglob("*"):
                if entry.is_file():
                    target=folder/entry.relative_to(staged)
                    target.parent.mkdir(parents=True,exist_ok=True)
                    entry.replace(target)
        else:
            staged.rename(folder)
    return data


def _render_comparison(folder,data,thresholds,stem,method,detector):
    folder.mkdir(parents=True,exist_ok=True)
    np.savetxt(folder/"frame_qc.csv",data,delimiter=",",header="time_s,original_normalized,scrubbed_normalized,flagged",comments="")
    time,original,after,flags=data.T
    time=time/60
    flag=flags.astype(bool)
    shown=np.r_[original,after,np.asarray(thresholds)]
    finite=shown[np.isfinite(shown)]
    lo,hi=(finite.min(),finite.max()) if finite.size else (0.,1.)
    log_scale=lo>0 and hi/lo>30
    limits=(lo/1.055,hi*1.07) if log_scale else (lo-.035,hi+.035)
    for name,bg,ink,muted,raw,clean,bad in (
        ("dark","#10151c","#eff4f9","#7c92a5","#71c9fc","#68e1aa","#ff8276"),
        ("white","#ffffff","#162638","#8193a3","#136b9c","#147553","#be433b")):
        dest=folder/name
        dest.mkdir(exist_ok=True)
        fig=Figure(figsize=(10.8,5.6 if detector else 4.0),facecolor=bg)
        panels=fig.subplots(3 if detector else 2,1,sharex=True)
        axes=panels[-2:]
        fig.subplots_adjust(left=.095,right=.973,top=.91,bottom=.13,hspace=.59)
        treatment="removed" if method=="Remove" else "interpolated"
        for ax,trace,color,label in zip(axes,(original,after),(raw,clean),
                                        (f"Before  |  {flag.sum()} of {len(flag)} volumes flagged",f"After  |  flagged volumes {treatment}")):
            if log_scale:
                ax.set_yscale("log")
                powers=np.arange(np.floor(np.log10(limits[0])),np.ceil(np.log10(limits[1])))
                ticks=np.ravel(np.array([1.,3.])*10**powers[:,None])
                ax.yaxis.set_major_locator(FixedLocator(ticks[(ticks>=limits[0])&(ticks<=limits[1])]))
                ax.yaxis.set_major_formatter(FuncFormatter(lambda tick,_: f"{tick:g}"))
                ax.yaxis.set_minor_locator(NullLocator())
            ax.plot(time,trace,color=color,lw=1.05)
            for limit in thresholds:
                ax.axhline(limit,color=bad,lw=.7,ls="--",alpha=.85)
            ax.set_title(label,loc="left",color=ink,fontsize=14,pad=6,weight="bold")
            ax.set(ylim=limits,xlim=(0,time[-1]))
        if detector:
            title,values,cutoff=detector
            panels[0].plot(time,values,color=raw,lw=1)
            panels[0].scatter(time[flag],values[flag],s=7,color=bad,zorder=3)
            if np.isfinite(cutoff):
                panels[0].axhline(cutoff,color=bad,lw=.7,ls="--")
            panels[0].set_title(f"Detection metric  |  {title}",loc="left",
                                color=ink,fontsize=14,pad=6,weight="bold")
        for ax in panels:
            ax.set_facecolor(bg)
            ax.tick_params(colors=ink,labelsize=10,length=3)
            ax.grid(color=muted,alpha=.19,lw=.6)
            ax.spines[["top","right"]].set_visible(False)
            for spine in ("left","bottom"):
                ax.spines[spine].set_color(muted)
        axes[0].scatter(time[flag],original[flag],s=7,color=bad,zorder=3)
        axes[1].set_xlabel("Acquisition time (min)",color=ink,fontsize=11)
        fig.text(.028,.36 if detector else .53,"Normalized Doppler intensity"+(" (log scale)" if log_scale else ""),rotation=90,ha="center",va="center",color=ink,fontsize=11)
        fig.savefig(dest/f"{stem}.png",format="png",dpi=180,facecolor=bg)
        fig.savefig(dest/f"{stem}.pdf",format="pdf",facecolor=bg)
