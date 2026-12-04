"""QC diagnostics on native acquisition clocks and grids."""
import numpy as np
from scipy import signal
from sklearn.utils.extmath import randomized_svd
from matplotlib.figure import Figure
from .processing import finite_mean
from .review import canvas_for
from .dialogs import TEAL
import tkinter as tk
from tkinter import ttk, filedialog


MODULES=("Temporal","Frequency","Spatial / tSNR","Motion / COM","Stability","Frame rate",
         "PCA","Burst","Contrast-to-noise","Common mode","Line outliers","Reliability")


def ratio(a,b):
    return np.divide(a,b,out=np.full(np.broadcast(a,b).shape,np.nan),where=np.isfinite(b)&(abs(b)>1e-12))


def measure(scan, mask, requested):
    a=scan.image
    t=scan.time
    shape=a.shape[:3]
    nt=a.shape[-1]
    z=(shape[2]-1)//2
    mean=np.stack([finite_mean(a[:,:,k,:],-1) for k in range(shape[2])],axis=2)
    if mask is None or not mask.any():
        positive=mean[np.isfinite(mean)&(mean>0)]
        mask=np.isfinite(mean)&(mean>np.percentile(positive,25)) if positive.size else np.isfinite(mean)
    # Stream across frames so QC scales to recordings larger than RAM headroom.
    global_signal=np.full(nt,np.nan)
    dv=np.full(nt,np.nan)
    sums=np.zeros(shape)
    squares=np.zeros(shape)
    counts=np.zeros(shape,int)
    base_sum=np.zeros(shape)
    base_square=np.zeros(shape)
    base_count=np.zeros(shape,int)
    line=np.empty((shape[1],nt))
    com=np.full((3,nt),np.nan)
    coords=np.ogrid[:shape[0],:shape[1],:shape[2]]
    nbase=max(1,int(np.searchsorted(t,t[0]+30,side="right")))
    if nbase==nt and nt>3:
        nbase=max(2,nt//5)
    previous=None
    maximum=np.full(shape,-np.inf)
    burst_coverage=np.zeros(nt)
    burst_threshold=4*mean
    brain_count=max(1,np.count_nonzero(mask))
    for i in range(nt):
        frame=a[...,i]
        f=frame[mask].astype(float)
        valid=np.isfinite(frame)
        maximum=np.maximum(maximum,np.where(valid,frame,-np.inf))
        burst_coverage[i]=np.count_nonzero((frame>=burst_threshold)&mask)/brain_count
        val=np.where(valid,frame,0).astype(float)
        if f.size and np.isfinite(f).any():
            global_signal[i]=np.nanmean(f)
            if previous is not None:
                delta=f-previous
                finite=np.isfinite(delta)
                if finite.any():
                    dv[i]=np.sqrt(np.mean(delta[finite]**2))
        sums+=val
        squares+=val*val
        counts+=valid
        if i<nbase:
            base_sum+=val
            base_square+=val*val
            base_count+=valid
        line[:,i]=finite_mean(frame,(0,2))
        weights=np.where(mask,np.maximum(val,0),0)
        if weights.sum()>0:
            com[:,i]=[(weights*axis).sum()/weights.sum() for axis in coords]
        previous=f
    if not np.isfinite(global_signal).any():
        raise ValueError("No finite signal is available in the QC mask.")
    midpoint=np.nanmedian(global_signal)
    power=ratio(sums,counts)
    sd=np.sqrt(np.clip(ratio(squares,counts)-power**2,0,None))
    baseline=ratio(base_sum,base_count)
    noise=np.sqrt(np.clip(ratio(base_square,base_count)-baseline**2,0,None))
    rel=ratio(global_signal,midpoint)
    lower=rel[np.isfinite(rel)&(rel<=1)]
    sigma=max(.02,1.4826*np.nanmedian(abs((lower if len(lower)>10 else rel)-1)))
    rejected=abs(rel-1)>3*sigma
    line_median=np.nanmedian(line,axis=1,keepdims=True)
    normalized=np.divide(line,line_median,out=line.copy(),where=np.isfinite(line_median)&(line_median!=0))
    lower=normalized[np.isfinite(normalized)&(normalized<1)]
    line_sd=np.std(lower,ddof=1) if lower.size>1 else np.nan
    if not np.isfinite(line_sd) or line_sd<=0:
        complete=normalized[np.isfinite(normalized)]
        line_sd=np.std(complete,ddof=1) if complete.size>1 else 0
    line_threshold=1+3*(line_sd if line_sd>0 else .02)
    line_outlier=normalized>line_threshold
    clocks=[np.diff(scan.clock(k)) for k in range(shape[2] if scan.slice_time is not None else 1)]
    reliability=ratio(counts,nt)
    response=ratio(sums-base_sum,counts-base_count)
    cnr=ratio(response-baseline,noise)
    tsnr=ratio(power,noise)
    burst=ratio(maximum,mean)
    burst[~mask|~np.isfinite(burst)]=np.nan
    common=pcs=None
    if "PCA" in requested or "Common mode" in requested:
        coords_idx=np.argwhere(mask)
        indices=coords_idx[::max(1,int(np.ceil(len(coords_idx)/1500)))]
        stride=max(1,int(np.ceil(nt/2400)))
        sample=a[indices[:,0],indices[:,1],indices[:,2],::stride]
        valid=np.isfinite(sample).all(1)&(np.std(sample,axis=1)>0)
        x=sample[valid].astype(float)
        x-=x.mean(1,keepdims=True)
        if len(x)>1 and x.shape[1]>1:
            if "PCA" in requested:
                _,sv,tc=randomized_svd(x,n_components=min(15,*x.shape),random_state=0)
                pcs=(100*sv**2/np.sum(x*x),tc,t[::stride])
            if "Common mode" in requested:
                common=np.corrcoef(x[:min(120,len(x))])
    return dict(t=t,z=z,power=power,sd=sd,mask=mask,global_signal=global_signal,dv=dv,rel=rel,
                com=com,clocks=clocks,cnr=cnr,tsnr=tsnr,burst=burst,burst_coverage=burst_coverage,reliability=reliability,
                rejected=rejected,line=normalized,line_outlier=line_outlier,line_threshold=line_threshold,common=common,pcs=pcs)


def plot(name, d, scan):
    fig=Figure(figsize=(10,6),layout="constrained")
    t=d["t"]
    z=d["z"]
    def time(ax, values, units, title, clock=t, **options):
        ax.plot(clock,values,lw=1,**options)
        ax.set(xlabel="Acquisition time (s)",ylabel=units,title=title)
        ax.grid(alpha=.22)
    def image(ax,values,label,title,clim=None,cmap="viridis"):
        im=ax.imshow(values,cmap=cmap,interpolation="nearest",aspect="auto",**(
            dict(vmin=clim[0],vmax=clim[1]) if clim else {}))
        ax.set(xlabel="Lateral pixel",ylabel="Depth pixel",title=title)
        fig.colorbar(im,ax=ax,label=label)
    def hist(ax,values,label,title):
        values=np.asarray(values).ravel()
        ax.hist(values[np.isfinite(values)],bins=40,color="#258e84")
        ax.set(xlabel=label,ylabel="Count",title=title)
    if name=="Temporal":
        ax=fig.subplots(2,2).ravel()
        time(ax[0],d["global_signal"],scan.units,"Masked global mean")
        time(ax[1],d["rel"],"Signal / median","Relative global signal")
        time(ax[2],d["dv"],scan.units,"Masked DVARS")
        time(ax[3],np.diff(d["rel"],prepend=np.nan),"Change / median","Frame-to-frame global change")
    elif name=="Frequency":
        y=d["global_signal"]
        if len(y)>2 and np.isfinite(y).sum()>2:
            y=np.interp(t,t[np.isfinite(y)],y[np.isfinite(y)])
            f,px=signal.welch(y,fs=1/scan.tr,nperseg=min(512,len(y)))
            for ax,limit in zip(fig.subplots(1,2),(.5/scan.tr,min(.1,.5/scan.tr))):
                ax.semilogy(f,np.maximum(px,np.finfo(float).tiny))
                ax.set(xlim=(0,limit),xlabel="Frequency (Hz)",ylabel=f"Power spectral density ({scan.units}²/Hz)",
                       title=f"Welch spectrum · 0–{limit:g} Hz")
    elif name=="Spatial / tSNR":
        ax=fig.subplots(2,2).ravel()
        image(ax[0],d["power"][:,:,z],scan.units,"Temporal mean",cmap="gray")
        image(ax[1],ratio(d["sd"],d["power"])[:,:,z],"SD / mean","Temporal coefficient of variation")
        image(ax[2],d["tsnr"][:,:,z],"Mean / baseline SD","Temporal signal-to-noise")
        hist(ax[3],d["tsnr"][d["mask"]],"tSNR","Masked tSNR distribution")
    elif name=="Motion / COM":
        for ax,axis,coord in zip(fig.subplots(3,1),d["com"],("Depth","Lateral","Slice")):
            time(ax,axis-axis[0],"Voxels",coord+" center-of-mass drift")
    elif name=="Stability":
        ax=fig.subplots(3,1)
        time(ax[0],d["rel"],"Signal / median","Global signal stability")
        rejected=d["rejected"]
        ax[0].scatter(t[rejected],d["rel"][rejected],color="#c0534b")
        time(ax[1],rejected.astype(int),"0 = kept · 1 = flagged","Flagged frames")
        hist(ax[2],d["rel"],"Signal / median","Stability histogram")
    elif name=="Frame rate":
        ax=fig.subplots(2,1)
        for k,dt in enumerate(d["clocks"]):
            time(ax[0],dt*1000,"Interval (ms)","Acquired frame intervals",clock=scan.clock(k)[1:],alpha=.56)
        hist(ax[1],np.concatenate(d["clocks"])*1000,"Interval (ms)","Interval distribution")
    elif name=="PCA" and d["pcs"] is not None:
        energy,tc,clock=d["pcs"]
        axes=fig.subplots(3,3).ravel()
        axes[0].plot(np.arange(len(energy))+1,energy,"o-")
        axes[0].set(xlabel="Component",ylabel="Explained variance (%)",title="Scree plot")
        for i,ax in enumerate(axes[1:]):
            if i<len(tc):
                time(ax,tc[i],"Score",f"PC{i+1} ({energy[i]:.2f}%)",clock=clock)
            else:
                ax.set_axis_off()
    elif name=="Burst":
        ax=fig.subplots(2,2).ravel()
        burst=d["burst"]
        image(ax[0],burst[:,:,z],"Peak / temporal mean","Burst ratio")
        image(ax[1],(burst[:,:,z]>=4),"Flag","Voxels above burst ratio 4",(0,1))
        hist(ax[2],burst[d["mask"]],"Peak / temporal mean","Burst ratio distribution")
        time(ax[3],d["burst_coverage"],"Fraction of brain voxels","Burst coverage")
        ax[3].axhline(.1,color="#b8584e",linestyle="--")
    elif name in ("Contrast-to-noise","Reliability"):
        ax=fig.subplots(1,2)
        key,label,title={
            "Contrast-to-noise":("cnr","Δ mean / baseline SD","Early baseline vs remaining frames"),
            "Reliability":("reliability","Finite fraction","Within-run data completeness")}[name]
        image(ax[0],d[key][:,:,z],label,title,(0,1) if name=="Reliability" else None)
        hist(ax[1],d[key][d["mask"]],label,"Masked distribution")
    elif name=="Common mode" and d["common"] is not None:
        ax=fig.subplots(1,2)
        mat=d["common"]
        im=ax[0].imshow(mat,vmin=-1,vmax=1,cmap="RdBu_r")
        ax[0].set(xlabel="Sampled voxel",ylabel="Sampled voxel",title="Pairwise correlation")
        fig.colorbar(im,ax=ax[0],label="Pearson r")
        hist(ax[1],mat[np.triu_indices(len(mat),1)],"Pearson r","Off-diagonal correlations")
    elif name=="Line outliers":
        ax=fig.subplots(2,2).ravel()
        for a,key,title in ((ax[0],"line",f"Normalized line signal · threshold {d['line_threshold']:.3f}"),(ax[1],"line_outlier","Flagged line-frames")):
            im=a.imshow(d[key],aspect="auto",extent=(t[0],max(t[-1],t[0]+scan.tr),d[key].shape[0],1))
            a.set(xlabel="Acquisition time (s)",ylabel="Lateral line",title=title)
            fig.colorbar(im,ax=a)
        ax[2].plot(d["line_outlier"].mean(1))
        ax[2].set(xlabel="Lateral line",ylabel="Flagged fraction",title="Flagged frames by line")
        hist(ax[3],d["line"],"Signal / line median","Line-signal distribution")
    if not fig.axes:
        ax=fig.add_subplot()
        ax.text(.5,.5,"Insufficient finite or varying samples for this diagnostic.",ha="center",va="center")
        ax.set_axis_off()
    fig.suptitle(f"{name} QC   |   {scan.name}",weight="bold")
    return fig


def dataset_folder(project_folder,label):
    import re
    from pathlib import Path
    tag=re.sub(r"[^a-zA-Z0-9._-]+","_",label).strip("._-") or "recording"
    return Path(project_folder)/"QC"/tag


def save_plots(scan,requested,result,folder):
    from pathlib import Path
    folder=Path(folder)
    folder.mkdir(parents=True,exist_ok=True)
    names={"Spatial / tSNR":"spatial_tSNR","Motion / COM":"motion_COM","Contrast-to-noise":"CNR"}
    for module in requested:
        stem=names.get(module,module.lower().replace(" ","_"))
        plot(module,result,scan).savefig(folder/f"QC_{stem}.png",dpi=170,facecolor="white")


def save_filter_qc(project_folder,scan,values,result):
    from datetime import datetime
    from .processing import filter_response
    tag=f"Filter_{values[0]}_{datetime.now():%Y%m%d_%H%M%S_%f}"
    out=dataset_folder(project_folder,tag)/"png"
    out.mkdir(parents=True,exist_ok=True)
    f,gain=filter_response(scan.tr,*values[:5],*values[6:8])
    fig=Figure(figsize=(8,5),layout="constrained")
    response,trace=fig.subplots(2,1)
    response.plot(f,gain,color="#167b9c")
    response.set(xlabel="Frequency (Hz)",ylabel="Two-pass gain (dB)",ylim=(-100,5))
    for label,recording,color in (("Input",scan,"#435c83"),("Filtered",result,"#c15839")):
        trace.plot(recording.time/60,finite_mean(recording.image,(0,1,2)),label=label,color=color,alpha=.8)
    trace.set(xlabel="Time (min)",ylabel="Mean PSC (%)" if scan.units=="PSC" else "Mean Doppler power")
    trace.legend()
    fig.savefig(out/"QC_filter.png",dpi=170)
    return out


def review(studio, scan, requested, result):
    page=studio.result_page("Recording QC")
    top=ttk.Frame(page,padding=6)
    top.pack(fill="x")
    selected=tk.StringVar(value=requested[0])
    ttk.Label(top,text="QC diagnostic",foreground=TEAL).pack(side="left")
    selector=ttk.Combobox(top,textvariable=selected,values=requested,state="readonly",width=23)
    selector.pack(side="left",padx=8)
    panel=ttk.Frame(page)
    panel.pack(fill="both",expand=True)
    def redraw(*_):
        for widget in panel.winfo_children():
            widget.destroy()
        canvas_for(plot(selected.get(),result,scan),panel).draw()
    def save():
        folder=filedialog.askdirectory(parent=page,initialdir=studio.dialog_dir("QC"),title="Export QC figures")
        if folder:
            save_plots(scan,requested,result,folder)
            studio.log_event(f"QC saved · {folder}")
    ttk.Button(top,text="Export plots…",command=studio.guarded(save)).pack(side="right")
    selector.bind("<<ComboboxSelected>>",redraw)
    redraw()
