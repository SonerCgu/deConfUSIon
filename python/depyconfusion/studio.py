"""Tk desktop Studio. All Tk and Matplotlib updates run on the GUI thread."""
import json
import os
import gc
from datetime import datetime
from time import monotonic, time
from .layout import BRAND, center_dialog, maximize, sidebar
from .signal_tabs import SignalTab, relative, scroll_canvas, release_canvas
from queue import Empty, SimpleQueue
from concurrent.futures import ThreadPoolExecutor, CancelledError
from threading import Event
from pathlib import Path
import tkinter as tk
from tkinter import ttk,filedialog,messagebox,simpledialog
import numpy as np
from matplotlib.figure import Figure
from matplotlib.backends.backend_tkagg import FigureCanvasTkAgg,NavigationToolbar2Tk
from PIL import Image,ImageTk
from .dialogs import BG,PANEL,TEXT,MUTED,TEAL,theme,form
from .desktop import Home, import_review, choose_dataset, button, RoundedButton
from .paths import Project, project_for, recording_start, preferences, remember, results_in, existing_location, data_root, recording_identity
from .resources import resource
from . import io,spatial,processing as pp
from .actions import Actions
from .roi_display import HoverTrace, roi_color, roi_box, style_time_axis

MODES=("Single slice","Step motor","3D probe")
FILES=[("Recordings","*.mat *.nii *.nii.gz *.scan *.npz *.npy"),("All files","*.*")]


class Studio(Actions):
    def __init__(self,root):
        # Retire callbacks from closed Tk workspaces on the GUI thread.
        gc.collect()
        self.root=root
        theme(root)
        root.title(BRAND+"  |  fUSI Analysis Studio")
        width=min(1340,root.winfo_screenwidth()-32)
        height=min(830,root.winfo_screenheight()-95)
        root.geometry(f"{width}x{height}")
        root.minsize(min(980,width),min(650,height))
        maximize(root)
        self.tools={}
        self.save_entries={}
        self.save_badge=tk.StringVar(value="SAVE QUEUE  |  idle")
        self.active_badge=tk.StringVar(value="DATASET  /  none")
        self.animal_badge=tk.StringVar(value="ANIMAL  /  —")
        self.work_poll=None
        self.play_timer=None
        self.hover_timer=None
        self.hover_xy=None
        self.roi_colors={}
        self.live=tk.BooleanVar(value=False)
        self.roi_width=tk.IntVar(value=10)
        self.brightness=tk.DoubleVar(value=0.)
        self.contrast=tk.DoubleVar(value=1.)
        self.gamma=tk.DoubleVar(value=1.)
        self.grayscale=tk.StringVar(value="gray")
        self.hist_eq=tk.BooleanVar(value=False)
        self.trace_settings=("None",.05,.20,4,0.)
        self.speed=tk.DoubleVar(value=1.)
        self.loop=tk.BooleanVar(value=True)
        self.pool=ThreadPoolExecutor(max_workers=1)
        self.future=None
        self.cancel_load=None
        self.playing=False
        self.datasets=[]
        self.stage_files={}
        self.stage_times={}
        self.workspace_id=0
        self.dataset_maps={}
        self.title=tk.StringVar(value="Select dataset")
        self.status=tk.StringVar(value="Open a recording to begin")
        self.roivar=tk.StringVar()
        self.view=tk.StringVar(value="Raw Intensity")
        self.bg=tk.StringVar(value="Doppler")
        self.z=tk.IntVar(value=1)
        self.frame=tk.IntVar(value=1)
        self.draw_spec=None
        self.points=[]
        self.mask=None
        self.overlay_mask=None
        self.labels=None
        self.anatomy=None
        self.bmode=None
        self.rois={}
        self.maps={}
        self.atlas_names={}
        self.spatial_meta={}
        self.current=None
        self.project=None
        self.saved_results=[]
        self.saved_labels={}
        self.last_import=preferences().get("last_import")
        self.means={}
        self.slice_traces={}
        self.grids={}
        self.color_range=None
        self.appearance=[1.,99.5,1.,.5,.78]
        self.map_style=["Signed","Red-blue",0.,0.]
        from matplotlib.colors import ListedColormap
        with np.load(resource("assets/display_luts.npz")) as palettes:
            self.palettes={name:ListedColormap(palettes[name]) for name in palettes}
        self.palettes["Red-blue"]="RdBu_r"
        self.trace_cache={}
        self.last_draw=None
        with Image.open(resource("assets/icons/brand.png")) as brand:
            self.icon=ImageTk.PhotoImage(brand.resize((64,64),Image.Resampling.LANCZOS),master=root)
        root.iconphoto(True,self.icon)
        self.build()
        self.home.update(None,None)
        self.tool_activity()
        self.log_event("Studio initialized. Choose Load fUSI Data.")
        root.protocol("WM_DELETE_WINDOW",self.close)

    def close(self):
        self.stop_playback()
        for tool in self.tools.values():
            tool.dispose()
        if self.hover_timer:
            self.root.after_cancel(self.hover_timer)
        if self.work_poll:
            self.root.after_cancel(self.work_poll)
        release_canvas(self.canvas)
        if self.cancel_load is not None:
            self.cancel_load.set()
        self.pool.shutdown(wait=False,cancel_futures=True)
        self.root.update_idletasks()
        self.root.destroy()
        gc.collect()

    def guarded(self,fn,*,while_busy=False):
        def run(*args):
            if self.future is not None and not while_busy:
                self.status.set("A calculation is running.")
                return
            try:
                return fn(*args)
            except Exception as e:
                self.error(e)
        return run

    def error(self,e):
        self.status.set(str(e))
        self.log_event(str(e))
        messagebox.showerror(BRAND,str(e),parent=self.root)

    def log_event(self,message):
        log=self.home.log
        log.configure(state="normal")
        log.insert("end",datetime.now().strftime("%H:%M")+"  "+message+"\n")
        if int(log.index("end-1c").split(".")[0])>180:
            log.delete("1.0","20.0")
        log.see("end")
        log.configure(state="disabled")

    @staticmethod
    def available_empty(name):
        return name in {"open_recording","advanced_open","bids_open","motor_split","open_demo","guide",
                        "measure_group","group_stats","titration","compare_fc"}

    def command(self,action):
        fn=getattr(self,action) if isinstance(action,str) else action
        name=fn.__name__
        def run():
            if self.current is None and not self.available_empty(name):
                self.status.set("Open a recording first.")
                return
            if name in {"draw_region","draw_tissue","snapshot","limits","gain","seed","square","auto_mask"} and self.current:
                self.show_viewer()
            return fn()
        return self.guarded(run,while_busy=name in {"show_viewer","show_video","scm"})

    @staticmethod
    def spatial_grid(scan):
        return scan.image.shape[:3],scan.affine.round(8).tobytes()

    def mask_editor(self):
        from .mask_editor import MaskEditor
        if str(getattr(self,"mask_page","")) in self.tabs.tabs() and self.mask_scan is self.current:
            self.tabs.select(self.mask_page)
        else:
            editor=MaskEditor(self)
            self.mask_page=editor.page
            self.mask_scan=self.current
        return self.mask_page

    def show_viewer(self):
        if str(self.viewer) not in self.tabs.tabs():
            self.tabs.add(self.viewer,text="Time-Course Viewer   ×")
        self.tabs.select(self.viewer)
        self.draw()
        self.canvas.get_tk_widget().focus_set()

    def open_tool(self,kind,source_tool=None):
        key=(kind,id(source_tool.scan if source_tool else self.current))
        if key in self.tools:
            self.tabs.select(self.tools[key].page)
            return self.tools[key]
        tool=SignalTab(self,kind,source_tool)
        self.tools[key]=tool
        others=[t for t in self.tools.values() if t.kind==kind]
        for item in others:
            title=kind if len(others)==1 else kind+" · "+item.label[:21]
            if item is tool:
                self.tabs.add(item.page,text=title+"   ×")
            else:
                self.tabs.tab(item.page,text=title+"   ×")
        self.tabs.select(tool.page)
        tool.apply()
        return tool

    def show_video(self):
        return self.open_tool("Video GUI")

    def close_tab(self,page=None):
        target=str(page or self.tabs.select())
        if not target or target==str(self.dashboard):
            return
        if target==str(self.viewer):
            self.stop_playback()
            self.draw_spec=None
            self.tabs.forget(self.viewer)
        else:
            for key,tool in list(self.tools.items()):
                if str(tool.page)==target:
                    self.tabs.forget(tool.page)
                    self.tools.pop(key)
                    tool.dispose()
                    break
            else:
                page=self.tabs.nametowidget(target)
                self.tabs.forget(page)
                page.destroy()
        self.tool_activity()

    def tab_click(self,event,middle=False):
        try:
            index=self.tabs.index("@%d,%d"%(event.x,event.y))
        except tk.TclError:
            return
        if index==0:
            return
        try:
            close_hit=self.tabs.index("@%d,%d"%(event.x+21,event.y))!=index
        except tk.TclError:
            close_hit=True
        if middle or close_hit:
            self.close_tab(self.tabs.tabs()[index])
            return "break"

    def tab_changed(self,event=None):
        page=self.tabs.select()
        if page!=str(self.viewer):
            self.stop_playback()
        for tool in self.tools.values():
            if page!=str(tool.page):
                tool.stop()

    def tool_activity(self,working=None):
        busy=working or self.future is not None
        jobs=sum(tool.job is not None for tool in self.tools.values())
        if busy:
            text,color="WORKING","#704033"
        elif self.current is None:
            text,color="NO RECORDING","#702933"
        else:
            text,color="STUDIO READY","#146b4d"
            if jobs:
                text+=f"   ·   {jobs} tool{'s' if jobs>1 else ''} running"
        self.activity.configure(text=text,bg=color)

    def switch_from_home(self):
        self.pick.current(self.home.pick.current())
        self.select_dataset()

    def browse_datasets(self):
        def display(found):
            self.saved_results=list(found)
            self.saved_labels.update(found)
            self.refresh_dataset_choices(self.active_index)
            rows=[]
            for item in self.dataset_order:
                if isinstance(item,Path):
                    rows.append((self.saved_labels.get(item,item.stem),str(item)))
                else:
                    name,scan=self.datasets[item]
                    rows.append((name,str(self.stage_files.get(item) or scan.info.get("source","In memory"))))
            index=choose_dataset(self.root,rows,self.dataset_order.index(self.active_index))
            if index is not None:
                self.pick.current(index)
                self.select_dataset()
        if self.project:
            folder=self.project.folder
            loaded={self.project.source,*self.stage_files.values()}
            self.background("Finding saved datasets",lambda:{p:io.saved_label(p) for p in results_in(folder) if p not in loaded},display)
        else:
            display({})

    def show_results(self):
        if self.project:
            import sys
            import subprocess
            if os.name=="nt":
                os.startfile(str(self.project.folder))
            else:
                opener="open" if sys.platform=="darwin" else "xdg-open"
                subprocess.Popen([opener,str(self.project.folder)])
        else:
            self.status.set("The demo has no analysis folder. Use Save session to keep your work.")

    def dialog_dir(self,area=""):
        if area=="source" and self.project:
            return str(self.project.source.parent)
        if area in ("raw","source"):
            return str(recording_start(self.last_import))
        if not self.project:
            choices=(preferences().get("output_parent"),Path.home()/"Documents",Path.home())
            return str(next(p for p in choices if p and Path(p).is_dir()))
        folder=self.project.folder/area
        return str(folder if folder.is_dir() else self.project.folder)

    def background(self,message,fn,done,on_error=None,reportable=False,progress_title=None):
        self.stop_playback()
        self.status.set(message+"…")
        self.log_event(message)
        self.tool_activity(working=True)
        self.root.config(cursor="watch")
        self.progress.configure(mode="indeterminate")
        self.progress.start(12)
        updates=SimpleQueue()
        cancelled=Event()
        self.cancel_load=cancelled if reportable and progress_title is None else None
        popup=None
        if reportable:
            popup=tk.Toplevel(self.root)
            popup.transient(self.root)
            popup.title(progress_title or "Loading recording")
            popup.resizable(False,False)
            scale=center_dialog(popup,self.root,540,190)
            box=tk.Frame(popup,bg="#0e121a")
            box.pack(fill="both",expand=True)
            stage=tk.Label(box,text=message,anchor="w",fg=TEXT,bg="#0e121a",font=("Arial",-round(17*scale),"bold"))
            stage.place(relx=.05,rely=.08,relwidth=.90,relheight=.24)
            eta=tk.Label(box,text="Estimating time remaining…",fg=MUTED,anchor="w",bg="#0e121a",font=("Arial",-round(16*scale)))
            eta.place(relx=.05,rely=.34,relwidth=.90,relheight=.17)
            started=monotonic()
            bar=ttk.Progressbar(box,length=420,maximum=100,mode="indeterminate")
            bar.place(relx=.05,rely=.56,relwidth=.90,relheight=.10)
            bar.start(12)
            def cancel():
                cancelled.set()
                stage.configure(text="Cancelling load…")
                stop_button.configure(state="disabled")
            stop_button=ttk.Button(box,text="Cancel",style="Danger.TButton",command=cancel)
            if progress_title is None:
                stop_button.place(relx=.72,rely=.74,relwidth=.23,relheight=.19)
                popup.protocol("WM_DELETE_WINDOW",cancel)
            else:
                popup.protocol("WM_DELETE_WINDOW",lambda:None)
        def report(fraction,stage):
            if cancelled.is_set():
                raise CancelledError()
            updates.put((fraction,stage))
        future=self.pool.submit(fn,report) if reportable else self.pool.submit(fn)
        self.future=future
        def poll():
            latest=None
            while True:
                try:
                    latest=updates.get_nowait()
                except Empty:
                    break
            if latest and not cancelled.is_set():
                fraction,label=latest
                for widget in (bar,self.progress):
                    mode="indeterminate" if fraction is None else "determinate"
                    if str(widget["mode"])!=mode:
                        widget.stop()
                        widget.configure(mode=mode)
                        if fraction is None:
                            widget.start(12)
                    if fraction is not None:
                        widget.configure(value=100*fraction)
                caption=label if fraction is None else f"{label}   {fraction:.0%}"
                if fraction is not None and .04<fraction<1:
                    eta.configure(text=f"Estimated remaining time   {max(1,round((monotonic()-started)*(1-fraction)/fraction))} s")
                else:
                    eta.configure(text="Preparing…" if fraction is None or fraction<.05 else "Finishing…")
                stage.configure(text=caption)
                self.status.set(caption)
            if not future.done():
                self.work_poll=self.root.after(55,poll)
                return
            self.work_poll=None
            self.future=None
            self.cancel_load=None
            self.progress.stop()
            self.progress.configure(mode="determinate",value=0)
            self.root.config(cursor="")
            self.tool_activity()
            if popup is not None:
                popup.destroy()
            try:
                result=future.result()
                if cancelled.is_set():
                    raise CancelledError()
                self.status.set("Ready")
                done(result)
            except CancelledError:
                self.status.set("Load cancelled")
                self.log_event("Load cancelled")
            except Exception as e:
                (on_error or self.error)(e)
        self.work_poll=self.root.after(30,poll)

    def build(self):
        header=ttk.Frame(self.root,padding=(24,8,24,7))
        header.pack(fill="x")
        header.columnconfigure(0,weight=1,uniform="header")
        header.columnconfigure(1,weight=1,uniform="header")
        header.columnconfigure(2,weight=1,uniform="header")
        branding=ttk.Frame(header)
        branding.grid(row=0,column=0,sticky="w")
        ttk.Label(branding,image=self.icon).pack(side="left",padx=(0,8))
        brand=ttk.Frame(branding)
        brand.pack(side="left")
        ttk.Label(brand,text=BRAND,font=("Segoe UI Semibold",22),foreground=TEAL).pack(anchor="w")
        ttk.Label(brand,text="fUSI ANALYSIS STUDIO",foreground=MUTED).pack(anchor="w")
        queue=ttk.Frame(header)
        queue.grid(row=0,column=1)
        ttk.Button(queue,textvariable=self.save_badge,style="StudioHeader.TButton",command=self.save_report,width=22).pack(
            side="left",padx=(0,8))
        ttk.Button(queue,text="SAVE SESSION",style="StudioHeader.TButton",command=self.command("save_session"),width=13).pack(side="left")
        tag=ttk.Frame(header)
        tag.grid(row=0,column=2,sticky="e")
        ttk.Label(tag,textvariable=self.animal_badge,foreground="#6fdbad",font=("Arial",13,"bold")).pack(anchor="e",pady=2)
        ttk.Label(tag,textvariable=self.active_badge,foreground="#7ac6e8",font=("Arial",12,"bold")).pack(anchor="e")
        self.tabs=ttk.Notebook(self.root)
        self.tabs.pack(fill="both",expand=True,padx=12,pady=(0,2))
        dashboard=ttk.Frame(self.tabs,padding=(8,9,8,2))
        right=ttk.Frame(self.tabs,padding=5)
        self.viewer=right
        self.tabs.add(dashboard,text="  Studio  ")
        self.dashboard=dashboard
        self.tabs.bind("<ButtonPress-1>",self.tab_click)
        self.tabs.bind("<ButtonPress-2>",lambda e:self.tab_click(e,True))
        self.tabs.bind("<<NotebookTabChanged>>",self.tab_changed)
        self.root.bind("<Control-w>",lambda e:self.close_tab())
        self.home=Home(dashboard,self)

        menubar=tk.Menu(self.root)
        for group,actions in self.action_groups():
            menu=tk.Menu(menubar,tearoff=False)
            menubar.add_cascade(label=group.split(" & ")[0],menu=menu)
            for title,fn in actions:
                menu.add_command(label=title,command=self.command(fn))
        workspace_menu=tk.Menu(menubar,tearoff=False)
        def list_tabs():
            workspace_menu.delete(0,"end")
            pinned={str(t.page):f"{t.kind} · {t.label}" for t in self.tools.values()}
            for page in self.tabs.tabs():
                title=pinned.get(page,self.tabs.tab(page,"text").strip().rstrip("×").strip())
                workspace_menu.add_command(label=title,command=lambda p=page:self.tabs.select(p))
            workspace_menu.add_separator()
            workspace_menu.add_command(label="Close current tab",accelerator="Ctrl+W",command=self.close_tab,
                state="disabled" if self.tabs.select()==str(self.dashboard) else "normal")
        workspace_menu.configure(postcommand=list_tabs)
        menubar.add_cascade(label="Tabs",menu=workspace_menu)
        self.root.config(menu=menubar)
        right.columnconfigure(1,weight=1)
        right.rowconfigure(0,weight=1)
        side=sidebar(right,"#152a39",380,fraction=.275,panel=True)
        ttk.Label(side,text="Time-Course Viewer",style="Panel.TLabel",font=("Arial",21,"bold"),foreground=TEAL).pack(anchor="w",pady=(0,12))
        def field(text):
            ttk.Label(side,text=text,style="Panel.TLabel",font=("Arial",15,"bold"),
                      foreground="#78ded4",padding=(0,4)).pack(fill="x",pady=(15,5))
        field("Active dataset")
        self.pick=ttk.Combobox(side,textvariable=self.title,state="readonly",width=27,font=("Arial",14))
        self.pick.pack(fill="x",ipady=4)
        self.pick.bind("<<ComboboxSelected>>",self.select_dataset)
        field("Display mode")
        self.views=ttk.Combobox(side,textvariable=self.view,width=22,state="readonly",font=("Arial",14))
        self.views.pack(fill="x",ipady=4)
        self.views.bind("<<ComboboxSelected>>",lambda e:self.draw())
        display_controls=ttk.Frame(side,style="Panel.TFrame")
        display_controls.pack(fill="x",pady=4)
        display_controls.columnconfigure(1,weight=1)
        for row,(label,var,lo,hi) in enumerate((
            ("Brightness",self.brightness,-1,1),("Contrast",self.contrast,.1,5),("Gamma",self.gamma,.1,5))):
            ttk.Label(display_controls,text=label,style="Panel.TLabel",font=("Arial",14)).grid(row=row,column=0,sticky="w",pady=6)
            ttk.Scale(display_controls,style="Studio.Horizontal.TScale",from_=lo,to=hi,variable=var,command=lambda _:self.draw(frame_only=True)).grid(row=row,column=1,sticky="ew",padx=5)
        colors=ttk.Combobox(display_controls,textvariable=self.grayscale,values=("gray","hot"),state="readonly",width=12,font=("Arial",15))
        colors.grid(row=3,column=0,sticky="w",ipady=6,pady=(4,0))
        colors.bind("<<ComboboxSelected>>",lambda _:self.draw(frame_only=True))
        ttk.Checkbutton(display_controls,text="Histogram equalization",style="Panel.TCheckbutton",variable=self.hist_eq,
                        command=lambda:self.draw(frame_only=True)).grid(row=3,column=1,sticky="w")
        field("PSC baseline (s)")
        baserow=ttk.Frame(side,style="Panel.TFrame")
        baserow.pack(fill="x")
        self.base_start,self.base_end=tk.StringVar(),tk.StringVar()
        for v in (self.base_start,self.base_end):
            en=ttk.Entry(baserow,textvariable=v,width=8,font=("Arial",13))
            en.pack(side="left",padx=(0,3))
            en.bind("<Return>",lambda _:self.guarded(self.apply_viewer_baseline)())
        ttk.Button(baserow,text="Apply",command=self.guarded(self.apply_viewer_baseline)).pack(side="left")
        field("Time course")
        self.roibox=ttk.Combobox(side,textvariable=self.roivar,width=23,state="readonly",font=("Arial",14))
        self.roibox.pack(fill="x")
        self.roibox.bind("<<ComboboxSelected>>",lambda e:self.draw())
        self.viewer_hover_button=ttk.Button(side,text="HOVER ROI OFF",style="Danger.TButton",command=self.flip_viewer_hover)
        self.viewer_hover_button.pack(fill="x",pady=(10,5))
        field("ROI width (px)")
        ttk.Spinbox(side,from_=2,to=150,increment=1,textvariable=self.roi_width,width=8,font=("Arial",13),command=self.preview_viewer_roi).pack(anchor="w",ipady=3)
        field("Time-course processing")
        prep=ttk.Frame(side,style="Panel.TFrame")
        prep.pack(fill="x")
        prep.columnconfigure(1,weight=1)
        mode=tk.StringVar(value="None")
        despike_enabled=tk.BooleanVar(value=True)
        vals=[tk.StringVar(value=str(v)) for v in (.05,.20,4,5.)]
        self.trace_settings=("None",.05,.20,4,5.)
        def update_trace(*_):
            try:
                lo,hi,order,threshold=float(vals[0].get()),float(vals[1].get()),int(vals[2].get()),float(vals[3].get())
                if not np.isfinite([lo,hi,threshold]).all() or order<1 or threshold<0:
                    return
            except ValueError:
                return
            self.trace_settings=(mode.get(),lo,hi,order,threshold if despike_enabled.get() else 0.)
            self.draw()
        ttk.Label(prep,text="Filter",style="Panel.TLabel").grid(row=0,column=0,sticky="w")
        filter_box=ttk.Combobox(prep,textvariable=mode,state="readonly",values=("None","Low-pass","High-pass","Band-pass"),width=13)
        filter_box.grid(row=0,column=1,sticky="ew",pady=3)
        filter_box.bind("<<ComboboxSelected>>",update_trace)
        for row,(label,var) in enumerate(zip(("Low cutoff (Hz)","High cutoff (Hz)","Order","Despike Z"),vals),1):
            ttk.Label(prep,text=label,style="Panel.TLabel").grid(row=row,column=0,sticky="w",pady=3)
            box=ttk.Entry(prep,textvariable=var,width=7)
            box.grid(row=row,column=1,sticky="w",pady=2,ipady=2)
            box.bind("<Return>",update_trace)
            box.bind("<FocusOut>",update_trace)
        ttk.Checkbutton(prep,text="Despike time course",variable=despike_enabled,style="Panel.TCheckbutton",command=update_trace).grid(row=5,column=0,columnspan=2,sticky="w",pady=3)
        field("Imregdemons preprocessing")
        self.viewer_blocks=tk.IntVar(value=50)
        self.viewer_iterations=tk.IntVar(value=25)
        self.viewer_average=tk.StringVar(value="Mean")
        demons=ttk.Frame(side,style="Panel.TFrame")
        demons.pack(fill="x")
        for row,(label,var) in enumerate((("Frames per block",self.viewer_blocks),("Iterations",self.viewer_iterations))):
            ttk.Label(demons,text=label,style="Panel.TLabel").grid(row=row,column=0,sticky="w",pady=4)
            ttk.Entry(demons,textvariable=var,width=8).grid(row=row,column=1,sticky="w",padx=5,ipady=2)
        ttk.Combobox(demons,textvariable=self.viewer_average,values=("Mean","Median","None"),state="readonly",width=10).grid(row=2,column=1,sticky="w",padx=5)
        ttk.Button(side,text="Apply Imregdemons",style="Start.TButton",command=self.command("viewer_demons")).pack(fill="x",pady=6)
        field("Anatomical underlay")
        u=ttk.Combobox(side,textvariable=self.bg,values=("Doppler","B-mode","Blend","Atlas"),state="readonly",width=15)
        u.pack(fill="x")
        u.bind("<<ComboboxSelected>>",lambda e:self.guarded(self.underlay_changed)())
        self.geom=ttk.Label(side,style="Panel.TLabel",foreground=MUTED,wraplength=230,padding=(0,12))
        self.geom.pack(anchor="w")
        ttk.Button(side,text="Close tab",style="Danger.TButton",command=lambda:self.close_tab(self.viewer)).pack(side="bottom",fill="x")
        plot=ttk.Frame(right)
        plot.grid(row=0,column=1,sticky="nsew")
        plot.columnconfigure(0,weight=1)
        plot.rowconfigure(0,weight=1)
        self.figure=Figure(figsize=(7,5),facecolor=BG)
        self.ax,self.trace=self.figure.subplots(2,1,gridspec_kw={"height_ratios":[1.45,1]})
        self.figure.subplots_adjust(left=.085,right=.93,top=.95,bottom=.09,hspace=.32)
        self.cax=self.figure.add_axes([.945,.5,.015,.25])
        self.cax.set_visible(False)
        self.canvas=FigureCanvasTkAgg(self.figure,master=plot)
        self.viewer_hover=HoverTrace(self.canvas,self.ax,self.trace)
        self.canvas.get_tk_widget().grid(row=0,column=0,sticky="nsew")
        self.canvas.mpl_connect("button_press_event",self.click)
        self.canvas.mpl_connect("motion_notify_event",self.hover)
        self.canvas.mpl_connect("key_press_event",self.key)
        scroll_canvas(self.canvas,self.move_slice)
        nav=ttk.Frame(plot,padding=(5,2))
        nav.grid(row=1,column=0,sticky="ew")
        for label,var,attr in [("Slice",self.z,"zbar"),("Frame",self.frame,"tbar")]:
            ttk.Label(nav,text=label).pack(side="left",padx=(8,2))
            scale=tk.Scale(nav,from_=1,to=2,orient="horizontal",variable=var,showvalue=True,
                           command=(lambda _:self.draw()) if attr=="zbar" else (lambda _:self.draw(frame_only=True)),
                           bg=BG,troughcolor="#254859",fg=TEXT,highlightthickness=0,length=90,width=18,sliderlength=26)
            scale.pack(side="left",fill="x",expand=True)
            setattr(self,attr,scale)
        row=ttk.Frame(plot,padding=(5,4))
        row.grid(row=2,column=0,sticky="ew")
        self.play=ttk.Button(row,text="Play",style="Start.TButton",command=self.toggle)
        self.play.pack(side="left",padx=4)
        ttk.Button(row,text="Replay",style="Start.TButton",command=self.replay).pack(side="left")
        ttk.Label(row,text="Speed (×)").pack(side="left",padx=(10,3))
        ttk.Spinbox(row,from_=.25,to=8,increment=.25,textvariable=self.speed,width=5).pack(side="left")
        ttk.Checkbutton(row,text="Loop",variable=self.loop).pack(side="left",padx=4)
        ttk.Label(row,text="Wheel or ← → for slices   ·   Space to play / pause",foreground=MUTED).pack(side="left",padx=10)
        foot=ttk.Frame(self.root,padding=(19,11,22,12))
        foot.pack(side="bottom",fill="x",before=self.tabs)
        self.activity=tk.Label(foot,text="NO RECORDING",font=self.home.action_font,fg=TEXT,padx=12,pady=7,width=26)
        foot.columnconfigure(1,weight=1)
        self.activity.grid(row=0,column=0,padx=(0,12),sticky="w")
        ttk.Label(foot,textvariable=self.status,foreground=MUTED,width=1).grid(row=0,column=1,sticky="ew")
        self.progress=ttk.Progressbar(foot,mode="determinate",length=110)
        controls=ttk.Frame(foot)
        controls.grid(row=0,column=3,sticky="e")
        for label,action,tint,edge,highlight,hover in (
            ("HELP",self.guide,"#296bd1","#5999ff","#78b8ff","#367de2"),
            ("EXPORT LOG",self.export_log,"#0a8c80","#33ccb8","#52ebd7","#139f92"),
            ("PUB READY",self.command("publication_ready"),"#6e47c7","#a67aff","#c599ff","#8157db"),
            ("CLOSE",self.close,"#a83840","#e66166","#ff8085","#bd474e"),
        ):
            b=RoundedButton(controls,label,action,tint,("Segoe UI",11,"bold"),edge=edge,top_line=highlight,
                            hover=hover,bg=BG,width=122,height=49)
            b.pack(side="left",padx=(8,0))
        self.progress.grid(row=0,column=2,padx=10)

    def accept(self,scan,reset=False,label=None,mean=None,project=None,saved=(),traces=None):
        if reset:
            self.workspace_id+=1
            self.current=None
            self.stage_files={}
            self.stage_times={}
            self.grids={}
            self.datasets=[]
            self.dataset_maps={}
            self.means={}
            self.slice_traces={}
            self.saved_results=list(saved)
            self.project=project
            self.rois={}
            self.roi_colors.clear()
            self.labels=self.anatomy=self.bmode=self.mask=self.overlay_mask=None
            self.spatial_meta={}
            self.atlas_names={}
            self.bg.set("Doppler")
        self.datasets.append((label or scan.name,scan))
        index=len(self.datasets)-1
        self.stage_times[index]=time()
        if mean is not None:
            self.means[index]=mean
        if traces is not None:
            self.slice_traces[index]=traces
        self.refresh_dataset_choices(index)
        self.select_dataset()
        self.tool_activity()
        if reset:
            self.tabs.select(self.dashboard)
        self.log_event("Active dataset · "+(label or scan.name))
        self.status.set("Active dataset · "+(label or scan.name))

    @staticmethod
    def compact_name(name,limit=35):
        return name if len(name)<=limit else name[:limit-13]+"…"+name[-12:]

    def dataset_label(self,name,path=None,scan=None,raw=False,stamp=None):
        import re
        info=scan.info if scan is not None else {}
        animal,scan_id=recording_identity(name,path,info)
        if animal and scan_id:
            base=f"{animal}_scan{scan_id}"
            stage=re.sub(r"(?i)^.*?scan[_ -]?0*\d+[_ -]*","",name).strip()
            stage=re.sub(r"(?i)\.(?:mat|npz|npy|nii(?:\.gz)?)$","",stage)
            stage=re.sub(r"(?:_|^)(?:19|20)\d{6}(?:_\d{6})?$","",stage)
            stage=re.sub(r"[^a-zA-Z0-9.]+","_",stage).strip("_")
            label=base+"_"+("raw" if raw else (stage or "processed"))
            label=self.compact_name(label,32)
        else:
            label=self.compact_name(name,35)
        if path and stamp is None:
            try:
                stamp=Path(path).stat().st_mtime
            except OSError:
                pass
        if stamp:
            label+=" | "+datetime.fromtimestamp(stamp).strftime("%d/%m/%y")
        return label

    def refresh_dataset_choices(self,index):
        def stamp(path,fallback):
            try:
                return Path(path).stat().st_mtime if path else fallback
            except OSError:
                return fallback
        rows=[]
        for i,(name,scan) in enumerate(self.datasets):
            src=self.stage_files.get(i) or (self.project.source if self.project else scan.info.get("source"))
            raw=i==0 and scan.units=="power" and not scan.info.get("history") and (
                self.project is not None and Path(self.project.source).suffix.lower()!=".npz")
            date_path=self.stage_files.get(i) or (src if i==0 else None)
            modified=stamp(date_path,self.stage_times.get(i,0))
            label=self.dataset_label(name,src,scan,raw=raw,stamp=modified)
            rows.append((modified,i,label))
        for path in self.saved_results:
            rows.append((stamp(path,0),path,self.dataset_label(self.saved_labels.get(path,path.stem),path)))
        rows.sort(key=lambda row:row[0],reverse=True)
        self.dataset_order=[row[1] for row in rows]
        labels=[row[2] for row in rows]
        counts={label:labels.count(label) for label in set(labels)}
        labels=[f"{label} ({i+1})" if counts[label]>1 else label for i,label in enumerate(labels)]
        self.pick["values"]=labels
        self.home.pick["values"]=labels
        pos=self.dataset_order.index(index)
        self.pick.current(pos)
        self.home.pick.current(pos)

    def select_dataset(self,event=None):
        pos=self.pick.current()
        if self.future is not None:
            self.refresh_dataset_choices(self.active_index)
            return
        if not 0<=pos<len(self.dataset_order):
            return
        index=self.dataset_order[pos]
        if isinstance(index,Path):
            self.refresh_dataset_choices(self.active_index)
            self.open_path(index,as_stage=True)
            return
        self.active_index=index
        name,selected=self.datasets[index]
        source=self.stage_files.get(index) or (self.project.source if self.project else selected.info.get("source"))
        animal,scan_id=recording_identity(name,source,selected.info)
        self.animal_badge.set("ANIMAL  /  "+(animal or "—"))
        self.active_badge.set(f"SCAN  /  {scan_id or '—'}    ·    "+self.compact_name(self.pick.get(),40))
        grid=self.spatial_grid
        if self.current is not None and grid(self.current)!=grid(selected):
            self.grids[grid(self.current)]=(self.rois,self.labels,self.anatomy,self.bmode,self.mask,self.overlay_mask,self.spatial_meta,self.atlas_names,self.bg.get())
            (self.rois,self.labels,self.anatomy,self.bmode,self.mask,self.overlay_mask,self.spatial_meta,self.atlas_names,bg)=self.grids.get(
                grid(selected),({},None,None,None,None,None,{},{}, "Doppler"))
            self.bg.set(bg)
        self.stop_playback()
        self.hover_xy=None
        self.current=selected
        self.display_limits={}
        self.viewer_base={}
        self.psc_trace_cache=None
        count=min(1000,len(selected.time))
        self.base_intervals=[slice(0,count)]*selected.image.shape[2]
        a=min(selected.clock(z)[0] for z in range(selected.image.shape[2]))
        b=max(selected.clock(z)[count-1] for z in range(selected.image.shape[2]))
        if b<=a:
            b=a+selected.tr
        self.base_start.set(f"{a:.8g}")
        self.base_end.set(f"{b:.8g}")
        self.maps=self.dataset_maps.setdefault(index,{})
        self.trace_cache={}
        self.color_range=None
        if index not in self.means:
            self.means[index]=pp.finite_mean(self.current.image,-1)
        self.mean=self.means[index]
        self.zbar.configure(to=self.current.image.shape[2])
        self.tbar.configure(to=len(self.current.time))
        self.z.set((self.current.image.shape[2]+1)//2)
        self.frame.set(1)
        self.draw_spec=None
        self.view.set("Raw Intensity" if self.current.units=="power" else "PSC frame")
        self.roivar.set("Slice mean")
        self.home.update(self.current,self.project)
        self.refresh()

    def refresh(self):
        self.views["values"]=["Raw Intensity" if self.current.units=="power" else "PSC frame","Normalized","% Signal Change","Temporal mean",*self.maps]
        self.roibox["values"]=["Slice mean",*self.rois]
        self.trace_cache={}
        self.draw()

    def selected_trace(self,z):
        name=self.roivar.get()
        cache=(name,z)
        if cache in self.trace_cache:
            return self.trace_cache[cache]
        roi=self.rois.get(name)
        a=self.current.image
        t=self.current.clock(z)
        if roi is None:
            if self.mask is None and self.active_index in self.slice_traces:
                return t,self.slice_traces[self.active_index][z]
            m=None if self.mask is None else self.mask[:,:,z]
            y=np.nanmean(a[:,:,z][m] if m is not None else a[:,:,z].reshape(-1,a.shape[-1]),axis=0)
        else:
            active=np.flatnonzero(roi.any(axis=(0,1)))
            if self.current.slice_time is not None:
                if len(active)==1:
                    z=active[0]
                    t=self.current.clock(z)
                select=roi[:,:,z]
                y=np.nanmean(a[:,:,z][select],axis=0) if select.any() else np.full(a.shape[-1],np.nan)
            else:
                y=np.nanmean(a[roi],axis=0)
        self.trace_cache[cache]=t,y
        return t,y

    def apply_viewer_baseline(self):
        try:
            a,b=float(self.base_start.get()),float(self.base_end.get())
            intervals=pp.windows(self.current,a,b)
        except (ValueError,TypeError) as e:
            raise ValueError(f"Check the baseline interval. {e}") from e
        self.viewer_base={}
        self.psc_trace_cache=None
        self.base_intervals=intervals
        self.view.set("% Signal Change")
        self.draw()

    def clean_viewer_trace(self,t,data,settings=None):
        from scipy import signal
        from scipy.interpolate import interp1d
        mode,lo,hi,order,threshold=self.trace_settings if settings is None else settings
        if threshold<0 or order<1:
            raise ValueError("Choose a nonnegative despike threshold and positive filter order.")
        val=np.array(data,dtype=float)
        if threshold>0:
            med=np.nanmedian(val)
            mad=np.nanmedian(abs(val-med))
            if mad>np.finfo(float).eps:
                spikes=.6745*abs(val-med)>threshold*mad
                keep=np.isfinite(val)&~spikes
                if spikes.any() and keep.sum()>=2:
                    val[spikes]=interp1d(t[keep],val[keep],fill_value="extrapolate")(t[spikes])
        if mode=="None":
            return val
        if len(t)<3:
            raise ValueError("Filtering needs at least three samples.")
        dt=np.median(np.diff(t))
        if not np.allclose(np.diff(t),dt,rtol=.01):
            raise ValueError("Resample to a uniform acquisition clock for time-course filtering.")
        kinds={"Low-pass":("lowpass",hi),"High-pass":("highpass",lo),"Band-pass":("bandpass",(lo,hi))}
        kind,cut=kinds[mode]
        sos=signal.butter(order,cut,btype=kind,fs=1/dt,output="sos")
        return signal.sosfiltfilt(sos,val)

    def move_slice(self,step):
        if self.current is not None:
            self.z.set(int(np.clip(self.z.get()+step,1,self.current.image.shape[2])))
            self.draw()

    def flip_viewer_hover(self):
        self.live.set(not self.live.get())
        self.toggle_viewer_hover()

    def toggle_viewer_hover(self):
        self.viewer_hover_button.configure(text="HOVER ROI ON" if self.live.get() else "HOVER ROI OFF",
                                           style="Start.TButton" if self.live.get() else "Danger.TButton")
        self.hover_xy=None
        self.viewer_hover.update()

    def hover(self,event):
        if not self.live.get() or self.draw_spec or self.current is None:
            return
        xy=None if event.inaxes!=self.ax or event.xdata is None else (round(event.ydata),round(event.xdata))
        if xy==self.hover_xy:
            return
        self.hover_xy=xy
        if self.hover_timer is None:
            def preview():
                self.hover_timer=None
                if self.tabs.select()==str(self.viewer):
                    self.preview_viewer_roi()
            self.hover_timer=self.root.after(28,preview)

    def roi_box(self,y,x):
        try:
            width=self.roi_width.get()
        except tk.TclError:
            width=10
        return roi_box(y,x,width,self.current.image.shape[:2])

    def display_roi_trace(self,clock,y,key):
        if key=="Normalized" and np.isfinite(y).any():
            y=(y-np.nanmin(y))/max(float(np.nanmax(y)-np.nanmin(y)),1e-10)
        try:
            return self.clean_viewer_trace(clock,y)
        except ValueError:
            return y

    def preview_viewer_roi(self):
        if not self.live.get() or self.hover_xy is None or self.draw_spec:
            self.viewer_hover.update()
            return
        z=self.z.get()-1
        box=self.roi_box(*self.hover_xy)
        clock=self.current.clock(z)
        key=self.view.get()
        if key=="% Signal Change" and self.current.units=="power":
            trace=self.viewer_psc_trace(z,box)
        else:
            trace=pp.finite_mean(self.current.image[:,:,z,:][box],(0,1))
        self.viewer_hover.update(box,clock,self.display_roi_trace(clock,trace,key))

    def baseline_plane(self,z):
        if z not in self.viewer_base:
            self.viewer_base[z]=pp.finite_mean(self.current.image[:,:,z,self.base_intervals[z]],-1)
        return self.viewer_base[z]

    def viewer_psc_trace(self,z,box):
        region=self.rois.get(self.roivar.get())
        key=(z,id(region),id(self.mask),None if box is None else tuple((s.start,s.stop) for s in box))
        if self.psc_trace_cache and self.psc_trace_cache[0]==key:
            return self.psc_trace_cache[1]
        planes=[z]
        if box is None and region is not None:
            used=np.flatnonzero(region.any(axis=(0,1)))
            if self.current.slice_time is None or len(used)==1:
                planes=used
        data=self.current.image
        total=np.zeros(data.shape[-1])
        count=np.zeros(data.shape[-1],int)
        for plane in planes:
            movie=data[:,:,plane,:]
            baseline=self.baseline_plane(plane)
            if box:
                movie=movie[box]
                baseline=baseline[box]
            elif region is not None or self.mask is not None:
                selected=(region if region is not None else self.mask)[:,:,plane]
                baseline=np.where(selected,baseline,np.nan)
            stride=max(1,(8*1024**2)//max(1,baseline.size*4))
            for start in range(0,data.shape[-1],stride):
                span=slice(start,start+stride)
                pct=relative(movie[...,span],baseline[...,None],"power")
                valid=np.isfinite(pct)
                total[span]+=np.sum(pct,where=valid,axis=(0,1),dtype=np.float64)
                count[span]+=valid.sum(axis=(0,1))
        result=np.divide(total,count,out=np.full_like(total,np.nan),where=count>0)
        self.psc_trace_cache=key,result
        return result

    def draw(self,frame_only=False):
        if self.current is None:
            return
        a=self.current.image
        z=int(np.clip(self.z.get()-1,0,a.shape[2]-1))
        k=int(np.clip(self.frame.get()-1,0,a.shape[-1]-1))
        self.ax.set_axis_off()
        clock=self.current.clock(z)
        self.geom.config(text=f"{self.current.mode}     ·     {a.shape[0]} × {a.shape[1]} × {a.shape[2]}     ·     {a.shape[-1]} frames     ·     {self.current.units}     ·     median TR {self.current.tr:.4g} s")
        key=self.view.get()
        under=self.current.power_underlay[:,:,z] if self.current.power_underlay is not None else self.mean[:,:,z]
        if key=="Temporal mean":
            under=self.mean[:,:,z]
        def norm(v):
            finite=v[np.isfinite(v)]
            if not len(finite):
                return np.zeros_like(v)
            lo,hi=np.percentile(finite,self.appearance[:2])
            return np.clip((v-lo)/max(1e-10,hi-lo),0,1)**(1/self.appearance[2])
        if self.bg.get() in ("B-mode","Blend") and self.bmode is not None:
            b=norm(self.bmode[:,:,z])
            mix=self.appearance[3]
            under=b if self.bg.get()=="B-mode" else b*mix+norm(under)*(1-mix)
        if self.bg.get()=="Atlas" and self.anatomy is not None:
            under=self.anatomy[:,:,z]
        is_map=key in self.maps or key=="PSC frame"
        if key=="Raw Intensity" and self.bg.get()=="Doppler":
            under=a[:,:,z,k]
        if key in ("Normalized","% Signal Change"):
            under=a[:,:,z,k]
        if key=="Raw Intensity" and self.bg.get()=="Doppler":
            if z not in self.display_limits:
                indices=np.unique(np.floor(np.linspace(0,a.shape[-1]-1,min(20,a.shape[-1]))+.5).astype(int))
                sample=a[:,:,z,indices].ravel(order="F")
                sample=sample[::max(1,int(np.ceil(sample.size/1e6)))]
                v=sample[np.isfinite(sample)]
                self.display_limits[z]=np.percentile(v,(1,99)) if v.size else (0,1)
            lo,hi=self.display_limits[z]
            shown=np.clip((under-lo)/max(float(hi-lo),1e-10),0,1)
        elif key=="% Signal Change":
            values=relative(under,self.baseline_plane(z),"power") if self.current.units=="power" else under
            finite=values[np.isfinite(values)]
            shown=(values-finite.min())/max(float(np.ptp(finite)),1e-10) if finite.size else np.zeros_like(under)
        elif key=="Normalized":
            finite=under[np.isfinite(under)]
            lo,hi=np.percentile(finite,(1,99)) if finite.size else (0,1)
            shown=np.clip((under-lo)/max(float(hi-lo),1e-10),0,1)
        else:
            shown=norm(under)
        shown=np.clip(shown*self.contrast.get()+self.brightness.get(),0,1)**self.gamma.get()
        if self.hist_eq.get() and np.isfinite(shown).any():
            from skimage.exposure import equalize_hist
            valid=np.isfinite(shown)
            shown=np.where(valid,equalize_hist(np.where(valid,shown,0),nbins=64,mask=valid),np.nan)
        caption=f"{key}     |     slice {z+1} / {a.shape[2]}     ·     frame {k+1} / {len(clock)}     ·     {clock[k]:.2f} s"
        if frame_only and not is_map and self.ax.images and self.last_draw==(id(self.current),z,key) and self.trace.lines:
            self.ax.images[0].set_data(shown)
            self.ax.images[0].set_cmap(self.grayscale.get())
            self.ax.set_title(caption,color=TEXT,fontsize=10)
            self.frame_marker.set_xdata([clock[k]]*2)
            self.canvas.draw_idle()
            return
        self.last_draw=(id(self.current),z,key)
        self.ax.clear()
        self.trace.clear()
        for ax in (self.ax,self.trace):
            ax.set_facecolor(BG)
            ax.tick_params(colors=MUTED,labelsize=8)
            for spine in ax.spines.values():
                spine.set_color("#374b5c")
        self.ax.set_axis_off()
        self.ax.imshow(shown,cmap=self.grayscale.get(),vmin=0,vmax=1,interpolation="nearest")
        for x,label,align in ((.01,"Left","left"),(.99,"Right","right")):
            self.ax.text(x,.98,label,ha=align,va="top",transform=self.ax.transAxes,
                         color="#ff4040",fontsize=11,fontweight="bold")
        self.trace.grid(True,alpha=.22)
        detail=""
        self.cax.clear()
        self.cax.set_visible(False)
        if is_map:
            v=self.maps[key][:,:,z] if key in self.maps else a[:,:,z,k]
            if self.mask is not None:
                v=np.where(self.mask[:,:,z],v,np.nan)
            finite=v[np.isfinite(v)]
            lo,hi=self.color_range or ((-max(.01,np.percentile(abs(finite),98)),max(.01,np.percentile(abs(finite),98))) if len(finite) else (-1,1))
            sign,palette,amin,amax=self.map_style
            if sign=="Positive":
                v=np.where(v>0,v,np.nan)
                lo=max(0,lo)
                hi=max(lo+.01,hi)
            elif sign=="Negative":
                v=np.where(v<0,v,np.nan)
                hi=min(0,hi)
                lo=min(hi-.01,lo)
            alpha=self.appearance[4]
            if amax>amin:
                alpha=alpha*np.nan_to_num(np.clip((abs(v)-amin)/(amax-amin),0,1))
            im=self.ax.imshow(np.ma.masked_invalid(v),cmap=self.palettes[palette],vmin=lo,vmax=hi,alpha=alpha,interpolation="nearest")
            self.cax.set_visible(True)
            self.figure.colorbar(im,cax=self.cax)
            self.cax.yaxis.set_ticks_position("left")
            self.cax.tick_params(colors=MUTED,labelsize=7)
            detail=f"    [{lo:.3g}, {hi:.3g}]"
        if self.labels is not None:
            from skimage.segmentation import find_boundaries
            boundary=find_boundaries(self.labels[:,:,z])
            overlay=np.zeros((*boundary.shape,4))
            overlay[boundary]=[.99,.74,.29,.72]
            self.ax.imshow(overlay,interpolation="nearest")
        style_time_axis(self.trace)
        chosen=self.roivar.get()
        roi=self.rois.get(chosen)
        region_names=[name for name,region in self.rois.items() if name.startswith("Live ROI") and region[:,:,z].any()]
        for name in region_names:
            plane=self.rois[name][:,:,z]
            tint=roi_color(self.roi_colors,(id(self.rois),name))
            if not plane.all():
                self.ax.contour(plane,levels=[.5],colors=[tint],linewidths=1.5)
            else:
                from matplotlib.patches import Rectangle
                self.ax.add_patch(Rectangle((-.5,-.5),plane.shape[1],plane.shape[0],fill=False,edgecolor=tint,lw=1.5))
        if roi is not None and chosen not in region_names and roi[:,:,z].any() and not roi[:,:,z].all():
            self.ax.contour(roi[:,:,z],levels=[.5],colors=[TEAL],linewidths=1)
        if self.draw_spec and self.points:
            x,y=np.asarray(self.points).T
            self.ax.plot(x,y,"o-",color=TEAL)
        self.ax.set_title(f"{caption}{detail}",color=TEXT,fontsize=10)
        if chosen in self.rois and (chosen in region_names or not chosen.startswith("Live ROI")):
            t,y=self.selected_trace(z)
            if key=="% Signal Change" and self.current.units=="power":
                y=self.viewer_psc_trace(z,None)
            tint=roi_color(self.roi_colors,(id(self.rois),chosen))
            self.trace.plot(t,self.display_roi_trace(t,y,key),color=tint,lw=1.4,label=chosen)
        for name in region_names:
            if name==chosen:
                continue
            mask=self.rois[name][:,:,z]
            data=a[:,:,z,:][mask]
            if key=="% Signal Change" and self.current.units=="power":
                data=relative(data,self.baseline_plane(z)[mask][:,None],"power")
            trace=self.display_roi_trace(clock,pp.finite_mean(data,0),key)
            self.trace.plot(clock,trace,lw=1.4,color=roi_color(self.roi_colors,(id(self.rois),name)),label=name)
        if region_names:
            self.trace.legend(loc="upper right",fontsize=8,facecolor="#102234",labelcolor=TEXT)
        self.frame_marker=self.trace.axvline(clock[k],color="#f4b65b",lw=1,label="_frame_marker")
        self.trace.set_xlim(clock[0],max(clock[-1],clock[0]+self.current.tr))
        self.trace.set(xlabel="Acquisition time (s)",ylabel="PSC (%)" if key=="% Signal Change" else "Normalized" if key=="Normalized" else self.current.units)
        self.trace.xaxis.label.set_color(MUTED)
        self.trace.yaxis.label.set_color(MUTED)
        self.viewer_hover.attach()
        self.preview_viewer_roi()
        self.canvas.draw_idle()

    def click(self,event):
        self.canvas.get_tk_widget().focus_set()
        if event.inaxes==self.trace and event.xdata is not None and self.current:
            t=self.current.clock(self.z.get()-1)
            self.frame.set(int(np.argmin(abs(t-event.xdata)))+1)
            self.draw(frame_only=True)
            return
        if self.future is not None or event.inaxes!=self.ax or event.xdata is None:
            return
        if self.draw_spec:
            if event.button==3:
                self.guarded(self.finish_draw)()
            elif event.button==1:
                self.points.append((event.xdata,event.ydata))
                if self.draw_spec[1]!="Polygon" and len(self.points)==2:
                    self.guarded(self.finish_draw)()
                else:
                    self.draw()
            return
        if self.live.get() and event.button==3 and event.ydata is not None:
            z=self.z.get()-1
            near=[]
            for name,region in self.rois.items():
                if name.startswith("Live ROI") and region[:,:,z].any():
                    yy,xx=np.where(region[:,:,z])
                    distance=(yy.mean()-event.ydata)**2+(xx.mean()-event.xdata)**2
                    near.append((distance,name))
            if near:
                self.roivar.set(min(near)[1])
                self.remove_roi()
            return
        if self.live.get() and event.button==1 and event.ydata is not None:
            self.hover_xy=(round(event.ydata),round(event.xdata))
            box=self.roi_box(round(event.ydata),round(event.xdata))
            roi=np.zeros(self.current.image.shape[:3],bool)
            roi[box[0],box[1],self.z.get()-1]=True
            self.add_roi("Live ROI",roi)
            return
        if self.labels is not None:
            z=self.z.get()-1
            y,x=round(event.ydata),round(event.xdata)
            if 0<=y<self.labels.shape[0] and 0<=x<self.labels.shape[1]:
                n=int(self.labels[y,x,z])
                self.status.set(f"Label {n}   {self.atlas_names.get(n,'')}   |   row {y+1}, column {x+1}")

    def key(self,event):
        if event.key in ("left","right"):
            self.move_slice(1 if event.key=="right" else -1)
        elif event.key==" ":
            self.toggle()
        elif event.key in ("up","down"):
            self.roi_width.set(int(np.clip(self.roi_width.get()+(1 if event.key=="up" else -1),2,150)))
            self.draw()
        elif event.key=="escape":
            self.draw_spec=None
            self.points=[]
            self.draw()
        elif event.key=="enter" and self.draw_spec:
            self.guarded(self.finish_draw)()

    def stop_playback(self):
        self.playing=False
        if self.play_timer is not None:
            self.root.after_cancel(self.play_timer)
            self.play_timer=None
        if hasattr(self,"play"):
            self.play.configure(text="Play")

    def replay(self):
        self.stop_playback()
        self.frame.set(1)
        self.toggle()

    def toggle(self):
        if self.playing:
            self.stop_playback()
            return
        if self.current is None:
            return
        if self.frame.get()==len(self.current.time):
            self.frame.set(1)
        self.playing=True
        self.play.configure(text="Pause")
        def step():
            self.play_timer=None
            if not self.playing:
                return
            n=len(self.current.time)
            if self.frame.get()==n and not self.loop.get():
                self.stop_playback()
                return
            self.frame.set(self.frame.get()%n+1)
            self.draw(frame_only=True)
            try:
                speed=np.clip(self.speed.get(),.25,8)
            except tk.TclError:
                speed=1.
            self.play_timer=self.root.after(round(100/speed),step)
        self.play_timer=self.root.after(100,step)

    def open_recording(self):
        path=filedialog.askopenfilename(parent=self.root,title="Open fUSI recording",initialdir=self.dialog_dir("raw"),filetypes=FILES)
        if path:
            self.open_path(path)

    def advanced_open(self):
        path=filedialog.askopenfilename(parent=self.root,title="Open recording with options",initialdir=self.dialog_dir("raw"),filetypes=FILES)
        if path:
            self.import_options(path)

    def import_options(self,path):
        opts=form(self.root,"Recording interpretation",[("Acquisition","Auto",("Auto",*MODES)),("MAT variable (optional)","")])
        if opts:
            self.open_path(path,var=opts[1] or None,mode=None if opts[0]=="Auto" else opts[0])

    def open_path(self,path,tr=None,var=None,mode=None,as_stage=False):
        prefs=preferences()
        roots=prefs.get("data_roots",[])
        path=existing_location(Path(path).absolute(),roots)
        session=path.suffix.lower()==".npz"
        def read(report):
            scan=io.load(path,tr,var,mode,progress=report,probe_default=not as_stage)
            extras={}
            if session:
                with np.load(path,allow_pickle=False) as f:
                    extras={k:f[k] for k in f.files if k.startswith(("roi_","map_")) or k in ("mask","overlay_mask","labels","anatomy","bmode","workspace","fit_map_names")}
            mean,traces=io.preview(scan,report)
            report(.98,"Locating analysis folder")
            if as_stage:
                project=self.project
            elif session and scan.info.get("synthetic"):
                project=None
            else:
                source=existing_location(scan.info.get("source") or path,roots) if session else path
                saved=scan.info.get("analysis_folder") if session else None
                project=project_for(source if source.exists() else path,existing_location(saved,roots) if saved else None)
            ws=json.loads(str(extras.get("workspace","{}")))
            rois={name:extras["roi_"+str(i)] for i,name in enumerate(ws.get("rois",[]))}
            map_names=ws.get("maps",[]) if "workspace" in extras else json.loads(str(extras.get("fit_map_names","[]")))
            maps={name:extras["map_"+str(i)] for i,name in enumerate(map_names)}
            for array in [*rois.values(),*maps.values(),*(extras[k] for k in ("mask","overlay_mask","labels","anatomy","bmode") if k in extras)]:
                if array.shape!=scan.image.shape[:3]:
                    raise ValueError("A saved region, map or underlay has a different grid from its recording.")
            report(1.,"Recording ready")
            return scan,mean,traces,project,extras,ws,rois,maps

        def finish(result):
            scan,mean,traces,project,extras,ws,rois,maps=result
            if as_stage:
                self.saved_results.remove(path)
                self.stage_files[len(self.datasets)]=path
                self.accept(scan,label=self.saved_labels.get(path,path.stem),mean=mean,traces=traces)
                if "workspace" in extras:
                    self.restore_workspace(extras,ws,rois,maps)
                elif maps:
                    self.maps.update(maps)
                    self.view.set(next(iter(maps)))
                    self.refresh()
                return
            custom=None
            if not session:
                choice=import_review(self.root,scan,project,preferences().get("output_parent"))
                if not choice:
                    self.status.set("Open recording cancelled")
                    self.log_event("Open cancelled · "+path.name)
                    return
                chosen_mode,dt,folder,custom,timing=choice
                if chosen_mode!=scan.mode:
                    scan.mode=chosen_mode
                    scan.info["acquisition_source"]="User selection"
                replace_clock=(timing!="Detected timing" and (scan.info.get("acquired_clock") or
                               not np.isclose(dt,scan.tr,rtol=1e-12,atol=0) or timing=="Custom interval"))
                if replace_clock and not scan.info.get("bids_clock_locked") and scan.slice_time is None:
                    if scan.info.get("acquired_clock"):
                        scan.info.update(source_times_s=scan.time.tolist(),source_timing=scan.info["timing_source"])
                    scan.time=np.arange(len(scan.time))*dt
                    scan.info.update(TR=dt,timing_source="User-confirmed · "+timing,acquired_clock=False,
                                     sample_span_seconds=float(scan.time[-1]-scan.time[0]))
                project=Project(project.source,project.name,folder)
            if project:
                prepare(result,project,custom)
            else:
                activate(result,None,None,[])

        def prepare(result,project,custom):
            def folders():
                project.prepare()
                return {p:io.saved_label(p) for p in results_in(project.folder) if p!=path}
            def alternate(error):
                if not isinstance(error,OSError):
                    self.error(error)
                    return
                self.log_event(str(error))
                if messagebox.askyesno("Analysis folder unavailable",f"{project.folder}\n\n{error}\n\nChoose a different output parent?",parent=self.root):
                    parent=filedialog.askdirectory(parent=self.root,title="Choose output parent for "+project.name)
                    if parent:
                        prepare(result,Project(project.source,project.name,Path(parent)/project.name),parent)
                        return
                self.status.set("Open recording cancelled")
            self.background("Preparing analysis folder",folders,lambda saved:activate(result,project,custom,saved),alternate)

        def activate(result,project,custom,saved):
            scan,mean,traces,_,extras,ws,rois,maps=result
            if project:
                scan.info["analysis_folder"]=str(project.folder)
            self.last_import=str(path.parent)
            root=data_root(project.source) if project else None
            known=list(dict.fromkeys([str(root),*roots]))[:24] if root else roots
            remember(last_import=self.last_import,data_roots=known,**({"output_parent":str(custom)} if custom else {}))
            self.saved_labels=dict(saved)
            self.accept(scan,reset=True,mean=mean,project=project,saved=saved,traces=traces)
            self.stage_files[0]=path
            self.refresh_dataset_choices(0)
            if "workspace" in extras:
                self.restore_workspace(extras,ws,rois,maps)
            elif maps:
                self.maps.update(maps)
                self.view.set(next(iter(maps)))
                self.refresh()
            if not session:
                self.tabs.select(0)
            self.log_event(f"{scan.mode} · {scan.tr*1000:.5g} ms · {scan.info.get('timing_source','Session clock')}")
            self.status.set("Loaded "+path.name+(f"   ·   {len(saved)} saved datasets available" if saved else ""))
        def recover(error):
            if isinstance(error,io.MissingTiming) and as_stage:
                dt=simpledialog.askfloat("Saved dataset timing",str(error),parent=self.root,minvalue=1e-12)
                if dt is not None:
                    self.open_path(path,dt,var,mode,as_stage=True)
            elif isinstance(error,io.AmbiguousNifti):
                replacement=filedialog.askopenfilename(parent=self.root,title="Spatial NIfTI selected · Choose the original 4D time series",
                                                       initialdir=str(path.parent),filetypes=FILES)
                if replacement:
                    self.open_path(replacement)
                else:
                    self.status.set("Open recording cancelled")
            else:
                self.error(error)
        self.background("Opening "+path.name,read,finish,recover,reportable=True)

    def restore_workspace(self,extras,ws,rois,maps):
        for key in ("mask","overlay_mask","labels","anatomy","bmode"):
            setattr(self,key,extras.get(key))
        self.rois=rois
        self.maps.update(maps)
        self.spatial_meta=ws.get("spatial",{})
        self.atlas_names={int(k):v for k,v in ws.get("atlas_names",{}).items()}
        if "display" in ws:
            d=ws["display"]
            self.appearance=d["appearance"]
            self.map_style=d["map_style"]
            self.color_range=d.get("limits")
            self.roivar.set(d["roi"] if d["roi"] in self.rois else "Slice mean")
            self.view.set("Raw Intensity" if d["view"]=="Doppler frame" else d["view"])
            for name in ("brightness","contrast","gamma","grayscale","hist_eq"):
                if name in d:
                    getattr(self,name).set(d[name])
            if "baseline_intervals" in d:
                self.base_intervals=[slice(start,end) for start,end in d["baseline_intervals"]]
                self.base_start.set(d["baseline_fields"][0])
                self.base_end.set(d["baseline_fields"][1])
                self.viewer_base.clear()
            self.bg.set(d["underlay"])
            self.z.set(d["slice"])
            self.frame.set(d["frame"])
        self.refresh()

    def record_save(self,path,state,detail=""):
        self.save_entries[str(path)]=(state,detail)
        self.save_badge.set("SAVE QUEUE  |  "+state)
        if state!="saving":
            self.log_event(f"Save {state} → {path}"+(f" · {detail}" if detail else ""))

    def save_report(self):
        content="\n\n".join(f"{state.upper()}  {path}\n{detail}" for path,(state,detail) in self.save_entries.items())
        self.text_window("Save queue",content or "No saves in this session.")

    def publication_ready(self):
        if self.project is None:
            self.status.set("Open a recording with an analysis folder to mark publication status.")
            return
        v=self.ask("Publication readiness",[("Publication usable","Yes",("Yes","No")),("Optional note","")])
        if not v:
            return
        status=v[0].upper()
        folder=self.project.folder
        path=folder/f"PUBLICATION_READY_{status}.txt"
        other=folder/f"PUBLICATION_READY_{'NO' if status=='YES' else 'YES'}.txt"
        stamp=datetime.now().isoformat(sep=" ",timespec="seconds")
        path.write_text(f"Publication ready: {status}\nTimestamp: {stamp}\nLoaded file: {self.project.source}\n"
                        f"Active dataset: {self.datasets[self.active_index][0]}\nAnalysed folder: {folder}\nNote: {v[1]}\n",encoding="utf-8")
        other.unlink(missing_ok=True)
        self.log_event("Publication ready · "+status)

    def export_log(self):
        path=filedialog.asksaveasfilename(parent=self.root,initialdir=self.dialog_dir(),initialfile="Studio_Log.txt",
                                          defaultextension=".txt",filetypes=[("Text log","*.txt")])
        if path:
            def write():
                Path(path).write_text(self.home.log.get("1.0","end-1c")+"\n",encoding="utf-8")
                self.status.set("Exported Studio log to "+path)
            self.guarded(write,while_busy=True)()

    def save_session(self):
        path=filedialog.asksaveasfilename(parent=self.root,initialdir=self.dialog_dir(),defaultextension=".npz",filetypes=[("Python Studio session","*.npz")])
        if not path:
            return
        extras={k:getattr(self,k) for k in ("mask","overlay_mask","labels","anatomy","bmode") if getattr(self,k) is not None}
        extras.update({"roi_"+str(i):v for i,v in enumerate(self.rois.values())})
        maps=dict(self.maps)
        scan=self.current
        pending=[]
        for tool in self.tools.values():
            if tool.kind=="SCM GUI" and tool.maps is self.maps and tool.job is not None:
                tool.saving_job=tool.job
                pending.append((tool.pending_name,tool.job))
        display=dict(appearance=self.appearance,map_style=self.map_style,limits=self.color_range,roi=self.roivar.get(),
                     view=self.view.get(),underlay=self.bg.get(),slice=self.z.get(),frame=self.frame.get())
        display.update({name:getattr(self,name).get() for name in ("brightness","contrast","gamma","grayscale","hist_eq")})
        display.update(baseline_intervals=[(int(s.start or 0),int(s.stop)) for s in self.base_intervals],
                       baseline_fields=(self.base_start.get(),self.base_end.get()))
        workspace=dict(rois=list(self.rois),spatial=self.spatial_meta,atlas_names=self.atlas_names,display=display)
        use_pending_view=str(self.viewer) not in self.tabs.tabs()
        def write():
            for name,job in pending:
                maps[name]=job.result()[1]
                if use_pending_view:
                    display["view"]=name
            extras.update({"map_"+str(i):v for i,v in enumerate(maps.values())})
            extras["workspace"]=json.dumps(dict(workspace,maps=list(maps)))
            io.save(path,scan,extras)
        self.record_save(path,"saving")
        def done(_):
            self.record_save(path,"verified")
            self.status.set("Saved and verified · "+path)
        def failed(error):
            self.record_save(path,"failed",str(error))
            self.error(error)
        self.background("Saving active dataset and regions",write,done,failed)

    def result_page(self,title):
        win=ttk.Frame(self.tabs,padding=7)
        self.tabs.add(win,text=title+"   ×")
        self.tabs.select(win)
        return win

    def setup_tab(self,title,fields,apply):
        from .dialogs import scroll_settings,settings_fields
        source=self.current
        page=self.result_page(title)
        header=ttk.Frame(page,padding=(24,18))
        header.pack(fill="x")
        ttk.Label(header,text=title,font=("Arial",21,"bold"),foreground=TEAL).pack(anchor="w")
        ttk.Label(header,text=self.datasets[self.active_index][0],foreground=MUTED).pack(anchor="w",pady=(5,0))
        action=ttk.Frame(page,padding=(26,12))
        action.pack(side="bottom",fill="x")
        padding=ttk.Frame(page,padding=(24,0))
        padding.pack(fill="both",expand=True)
        content=ttk.Frame(padding,width=850)
        content.pack(side="left",fill="both",expand=True)
        read=settings_fields(scroll_settings(content),fields,large=True)
        def run():
            if self.current is not source:
                raise ValueError("Select this tab's source recording in Studio before applying.")
            apply(read())
        ttk.Button(action,text="Apply settings",style="Start.TButton",command=self.guarded(run)).pack(side="right",padx=(8,0))
        ttk.Button(action,text="Close tab",style="Danger.TButton",command=lambda:self.close_tab(page)).pack(side="right")
        return page

    def figure_window(self,title,fig):
        win=self.result_page(title)
        canvas=FigureCanvasTkAgg(fig,master=win)
        canvas.get_tk_widget().bind("<Destroy>",lambda _:release_canvas(canvas),add="+")
        NavigationToolbar2Tk(canvas,win,pack_toolbar=False).pack(side="bottom",fill="x")
        canvas.get_tk_widget().pack(side="top",fill="both",expand=True)
        canvas.draw()
        return win

    def text_window(self,title,content):
        win=self.result_page(title)
        txt=tk.Text(win,wrap="none",bg=BG,fg=TEXT,font=("Consolas",10),width=94,height=23)
        txt.pack(fill="both",expand=True)
        txt.insert("1.0",content)
        txt.configure(state="disabled")
        def save():
            p=filedialog.asksaveasfilename(parent=win,initialdir=self.dialog_dir("QC"),defaultextension=".txt")
            if p:
                Path(p).write_text(content,encoding="utf-8")
        ttk.Button(win,text="Save text…",command=save).pack(anchor="e",padx=8,pady=4)
