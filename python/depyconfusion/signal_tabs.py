"""Nonmodal SCM and video tools. Each open tab owns its dataset and display state."""
import tkinter as tk
from tkinter import ttk, filedialog
from pathlib import Path
import tempfile
import os
import re
from collections import OrderedDict
import numpy as np
from scipy.ndimage import gaussian_filter
from matplotlib.figure import Figure
from matplotlib.backends.backend_tkagg import FigureCanvasTkAgg
from . import processing as pp, io
from .dialogs import BG, TEXT, MUTED, TEAL
from .layout import sidebar
from matplotlib.colors import ListedColormap
from .roi_display import HoverTrace, roi_box, roi_color, style_time_axis


def initial_windows(scan):
    clocks=[scan.clock(z) for z in range(scan.image.shape[2])]
    lo=min(t[0] for t in clocks)
    hi=max(t[-1] for t in clocks)
    def usable(a,b):
        if not lo<=a<b<=hi:
            return False
        return all(np.any((t>=a)&(t<=b)) for t in clocks)
    def choose(a,b,first,last):
        if usable(a,b):
            return a,b
        a,b=lo+first*(hi-lo),lo+last*(hi-lo)
        if usable(a,b):
            return a,b
        return lo,max(lo+scan.tr,hi)
    return (*choose(30,240,0,.2),*choose(840,900,.65,1))


def window_mean(scan,start,end):
    slices=pp.windows(scan,start,end)
    out=np.empty(scan.image.shape[:3],np.float32)
    for z,sl in enumerate(slices):
        block=scan.image[:,:,z,sl]
        # Bound temporary masks even with thousands of frames on a plane.
        rows=max(1,(16*1024**2)//max(1,block.shape[1]*block.shape[2]*4))
        for y in range(0,len(block),rows):
            out[y:y+rows,:,z]=pp.finite_mean(block[y:y+rows],-1)
    return out


def relative(signal,baseline,units):
    denom=baseline if units=="power" else 100.+baseline
    valid=np.isfinite(denom)&(denom>(0 if units=="power" else np.sqrt(np.finfo(np.float32).eps)))
    return np.divide(100.*(signal-baseline),denom,out=np.full_like(signal,np.nan,dtype=np.float32),where=valid)


def underlay_image(frame,standard):
    a=np.where(np.isfinite(frame),frame,0).astype(float)
    if not standard:
        lo,hi=np.percentile(a,(1,99))
        return np.clip((a-lo)/max(hi-lo,1e-12),0,1)
    a=(a-a.min())*(1+2*np.arange(len(a))[:,None]/len(a))
    a/=max(a.max(),1e-12)
    med=np.clip(np.median(a),np.finfo(float).eps,1)
    a=a**(-1/np.log2(med) if med<1 else 1)
    x=(np.clip((a-.40)/.40,0,1)*.5+.10)**(1/1.10)
    detail=x-gaussian_filter(x,1.55,mode="nearest",truncate=2.)
    x=np.clip(x+4.5*(1-np.exp(-2.5))*.35*np.tanh(detail/.35),0,1)
    curve=lambda v: np.tanh(5*(v-.48))
    tone=np.clip((curve(x)-curve(0))/(curve(1)-curve(0)),0,1)
    return .6*x+.4*(.92*tone+.08*np.sqrt(tone))


def smooth_signal(plane,sigma):
    if not sigma:
        return plane
    valid=np.isfinite(plane)
    weights=gaussian_filter(valid.astype("f"),sigma,mode="nearest")
    total=gaussian_filter(np.where(valid,plane,0),sigma,mode="nearest")
    return np.divide(total,weights,out=np.full_like(plane,np.nan),where=valid&(weights>0))

def overlay(raw,sign,threshold,ramp,opacity):
    visible=raw>0 if sign=="Positive only" else raw<0 if sign=="Negative only" else raw!=0
    visible=visible & np.isfinite(raw) & (abs(raw)>=threshold)
    values=np.abs(raw) if sign=="Negative only" else raw
    low=max(threshold,ramp[0])
    high=ramp[1] if ramp[1]>low else np.max(abs(raw[visible]),initial=low)
    weight=np.nan_to_num(np.clip((abs(raw)-low)/max(high-low,1e-8),0.,1.))
    if sign!="Positive only":
        weight=.20+.80*weight
    return values,weight*visible*opacity


def scroll_canvas(canvas,change):
    widget=canvas.get_tk_widget()
    def wheel(event):
        steps=int(event.delta/120) or int(np.sign(event.delta))
        if steps:
            change(-steps)
        return "break"
    widget.bind("<MouseWheel>",wheel)
    canvas.mpl_connect("scroll_event",lambda event:change(-(int(event.step) or (1 if event.button=="up" else -1))))


def release_canvas(canvas):
    widget=canvas.get_tk_widget()
    idle=getattr(canvas,"_idle_draw_id",None)
    if idle:
        widget.after_cancel(idle)
        canvas._idle_draw_id=None


class SignalTab:
    def __init__(self,studio,kind,source_tool=None):
        self.studio,self.kind=studio,kind
        self.scan=source_tool.scan if source_tool else studio.current
        self.maps=source_tool.maps if source_tool else studio.maps
        self.brain_mask=source_tool.brain_mask if source_tool else studio.mask
        self.mask=source_tool.mask if source_tool else studio.overlay_mask if studio.overlay_mask is not None else studio.mask
        self.labels=source_tool.labels if source_tool else studio.labels
        self.region_names=source_tool.region_names if source_tool else studio.atlas_names
        self.atlas_lines=tk.BooleanVar(value=studio.labels is not None)
        self.use_mask=tk.BooleanVar(value=True)
        self.show_colorbar=tk.BooleanVar(value=True)
        self.under_gain=tk.DoubleVar(value=1.)
        self.under_gamma=tk.DoubleVar(value=1.)
        self.reg_name=None
        self.marked={}
        self.fixed_curves={}
        self.marked_artists=[]
        self.roi_colors={}
        self.apply_timer=None
        self.apply_again=False
        self.applied_key=None
        self.mean_cache=OrderedDict()
        self.median_underlay=None
        self.roi_width=tk.IntVar(value=10)
        self.hover_enabled=tk.BooleanVar(value=kind=="SCM GUI")
        self.hover_timer=None
        self.hover_pending=None
        self.hover_trace=None
        self.mean=source_tool.mean if source_tool else studio.mean
        self.project=source_tool.project if source_tool else studio.project
        self.label=source_tool.label if source_tool else studio.datasets[studio.active_index][0]
        self.page=ttk.Frame(studio.tabs,padding=8)
        self.job=self.timer=self.poll_id=None
        self.saving_job=None
        self.closed=False
        self.base=self.map=self.under=None
        self.last_key=None
        self.applied=None
        self.external=None
        self.bg_key=None
        self.bg_plane=None
        self.roi=None
        self.z=tk.IntVar(value=source_tool.z.get() if source_tool else (self.scan.image.shape[2]+1)//2)
        self.frame=tk.IntVar(value=1)
        self.rate=tk.DoubleVar(value=10.)
        self.loop=tk.BooleanVar(value=False)
        self.opacity=tk.DoubleVar(value=1.)
        self.limit=tk.StringVar(value="30" if kind=="SCM GUI" else "100")
        self.sign=tk.StringVar(value="Positive only")
        self.ramp=[tk.StringVar(value=v) for v in (("5","10") if kind=="SCM GUI" else ("-20","20"))]
        self.threshold=tk.StringVar(value="0")
        self.sigma=tk.StringVar(value="0")
        self.signal_sigma=0.
        self.palette=tk.StringVar(value="Auto by sign")
        self.spatial_scale=None
        self.scale_artist=None
        warm=studio.palettes["Blackbody"]
        cold=studio.palettes["Winter brain"]
        self.luts={"Positive only":warm,"Negative only":cold,"Positive + negative":ListedColormap(
            np.vstack((cold(np.linspace(1,0,128)),warm(np.linspace(0,1,128)))))}

        self.source=tk.StringVar(value="Recommended standard")
        self.note=tk.StringVar()
        times=source_tool.applied if source_tool and source_tool.applied else initial_windows(self.scan)
        self.windows=[tk.StringVar(value=f"{t:.10g}") for t in times]
        if source_tool:
            self.external=source_tool.external
            self.use_mask.set(source_tool.use_mask.get())
            self.sign.set(source_tool.sign.get())
            self.opacity.set(source_tool.opacity.get())
        self.build()
        if source_tool and source_tool.under is not None:
            current=source_tool.source.get()
            self.underlays[current]=source_tool.under
            self.underbox.configure(values=list(self.underlays))
            self.source.set(current)
        for value in self.windows[:2 if kind=="Video GUI" else 4]+[self.sigma]:
            value.trace_add("write",self.queue_apply)

    def build(self):
        pane=self.page
        pane.columnconfigure(0,weight=1)
        pane.rowconfigure(0,weight=1)
        self.build_controls(pane)
        video=self.kind=="Video GUI"
        right=ttk.Frame(pane)
        right.grid(row=0,column=0,sticky="nsew")
        right.columnconfigure(0,weight=1)
        right.rowconfigure(0,weight=1)
        self.fig=Figure(figsize=(7,5),facecolor=BG)
        self.ax,self.trace=self.fig.subplots(2,1,gridspec_kw={"height_ratios":[3.4,1]})
        self.fig.subplots_adjust(left=.095,right=.94,bottom=.10,top=.94,hspace=.32)
        self.ax.set_axis_off()
        style_time_axis(self.trace)
        from matplotlib.ticker import FuncFormatter
        self.trace.xaxis.set_major_formatter(FuncFormatter(lambda value,_:f"{value/60:.3g}"))
        self.trace.set_xlabel("Time (min)",color=TEXT)
        self.trace.set_ylabel("PSC (%)",color=TEXT)
        self.canvas=FigureCanvasTkAgg(self.fig,master=right)
        self.canvas.get_tk_widget().grid(row=0,column=0,sticky="nsew")
        scroll_canvas(self.canvas,self.move_slice)
        self.canvas.mpl_connect("key_press_event",self.key)
        self.canvas.mpl_connect("button_press_event",self.click)
        if not video:
            self.canvas.mpl_connect("motion_notify_event",self.hover)
        row=ttk.Frame(right)
        row.grid(row=1,column=0,sticky="ew",pady=4)
        self.slider(row,"Slice",self.z,self.scan.image.shape[2],self.change_slice)
        if self.kind=="Video GUI":
            self.slider(row,"Frame",self.frame,self.scan.image.shape[-1],self.render)
            row=ttk.Frame(right)
            row.grid(row=2,column=0,sticky="ew")
            self.play=ttk.Button(row,text="Play",style="Start.TButton",command=self.toggle)
            self.play.pack(side="left")
            ttk.Button(row,text="Replay",style="Start.TButton",command=self.replay).pack(side="left",padx=4)
            ttk.Label(row,text="Frames/s").pack(side="left")
            ttk.Spinbox(row,from_=1,to=60,width=5,textvariable=self.rate).pack(side="left",padx=4)
            ttk.Checkbutton(row,text="Loop",variable=self.loop).pack(side="left")
        self.layer=self.back=self.line=self.marker=self.legend=self.boundaries=None
        self.boundary_key=None
        self.bands=[]

    def build_controls(self,pane):
        video=self.kind=="Video GUI"
        side,footer=sidebar(pane,"#152432",column=1,fraction=.35,panel=True,fixed_footer=True)
        self.range_inputs={}
        ttk.Label(side,text="Video Controls" if video else "SCM Controls",style="Panel.TLabel",
                  font=("Arial",17,"bold"),foreground="#bdeaf4").pack(anchor="w",pady=(0,5))
        modes=ttk.Notebook(side)
        modes.pack(fill="x")
        signal=ttk.Frame(modes,padding=10) if video else None
        overlay_tab=ttk.Frame(modes,padding=10)
        under=ttk.Frame(modes,padding=10)
        if video:
            modes.add(signal,text="Video / Mask")
            modes.add(under,text="Underlay")
            modes.add(overlay_tab,text="Overlay")
        else:
            modes.add(overlay_tab,text="Overlay")
            modes.add(under,text="Underlay")
        overlay_tab.columnconfigure(1,weight=1)
        under.columnconfigure(1,weight=1)

        def label(parent,text):
            return ttk.Label(parent,text=text,font=("Arial",12,"bold"),foreground="#d5e8f4")
        def ctrl(parent,text,fn,style="Control.TButton"):
            return ttk.Button(parent,text=text,style=style,command=fn)
        def pair(parent,row,left,right):
            bar=ttk.Frame(parent)
            bar.grid(row=row,column=0,columnspan=2,sticky="ew",pady=3)
            for i,(text,fn,style) in enumerate((left,right)):
                bar.columnconfigure(i,weight=1,uniform="pair")
                ctrl(bar,text,fn,style).grid(row=0,column=i,sticky="ew",padx=(0,4) if not i else 0)
        def entry(parent,row,title,var,callback):
            label(parent,title).grid(row=row,column=0,sticky="w",pady=4,padx=(0,5))
            widget=ttk.Entry(parent,width=8,textvariable=var,font=("Arial",14))
            widget.grid(row=row,column=1,sticky="e",ipady=3,pady=4)
            widget.bind("<Return>",callback)
            widget.bind("<FocusOut>",callback)
            return widget

        row=0
        if not video:
            label(overlay_tab,"ROI size (px)").grid(row=row,column=0,sticky="w")
            scale=ttk.Scale(overlay_tab,from_=1,to=150,style="Studio.Horizontal.TScale",
                            command=lambda v:self.roi_width.set(round(float(v))))
            scale.set(self.roi_width.get())
            scale.grid(row=row,column=1,sticky="ew",padx=(0,55))
            size=ttk.Spinbox(overlay_tab,from_=1,to=150,width=4,textvariable=self.roi_width,font=("Arial",13),command=self.preview_roi)
            size.grid(row=row,column=1,sticky="e",ipady=2)
            self.roi_width.trace_add("write",lambda *_:self.preview_roi())
            row+=1
            label(overlay_tab,"Add ROI by center (x y)").grid(row=row,column=0,sticky="w",pady=3)
            coords=ttk.Frame(overlay_tab)
            coords.grid(row=row,column=1,sticky="ew")
            self.roi_xy=tk.StringVar()
            xy=ttk.Entry(coords,textvariable=self.roi_xy,font=("Arial",13),width=10)
            xy.pack(side="left",expand=True,fill="x",ipady=3)
            xy.bind("<Return>",lambda _:self.studio.guarded(self.add_xy)())
            ctrl(coords,"Add ROI",self.studio.guarded(self.add_xy)).pack(side="right",padx=(4,0))
            row+=1
        self.base_label=tk.StringVar(value="Baseline source…")
        if self.scan.units=="power":
            pair(overlay_tab,row,("Baseline source…",self.studio.guarded(self.reference),"Control.TButton"),
                 ("Reset local baseline",self.reset_reference,"Control.TButton"))
            row+=1
        for title,a,b in (("Baseline window (s)",0,1),("Signal window (s)",2,3)):
            if video and a==2:
                break
            label(overlay_tab,title).grid(row=row,column=0,sticky="w",pady=4,padx=(0,6))
            field=self.make_range_entry(overlay_tab,title,self.windows[a],self.windows[b])
            field.grid(row=row,column=1,sticky="e",ipady=4,pady=4)
            row+=1
        label(overlay_tab,"Overlay alpha (%)").grid(row=row,column=0,sticky="w",pady=4)
        scale=ttk.Scale(overlay_tab,style="Studio.Horizontal.TScale",from_=0,to=1,variable=self.opacity,command=self.render)
        scale.grid(row=row,column=1,sticky="ew",pady=3)
        row+=1
        for title,var in (("Threshold (abs %)",self.threshold),("Display range (min max)",self.limit)):
            entry(overlay_tab,row,title,var,lambda _:self.render())
            row+=1
        label(overlay_tab,"Signal sign display").grid(row=row,column=0,sticky="w",pady=4)
        signs=ttk.Combobox(overlay_tab,values=list(self.luts),textvariable=self.sign,state="readonly",font=("Arial",13))
        signs.grid(row=row,column=1,sticky="ew",ipady=2)
        signs.bind("<<ComboboxSelected>>",self.render)
        row+=1
        for i,var in enumerate(self.ramp):
            entry(overlay_tab,row,"Mod min (abs %)" if not i else "Mod max (abs %)",var,lambda _:self.render())
            row+=1
        label(overlay_tab,"Colormap").grid(row=row,column=0,sticky="w",pady=4)
        palettes=ttk.Combobox(overlay_tab,values=("Auto by sign",*self.studio.palettes),textvariable=self.palette,
                              state="readonly",font=("Arial",13))
        palettes.grid(row=row,column=1,sticky="ew",ipady=2)
        palettes.bind("<<ComboboxSelected>>",self.render)
        row+=1
        entry(overlay_tab,row,"Smoothing sigma (px)",self.sigma,self.apply_from_entry)
        row+=1
        ttk.Checkbutton(overlay_tab,text="Show color scale",variable=self.show_colorbar,
                        command=self.render).grid(row=row,column=0,sticky="w",pady=3)
        ctrl(overlay_tab,"Scale / units…",self.studio.guarded(self.scale_settings)).grid(row=row,column=1,sticky="e",pady=3)
        row+=1
        if not video:
            pair(overlay_tab,row,("Export ROIs (TXT)",self.studio.guarded(self.export_regions),"Control.TButton"),
                 ("Export SCM image",self.studio.guarded(self.save_figure),"Control.TButton"))
            pair(overlay_tab,row+1,("Export time course PNG",self.studio.guarded(self.save_trace_png),"Control.TButton"),
                 ("Export PPT",self.studio.guarded(self.export_ppt),"Control.TButton"))
            pair(overlay_tab,row+2,("Export SCM bundle",self.studio.guarded(self.save_bundle),"Control.TButton"),
                 ("Open SCM bundle",self.studio.guarded(self.load_bundle),"Control.TButton"))
            pair(overlay_tab,row+3,("Save signed map",self.studio.guarded(self.save_map),"Control.TButton"),
                 ("Send ROIs to Studio",self.studio.guarded(self.send_regions),"Control.TButton"))

        self.underlays={"Recommended standard":self.mean,"Mean intensity":self.mean,"Median intensity":None}
        if self.scan.power_underlay is not None:
            self.underlays["Recommended standard"]=self.scan.power_underlay
        for title,arr in (("B-mode",self.studio.bmode),("Atlas",self.studio.anatomy)):
            if arr is not None and arr.shape==self.scan.image.shape[:3]:
                self.underlays[title]=arr
        label(under,"Anatomical underlay").grid(row=0,column=0,columnspan=2,sticky="w",pady=4)
        self.underbox=ttk.Combobox(under,textvariable=self.source,values=list(self.underlays),state="readonly",font=("Arial",14))
        self.underbox.grid(row=1,column=0,columnspan=2,sticky="ew",ipady=3)
        self.underbox.bind("<<ComboboxSelected>>",lambda _:self.apply())
        ctrl(under,"Load external underlay…",self.studio.guarded(self.load_underlay)).grid(row=2,column=0,columnspan=2,sticky="ew",pady=4)
        ctrl(under,"Load LightSuite export…",self.studio.guarded(lambda:self.studio.lightsuite(self))).grid(row=3,column=0,columnspan=2,sticky="ew",pady=4)
        ttk.Checkbutton(under,text="Atlas region boundaries",variable=self.atlas_lines,
                        command=self.render).grid(row=4,column=0,columnspan=2,sticky="w",pady=3)
        for i,(title,var,lo,hi) in enumerate((("Underlay gain",self.under_gain,.1,3.),("Underlay gamma",self.under_gamma,.1,3.)),5):
            label(under,title).grid(row=i,column=0,sticky="w",pady=5)
            ttk.Scale(under,style="Studio.Horizontal.TScale",from_=lo,to=hi,variable=var,command=self.render).grid(row=i,column=1,sticky="ew")
        ctrl(under,"Use clicked atlas region",self.studio.guarded(self.select_region)).grid(row=7,column=0,columnspan=2,sticky="ew",pady=5)
        if video:
            ttk.Label(signal,text="Playback and signal mask",font=("Arial",14,"bold"),foreground=TEAL).pack(anchor="w",pady=5)
            ttk.Checkbutton(signal,text="Restrict signal to mask",variable=self.use_mask,command=self.apply).pack(anchor="w",pady=6)
            ctrl(signal,"Load mask…",self.studio.guarded(self.load_signal_mask)).pack(fill="x",pady=4)
            ctrl(signal,"Draw mask…",self.studio.guarded(self.edit_mask)).pack(fill="x",pady=4)
        else:
            ttk.Checkbutton(under,text="Restrict signal to mask",variable=self.use_mask,
                            command=self.apply).grid(row=8,column=0,columnspan=2,sticky="w",pady=4)
        ttk.Label(footer,textvariable=self.note,style="Panel.TLabel",wraplength=360,foreground=MUTED).pack(fill="x",pady=(0,5))
        action=ttk.Frame(footer,style="Panel.TFrame")
        action.pack(fill="x",pady=(2,0))
        action.columnconfigure(0,weight=1,uniform="bottom");action.columnconfigure(1,weight=1,uniform="bottom")
        if video:
            ctrl(action,"Apply settings",self.apply,"Start.TButton").grid(row=0,column=0,sticky="ew",padx=(0,4),pady=3)
            ctrl(action,"Save MP4…",self.studio.guarded(self.export_video),"Start.TButton").grid(row=0,column=1,sticky="ew",pady=3)
            if self.scan.image.shape[2]>1:
                ctrl(action,"Open 3D Model",self.studio.guarded(self.surface),"Control.TButton").grid(row=1,column=0,columnspan=2,sticky="ew",pady=3)
            ctrl(action,"Export time course…",self.studio.guarded(self.export_trace)).grid(row=2,column=0,sticky="ew",padx=(0,4),pady=3)
            ctrl(action,"Close",lambda:self.studio.close_tab(self.page),"Danger.TButton").grid(row=2,column=1,sticky="ew",pady=3)
        else:
            self.hover_btn=ctrl(action,"",self.flip_hover,"Start.TButton")
            self.hover_btn.grid(row=0,column=0,sticky="ew",pady=3,padx=(0,4))
            self.update_hover_button()
            ctrl(action,"Clear all ROIs",self.clear_regions,"Danger.TButton").grid(row=0,column=1,sticky="ew",pady=3)
            ctrl(action,"Compute SCM",self.apply,"Start.TButton").grid(row=1,column=0,sticky="ew",padx=(0,4),pady=3)
            ctrl(action,"Automatic analysis",self.studio.guarded(self.automatic)).grid(row=1,column=1,sticky="ew",pady=3)
            ctrl(action,"Load mask…",self.studio.guarded(self.load_signal_mask)).grid(row=2,column=0,sticky="ew",padx=(0,4),pady=3)
            ctrl(action,"Draw mask…",self.studio.guarded(self.edit_mask)).grid(row=2,column=1,sticky="ew",pady=3)
            ctrl(action,"Open Video GUI",lambda:self.studio.guarded(lambda:self.studio.open_tool("Video GUI",self),while_busy=True)(),
                 "Start.TButton").grid(row=3,column=0,columnspan=2,sticky="ew",pady=3)
            ctrl(action,"Help",self.studio.guide).grid(row=4,column=0,sticky="ew",padx=(0,4),pady=3)
            ctrl(action,"Close",lambda:self.studio.close_tab(self.page),"Danger.TButton").grid(row=4,column=1,sticky="ew",pady=3)

    def make_range_entry(self,parent,title,start,end):
        shown=tk.StringVar(value=f"{start.get()}–{end.get()}")
        self.range_inputs[title]=shown
        syncing=False
        number=r"(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?"
        pattern=re.compile(rf"^\s*({number})\s*(?:[-–,:]|\s)\s*({number})\s*$")
        def from_entry(*_):
            nonlocal syncing
            if syncing:
                return
            values=pattern.fullmatch(shown.get())
            if values is None:
                return
            syncing=True
            try:
                for variable,value in zip((start,end),values.groups()):
                    if variable.get()!=value:
                        variable.set(value)
            finally:
                syncing=False
        def from_value(*_):
            nonlocal syncing
            if syncing:
                return
            syncing=True
            try:
                shown.set(f"{start.get()}–{end.get()}")
            finally:
                syncing=False
        def commit(event):
            if pattern.fullmatch(shown.get()) is None:
                self.note.set("Use an interval such as 30–60 seconds.")
                return "break"
            return self.apply_from_entry(event)
        shown.trace_add("write",from_entry)
        start.trace_add("write",from_value)
        end.trace_add("write",from_value)
        field=ttk.Entry(parent,width=16,textvariable=shown,font=("Arial",14,"bold"))
        field.bind("<Return>",commit)
        field.bind("<FocusOut>",commit)
        return field

    def update_hover_button(self):
        active=self.hover_enabled.get()
        self.hover_btn.configure(text="HOVER ACTIVE" if active else "HOVER INACTIVE",
                                 style="Start.TButton" if active else "Danger.TButton")

    def flip_hover(self):
        self.hover_enabled.set(not self.hover_enabled.get())
        self.toggle_hover()
        self.update_hover_button()

    def add_xy(self):
        yx=self.roi_xy.get().replace(","," ").split()
        if len(yx)!=2:
            raise ValueError("Enter the native X and Y coordinates, such as 20 30.")
        x,y=(int(v)-1 for v in yx)
        if not (0<=y<self.scan.image.shape[0] and 0<=x<self.scan.image.shape[1]):
            raise ValueError("The ROI center is outside the native plane.")
        self.roi=y,x
        self.reg_name=None
        self.mark_roi()

    def slider(self,row,title,var,maximum,callback):
        ttk.Label(row,text=title).pack(side="left",padx=4)
        tk.Scale(row,from_=1,to=maximum,variable=var,showvalue=True,orient="horizontal",length=120,
                 command=lambda _:callback(),bg=BG,troughcolor="#254859",fg=TEXT,highlightthickness=0,width=18,sliderlength=26).pack(side="left",expand=True,fill="x")

    def reference(self):
        path=filedialog.askopenfilename(parent=self.page,title="Choose an aligned absolute-power baseline",initialdir=str(self.project.source.parent) if self.project else None,
                                        filetypes=[("Recordings","*.mat *.nii *.nii.gz *.scan *.npz *.npy")])
        if path:
            self.external=path
            self.base_label.set("External · "+Path(path).name)
            self.apply()

    def reset_reference(self):
        self.external=None
        for field,value in zip(self.windows[:2],initial_windows(self.scan)[:2]):
            field.set(f"{value:.10g}")
        self.base_label.set("Baseline source…")
        self.apply()

    def load_underlay(self):
        folder=self.project.folder/"Registration2D" if self.project else None
        arr,path=self.studio._spatial_file("External underlay",area="Registration2D",scan=self.scan,folder=folder)
        if arr is None:
            return
        if arr.shape!=self.scan.image.shape[:3]:
            raise ValueError("The underlay must match this tab's spatial grid.")
        self.underlays["External underlay"]=arr
        self.underbox.configure(values=list(self.underlays))
        self.source.set("External underlay")
        self.apply()

    def automatic(self):
        if self.map is None:
            raise ValueError("Wait for the current SCM calculation to finish.")
        from .automatic_scm import open_search
        open_search(self)

    def run_fixed_protocol(self):
        import json
        from .fixed_protocol import protocol_curves
        path=filedialog.askopenfilename(parent=self.page,title="Fixed MATLAB AutomaticSCM protocol",
                                        filetypes=[("Protocol JSON","*.json")])
        if not path:
            return
        protocol=json.loads(Path(path).read_text(encoding="utf-8-sig"))
        if not isinstance(protocol,dict):
            raise ValueError("Choose an AutomaticSCM protocol object.")
        if protocol.get("baselineMode")=="external":
            expected=protocol.get("baselineReference",{}).get("windowSec")
            if self.external is None or expected is None or not np.allclose(expected,self.applied[:2]):
                raise ValueError("Apply the protocol’s external baseline source and window first.")
        marks,curves=protocol_curves(protocol,self.scan,relative,self.base if self.external else None)
        if self.project:
            out=self.project.folder/"ROI"/"Automatic"
            out.mkdir(parents=True,exist_ok=True)
        else:
            out=filedialog.askdirectory(parent=self.page,initialdir=self.studio.dialog_dir("Visualization"),
                                        title="Export protocol target and control traces")
        if not out:
            return
        dest=Path(tempfile.mkdtemp(prefix="AutomaticSCM_",dir=out))
        (dest/"protocol.json").write_text(json.dumps(protocol,indent=2),encoding="utf-8")
        for (z,name),(clock,trace) in curves.items():
            self.write_trace(dest/f"ROI1_{name}_d1.txt",clock,trace,name)
        self.marked.update(marks)
        self.fixed_curves.update(curves)
        self.last_key=None
        self.render()
        self.note.set("Fixed protocol traces saved to "+dest.name)
        self.studio.log_event(f"SCM protocol traces · {dest}")

    def automatic_peak(self):
        from .analysis import peak_square
        z=self.z.get()-1
        size=min(self.roi_width.get(),*self.scan.image.shape[:2])
        v=self.studio.ask("Peak square ROI",[("ROI width (pixels)",size),("Polarity","Increase",("Increase","Decrease","Absolute")),
                        ("Search area","Both",("Both","Image left","Image right"))])
        if v:
            data=self.analysis_map[:,:,z]
            if self.mask is not None and self.use_mask.get():
                data=np.where(self.mask[:,:,z],data,np.nan)
            self.marked[z,f"Peak {v[1].lower()} · {v[2]}"]=peak_square(data,*v)
            self.last_key=None
            self.render()

    def automatic_rank(self):
        v=self.studio.ask("Rank registered regions",[("Score","Mean",("Mean","Peak")),
                        ("Polarity","Increase",("Increase","Decrease","Absolute")),
                        ("Minimum finite coverage",.75)])
        if not v:
            return
        metric,direction,coverage=v
        if not 0<coverage<=1:
            raise ValueError("Coverage must be between zero and one.")
        data,labels=self.analysis_map,self.labels
        mask=self.mask if self.use_mask.get() else None
        def calculate():
            rows=[]
            active=np.isfinite(data)
            if mask is not None:
                active=active&mask
            for index in np.unique(labels):
                if index<=0: continue
                region=labels==index
                valid=region&active
                if valid.sum()<coverage*region.sum(): continue
                values=data[valid]
                if metric=="Mean":
                    score=float(np.mean(values))
                elif direction=="Decrease":
                    score=float(values.min())
                elif direction=="Absolute":
                    score=float(values[np.argmax(abs(values))])
                else:
                    score=float(values.max())
                rows.append((int(index),score,int(valid.sum())))
            return sorted(rows,key=lambda row: -row[1] if direction=="Increase" else row[1] if direction=="Decrease" else -abs(row[1]))
        def show(rows):
            if not rows:
                raise ValueError("No regions meet the coverage requirement.")
            page=self.studio.result_page("SCM regional ranking")
            tree=ttk.Treeview(page,columns=("name","score","voxels"),show="headings",selectmode="extended")
            for key,text in (("name","Region"),("score","Signal change (%)"),("voxels","Voxels")):
                tree.heading(key,text=text)
            for index,score,count in rows:
                tree.insert("","end",iid=str(index),values=(self.region_names.get(index,f"Region {index}"),f"{score:.3f}",count))
            tree.pack(fill="both",expand=True)
            def keep():
                for index in (int(i) for i in tree.selection()):
                    region=self.labels==index
                    for z in np.flatnonzero(region.any(axis=(0,1))):
                        self.marked[z,self.region_names.get(index,f"Region {index}")]=region[:,:,z]
                self.last_key=None
                self.render()
                self.studio.tabs.select(self.page)
            ttk.Button(page,text="Keep selected regions",style="Start.TButton",command=self.studio.guarded(keep)).pack(pady=8)
        self.studio.background("Ranking registered regions",calculate,show)

    def import_fixed_regions(self):
        import json
        path=filedialog.askopenfilename(parent=self.page,title="Studio session with fixed native ROIs",
                                        filetypes=[("Studio workspaces","*.npz")])
        if not path:
            return
        with np.load(path,allow_pickle=False) as archive:
            if "workspace" not in archive or not np.allclose(archive["affine"],self.scan.affine):
                raise ValueError("Choose a session with fixed ROIs on the same anatomical grid.")
            names=json.loads(str(archive["workspace"])).get("rois",[])
            regions=[archive[f"roi_{i}"].astype(bool) for i in range(len(names))]
        if not regions or any(mask.shape!=self.scan.image.shape[:3] for mask in regions):
            raise ValueError("No matching fixed ROIs in this session.")
        for name,mask in zip(names,regions):
            for z in np.flatnonzero(mask.any(axis=(0,1))):
                self.marked[z,name]=mask[:,:,z]
        self.last_key=None
        self.render()

    def edit_mask(self):
        from .mask_editor import MaskEditor
        if str(getattr(self,"mask_page","")) in self.studio.tabs.tabs():
            self.studio.tabs.select(self.mask_page)
        else:
            self.mask_page=MaskEditor(self.studio,self).page

    def load_signal_mask(self):
        arr,path=self.studio._spatial_file("Native signal mask",scan=self.scan,folder=self.project.folder if self.project else None)
        if path:
            if arr.shape!=self.scan.image.shape[:3]:
                raise ValueError("The mask must match this recording's native grid.")
            self.mask=np.isfinite(arr)&(arr!=0)
            self.use_mask.set(True)
            self.apply()

    def install_atlas(self,labels,background,names,mask):
        self.labels,self.region_names=labels,names
        self.boundary_key=None
        self.atlas_lines.set(True)
        if mask is not None and self.mask is None:
            self.mask=mask
        if background is not None:
            self.underlays["LightSuite / Atlas"]=background
            self.underbox.configure(values=list(self.underlays))
            self.source.set("LightSuite / Atlas")
        self.apply()

    def surface(self):
        from .volume_tool import open_volume
        if self.under is None or self.scan.image.shape[2]<2:
            return
        self.stop()
        return open_volume(self)

    def select_region(self):
        if self.labels is None or self.roi is None:
            raise ValueError("Load a native atlas and click a voxel first.")
        y,x=self.roi
        label=int(self.labels[y,x,self.z.get()-1])
        if label<=0:
            raise ValueError("The selected voxel has no atlas region.")
        self.reg_name=self.region_names.get(label,f"Region {label}")
        self.reg_id=label
        self.last_key=None
        self.render()

    def roi_plane(self,y,x):
        plane=np.zeros(self.scan.image.shape[:2],bool)
        plane[roi_box(y,x,self.roi_width.get(),plane.shape)]=True
        return plane

    def mark_roi(self):
        if self.roi is None:
            raise ValueError("Click an image voxel to place the ROI center.")
        y,x=self.roi
        z=self.z.get()-1
        name=self.reg_name or f"ROI ({x+1}, {y+1}) · slice {z+1}"
        plane=self.labels[:,:,z]==self.reg_id if self.reg_name else self.roi_plane(y,x)
        key=(z,name)
        self.marked[key]=plane
        self.fixed_curves.pop(key,None)
        roi_color(self.roi_colors,key)
        self.last_key=None
        self.render()

    def remove_nearest(self,y,x):
        z=self.z.get()-1
        candidates=[]
        for key,region in self.marked.items():
            if key[0]==z and region.any():
                yy,xx=np.where(region)
                candidates.append(((yy.mean()-y)**2+(xx.mean()-x)**2,key))
        if candidates:
            key=min(candidates)[1]
            self.marked.pop(key)
            self.fixed_curves.pop(key,None)
            self.roi_colors.pop(key,None)
            self.last_key=None
            self.render()

    def clear_regions(self):
        self.marked.clear()
        self.fixed_curves.clear()
        self.roi_colors.clear()
        self.last_key=None
        self.render()

    def send_regions(self):
        if self.studio.current is not self.scan:
            raise ValueError("Select this tab's source recording in Studio first.")
        for (z,name),plane in self.marked.items():
            shape=self.scan.image.shape[:3]
            roi=np.zeros(shape,bool)
            roi[:,:,z]=plane
            self.studio.add_roi(name,roi)
        self.note.set(f"Sent {len(self.marked)} ROIs to Studio")

    def roi_curve(self,z,plane):
        data=self.scan.image[:,:,z,:][plane]
        if self.base is not None:
            data=relative(data,self.base[:,:,z][plane][:,None],self.scan.units)
        return pp.finite_mean(data,0)

    def marked_curve(self,z,name,region):
        cached=self.fixed_curves.get((z,name))
        return cached if cached is not None else (self.scan.clock(z),self.roi_curve(z,region))

    def write_trace(self,path,t,y,label):
        with open(path,"w",encoding="utf-8") as f:
            f.write(f"# ROI export from deConfUSIon-py\n# FileLabel: {self.label}\n# ROI_LABEL: {label}\n"
                    f"# TR_sec: {self.scan.tr:.12g}\n# columns: time_sec\ttime_min\tPSC\n")
            np.savetxt(f,np.column_stack((t,t/60,y)),delimiter="\t",fmt="%.12g")

    def export_path(self,area,stem,suffix,types):
        if self.project and self.kind=="SCM GUI":
            from datetime import datetime
            folder=self.project.folder/area
            folder.mkdir(parents=True,exist_ok=True)
            label=re.sub(r"[^a-zA-Z0-9._-]+","_",self.label).strip("._-") or "SCM"
            return folder/f"{label}_{stem}_{datetime.now():%Y%m%d_%H%M%S_%f}{suffix}"
        return filedialog.asksaveasfilename(parent=self.page,initialdir=self.studio.dialog_dir("Visualization"),
                                          defaultextension=suffix,filetypes=types)

    def exported(self,path):
        self.note.set("Saved "+Path(path).name)
        self.studio.log_event(f"{self.kind} export · {path}")

    def export_ppt(self):
        if self.map is None:
            return
        from io import BytesIO
        from pptx import Presentation
        from pptx.dml.color import RGBColor
        from pptx.util import Inches
        path=self.export_path("SCM/Series","SCM",".pptx",[("PowerPoint","*.pptx")])
        if path:
            slide_deck=Presentation()
            slide_deck.slide_width=Inches(13.333)
            slide_deck.slide_height=Inches(7.5)
            slide=slide_deck.slides.add_slide(slide_deck.slide_layouts[6])
            slide.background.fill.solid()
            slide.background.fill.fore_color.rgb=RGBColor.from_string(BG.lstrip("#"))
            buffer=BytesIO()
            self.fig.savefig(buffer,format="png",dpi=180,facecolor=self.fig.get_facecolor())
            buffer.seek(0)
            from PIL import Image
            with Image.open(buffer) as snapshot:
                ratio=snapshot.width/snapshot.height
            width=min(13.,7.2*ratio)
            height=width/ratio
            buffer.seek(0)
            slide.shapes.add_picture(buffer,Inches((13.333-width)/2),Inches((7.5-height)/2),
                                     width=Inches(width),height=Inches(height))
            slide_deck.save(path)
            self.exported(path)

    def export_regions(self):
        if not self.marked:
            raise ValueError("Mark one or more ROIs to export.")
        if self.project:
            folder=self.project.folder/"ROI"
            folder.mkdir(parents=True,exist_ok=True)
            folder=tempfile.mkdtemp(prefix="ROI_",dir=folder)
        else:
            folder=filedialog.askdirectory(parent=self.page,initialdir=self.studio.dialog_dir("Visualization"),
                                           title="Export marked SCM region traces")
        if folder:
            for i,((z,name),plane) in enumerate(self.marked.items(),1):
                stem=re.sub(r"[^a-zA-Z0-9]+","_",name).strip("_")
                path=Path(folder)/f"ROI{i}_{stem}_slice{z+1}_d1.txt"
                t,y=self.marked_curve(z,name,plane)
                self.write_trace(path,t,y,name)
            self.note.set(f"Exported {len(self.marked)} ROI traces")
            self.studio.log_event(f"SCM ROI traces · {folder}")

    def export_trace(self):
        if self.kind=="SCM GUI" and not self.reg_name:
            self.export_regions()
            return
        if self.line is None:
            return
        path=self.export_path("SCM/Timecourse","SCM_trace",".txt",[("SCM regional trace","*.txt"),("CSV trace","*.csv")])
        if path:
            t,y=self.line.get_xdata(),self.line.get_ydata()
            if Path(path).suffix.lower()==".txt":
                self.write_trace(path,t,y,self.reg_name or self.trace.get_title())
            else:
                import csv
                with open(path,"w",encoding="utf-8",newline="") as f:
                    writer=csv.writer(f)
                    writer.writerow(("region","time_s","value","units"))
                    label=self.reg_name or self.trace.get_title()
                    writer.writerows((label,seconds,value,"PSC") for seconds,value in zip(t,y))
            self.exported(path)

    def queue_apply(self,*_):
        if self.closed:
            return
        if self.apply_timer is not None:
            self.page.after_cancel(self.apply_timer)
        self.apply_timer=self.page.after(350,self.apply)

    def apply_from_entry(self,event=None):
        self.apply()
        if event is not None and event.keysym=="Return":
            return "break"

    def cached_window(self,scan,identifier,start,end):
        key=(identifier,start,end)
        if key not in self.mean_cache:
            self.mean_cache[key]=window_mean(scan,start,end)
            if len(self.mean_cache)>5:
                self.mean_cache.popitem(last=False)
        self.mean_cache.move_to_end(key)
        return self.mean_cache[key]

    def apply(self):
        if self.closed:
            return
        if self.apply_timer is not None:
            self.page.after_cancel(self.apply_timer)
            self.apply_timer=None
        if self.job is not None:
            self.apply_again=True
            return
        self.apply_again=False
        try:
            values=tuple(float(v.get()) for v in self.windows)
            if not np.all(np.isfinite(values)):
                raise ValueError("Enter finite times in seconds.")
            pairs=[values[:2]] if self.kind=="Video GUI" else [values[:2],values[2:]]
            if any(a<0 or b<=a for a,b in pairs):
                raise ValueError("Enter an increasing time window in seconds.")
        except ValueError as exc:
            self.note.set(str(exc))
            return
        try:
            sigma=float(self.sigma.get())
            if not np.isfinite(sigma) or sigma<0:
                raise ValueError("Enter a nonnegative smoothing sigma.")
        except ValueError as exc:
            self.note.set(str(exc))
            return
        external=self.external
        mask=self.mask if self.use_mask.get() else None
        choice=self.source.get()
        image=self.underlays[choice]
        key=(values,sigma,external,choice,id(image),id(mask))
        if key==self.applied_key:
            return
        self.stop()
        self.note.set("Computing signal change…" if self.kind=="SCM GUI" else "Preparing video baseline…")
        map_name=f"SCM {values[2]:g}–{values[3]:g} s · baseline {values[0]:g}–{values[1]:g} s"
        self.pending_name=map_name+(" · "+Path(external).name if external else "")
        if sigma:
            self.pending_name+=f" · σ {sigma:g} px"
        def calculate():
            base=None
            if external:
                stamp=Path(external).stat().st_mtime_ns
                identity=(external,stamp)
                if (identity,*values[:2]) in self.mean_cache:
                    base=self.mean_cache[(identity,*values[:2])]
                else:
                    ref=io.load(external)
                    if ref.units!="power" or ref.image.shape[:3]!=self.scan.image.shape[:3] or not np.allclose(ref.affine,self.scan.affine):
                        raise ValueError("External reference must be aligned absolute power on this grid.")
                    base=self.cached_window(ref,identity,*values[:2])
            elif self.kind=="SCM GUI" or self.scan.units=="power":
                base=self.cached_window(self.scan,None,*values[:2])
            result=unsmoothed=None
            if self.kind=="SCM GUI":
                unsmoothed=relative(self.cached_window(self.scan,None,*values[2:]),base,self.scan.units)
                result=np.stack([smooth_signal(unsmoothed[:,:,z],sigma) for z in range(unsmoothed.shape[2])],axis=2) if sigma else unsmoothed
                if mask is not None:
                    result=np.where(mask,result,0.)
            under=image
            if under is None and self.median_underlay is None:
                under=np.empty(self.scan.image.shape[:3],np.float32)
                for z in range(under.shape[2]):
                    for y in range(0,under.shape[0],8):
                        under[y:y+8,:,z]=np.nanmedian(self.scan.image[y:y+8,:,z,:],axis=-1)
                self.median_underlay=under
            if under is None:
                under=self.median_underlay
            return base,result,under,unsmoothed
        self.job=self.studio.pool.submit(calculate)
        self.studio.tool_activity()
        def finish():
            if not self.job.done():
                self.poll_id=self.page.after(35,finish)
                return
            future,self.job=self.job,None
            self.saving_job=None
            self.poll_id=None
            self.studio.tool_activity()
            try:
                self.base,self.map,self.under,self.analysis_map=future.result()
            except Exception as exc:
                self.note.set(str(exc))
                if self.apply_again:
                    self.apply()
                return
            self.applied=values
            self.applied_key=key
            self.signal_sigma=sigma
            self.standard=choice=="Recommended standard"
            self.bg_key=self.last_key=None
            if self.map is not None:
                name=self.pending_name
                self.maps[name]=self.map
                if self.maps is self.studio.maps:
                    if str(self.studio.viewer) in self.studio.tabs.tabs():
                        self.studio.views["values"]=list(dict.fromkeys([*self.studio.views["values"],name]))
                    else:
                        self.studio.add_map(name,self.map)
            self.note.set("Hover to preview a region. Left click marks, right click removes. Scroll to change slice."
                          if self.kind=="SCM GUI" else "Click the image for a voxel time course. Scroll to change slice.")
            self.change_slice()
            if self.apply_again:
                self.apply()
        self.poll_id=self.page.after(10,finish)

    def values_at(self,z,k):
        if self.kind=="SCM GUI":
            return self.map[:,:,z]
        frame=self.scan.image[:,:,z,k]
        raw=relative(frame,self.base[:,:,z],"power") if self.scan.units=="power" else frame
        raw=smooth_signal(raw,self.signal_sigma)
        return np.where(self.mask[:,:,z],raw,np.nan) if self.mask is not None and self.use_mask.get() else raw

    def key(self,event):
        if event.key in ("left","right"):
            self.move_slice(1 if event.key=="right" else -1)
        elif event.key==" " and self.kind=="Video GUI":
            self.toggle()

    def move_slice(self,step):
        self.z.set(int(np.clip(self.z.get()+step,1,self.scan.image.shape[2])))
        self.change_slice()

    def change_slice(self):
        self.last_key=None
        self.render()

    def pointer(self,event):
        if event.inaxes!=self.ax or event.xdata is None:
            return None
        return (int(np.clip(round(event.ydata),0,self.scan.image.shape[0]-1)),
                int(np.clip(round(event.xdata),0,self.scan.image.shape[1]-1)))

    def toggle_hover(self):
        self.hover_pending=None
        if self.hover_trace is not None:
            self.hover_trace.update()

    def hover(self,event):
        if not self.hover_enabled.get() or self.base is None:
            return
        point=self.pointer(event)
        if point==self.hover_pending:
            return
        self.hover_pending=point
        if self.hover_timer is None:
            def preview():
                self.hover_timer=None
                if self.studio.tabs.select()==str(self.page):
                    self.preview_roi()
            self.hover_timer=self.page.after(26,preview)

    def preview_roi(self):
        if self.hover_trace is None:
            return
        if not self.hover_enabled.get() or self.hover_pending is None or self.base is None:
            self.hover_trace.update()
            return
        try:
            box=roi_box(*self.hover_pending,self.roi_width.get(),self.scan.image.shape[:2])
        except tk.TclError:
            return
        z=self.z.get()-1
        data=self.scan.image[:,:,z,:][box]
        values=relative(data,self.base[:,:,z][box][...,None],self.scan.units)
        self.hover_trace.update(box,self.scan.clock(z),pp.finite_mean(values,(0,1)))

    def click(self,event):
        self.canvas.get_tk_widget().focus_set()
        point=self.pointer(event)
        if point is not None:
            self.roi=point
            self.reg_name=None
            self.last_key=None
            if self.kind=="SCM GUI" and self.hover_enabled.get() and event.button==1:
                self.mark_roi()
            elif self.kind=="SCM GUI" and self.hover_enabled.get() and event.button==3:
                self.remove_nearest(*point)
            else:
                self.render()
        elif event.inaxes==self.trace and event.xdata is not None and self.kind=="Video GUI":
            self.frame.set(int(np.argmin(abs(self.scan.clock(self.z.get()-1)-event.xdata)))+1)
            self.render()

    def adjust_underlay(self,plane):
        return np.clip(plane*self.under_gain.get(),0,1)**self.under_gamma.get()

    def signal_cmap(self,sign):
        from matplotlib import colormaps
        value=self.studio.palettes.get(self.palette.get(),self.luts[sign])
        return colormaps[value] if isinstance(value,str) else value

    def scale_settings(self):
        default=self.spatial_scale or (float(np.linalg.norm(self.scan.affine[:3,0])*1000)
                                       if self.scan.info.get("geometry")=="NIfTI" else 0.,500.)
        v=self.studio.ask("Scale / units",[("Show scale bar","Yes",("Yes","No")),
                     ("Lateral pixel spacing (µm)",default[0]),("Scale bar length (µm)",default[1])])
        if not v:
            return
        if v[0]=="Yes" and (not np.isfinite(v[1:]).all() or min(v[1:])<=0):
            raise ValueError("Enter the acquired lateral spacing and a positive scale bar length.")
        if v[0]=="Yes" and v[2]/v[1]>=self.scan.image.shape[1]:
            raise ValueError("Choose a bar shorter than the image width.")
        self.spatial_scale=tuple(v[1:]) if v[0]=="Yes" else None
        if self.scale_artist is not None:
            self.scale_artist.remove()
            self.scale_artist=None
        if self.spatial_scale:
            from mpl_toolkits.axes_grid1.anchored_artists import AnchoredSizeBar
            pitch,length=self.spatial_scale
            self.scale_artist=AnchoredSizeBar(self.ax.transData,length/pitch,f"{length:g} µm","lower right",
                                              color="white",frameon=False,size_vertical=.5,sep=4)
            self.ax.add_artist(self.scale_artist)
        self.canvas.draw_idle()

    def display_settings(self):
        bounds=tuple(float(v) for v in self.limit.get().replace(","," ").split())
        if len(bounds) not in (1,2):
            raise ValueError("Enter a maximum or a minimum and maximum.")
        lim=bounds[-1]
        self.display_min=bounds[0] if len(bounds)==2 else None
        if self.display_min is not None and not np.isfinite(self.display_min):
            raise ValueError("Enter a finite display minimum.")
        threshold=float(self.threshold.get())
        ramp=tuple(sorted(float(v.get()) for v in self.ramp))
        if not np.isfinite([lim,threshold,*ramp]).all() or lim<=0 or threshold<0:
            raise ValueError("Check the overlay display values.")
        return self.sign.get(),lim,threshold,ramp,self.opacity.get()

    def render(self,*_):
        if self.closed or self.under is None:
            return
        z,k=self.z.get()-1,self.frame.get()-1
        try:
            sign,lim,thresh,ramp,opacity=self.display_settings()
        except (ValueError,tk.TclError):
            self.note.set("Check the range, threshold and alpha ramp.")
            return
        if self.bg_key!=z:
            self.bg_plane=underlay_image(self.under[:,:,z],self.standard)
            self.bg_key=z
        vals,alpha=overlay(self.values_at(z,k),sign,thresh,ramp,opacity)
        low=self.display_min if self.display_min is not None else -lim if sign=="Positive + negative" else 0
        if low>=lim:
            self.note.set("Display minimum must be below the maximum.")
            return
        limits=(low,lim)
        if self.back is None:
            self.back=self.ax.imshow(self.bg_plane,cmap="gray",vmin=0,vmax=1,interpolation="nearest")
            self.layer=self.ax.imshow(vals,cmap=self.signal_cmap(sign),vmin=limits[0],vmax=lim,interpolation="nearest")
            self.legend=self.fig.colorbar(self.layer,ax=self.ax,fraction=.04,pad=.02)
            self.ax.set_anchor("C")
            self.legend.set_label("PSC (%)",color=TEXT)
            self.legend.ax.tick_params(colors=MUTED)
            self.line,=self.trace.plot([],[],color=TEAL)
            self.marker=self.trace.axvline(0,color="#f2a834",label="_frame_marker")
            if self.kind=="SCM GUI":
                self.hover_trace=HoverTrace(self.canvas,self.ax,self.trace)
                self.hover_trace.attach()
        self.back.set_data(self.adjust_underlay(self.bg_plane))
        self.legend.ax.set_visible(self.show_colorbar.get())
        boundary_key=(z,id(self.labels),self.atlas_lines.get())
        if self.boundary_key!=boundary_key:
            from skimage.segmentation import find_boundaries
            outline=np.zeros((*vals.shape,4))
            if self.atlas_lines.get() and self.labels is not None:
                outline[find_boundaries(self.labels[:,:,z],mode="inner")]=(.99,.77,.32,.72)
            if self.boundaries is None:
                self.boundaries=self.ax.imshow(outline,interpolation="nearest",zorder=3)
            else:
                self.boundaries.set_data(outline)
            self.boundary_key=boundary_key
        self.layer.set_data(np.ma.masked_invalid(vals))
        palette=self.signal_cmap(sign)
        tag=(sign,self.palette.get())
        if getattr(self,"palette_key",None)!=tag:
            self.layer.set_cmap(palette)
            self.palette_key=tag
        if self.layer.get_clim()!=limits:
            self.layer.set_clim(*limits)
        self.layer.set_alpha(alpha)
        clock=self.scan.clock(z)
        key=(z,self.roi,self.reg_name)
        if self.last_key!=key:
            y,x=self.roi or (vals.shape[0]//2,vals.shape[1]//2)
            signal=self.scan.image[y,x,z,:]
            values=relative(signal,self.base[y,x,z],self.scan.units) if self.base is not None else signal
            if self.reg_name:
                selected=self.labels[:,:,z]==self.reg_id
                values=self.roi_curve(z,selected)
            self.line.set_data(clock,values)
            self.line.set_visible(self.kind=="Video GUI" or bool(self.reg_name))
            for item in self.marked_artists:
                item.remove()
            self.marked_artists=[]
            for (plane,name),region in self.marked.items():
                if plane==z:
                    t,trace=self.marked_curve(z,name,region)
                    curve,=self.trace.plot(t,trace,label=name,lw=1.4,color=roi_color(self.roi_colors,(plane,name)))
                    self.marked_artists.append(curve)
                    if region.any() and not region.all():
                        from matplotlib.colors import to_rgba
                        from skimage.segmentation import find_boundaries
                        outline=np.zeros((*region.shape,4))
                        outline[find_boundaries(region,mode="inner")]=to_rgba(curve.get_color())
                        self.marked_artists.append(self.ax.imshow(outline,interpolation="nearest",zorder=4))
            if self.trace.legend_:
                self.trace.legend_.remove()
            if self.marked_artists:
                self.trace.legend(loc="upper right",fontsize=8,facecolor="#102234",labelcolor=TEXT)
            self.marker.set_visible(False)
            for band in self.bands:
                band.remove()
            self.bands=[]
            self.trace.relim(visible_only=True)
            self.trace.autoscale_view()
            self.trace.set_xlim(clock[0],max(clock[-1],clock[0]+self.scan.tr))
            a,b,c,d=self.applied
            self.bands.append(self.trace.axvspan(a,b,color="#319c70",alpha=.22))
            if self.kind=="SCM GUI":
                self.bands.append(self.trace.axvspan(c,d,color="#e6ab39",alpha=.25))
            self.trace.set_title(self.reg_name or f"Voxel time course · row {y+1}, column {x+1}",color=TEXT,fontsize=10)
            self.last_key=key
        if self.kind=="SCM GUI":
            self.preview_roi()
        self.marker.set_visible(self.kind=="Video GUI")
        self.marker.set_xdata([clock[k]]*2)
        frame_label=f" · frame {k+1}/{len(clock)} · {clock[k]:.2f} s" if self.kind=="Video GUI" else ""
        self.ax.set_title(f"{self.kind} · slice {z+1}/{self.scan.image.shape[2]}"+frame_label,color=TEXT)
        self.canvas.draw_idle()

    def stop(self):
        if self.timer is not None:
            self.page.after_cancel(self.timer)
            self.timer=None
        if hasattr(self,"play"):
            self.play.configure(text="Play")

    def toggle(self):
        if self.timer is not None:
            self.stop()
        elif self.under is not None:
            if self.frame.get()==self.scan.image.shape[-1]:
                self.frame.set(1)
            self.play.configure(text="Pause")
            self.tick()

    def tick(self):
        self.render()
        def advance():
            self.timer=None
            n=self.scan.image.shape[-1]
            if self.frame.get()>=n and not self.loop.get():
                self.stop()
                return
            self.frame.set(self.frame.get()%n+1)
            self.tick()
        try:
            fps=max(1,min(60,self.rate.get()))
        except tk.TclError:
            fps=10
        self.timer=self.page.after(round(1000/fps),advance)

    def replay(self):
        self.stop()
        self.frame.set(1)
        self.toggle()

    def save_trace_png(self):
        if self.line is None:
            return
        path=self.export_path("SCM/Timecourse","SCM_timecourse",".png",[("PNG image","*.png")])
        if path:
            self.canvas.draw()
            bbox=self.trace.get_tightbbox(self.canvas.get_renderer()).transformed(self.fig.dpi_scale_trans.inverted())
            self.fig.savefig(path,bbox_inches=bbox.expanded(1.02,1.10),dpi=210,facecolor=self.fig.get_facecolor())

    def save_bundle(self):
        if self.map is None:
            return
        import json
        path=self.export_path("SCM/Series","SCM_bundle",".npz",[("Python SCM bundle","*.npz")])
        if path:
            meta=json.dumps(dict(dataset=self.label,windows=self.applied,regions=list(self.marked)))
            arrays={f"roi_{i}":mask for i,mask in enumerate(self.marked.values())}
            np.savez_compressed(path,scm=self.map,raw_scm=self.analysis_map,affine=self.scan.affine,metadata=meta,**arrays)
            self.exported(path)

    def load_bundle(self):
        import json
        if self.base is None:
            raise ValueError("Wait for the current SCM calculation to finish.")
        path=filedialog.askopenfilename(parent=self.page,title="Open Python SCM bundle",
                                        filetypes=[("Python SCM bundle","*.npz")])
        if not path:
            return
        with np.load(path,allow_pickle=False) as data:
            if "scm" not in data or "affine" not in data or data["scm"].shape!=self.scan.image.shape[:3] or not np.allclose(data["affine"],self.scan.affine):
                raise ValueError("This bundle must match the source recording's native grid.")
            meta=json.loads(str(data["metadata"]))
            scores=data["scm"]
            original=data["raw_scm"] if "raw_scm" in data else scores
            if original.shape!=scores.shape:
                raise ValueError("The unsmoothed map does not match the saved SCM grid.")
            loaded={}
            for i,(z,name) in enumerate(meta.get("regions",[])):
                region=data[f"roi_{i}"].astype(bool)
                if not 0<=z<self.scan.image.shape[2] or region.shape!=self.scan.image.shape[:2]:
                    raise ValueError("A bundle ROI does not match the recording grid.")
                loaded[(z,name)]=region
        self.maps["Imported SCM · "+Path(path).stem]=scores
        self.map,self.analysis_map=scores,original
        self.applied_key=None
        self.marked.update(loaded)
        for key in loaded:
            self.fixed_curves.pop(key,None)
        self.last_key=None
        self.render()
        self.note.set("Showing saved SCM and ROI geometry from "+Path(path).name)

    def save_figure(self):
        if self.map is None:
            return
        path=self.export_path("SCM/Images","SCM_image",".png",[("PNG image","*.png"),("PDF figure","*.pdf"),("SVG","*.svg")])
        if path:
            self.fig.savefig(path,dpi=240,facecolor=self.fig.get_facecolor())
            self.exported(path)

    def save_map(self):
        if self.map is None:
            return
        path=self.export_path("SCM/Images","SCM_map",".npy",[("Signed PSC volume","*.npy")])
        if path:
            np.save(path,self.map,allow_pickle=False)
            self.exported(path)

    def export_video(self):
        if self.under is None:
            return
        path=filedialog.asksaveasfilename(parent=self.page,initialdir=str(self.project.folder/"Visualization") if self.project else None,
                                          defaultextension=".mp4",filetypes=[("MP4 video","*.mp4")])
        if not path:
            return
        z=self.z.get()-1
        under=self.adjust_underlay(underlay_image(self.under[:,:,z],self.standard))
        sign,limit,threshold,ramp,alpha=self.display_settings()
        cmap=self.signal_cmap(sign)
        low=self.display_min if self.display_min is not None else -limit if sign=="Positive + negative" else 0
        if low>=limit:
            raise ValueError("Display minimum must be below the maximum.")
        fps=self.rate.get()
        if not np.isfinite([limit,fps]).all() or limit<=0 or fps<=0:
            raise ValueError("Enter a positive display range and playback rate.")
        scan,base,mask=self.scan,self.base,self.mask if self.use_mask.get() else None
        sigma=self.signal_sigma
        boundary=None
        if self.atlas_lines.get() and self.labels is not None:
            from skimage.segmentation import find_boundaries
            boundary=find_boundaries(self.labels[:,:,z],mode="inner")
        def encode():
            import imageio_ffmpeg as ff
            height,width=under.shape
            with tempfile.NamedTemporaryFile(dir=Path(path).parent,suffix=".mp4",delete=False) as tmp:
                name=tmp.name
            try:
                writer=ff.write_frames(name,(width+width%2,height+height%2),fps=fps,codec="libx264",macro_block_size=1)
                writer.send(None)
                try:
                    for k in range(scan.image.shape[-1]):
                        data=scan.image[:,:,z,k]
                        vals=relative(data,base[:,:,z],"power") if scan.units=="power" else data
                        display,strength=overlay(smooth_signal(vals,sigma),sign,threshold,ramp,alpha)
                        if mask is not None:
                            strength*=mask[:,:,z]
                        color=cmap(np.clip((display-low)/(limit-low),0,1))[...,:3]
                        rgb=under[...,None]*(1-strength[...,None])+color*strength[...,None]
                        if boundary is not None:
                            rgb[boundary]=rgb[boundary]*.28+np.array((.99,.77,.32))*.72
                        writer.send(np.pad(np.uint8(255*np.clip(rgb,0,1)),((0,height%2),(0,width%2),(0,0)),mode="edge").tobytes())
                finally:
                    writer.close()
                if not Path(name).stat().st_size:
                    raise ValueError("Video encoding produced an empty file.")
                os.replace(name,path)
            finally:
                Path(name).unlink(missing_ok=True)
        self.studio.background("Exporting video",encode,lambda _:self.studio.status.set("Saved "+path))

    def dispose(self):
        self.closed=True
        self.stop()
        if self.hover_timer is not None:
            self.page.after_cancel(self.hover_timer)
            self.hover_timer=None
        if self.apply_timer is not None:
            self.page.after_cancel(self.apply_timer)
            self.apply_timer=None
        if self.poll_id:
            self.page.after_cancel(self.poll_id)
        if self.job and self.job is not self.saving_job:
            self.job.cancel()
        release_canvas(self.canvas)
        self.page.destroy()
