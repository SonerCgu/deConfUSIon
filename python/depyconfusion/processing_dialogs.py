"""Compact MATLAB-style dialogs for processing settings."""
import tkinter as tk
from tkinter import ttk, messagebox
import numpy as np
from scipy import signal
from matplotlib.figure import Figure
from .dialogs import BG, MUTED, TEXT, TEAL, settings_fields
from .layout import center_dialog


def popup(parent,title,w,h):
    win=tk.Toplevel(parent)
    win.title(title)
    win.transient(parent)
    win.configure(bg=BG)
    center_dialog(win,parent,w,h)
    win.bind("<Escape>",lambda _:win.destroy())
    return win


def choices(parent,title,buttons,default=None):
    win=popup(parent,title,760 if len(buttons)>3 else 670,255)
    ttk.Label(win,text=title,font=("Arial",19,"bold"),foreground=TEAL).pack(anchor="w",padx=20,pady=(19,12))
    row=ttk.Frame(win,padding=(18,10))
    row.pack(fill="both",expand=True)
    results=[]
    def select(label):
        results.append(label)
        win.destroy()
    for i,(label,description) in enumerate(buttons):
        row.columnconfigure(i,weight=1,uniform="choice")
        frame=ttk.Frame(row,padding=7,style="Panel.TFrame")
        frame.grid(row=0,column=i,sticky="nsew",padx=4)
        control=ttk.Button(frame,text=label,command=lambda name=label:select(name),
                           style="Start.TButton" if label==default else "Control.TButton")
        control.pack(fill="x",ipady=7)
        if label==default:
            control.focus_set()
        wrap=155 if len(buttons)>3 else 185 if len(buttons)==3 else 265
        ttk.Label(frame,text=description,wraplength=wrap,justify="left",style="Panel.TLabel").pack(fill="x",pady=8)
    ttk.Button(win,text="Cancel",style="Danger.TButton",command=win.destroy).pack(anchor="e",padx=20,pady=(0,12))
    win.grab_set()
    parent.wait_window(win)
    return results[0] if results else None


def footer(win,action,run,left=()):
    row=ttk.Frame(win,padding=(17,9))
    row.pack(side="bottom",fill="x")
    ttk.Button(row,text="Cancel",style="Danger.TButton",command=win.destroy).pack(side="right")
    ttk.Button(row,text=action,style="Start.TButton",command=run).pack(side="right",padx=8)
    for title,callback in left:
        ttk.Button(row,text=title,style="Control.TButton",command=callback).pack(side="left",padx=4)


def filter_dialog(parent,scan):
    from .review import canvas_for
    from .processing import filter_response
    tr=scan.tr
    n=len(scan.time)
    nyq=.5/tr
    families={"Butterworth":"butter","Chebyshev I":"cheby1","Chebyshev II":"cheby2","Elliptic":"ellip","FIR (Hamming)":"fir","FFT (strict bins)":"fft"}
    kinds={"Band-pass":"bandpass","Low-pass":"lowpass","High-pass":"highpass","Band-stop":"bandstop"}
    fields=[("Filter type","Band-pass",tuple(kinds)),("Filter family","Butterworth",tuple(families)),
            ("Order / prototype",min(4,max(1,(n-1)//6))),("Low cutoff (Hz)",min(.001,.2*nyq)),
            ("High cutoff (Hz)",.8*nyq),("Final passband ripple (dB)",.5),("Final stopband attenuation (dB)",60.),
            ("Trim start (s)",0.),("Trim end (s)",0.)]
    win=popup(parent,"Temporal Filtering Setup",1090,710)
    ttk.Label(win,text="Temporal filtering",font=("Arial",19,"bold"),foreground=TEAL).pack(pady=(15,5))
    ttk.Label(win,text=f"TR {tr:g} s  ·  Fs {1/tr:.6g} Hz  ·  Nyquist {nyq:.6g} Hz  ·  {n} samples").pack()
    result=[]
    saved=tk.BooleanVar(win,value=True)
    restore=tk.BooleanVar(win,value=True)
    taper=tk.BooleanVar(win,value=True)
    opts=ttk.Frame(win,padding=(16,8))
    def read_options():
        k,m,order,lo,hi,ripple,att,a,b=read()
        if min(a,b)<0 or not np.isfinite([a,b]).all() or int(np.floor(a/tr+.5))+int(np.floor(b/tr+.5))>=n:
            raise ValueError("Check trimming. The interval must retain acquired frames.")
        return kinds[k],families[m],lo,hi,order,restore.get(),ripple,att,a,b,taper.get()
    def response(settings):
        if not scan.uniform():
            raise ValueError("Resample to a uniform clock before frequency filtering.")
        trimmed=int(np.floor(settings[8]/tr+.5))+int(np.floor(settings[9]/tr+.5))
        return filter_response(tr,*settings[:5],*settings[6:8],samples=n-trimmed)
    def run():
        try:
            settings=read_options()
            response(settings)
        except ValueError as exc:
            messagebox.showerror("Temporal filtering",str(exc),parent=win)
            return
        result.extend((settings,saved.get()))
        win.destroy()
    def reset():
        for label,value,*_ in fields:
            variables[label].set(value)
        restore.set(True); taper.set(True); saved.set(True)
    footer(win,"RUN FILTERING",run,(("Reset defaults",reset),))
    opts.pack(side="bottom",fill="x")
    for title,var in (("Preserve voxel mean",restore),("Taper trim edges",taper),("Save QC plots",saved)):
        ttk.Checkbutton(opts,text=title,variable=var).pack(side="left",padx=14)
    content=ttk.Frame(win,padding=12)
    content.pack(fill="both",expand=True)
    left=ttk.LabelFrame(content,text="Filter settings",padding=9)
    left.pack(side="left",fill="y",padx=(0,8))
    right=ttk.LabelFrame(content,text="Response and interpretation",padding=10)
    right.pack(side="left",fill="both",expand=True)
    variables={}
    read=settings_fields(left,fields,variables=variables,compact=True)
    caption=tk.StringVar(win)
    ttk.Label(right,textvariable=caption,wraplength=420,foreground=MUTED).pack(anchor="w",pady=(0,6))
    fig=Figure(figsize=(4.5,2.5),facecolor=BG,layout="constrained")
    ax=fig.add_subplot()
    canvas=canvas_for(fig,right)
    def refresh(*_):
        try:
            v=read_options()
            f,gain=response(v)
            caption.set("The two-pass response is zero phase. Preserve voxel mean restores the original DC level.")
        except (ValueError,TypeError) as exc:
            caption.set(str(exc))
            return
        ax.clear()
        ax.plot(f,gain,color="#4bc5fa",lw=2)
        ax.set(xlabel="Frequency (Hz)",ylabel="Final gain (dB)",ylim=(-100,5),xlim=(0,nyq))
        ax.set_facecolor("#14202c")
        ax.tick_params(colors=TEXT)
        ax.xaxis.label.set_color(TEXT); ax.yaxis.label.set_color(TEXT)
        ax.grid(alpha=.3)
        canvas.draw_idle()
    for var in variables.values():
        var.trace_add("write",refresh)
    refresh()
    win.grab_set()
    parent.wait_window(win)
    return result or None


def temporal_dialog(parent,scan):
    n=len(scan.time)
    tr=scan.tr
    ops=("Sliding temporal smoothing","Block averaging / subsampling","Resample to a uniform clock")
    fields=[("Operation",ops[0],ops),("Smoothing window (s)",min(60.,tr*n)),("Subsampling factor (frames)",min(50,n)),
            ("Block method","Mean",("Mean","Median")),("Memory chunk (voxels)",50000),("Uniform output TR (s)",tr)]
    win=popup(parent,"Temporal Interpolation",900,585)
    ttk.Label(win,text="Temporal Interpolation",font=("Arial",19,"bold"),foreground=TEAL).pack(anchor="w",padx=20,pady=(16,6))
    ttk.Label(win,text=f"Input: {n} volumes   ·   TR: {tr:g} s   ·   Total time: {n*tr/60:.2f} min").pack(anchor="w",padx=20)
    variables={};result=[]
    def reset(mode=0):
        for label,value,*_ in fields:
            variables[label].set(value)
        variables["Operation"].set(ops[mode])
    def run():
        try:
            v=read()
            if min(*v[1:3],*v[4:])<=0 or not np.isfinite([v[1],v[2],v[4],v[5]]).all() or (
                v[0]==ops[0] and int(np.floor(v[1]/tr+.5))>n) or (v[0]==ops[1] and v[2]>n):
                raise ValueError("Use positive settings and a window or block that fits this recording.")
        except ValueError as exc:
            messagebox.showerror("Temporal Interpolation",str(exc),parent=win)
            return
        result.extend(v);win.destroy()
    footer(win,"RUN PROCESSING",run,(("Smooth 60 s",lambda:reset(0)),("Subsample n=50",lambda:reset(1)),("Reset defaults",reset)))
    summary=tk.StringVar(win)
    ttk.Label(win,textvariable=summary,foreground=TEAL,padding=12).pack(side="bottom",fill="x")
    box=ttk.LabelFrame(win,text="Processing settings",padding=18)
    box.pack(fill="both",expand=True,padx=19,pady=12)
    read=settings_fields(box,fields,variables=variables)
    def refresh(*_):
        try:
            mode,sec,block,stat,chunk,target=read()
            text={ops[0]:f"Window {sec:g} s · {max(1,int(np.floor(sec/tr+.5)))} frames · {n} output volumes",
                  ops[1]:f"{stat} per block · {n//max(block,1)} output volumes · TR {tr*block:g} s",
                  ops[2]:f"Uniform acquired-time grid · output TR {target:g} s"}[mode]
            summary.set(text+f"   ·   {chunk:,} voxels per smoothing chunk")
        except (ValueError,OverflowError):
            summary.set("Enter valid numeric settings.")
    for var in variables.values():
        var.trace_add("write",refresh)
    refresh()
    win.grab_set()
    parent.wait_window(win)
    return result or None


def drift_dialog(parent,scan,fields,extra):
    win=popup(parent,"Signal Drift Compensation",1120,760)
    ttk.Label(win,text="SIGNAL DRIFT COMPENSATION",font=("Arial",19,"bold"),foreground=TEXT).pack(anchor="w",padx=20,pady=13)
    methods=list(fields[0][2])
    visible=[*extra,*methods]
    method=tk.StringVar(win,value=visible[0])
    result=[]
    def run():
        try:
            values=read()
        except ValueError as exc:
            messagebox.showerror("Drift compensation",str(exc),parent=win)
            return
        result.extend([method.get(),*values]);win.destroy()
    footer(win,"RUN",run)
    base=ttk.LabelFrame(win,text="Always applied",padding=10)
    base.pack(side="bottom",fill="x",padx=18)
    read_base=settings_fields(base,[*fields[1:3],fields[8]],compact=True)
    ttk.Label(base,text=f"Run: {len(scan.time)} frames  ·  TR {scan.tr:g} s").grid(row=0,column=2,sticky="w")
    body=ttk.Frame(win,padding=14)
    body.pack(fill="both",expand=True)
    left=ttk.LabelFrame(body,text="Method",padding=8)
    left.pack(side="left",fill="y",padx=(0,9))
    right=ttk.LabelFrame(body,text="Details",padding=12)
    right.pack(side="left",fill="both",expand=True)
    title=tk.StringVar(win)
    description=tk.StringVar(win)
    descriptions={
        "Task GLM":"Fit repeated event timing, protected task effects and nuisance trends on the acquired clock.",
        "PACAP response":"Protect the early injection response and fit the delayed drift component separately.",
        "Injection GLM":"Fit a specified response interval jointly with a polynomial drift term.",
        "CompCor":"Estimate and regress nuisance components from the selected voxel source.",
        "Anchor":"Fit the drift using observations in the baseline and tail anchor windows.",
        "Vehicle subtraction":"Use an aligned absolute-power vehicle scan on the same anatomical grid.",
        "Robust spline":"Estimate a piecewise trend with outlier down-weighting.",
        "Robust polynomial":"Fit a polynomial with outlier down-weighting.",
        "Baseline only":"Estimate a trend during baseline and extrapolate it.",
        "Polynomial":"Fit and remove a polynomial trend over the analyzed run.",
        "DCT":"Use low-frequency cosine terms to model and remove drift.",
        "Reference ROI":"Regress the time course from the selected nuisance ROI.",
    }
    ttk.Label(right,textvariable=title,font=("Arial",16,"bold"),foreground=TEAL).pack(anchor="w",pady=6)
    ttk.Label(right,textvariable=description,wraplength=525,foreground=MUTED).pack(anchor="w",pady=(0,7))
    panel=ttk.Frame(right)
    panel.pack(fill="both",expand=True)
    from .dialogs import scroll_settings
    details=scroll_settings(panel)
    detail_fields=[*fields[3:8],*fields[9:]]
    read_detail=settings_fields(details,detail_fields,compact=True)
    by_method={
        "Anchor":(0,1,2), "Baseline only":(2,), "CompCor":(5,6), "DCT":(3,),
        "Injection GLM":(2,7,8), "Polynomial":(2,), "Robust polynomial":(2,4), "Robust spline":(3,4),
    }
    def read():
        a,b,restore=read_base()
        detail=read_detail()
        return [a,b,*detail[:5],restore,*detail[5:]]
    def choose(key):
        method.set(key)
        title.set(key)
        description.set(descriptions[key])
        shown=by_method.get(key,())
        for widget in details.winfo_children():
            row=int(widget.grid_info()["row"]) if widget.grid_info().get("row") is not None else widget.setting_row
            widget.setting_row=row
            if row in shown:
                widget.grid()
            else:
                widget.grid_remove()
        for label,button in buttons.items():
            button.configure(style="Start.TButton" if label==key else "Control.TButton")
        if key in extra:
            panel.pack_forget()
        else:
            panel.pack(fill="both",expand=True)
    buttons={}
    for key in visible:
        b=ttk.Button(left,text=key,command=lambda k=key:choose(k))
        b.pack(fill="x",pady=1)
        buttons[key]=b
    choose(visible[0])
    win.grab_set()
    parent.wait_window(win)
    return result or None
