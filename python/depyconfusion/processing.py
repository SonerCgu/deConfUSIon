import numpy as np
from scipy import signal, ndimage as ndi
from scipy.interpolate import interp1d


def windows(scan,start,end):
    if not np.isfinite([start,end]).all() or start<0 or end<=start:
        raise ValueError("Enter an increasing interval in seconds.")
    indices = []
    for z in range(scan.image.shape[2]):
        t = scan.clock(z)
        if start>t[-1] or end<t[0]:
            raise ValueError(f"Time window misses slice {z+1}.")
        if scan.slice_time is not None or not scan.uniform():
            idx=np.flatnonzero((t>=start)&(t<=end))
            if not len(idx):
                raise ValueError(f"No acquired samples on slice {z+1} within that window.")
            indices.append(slice(idx[0],idx[-1]+1))
            continue
        # At exact half frames MATLAB rounds positive indices upwards.
        edges = (t[1:]+t[:-1])/2
        a,b = np.searchsorted(edges,[start,end],side="right")
        indices.append(slice(a,b+1))
    return indices


def resample(scan,tr,common=False):
    if tr<=0 or not np.isfinite(tr):
        raise ValueError("TR must be positive.")
    clocks = [scan.clock(z) for z in range(scan.image.shape[2])]
    start = max(t[0] for t in clocks) if common else clocks[0][0]
    end = min(t[-1] for t in clocks) if common else clocks[0][-1]
    if scan.slice_time is not None and not common:
        raise ValueError("Choose a shared grid for sequential slice clocks.")
    grid = start+np.arange(int(np.floor((end-start)/tr+1e-8))+1)*tr
    if len(grid)<2:
        raise ValueError("The acquired slices have insufficient overlapping time.")
    out=np.empty((*scan.image.shape[:3],len(grid)),np.float32)
    for z,t in enumerate(clocks):
        out[:,:,z]=interp1d(t,scan.image[:,:,z],axis=-1,bounds_error=False,fill_value=np.nan)(grid)
    return scan.derive(out,{"resample_TR":tr,"method":"linear"},time=grid,slice_time=None)


def psc(scan,start,end,factor=1,external=None,lpf=0,gauss_size=0,sigma=1,disk=0,level=0):
    if scan.units=="PSC":
        raise ValueError("Choose an absolute power dataset for PSC conversion.")
    if int(factor)!=factor or factor<1:
        raise ValueError("Interpolation must be a positive integer.")
    power_mean=finite_mean(scan.image,-1)
    if factor>1:
        if not scan.uniform() or scan.slice_time is not None:
            raise ValueError("Resample explicitly before interpolating this acquisition.")
        scan=resample(scan,scan.tr/factor)
    out=np.empty_like(scan.image)
    intervals=windows(scan,start,end) if external is None else [None]*scan.image.shape[2]
    if external is not None and np.shape(external)!=scan.image.shape[:3]:
        raise ValueError("External baseline must be aligned on the same spatial grid.")
    for z,sl in enumerate(intervals):
        plane=scan.image[:,:,z,:]
        base=np.nanmean(plane[...,sl],axis=-1) if external is None else external[:,:,z]
        base=np.where(np.isfinite(base)&(base>0),base,np.nan)
        out[:,:,z,:]=(plane-base[...,None])/base[...,None]*100
    if lpf:
        if not scan.uniform():
            raise ValueError("A uniform sampling interval is needed for low-pass filtering.")
        b,a=signal.butter(4,lpf)
        out=(signal.filtfilt(b,a,out,padlen=12) if out.shape[-1]>12 else signal.lfilter(b,a,out)).astype(np.float32)
    if disk>0:
        yy,xx=np.ogrid[-disk:disk+1,-disk:disk+1]
        kernel=(xx*xx+yy*yy<=disk*disk).astype(float)
        weights=ndi.convolve((out>level).astype("f"),(kernel/kernel.sum())[:,:,None,None],mode="constant")
        out*=weights**2
    if gauss_size:
        if sigma<=0 or gauss_size<1:
            raise ValueError("Gaussian size and sigma must be positive.")
        v=signal.windows.gaussian(gauss_size,sigma)
        kernel=np.outer(v,v)[:,:,None,None]/v.sum()**2
        valid=np.isfinite(out)
        weights=ndi.convolve(valid.astype("f"),kernel,mode="constant")
        full=ndi.convolve(np.ones((*out.shape[:2],1,1),"f"),kernel,mode="constant")
        with np.errstate(invalid="ignore",divide="ignore"):
            out=np.where(valid,ndi.convolve(np.nan_to_num(out),kernel,mode="constant")*full/weights,np.nan)
    return scan.derive(out,dict(operation="PSC",baseline=[start,end],external=external is not None,
                                interpolation=factor,lpf=lpf,gaussian=[gauss_size,sigma],disk=[disk,level]),
                       units="PSC",power_underlay=power_mean)


def finite_mean(a,axis):
    """Keep empty tissue voxels as NaN without warning on every displayed slice."""
    valid=np.isfinite(a)
    count=valid.sum(axis=axis)
    total=np.sum(a,axis=axis,where=valid,dtype=np.float64)
    return np.divide(total,count,out=np.full_like(total,np.nan),where=count>0).astype(np.float32)


def despike(scan,threshold=5,progress=None):
    if threshold<=0:
        raise ValueError("MAD threshold must be positive.")
    n=scan.image.shape[-1]
    out=scan.image.copy(order="C")
    flat=out.reshape(-1,n)
    block_size=max(1,2**20//n)
    for first in range(0,len(flat),block_size):
        if progress and (first//block_size)%max(1,len(flat)//(100*block_size))==0:
            progress(.04+.91*first/len(flat),"Detecting and interpolating voxel spikes")
        block=flat[first:first+block_size]
        centered=block-np.median(block,axis=1,keepdims=True)
        mad=np.median(abs(centered),axis=1,keepdims=True)
        bad=(.6745*abs(centered)>threshold*mad)&(mad>=np.finfo(float).eps)
        for i in np.flatnonzero(bad.any(axis=1)):
            good=np.flatnonzero(~bad[i])
            if len(good)>=2:
                block[i,bad[i]]=interp1d(good,block[i,good],fill_value="extrapolate")(np.flatnonzero(bad[i]))
    return scan.derive(out,{"despike_MAD":threshold})


def _filter_design(tr,kind,method,low,high,order,ripple,attenuation):
    nyquist=.5/tr
    wn={"lowpass":[high],"highpass":[low],"bandpass":[low,high],"bandstop":[low,high]}[kind]
    if not np.isfinite(wn).all() or min(wn)<=0 or max(wn)>=nyquist or (len(wn)==2 and low>=high) or order<1:
        raise ValueError(f"Cutoffs must increase between 0 and Nyquist ({nyquist:g} Hz).")
    if method=="fft":
        return wn,None,0
    if method=="fir":
        weights=signal.firwin(order+1,wn,fs=1/tr,pass_zero=kind,window="hamming")
        return wn,weights,3*order
    sos=signal.iirfilter(order,wn if len(wn)>1 else wn[0],fs=1/tr,btype=kind,ftype=method,
                         output="sos",rp=ripple/2,rs=attenuation/2)
    return wn,sos,3*order*len(wn)


def _fft_band(f,kind,low,high):
    return {"lowpass":f<=high,"highpass":f>=low,"bandpass":(f>=low)&(f<=high),
            "bandstop":(f<low)|(f>high)}[kind]


def filter_response(tr,kind,method,low,high,order,ripple,attenuation,samples=None):
    _,coeff,pad=_filter_design(tr,kind,method,low,high,order,ripple,attenuation)
    if samples is not None and samples<=max(1,pad):
        raise ValueError(f"Zero-phase filter needs more than {max(1,pad)} samples after trimming.")
    if method=="fft" and samples:
        f=np.fft.rfftfreq(samples,tr)
    else:
        f=np.linspace(0,.5/tr,512)
    if method=="fft":
        gain=_fft_band(f,kind,low,high)
    elif method=="fir":
        gain=abs(signal.freqz(coeff,worN=f,fs=1/tr)[1])
    else:
        gain=abs(signal.sosfreqz(coeff,worN=f,fs=1/tr)[1])
    return f,40*np.log10(np.maximum(gain,1e-5))


def filtering(scan,kind,method,low,high,order=4,restore=True,ripple=1,attenuation=40,
              trim_start=0,trim_end=0,taper=False):
    if not scan.uniform():
        raise ValueError("Resample to a uniform clock before frequency filtering.")
    wn,coeff,pad=_filter_design(scan.tr,kind,method,low,high,order,ripple,attenuation)
    if not np.isfinite([trim_start,trim_end]).all() or min(trim_start,trim_end)<0:
        raise ValueError("Trim durations must be finite and nonnegative.")
    start,trim=np.floor(np.array([trim_start,trim_end])/scan.tr+.5).astype(int)
    end=len(scan.time)-trim
    n=end-start
    if n<=max(1,pad):
        raise ValueError(f"Zero-phase filter needs more than {max(1,pad)} samples after trimming.")
    a=scan.image
    out=a.copy()
    edge=min(int(np.floor(2/scan.tr+.5)),n//4) if taper and (trim_start or trim_end) else 0
    weight=np.ones(n)
    if edge>5:
        rise=signal.windows.gaussian(2*edge,(2*edge-1)/5)
        rise/=rise.max()
        weight[:edge],weight[-edge:]=rise[:edge],rise[edge:]
    if method=="fft":
        keep=_fft_band(np.fft.rfftfreq(n,scan.tr),kind,low,high)
    rows=max(1,(32*1024**2)//(max(1,a.shape[1])*n*8*6))
    for z in range(a.shape[2]):
        for row in range(0,a.shape[0],rows):
            span=slice(row,row+rows)
            y=a[span,:,z,start:end]
            level=finite_mean(y,-1)[...,None]
            centered=(y-level)*weight
            valid=np.isfinite(centered).all(axis=-1)
            traces=centered[valid]
            if traces.size:
                if method=="fft":
                    filtered=np.fft.irfft(np.fft.rfft(traces)*keep,n=n)
                elif method=="fir":
                    filtered=signal.filtfilt(coeff,[1.],traces,padlen=pad)
                else:
                    filtered=signal.sosfiltfilt(coeff,traces,padlen=pad)
                if restore:
                    filtered-=filtered.mean(axis=-1,keepdims=True)
                centered[valid]=filtered
            out[span,:,z,start:end]=centered+level if restore else centered
    return scan.derive(out,dict(filter=method,type=kind,cutoffs_Hz=wn,order=order,restore_mean=restore,
                                ripple_db=ripple,attenuation_db=attenuation,trim_seconds=[trim_start,trim_end],
                                taper_trim_edges=bool(taper)))


def smooth(scan,seconds,method,chunk=50000):
    if not np.isfinite(seconds) or seconds<=0 or (method=="Sliding mean" and not scan.uniform()):
        raise ValueError("Use a positive window and a uniform clock for sliding smoothing.")
    n=max(1,int(np.floor(seconds/scan.tr+.5)))
    if n>len(scan.time) or chunk<1:
        raise ValueError("The smoothing window and processing chunk must fit the recording.")
    a=scan.image
    changes={}
    frames=len(scan.time)
    end=frames//n*n
    output_frames=frames if method=="Sliding mean" else end//n
    flattened=np.reshape(a,(-1,frames))
    out=np.empty((len(flattened),output_frames),np.float32)
    for start in range(0,len(flattened),chunk):
        x=flattened[start:start+chunk]
        if method=="Sliding mean":
            valid=np.isfinite(x)
            weights=ndi.uniform_filter1d(valid.astype("f"),n,mode="nearest")
            values=ndi.uniform_filter1d(np.where(valid,x,0),n,mode="nearest")
            out[start:start+chunk]=np.divide(values,weights,out=np.full_like(values,np.nan),where=weights>0)
        else:
            blocks=x[:,:end].reshape(len(x),-1,n)
            reducer=finite_mean if method=="Block mean" else np.nanmedian
            out[start:start+chunk]=reducer(blocks,-1)
    if method!="Sliding mean":
        changes["time"]=scan.time[:end].reshape(-1,n).mean(axis=-1)
        if scan.slice_time is not None:
            changes["slice_time"]=scan.slice_time[:,:end].reshape(a.shape[2],-1,n).mean(axis=-1)
    result=scan.derive(out.reshape(*a.shape[:3],output_frames),{"smoothing":method,"window_frames":n},**changes)
    if changes:
        result.info["TR"]=scan.tr*n
    return result


def quality(scan):
    a=scan.image
    trace=np.nanmean(a,axis=(0,1,2),dtype=np.float64)
    dvars=np.zeros(len(trace))
    for k in range(1,len(trace)):
        diff=a[...,k]-a[...,k-1]
        dvars[k]=np.sqrt(np.nanmean(diff**2))
    return trace,dvars


def _scrubbing_metric(image,metric,mask,progress):
    if mask is None:
        mean=np.mean(image,axis=-1)
        mx=np.max(mean)
        mask=(mean>.05*mx) if np.isfinite(mx) and mx>0 else np.ones(mean.shape,bool)
    if image.flags.f_contiguous:
        return _scrubbing_metric_contiguous_volumes(image,metric,mask,progress)

    totals=np.zeros(image.shape[-1]-(metric=="DVARS"))
    count=0
    chunk=max(1,(32*1024**2)//(16*np.prod(image.shape[1:])))
    for start in range(0,len(image),chunk):
        stop=min(start+chunk,len(image))
        slab=image[start:stop]
        selected=slab[mask[start:stop]&np.isfinite(slab).all(-1)]
        count+=len(selected)
        if metric=="DVARS":
            delta=np.subtract(selected[:,1:],selected[:,:-1],dtype=float)
            np.square(delta,out=delta)
            totals+=delta.sum(0)
        else:
            totals+=selected.sum(0,dtype=float)
        if progress:
            progress(.08+.60*stop/len(image),f"Measuring {metric}")
    if not count:
        raise ValueError("No complete traces in the scrubbing mask.")
    return np.r_[np.nan,np.sqrt(totals/count)] if metric=="DVARS" else totals/count


def _scrubbing_metric_contiguous_volumes(image,metric,mask,progress):
    n=image.shape[-1]
    flat=image.reshape(-1,n,order="F")
    valid=mask.ravel(order="F").copy()
    chunk=max(1,(32*1024**2)//(16*len(flat)))
    for start in range(0,n,chunk):
        valid&=np.isfinite(flat[:,start:start+chunk]).all(1)
    if not valid.any():
        raise ValueError("No complete traces in the scrubbing mask.")
    values=np.empty(n)
    dvars=metric=="DVARS"
    for start in range(0,n,chunk):
        stop=min(start+chunk,n)
        if dvars:
            first=max(0,start-1)
            block=flat[:,first:stop][valid]
            delta=np.subtract(block[:,1:],block[:,:-1],dtype=float)
            np.square(delta,out=delta)
            values[max(1,start):stop]=np.sqrt(delta.mean(0))
        else:
            values[start:stop]=flat[:,start:stop][valid].mean(0,dtype=float)
        if progress:
            progress(.08+.60*stop/n,f"Measuring {metric}")
    if dvars:
        values[0]=np.nan
    return values


def scrub(scan,threshold,method,frames=(),metric="DVARS",mask=None,interpolation="linear",
          progress=None,*,qc_folder=None,frame_index_clock=False):
    d=np.zeros(len(scan.time))
    detector=None
    if threshold>0:
        if progress:
            progress(.08,f"Measuring {metric}")
        d=_scrubbing_metric(scan.image,metric,mask,progress)
        med=np.nanmedian(d)
        scale=np.nanmedian(abs(d-med))
        cutoff=med+threshold*scale
        bad=d>cutoff
        detector=(metric,d,cutoff)
    else:
        bad=np.zeros(len(d),bool)
    ids=np.asarray(frames,int)-1
    if np.any((ids<0)|(ids>=len(d))):
        raise ValueError("Frame indices start at 1 and must lie in the scan.")
    bad[ids]=True
    good=~bad
    if good.sum()<2:
        raise ValueError("Keep at least two frames.")
    changes={}
    if method=="Remove":
        if progress:
            progress(.80,f"Removing {bad.sum()} flagged frames")
        out=scan.image[...,good]
        changes=dict(time=scan.time[good],slice_time=None if scan.slice_time is None else scan.slice_time[:,good])
    elif interpolation=="linear" or frame_index_clock:
        out=_interpolate_flagged(scan.image,bad,None if frame_index_clock else scan.clock,progress)
    else:
        out=scan.image.copy()
        for z in range(out.shape[2]):
            if progress:
                progress(.70+.25*z/out.shape[2],f"Interpolating flagged frames: slice {z+1} of {out.shape[2]}")
            t=scan.clock(z)
            plane=out[:,:,z]
            if bad.any():
                retained=plane[...,good]
                plane[...,bad]=interp1d(t[good],retained,kind=interpolation,axis=-1,bounds_error=False,
                    fill_value=(retained[...,0],retained[...,-1]),assume_sorted=True,copy=False)(t[bad])
    result=scan.derive(out,{"scrub":method,"threshold":threshold,"frames_one_based":(np.flatnonzero(bad)+1).tolist()},**changes)
    _save_motion_qc(qc_folder,scan,result,bad,method,progress,detector=detector)
    return result

def reject_frames(scan,k=3,direction="Both",method="Interpolate",progress=None,qc_folder=None):
    from .frame_qc import frame_limits, frame_signal

    if not np.isfinite(k) or k<=0:
        raise ValueError("Sigma threshold must be positive.")
    if progress:
        progress(.08,"Measuring the global intensity of each frame")
    global_signal,_=frame_signal(scan.image)
    _,_,_,bad=frame_limits(global_signal,k,direction)
    result=scrub(scan,0,method,np.flatnonzero(bad)+1,progress=progress,frame_index_clock=True)
    result.info["history"][-1].update(frame_rejection_sigma=k,direction=direction)
    _save_motion_qc(qc_folder,scan,result,bad,method,progress,rejection=(k,direction),original=global_signal)
    return result


def _interpolate_flagged(image,bad,clock,progress):
    """Fetch only the retained neighbours needed to replace flagged frames."""
    out=image.copy()
    if not bad.any():
        return out
    kept=np.flatnonzero(~bad)
    first,last=kept[[0,-1]]
    targets=np.flatnonzero(bad[first:last])+first
    right=np.searchsorted(kept,targets)
    left,right=kept[right-1],kept[right]
    if clock is None:
        # Frame rejection uses the original MATLAB arithmetic on frame indices.
        weights=(targets-left)/(right-left)
    chunk=max(1,(16*1024**2)//(8*image.shape[0]*image.shape[1]))
    for z in range(image.shape[2]):
        if progress:
            progress(.70+.25*z/image.shape[2],f"Interpolating flagged frames: slice {z+1} of {image.shape[2]}")
        source=image[:,:,z]
        plane=out[:,:,z]
        if clock is not None:
            t=clock(z)
        plane[...,:first]=source[...,first,None]
        plane[...,last+1:]=source[...,last,None]
        for start in range(0,len(targets),chunk):
            batch=slice(start,start+chunk)
            before=source[...,left[batch]]
            after=source[...,right[batch]]
            if clock is None:
                delta=np.subtract(after,before,dtype=float)
                replacement=before+weights[batch]*delta
            else:
                dt=t[right[batch]]-t[left[batch]]
                slope=(after-before)/dt
                replacement=before+slope*(t[targets[batch]]-t[left[batch]])
            plane[...,targets[batch]]=replacement
    return out


def _save_motion_qc(folder,scan,result,bad,method,progress,*,rejection=None,original=None,detector=None):
    """Report the actual changes on the original acquisition clock."""
    for key in ("frame_qc_saved","frame_qc_error"):
        result.info.pop(key,None)
    if folder is None:
        return
    from .frame_qc import frame_signal, save_comparison

    if progress:
        progress(.95,"Exporting before/after QC as PNG and PDF")
    try:
        if original is None:
            original,_=frame_signal(scan.image)
        after=original.copy()
        if method=="Remove":
            after[bad]=np.nan
        elif bad.any():
            after[bad],_=frame_signal(result.image,indices=np.flatnonzero(bad))
        if rejection is None:
            save_comparison(folder,scan.time,original,after=after,method=method,flagged=bad,detector=detector)
        else:
            save_comparison(folder,scan.time,original,*rejection,after=after,method=method)
        result.info["frame_qc_saved"]=str(folder)
    except (OSError,ValueError,RuntimeError) as exc:
        result.info["frame_qc_error"]=str(exc)
