import json
from pathlib import Path
import tkinter as tk
from tkinter import ttk,filedialog,simpledialog,messagebox
import numpy as np
import pandas as pd
from matplotlib.figure import Figure
from PIL import Image
from .dialogs import form,numbers,TEAL
from . import io,analysis,spatial,motor,processing as pp
from .model import demo
from .workflows import Workflows


class Actions(Workflows):
    def action_groups(self):
        return [
            ("Recording",[("Time-Course Viewer",self.show_viewer),("Video GUI",self.show_video),("Open recording…",self.open_recording),("Open with import options…",self.advanced_open),("Open BIDS recording…",self.bids_open),
                ("Continuous step motor…",self.motor_continuous),("Split motor files…",self.motor_split),
                ("Load demo…",self.open_demo),("Metadata & processing history",self.metadata),
                ("Timing & quality control",self.qc),("Reorient spatial axes…",self.orient),("Resample to uniform timing…",self.resample)]),
            ("Preprocessing",[("Chop data…",self.chop),("Brain mask…",self.auto_mask),("Mask Editor",self.mask_editor),
                ("Apply tissue mask",self.apply_mask),("Motion correction…",self.motion),
                ("MAD despiking…",self.despike),("Scrub or interpolate frames…",self.scrub),
                ("Temporal filter…",self.filter_data),("Sliding or block smoothing…",self.smooth),
                ("PCA / ICA / SVD review…",self.decompose),("Polynomial / DCT drift…",self.drift),
                ("Drift / CompCor / vehicle models…",self.advanced_drift),("Frame rejection…",self.reject_frames),
                ("Task GLM…",self.task_glm),("PACAP protected response…",self.pacap),
                ("Standardized analysis A–J…",self.presets),("Run processing recipe…",self.recipe)]),
            ("Signal change & regions",[("Compute PSC…",self.compute_psc),("Signal change map…",self.scm),
                ("Rebase PSC to another window…",self.rebase),("Import fixed ROI protocol…",self.import_protocol),
                ("Draw ROI…",self.draw_region),("Automatic square ROI…",self.square),
                ("Rank atlas regions…",self.rank),("Extract atlas region…",self.atlas_roi),
                ("Load ROI / mask…",self.load_roi),("Remove ROI…",self.remove_roi),
                ("Event-aligned responses…",self.events),("Export regional curves…",self.export_curves)]),
            ("Atlas & volume",[("Coronal atlas alignment…",self.coronal),("3D landmark registration…",self.landmarks),
                ("Refine atlas alignment…",self.refine_atlas),("Load LightSuite native export…",self.lightsuite),
                ("Load registered labels…",self.load_labels),("Load B-mode underlay…",self.load_bmode),
                ("Orthogonal volume viewer",self.volume),("Interactive 3D surface…",self.render_surface),("Coronal slice plate",self.plate),
                ("Map color limits…",self.limits),("Anatomy contrast / blend…",self.gain)]),
            ("Connectivity",[("Seed correlation map",self.seed),("ROI correlation matrix",self.matrix),
                ("Sliding-window connectivity…",self.dynamic_fc),("Compare FC matrices…",self.compare_fc)]),
            ("Group analysis",[("Build measurements from ROI curves…",self.measure_group),("Regional statistics…",self.group_stats),
                ("Dose titration…",self.titration),
                ("Group signal maps…",self.group_maps),("Group FC matrices…",lambda:self.group_maps(True)),
                ("Compare groups · maps…",self.group_comparison),("Compare groups · FC…",lambda:self.group_comparison(True))]),
            ("Export",[("Save analysis session…",self.save_session),("Export recording…",self.export_data),
                ("Export BIDS dataset…",self.bids_export),("Export map / mask / labels…",self.export_spatial),
                ("MATLAB SCM trace TXT…",self.scm_txt),("Save current figure…",self.snapshot),("Export slice movie…",self.movie),
                ("Quick start PDF",self.guide)])]

    def open_demo(self):
        v=form(self.root,"Synthetic recording",[("Acquisition","3D probe",("Single slice","Step motor","3D probe"))])
        if v:
            self.accept(demo(v[0]),reset=True)

    def metadata(self):
        s=self.current
        self.text_window("Recording metadata",json.dumps(dict(name=s.name,mode=s.mode,shape=s.image.shape,
                         units=s.units,TR=s.tr,uniform=s.uniform(),metadata=s.info,spatial=self.spatial_meta),
                         indent=2,default=str))

    def qc(self,requested=None):
        from .qc import MODULES,measure,report_folder,review,save_plots
        scan=self.current
        selected=requested or MODULES
        mask=self.mask
        index=self.active_index
        label=self.datasets[index][0]
        is_raw=index==0 and scan.units=="power" and not scan.info.get("history")
        dataset_label="raw" if is_raw else label
        folder=report_folder(self.project.folder,"RecordingQC",dataset_label) if self.project else None
        def compute(report):
            report(None,"Measuring recording quality")
            result=measure(scan,mask,selected)
            error=None
            if folder:
                report(.75,"Saving QC plots")
                try:
                    save_plots(scan,selected,result,folder)
                except (OSError,ValueError) as exc:
                    error=str(exc)
            return result,error
        def done(payload):
            result,error=payload
            if folder:
                self.log_event(f"QC export failed · {error}" if error else f"QC saved · {folder}")
            review(self,scan,selected,result,dataset_label)
        self.background("Measuring recording quality",compute,done,reportable=True,progress_title="Recording QC")

    def specific_qc(self):
        from .qc import MODULES
        from .processing_dialogs import popup,footer
        win=popup(self.root,"Specific QC",665,460)
        ttk.Label(win,text="Specific QC",font=("Arial",19,"bold"),foreground=TEAL).pack(anchor="w",padx=18,pady=14)
        selections={}
        def run():
            selected=tuple(module for module,enabled in selections.items() if enabled.get())
            if selected:
                win.destroy()
                self.qc(selected)
        footer(win,"RUN SELECTED QC",self.guarded(run))
        box=ttk.Frame(win,padding=10)
        box.pack(fill="both",expand=True)
        colors=("#15516a","#2c4971","#464573","#275860","#385d43","#66522f")
        for i,module in enumerate(MODULES):
            selected=tk.BooleanVar(win,value=module in ("Temporal","Frame rate"))
            selections[module]=selected
            box.columnconfigure(i%2,weight=1,uniform="quality")
            tk.Checkbutton(box,text=module,variable=selected,anchor="w",bg=colors[i%len(colors)],
                activebackground=colors[i%len(colors)],fg="white",activeforeground="white",selectcolor="#152633",
                padx=8,pady=7,font=("Arial",12,"bold")).grid(row=i//2,column=i%2,sticky="ew",padx=5,pady=5)

    def processed(self,label,fn,*,progress=False,staged=False,qc_key=None,qc_operation=None,
                  after_save=None,project=None,reset=False,fit_maps=None):
        project=project or self.project
        source=self.current if qc_operation else None
        if project and qc_operation:
            qc_key="preprocessing"
        reportable=progress or staged or bool(project and qc_operation)
        options={"reportable":True,"progress_title":label} if reportable else {}
        def process(report=None):
            if report:
                report(None,label)
            result=fn(report) if staged else fn()
            if project and qc_operation:
                from .qc import record_stage_qc
                report(.96,"Saving QC plots")
                record_stage_qc(project.folder,qc_operation,source,result)
            return result
        def display(result):
            saved=()
            if reset and project:
                from .paths import results_in
                saved=(stage for stage in results_in(project.folder) if stage!=path)
            self.accept(result,label=label,project=project,reset=reset,saved=saved)
            if fit_maps:
                self.maps.update(fit_maps)
                self.view.set(next(iter(fit_maps)))
                self.refresh()
            if qc_key:
                if folder:=result.info.get(f"{qc_key}_qc_saved"):
                    self.log_event(f"QC saved · {folder}")
                    if qc_key=="frame":
                        self.status.set("QC PNG and PDF saved · "+str(folder))
                if detail:=result.info.get(f"{qc_key}_qc_error"):
                    self.log_event(f"QC export failed · {detail}")
                    self.status.set(f"QC export failed · {detail}")
        if project is None:
            def preview(result):
                display(result)
                if after_save:
                    after_save(result)
            self.background(label,process,preview,**options)
            return
        import re
        from datetime import datetime
        tag=re.sub(r"[^a-zA-Z0-9]+","_",label).strip("_")
        path=project.folder/"Preprocessing"/f"{tag}_{datetime.now():%Y%m%d_%H%M%S_%f}.npz"
        self.record_save(path,"saving")
        def compute(report=None):
            result=process(report)
            if report and qc_key!="frame":
                report(.98,"Saving processed recording")
            try:
                extras={"dataset_label":np.array(label)}
                if fit_maps:
                    extras["fit_map_names"]=json.dumps(list(fit_maps))
                    extras.update({f"map_{i}":m for i,m in enumerate(fit_maps.values())})
                io.save(path,result,extras,
                        progress=report if qc_key=="frame" else None)
            except (OSError,ValueError,TypeError) as exc:
                return result,str(exc)
            return result,None
        def done(payload):
            result,error=payload
            display(result)
            if error:
                self.record_save(path,"failed",error)
                self.status.set(f"{label} is in memory. Save failed: {error}")
            else:
                self.stage_files[self.active_index]=path
                self.refresh_dataset_choices(self.active_index)
                self.record_save(path,"verified")
                if after_save and not (qc_key and result.info.get(f"{qc_key}_qc_error")):
                    after_save(result)
        def failed(exc):
            self.record_save(path,"failed",str(exc))
            self.error(exc)
        self.background(label,compute,done,failed,**options)

    def ask(self,title,fields):
        return form(self.root,title,fields)

    def window_defaults(self):
        s=self.current
        lo=max(s.clock(z)[0] for z in range(s.image.shape[2]))
        hi=min(s.clock(z)[-1] for z in range(s.image.shape[2]))
        return float(lo),float(hi)

    def motor_continuous(self):
        settings=self.current.info.get("scanner_log",{}).get("step_motor",{})
        slices,block=3,5
        if settings.get("enabled","").casefold() in ("on","true","yes","1"):
            try:
                span=abs(float(settings["end position (mm)"])-float(settings["start position (mm)"]))
                step=abs(float(settings["step size (mm)"]))
                if step:
                    slices=max(1,1+round(span/step))
                block=max(1,int(settings["frames per position"]))
            except (KeyError,ValueError,OverflowError):
                pass
        v=self.ask("Reconstruct continuous step motor",[("Number of slices",slices),("Frames per slice block",block),
            ("Initial baseline frames per slice",0),("Trim frames at each block end",0),
            ("Correction","Raw",("Raw","Additive","Scalar PSC")),("Frame despike threshold (0 disables)",0.)])
        if v:
            s=self.current
            self.processed("Continuous motor reconstruction",lambda:motor.continuous(s,*v),
                           progress=True,reset=True,qc_operation="Motor")

    def motor_split(self):
        p=filedialog.askdirectory(initialdir=self.dialog_dir('raw'),title="Folder with slice1_t001.mat, slice2_t001.mat, …")
        if not p:
            return
        v=self.ask("Reconstruct split motor blocks",[("Fallback frame interval (s)",""),("Initial baseline blocks per slice",0),
            ("Trim frames at each end",0),("Correction","Raw",("Raw","Additive","Scalar PSC")),("Frame despike threshold (0 disables)",0.)])
        if v:
            from .paths import project_for,remember
            project=project_for(p)
            def reconstruct():
                scan=motor.split(p,float(v[0]) if v[0] else None,*v[1:])
                project.prepare()
                scan.info["analysis_folder"]=str(project.folder)
                return scan
            def finish(scan):
                self.last_import=str(Path(p).parent)
                remember(last_import=self.last_import)
            self.processed("Split motor reconstruction",reconstruct,progress=True,reset=True,
                           project=project,after_save=finish,qc_operation="Motor")

    def resample(self):
        v=self.ask("Uniform time grid",[("Target interval (s)",self.current.tr)])
        if v:
            if v[0]>min(np.min(np.diff(self.current.clock(z))) for z in range(self.current.image.shape[2]))*1.00001:
                raise ValueError("For downsampling, use block averaging. Choose an interval at most the shortest acquired interval.")
            scan=self.current
            self.processed("Uniform time grid",lambda:pp.resample(scan,v[0],True),qc_operation="TemporalInterpolation")

    def auto_mask(self):
        v=self.ask("Tissue mask",[("Intensity percentile (0 = Otsu)",0.),("Fill enclosed holes","Yes",("Yes","No"))])
        if v:
            def done(mask):
                self.mask=mask
                self.add_map("Tissue mask",mask.astype(float))
            self.background("Finding tissue",lambda:spatial.brain_mask(self.current,v[0],v[1]=="Yes"),done)

    def apply_mask(self):
        if self.mask is None:
            raise ValueError("Draw or load a tissue mask first.")
        self.processed("Tissue masked",lambda:self.current.derive(np.where(self.mask[...,None],self.current.image,np.nan),
                                                                {"tissue_mask_voxels":int(self.mask.sum())}))

    def draw_tissue(self):
        self.draw_region(True)

    def demons(self):
        from .presets import block_demons
        scan=self.current
        default=min(100,max(1,len(scan.time)//4))
        v=self.ask("Imregdemons preprocessing",[("Frames per block",default),
              ("Block averaging","Median",("Median","Mean")),("Demons iterations",25),
              ("Registration mode","Auto",("Auto","Slice-wise","Volume"))])
        if v:
            n,method,iters,mode=v
            volume=scan.mode=="3D probe" if mode=="Auto" else mode=="Volume"
            self.processed("Imregdemons",lambda report:block_demons(scan,n,iters,reducer=method.lower(),volume=volume,progress=report),
                           staged=True,qc_operation="Imregdemons")

    def viewer_demons(self):
        from .presets import block_demons
        scan=self.current
        mode=self.viewer_average.get()
        block=min(self.viewer_blocks.get(),len(scan.time))
        iterations=self.viewer_iterations.get()
        if block<1 or iterations<1:
            raise ValueError("Frames per block and iterations must be positive.")
        if mode=="None":
            self.processed("Imregdemons",lambda report:spatial.motion(scan,"Demons",min(10,len(scan.time)),
                           iterations,scan.mode=="3D probe",reference="median",progress=report),
                           staged=True,qc_operation="Imregdemons")
        else:
            self.processed("Imregdemons",lambda report:block_demons(scan,block,iterations,
                           reducer=mode.lower(),progress=report),staged=True,qc_operation="Imregdemons")

    def chop(self):
        s=self.current
        v=self.ask("Chop data",[("Remove from start (s)",0.),("Remove from end (s)",0.)])
        if not v:
            return
        if not np.isfinite(v).all() or min(v)<0:
            raise ValueError("Trim durations must be finite and nonnegative.")
        t=s.time-s.time[0]
        ids=np.flatnonzero((t>=v[0]-1e-9)&(t<=t[-1]-v[1]+1e-9))
        if len(ids)<2:
            raise ValueError("Keep at least two acquired frames.")
        sel=slice(ids[0],ids[-1]+1)
        def cut():
            clocks=None if s.slice_time is None else s.slice_time[:,sel]-s.time[ids[0]]
            result=s.derive(s.image[...,sel],dict(operation="Chop data",trim_seconds=v),
                            time=t[sel]-t[ids[0]],slice_time=clocks)
            origin=s.info.get("source_times_s",s.time)
            frames=s.info.get("original_frame_indices",np.arange(len(t))+1)
            result.info.update(source_times_s=np.asarray(origin)[sel].tolist(),original_frame_indices=np.asarray(frames)[sel].tolist(),
                               sample_span_seconds=float(result.time[-1]))
            return result
        self.processed("Chop data",cut)

    def motion(self):
        actions={"Frame rejection":self.reject_frames,"Despiking":self.despike,"Scrubbing":self.scrub,
                 "Translation registration":self.translation_motion}
        from .processing_dialogs import choices
        choice=choices(self.root,"Motion correction",(
            ("Frame rejection","Flag global intensity outliers"),("Despiking","Correct voxel-wise spikes"),
            ("Scrubbing","Flag or interpolate motion-affected frames"),
            ("Translation registration","Align frames to a reference")),default="Frame rejection")
        if choice:
            actions[choice]()

    def translation_motion(self):
        scan=self.current
        v=self.ask("Translation registration",[("Mean reference frames",min(5,len(scan.time))),
                   ("Scope","Each slice",("Each slice","Volume"))])
        if v:
            self.processed("Translation motion correction",
                lambda report:spatial.motion(scan,"Translation",v[0],volume=v[1]=="Volume",progress=report),
                staged=True,qc_operation="Translation")

    def despike(self):
        v=self.ask("Voxel-wise despiking",[("Robust Z threshold",5.)])
        if v:
            scan=self.current
            self.processed("MAD despiking",lambda report:pp.despike(scan,v[0],progress=report),
                           staged=True,qc_operation="Despiking")

    def scrub(self):
        v=self.ask("Frame scrubbing",[("Raw MAD threshold (0 = manual only)",2.5),
              ("Manual frames (1-based, comma-separated)",""),("Action","Interpolate",("Interpolate","Remove")),
              ("Metric","DVARS",("DVARS","Global signal")),("Interpolation","linear",("linear","nearest","cubic"))])
        if v:
            scan,mask=self.current,self.mask
            frames=numbers(v[1],int)
            output=self.motion_qc_folder("Scrubbing")
            self.processed("Scrub · "+v[2],
                lambda report:pp.scrub(scan,v[0],v[2],frames,v[3],mask,v[4],progress=report,qc_folder=output),
                staged=True,qc_key="frame")

    def motion_qc_folder(self,operation):
        from .qc import report_folder
        if self.project:
            root=self.project.folder
        else:
            selected=filedialog.askdirectory(parent=self.root,initialdir=self.dialog_dir(),
                title="Choose the project folder for PNG and PDF QC reports")
            if not selected:
                return None
            root=Path(selected)
        return report_folder(root,operation)

    def filter_data(self):
        from .processing_dialogs import filter_dialog
        scan=self.current
        setup=filter_dialog(self.root,scan)
        if not setup:
            return
        values,save_qc=setup
        self.processed("Filter · "+values[0],lambda:self.filtered_stage(scan,values,save_qc),
                       progress=True,qc_key="filter")

    def filtered_stage(self,scan,values,save_qc=True):
        result=pp.filtering(scan,*values)
        result.info.pop("filter_qc_saved",None)
        result.info.pop("filter_qc_error",None)
        if save_qc and self.project:
            from .qc import save_filter_qc
            try:
                folder=save_filter_qc(self.project.folder,scan,values,result)
                result.info["filter_qc_saved"]=str(folder)
            except (OSError,ValueError,RuntimeError) as exc:
                result.info["filter_qc_error"]=str(exc)
        return result

    def temporal_setup(self):
        from .processing_dialogs import temporal_dialog
        scan=self.current
        settings=temporal_dialog(self.root,scan)
        if not settings:
            return
        mode,seconds,frames,stat,chunk,tr=settings
        if mode=="Resample to a uniform clock":
            self.processed(mode,lambda:pp.resample(scan,tr,True),qc_operation="TemporalInterpolation")
        elif mode=="Sliding temporal smoothing":
            self.processed(mode,lambda:pp.smooth(scan,seconds,"Sliding mean",chunk),qc_operation="TemporalInterpolation")
        else:
            self.processed("Block "+stat.lower(),lambda:pp.smooth(scan,frames*scan.tr,"Block "+stat.lower(),chunk),
                           qc_operation="TemporalInterpolation")

    def smooth(self):
        v=self.ask("Temporal smoothing",[("Window (s)",round(3*self.current.tr,5)),
                    ("Method","Sliding mean",("Sliding mean","Block mean","Block median"))])
        if v:
            scan=self.current
            self.processed(v[1],lambda:pp.smooth(scan,*v),qc_operation="TemporalInterpolation")

    def svd_review(self):
        self.decompose("SVD")

    def decompose(self,default="PCA"):
        from .processing_dialogs import choices
        scan=self.current
        method=default if default=="SVD" else choices(self.root,"Choose decomposition mode",(
            ("PCA","Variance-based components"),("ICA","Independent components")),default="ICA")
        if method:
            scope="Each slice" if scan.slice_time is not None else "All slices"
            self.compute_components(scan,method,min(25,max(1,len(scan.time)-1)),scope,self.z.get()-1,True)

    def compute_components(self,scan,method,count,scope,z,center,previous=None):
        from .review import component_review
        def done(result):
            if previous is not None and previous.winfo_exists():
                self.close_tab(previous)
            actual=min(item[2].shape[0] for item in result)
            component_review(self,scan,method,actual,scope,z,center,result)
        self.background("Computing "+method,lambda report:analysis.components(
            scan,method,count,scope=scope,z=z,center=center,review_only=True,
            auto_count=previous is None,progress=report)[1],done,
            reportable=True,progress_title="Computing "+method)

    def drift(self):
        lo,hi=self.window_defaults()
        v=self.ask("Baseline-preserving drift removal",[("Drift basis","polynomial",("polynomial","dct")),
            ("Polynomial order (0–3)",1),("DCT cutoff period (s)",180.),("Baseline start (s)",lo),
            ("Baseline end, exclusive (s)",lo+(hi-lo)*.25)])
        if not v:
            return
        s=self.current
        def fit():
            out=s.image.copy()
            for z in range(out.shape[2]):
                t=s.clock(z)
                u=(t-t[0])/(t[-1]-t[0])
                if v[2]<=0 or not 0<=v[1]<=3:
                    raise ValueError("Check drift order and cutoff period.")
                basis=([(2*u-1)**j for j in range(1,v[1]+1)] if v[0]=="polynomial" else
                       [np.cos(np.pi*j*u) for j in range(1,int(2*np.ptp(t)/v[2])+1)])
                X=np.column_stack([np.ones(len(t)),*basis])
                base=(t>=v[3])&(t<v[4])
                if base.sum()<2 or X.shape[1]>=len(t):
                    raise ValueError("Insufficient baseline or fit observations.")
                y=out[:,:,z]
                ok=np.isfinite(y).all(-1)
                trend=X@np.linalg.lstsq(X,y[ok].T,rcond=None)[0]
                y[ok]-=(trend-trend[base].mean(0)).T
            return s.derive(out,{"drift":v})
        self.processed("Drift · "+v[0],fit,qc_operation="DriftCompensation")

    def task_glm(self):
        lo,hi=self.window_defaults()
        span=hi-lo
        v=self.ask("Task GLM  ·  acquired seconds",[("Event onsets (s, comma-separated)",f"{lo+.4*span:g}"),
                ("Durations (s, single or per event)",f"{span*.15:g}"),("FIR bin edges (blank = boxcar)",""),
                ("Drift","polynomial",("polynomial","dct","none")),("Polynomial order",1),("DCT cutoff period (s)",180.),
                ("Baseline start (s)",lo),("Baseline end, exclusive (s)",lo+.25*span),
                ("Censored frames (1-based)",""),("Contrast weights (optional)",""),
                ("Custom nuisance CSV (optional)","")])
        if not v:
            return
        scan=self.current
        mask=self.mask
        fit_maps={}
        def run():
            keep=np.ones(len(scan.time),bool)
            ids=np.array(numbers(v[8],int),int)-1
            if np.any((ids<0)|(ids>=len(keep))):
                raise ValueError("Censored frame outside recording.")
            keep[ids]=False
            corrected,maps,_=analysis.glm(scan,numbers(v[0]),numbers(v[1]),v[6:8],v[3],v[4],v[5],
                                numbers(v[2]),np.loadtxt(v[10],delimiter=",",ndmin=2) if v[10] else None,
                                keep,mask,contrast=numbers(v[9]) or None)
            fit_maps.update(maps)
            return corrected
        self.processed("Task GLM",run,fit_maps=fit_maps,qc_operation="TaskGLM")

    def compute_psc(self):
        lo,hi=self.window_defaults()
        v=self.ask("Percent signal change",[("Reference","Current recording",("Current recording","External recording")),
                ("Baseline start (s)",lo),("Baseline end, inclusive (s)",lo+.2*(hi-lo)),
                ("Temporal interpolation factor",1),("Low-pass (0 off, fraction of Nyquist)",0.),
                ("Gaussian kernel size (0 off)",0),("Gaussian sigma (pixels)",1.),
                ("Connectivity disk radius (0 off)",0),("Connectivity threshold (%)",0.)])
        if not v:
            return
        p=filedialog.askopenfilename(initialdir=self.dialog_dir('source'),title="Aligned absolute-power reference") if v[0]=="External recording" else None
        if v[0]=="External recording" and not p:
            return
        def calculate():
            ref=None
            if p:
                other=io.load(p)
                if other.units!="power" or other.image.shape[:3]!=self.current.image.shape[:3] or not np.allclose(other.affine,self.current.affine):
                    raise ValueError("External baseline must be aligned absolute power on the same grid.")
                ref=analysis.signal_map(other,v[1],v[2])
            result=pp.psc(self.current,v[1],v[2],v[3],ref,*v[4:])
            if p:
                result.info["external_baseline_path"]=p
            return result
        self.processed("Percent signal change",calculate)

    def add_map(self,name,m):
        self.maps[name]=m
        self.view.set(name)
        self.color_range=None
        self.refresh()

    def scm(self):
        return self.open_tool("SCM GUI")

    def draw_region(self,mask=False):
        v=self.ask("Draw tissue mask" if mask else "Draw ROI",[("Name","Tissue" if mask else f"ROI {len(self.rois)+1}"),
                  ("Shape","Polygon",("Polygon","Ellipse","Rectangle")),("Slice scope","Current slice",("Current slice","All slices"))])
        if v:
            if not v[0].strip():
                raise ValueError("Enter a region name.")
            self.draw_spec=(mask,v[1],v[0],v[2]=="All slices",self.z.get()-1)
            self.points=[]
            self.status.set("Click vertices, then right-click to finish." if v[1]=="Polygon" else "Click two opposite corners on the image.")

    def finish_draw(self):
        mask,kind,name,all_z,z=self.draw_spec
        if len(self.points)<(3 if kind=="Polygon" else 2):
            raise ValueError("Add more points before finishing.")
        roi=spatial.drawn(self.current.image.shape[:3],self.points,z,kind,all_z)
        self.draw_spec=None
        self.points=[]
        if mask:
            self.mask=roi
            self.add_map("Tissue mask",roi.astype(float))
        else:
            self.add_roi(name,roi)
        self.status.set(f"{name} · {roi.sum()} voxels")

    def add_roi(self,name,roi):
        if not name.strip() or name=="Slice mean":
            raise ValueError("Choose a unique, nonempty region name.")
        if name in self.rois:
            i=2
            while f"{name} ({i})" in self.rois:
                i+=1
            name=f"{name} ({i})"
        self.rois[name]=roi
        self.roivar.set(name)
        self.refresh()

    def remove_roi(self):
        name=self.roivar.get()
        if name in self.rois:
            del self.rois[name]
            self.roivar.set("Slice mean")
            self.refresh()

    def square(self):
        lo,hi=self.window_defaults()
        v=self.ask("Automatic square ROI",[("Signal start (s)",lo+.4*(hi-lo)),("Signal end (s)",lo+.65*(hi-lo)),
              ("Square width (pixels)",5),("Rank direction","Increase",("Increase","Decrease","Absolute")),
              ("Search area","Both",("Both","Image left","Image right")),("Role","Target",("Target","Control"))])
        if v:
            self.add_roi(v[5],analysis.auto_square(self.current,*v[:3],self.z.get()-1,*v[3:5]))

    def roi_data(self):
        if not self.rois:
            raise ValueError("Draw or load a region first.")
        data={}
        for name,roi in self.rois.items():
            zs=np.flatnonzero(roi.any(axis=(0,1)))
            if self.current.slice_time is not None and len(zs)>1:
                raise ValueError("Resample onto a common clock before pooling a multi-slice motor ROI.")
            data[name]=(self.current.clock(zs[0]),np.nanmean(self.current.image[roi],axis=0))
        return data

    def export_curves(self):
        data=self.roi_data()
        p=filedialog.asksaveasfilename(initialdir=self.dialog_dir('Visualization'),defaultextension=".csv",filetypes=[("CSV table","*.csv")])
        if p:
            pd.concat([pd.DataFrame(dict(region=k,time_s=t,value=y,units=self.current.units)) for k,(t,y) in data.items()]).to_csv(p,index=False)
            self.status.set("Saved "+p)

    def seed(self):
        roi=self.rois.get(self.roivar.get())
        if roi is None:
            raise ValueError("Select a seed ROI in Trace.")
        self.background("Computing seed correlations",lambda:analysis.seed_map(self.current,roi),
                        lambda m:self.add_map("Seed r · "+self.roivar.get(),m))

    def common_curves(self):
        data=self.roi_data()
        traces=list(data.values())
        if not self.current.uniform() or any(not np.allclose(t,traces[0][0]) for t,_ in traces):
            raise ValueError("Resample to a shared uniform acquisition clock for ROI connectivity.")
        return list(data),traces[0][0],np.column_stack([y for _,y in traces])

    def group_workspace(self):
        for tab in self.tabs.tabs():
            if self.tabs.tab(tab,"text").strip().startswith("Group Analysis   "):
                self.tabs.select(tab)
                return
        from .desktop import button
        pane=self.result_page("Group Analysis")
        grid=ttk.Frame(pane,padding=28)
        grid.pack(fill="both",expand=True)
        for i in range(3):
            grid.columnconfigure(i,weight=1,uniform="group")
        groups=(
            ("Regional measurements","#a588e5",
             (("Build table from SCM traces","measure_group"),("Animal-level statistics","group_stats"),("Dose titration","titration"))),
            ("Signal change maps","#58c2a8",
             (("Average signed maps",self.group_maps),("Compare groups",self.group_comparison))),
            ("Functional connectivity","#71a7ef",
             (("Average FC matrices",lambda:self.group_maps(True)),("Compare groups",lambda:self.group_comparison(True)))),
        )
        for i,(label,tint,items) in enumerate(groups):
            box=ttk.Frame(grid,padding=15)
            box.grid(row=0,column=i,sticky="nsew",padx=8)
            ttk.Label(box,text=label,foreground=tint,font=("Arial",17,"bold")).pack(anchor="w",pady=(0,12))
            for title,fn in items:
                button(box,title,self.command(fn),tint).pack(fill="x",pady=6,ipady=8)

    def matrix(self):
        if self.rois or self.labels is None:
            names,t,curves=self.common_curves()
            self.show_matrix("Functional connectivity",analysis.fc(curves),names)
            return
        scan,labels=self.current,self.labels
        if not scan.uniform() or scan.slice_time is not None and not np.allclose(scan.slice_time,scan.time):
            raise ValueError("Resample sequential slices onto a shared acquisition clock for atlas connectivity.")
        if self.mask is not None:
            labels=np.where(self.mask,labels,0)
        names=self.atlas_names
        def calculate():
            ids=sorted(int(k) for k in np.unique(labels) if k>0)
            if len(ids)<2:
                raise ValueError("At least two atlas regions must intersect the brain mask.")
            labels_order=[f"{names.get(k,'Region')} [{k}]" for k in ids]
            indices=np.searchsorted(ids,labels[labels>0])
            voxels=labels>0
            values=np.full((len(scan.time),len(ids)),np.nan)
            for i in range(len(scan.time)):
                sample=scan.image[...,i][voxels]
                finite=np.isfinite(sample)
                sums=np.bincount(indices[finite],weights=sample[finite],minlength=len(ids))
                counts=np.bincount(indices[finite],minlength=len(ids))
                np.divide(sums,counts,out=values[i],where=counts>0)
            return analysis.fc(values),labels_order
        self.background("Computing native atlas connectivity",calculate,
                        lambda result:self.show_matrix("Atlas functional connectivity",*result))

    def show_matrix(self,title,matrix,names):
        fig=Figure(figsize=(6,5),layout="constrained")
        ax=fig.subplots()
        limit=max(1,np.nanmax(np.abs(matrix))) if np.isfinite(matrix).any() else 1
        im=ax.imshow(matrix,cmap="RdBu_r",vmin=-limit,vmax=limit)
        fig.colorbar(im,ax=ax,shrink=.8)
        ax.set_xticks(range(len(names)),names,rotation=70,ha="right")
        ax.set_yticks(range(len(names)),names)
        ax.set_title(title)
        win=self.figure_window(title,fig)
        def save():
            p=filedialog.asksaveasfilename(initialdir=self.dialog_dir('Visualization'),parent=win,defaultextension=".csv")
            if p:
                pd.DataFrame(matrix,index=names,columns=names).to_csv(p)
        ttk.Button(win,text="Export matrix CSV…",command=save).pack(pady=5)

    def advanced_drift(self):
        from .drift import METHODS,compensate
        lo,hi=self.window_defaults()
        fields=[("Method","Anchor",METHODS),("Baseline start (s)",lo),
            ("Baseline end (s)",lo+.2*(hi-lo)),("Tail start (s)",lo+.75*(hi-lo)),("Tail end (s)",hi),
            ("Polynomial order",1),("Knot spacing / DCT cutoff (s)",180.),("Robust fit iterations",5),
            ("Restore level","Baseline",("Baseline","Run mean","None")),("CompCor components",3),
            ("CompCor noise source","High variance",("High variance","Low variance","Selected ROI")),
            ("Injection onset (s)",lo+.25*(hi-lo)),("Response duration (s)",(hi-lo)/4)]
        def apply(v):
            path=None
            if v[0]=="Vehicle subtraction":
                path=filedialog.askopenfilename(initialdir=self.dialog_dir('source'),title="Aligned absolute-power vehicle recording")
                if not path:
                    return
            roi=self.rois.get(self.roivar.get())
            from .review import drift_review
            source=self.current
            z=self.z.get()-1
            label="Drift · "+v[0]
            def calculate():
                corrected=compensate(source,v[0],v[1:3],v[3:5],*v[5:9],roi,*v[9:],io.load(path) if path else None)
                return corrected,pp.finite_mean(source.image[:,:,z],(0,1)),pp.finite_mean(corrected.image[:,:,z],(0,1))
            self.background("Previewing "+label,calculate,
                            lambda result:drift_review(self,source,result[0],label,z,*result[1:]))
        from .processing_dialogs import drift_dialog
        extra=("Task GLM","PACAP response")
        chosen=drift_dialog(self.root,self.current,fields,extra)
        if chosen:
            if chosen[0] in extra:
                (self.task_glm if chosen[0]==extra[0] else self.pacap)()
            else:
                apply(chosen)

    def reject_frames(self):
        v=self.ask("Global intensity frame rejection",[("Sigma threshold",3.),
            ("Direction","Both",("Both","High","Low")),("Action","Interpolate",("Interpolate","Remove"))])
        if v:
            scan=self.current
            output=self.motion_qc_folder("FrameRejection")
            self.processed("Frame rejection",
                lambda report:pp.reject_frames(scan,*v,progress=report,qc_folder=output),
                staged=True,qc_key="frame")

    def pacap(self):
        from .pacap import estimate
        lo,hi=self.window_defaults()
        v=self.ask("PACAP early protected / delayed drift",[("Baseline start (s)",lo),("Baseline end (s)",lo+.2*(hi-lo)),
             ("Injection time (s)",lo+.2*(hi-lo)),("Delayed drift starts (s)",lo+.55*(hi-lo)),
             ("Strictness (0–3)",1),("Remove delayed contribution","Yes",("Yes","No")),
             ("Include transient injection artifacts","Yes",("Yes","No"))])
        if v:
            scan=self.current
            fit_maps={}
            def fit():
                corrected,maps=estimate(scan,v[:2],*v[2:5],v[5]=="Yes",v[6]=="Yes")
                fit_maps.update(maps)
                return corrected
            self.processed("PACAP early protected",fit,fit_maps=fit_maps,qc_operation="DriftCompensation")

    def rebase(self):
        s=self.current
        if s.units!="PSC":
            raise ValueError("Open or compute percent signal change first.")
        lo,hi=self.window_defaults()
        v=self.ask("Rebase each voxel to a local PSC reference",[("Baseline start (s)",lo),("Baseline end (s)",lo+(hi-lo)*.2)])
        if v:
            def calculate():
                ref=analysis.signal_map(s,*v)
                valid=np.isfinite(ref)&(100+ref>np.sqrt(np.finfo("f").eps))
                with np.errstate(divide="ignore",invalid="ignore"):
                    image=np.where(valid[...,None],100*(s.image-ref[...,None])/(100+ref[...,None]),np.nan)
                return s.derive(image,dict(operation="Rebase PSC",baseline=v))
            self.processed("Local PSC reference",calculate)

    def import_protocol(self):
        p=filedialog.askopenfilename(initialdir=self.dialog_dir(''),title="Saved Studio session with fixed ROIs on the aligned grid",filetypes=[("Studio session","*.npz")])
        if not p:
            return
        with np.load(p,allow_pickle=False) as f:
            if "workspace" not in f or "affine" not in f or not np.allclose(f["affine"],self.current.affine):
                raise ValueError("Expected fixed ROIs and matching grid affine.")
            ws=json.loads(str(f["workspace"]))
            loaded={name:f[f"roi_{i}"].astype(bool) for i,name in enumerate(ws.get("rois",[]))}
        if not loaded or any(a.shape!=self.current.image.shape[:3] for a in loaded.values()):
            raise ValueError("Fixed regions must match the aligned native grid.")
        for name,roi in loaded.items():
            self.add_roi(name,roi)
        self.spatial_meta["fixed_ROI_source"]=p

    def group_comparison(self,connectivity=False):
        from scipy import stats
        from statsmodels.stats.multitest import multipletests
        p=filedialog.askopenfilename(initialdir=self.dialog_dir(''),title="Study manifest CSV with animal, group, file (one map / FC CSV per animal and group)",
                                    filetypes=[("Study manifest","*.csv")])
        if not p:
            return
        tab=pd.read_csv(p,dtype={"animal":str,"group":str})
        if not {"animal","group","file"}<=set(tab) or tab[["animal","group","file"]].isna().any().any():
            raise ValueError("Manifest needs animal, group and file for each row.")
        if tab.duplicated(["animal","group"]).any():
            raise ValueError("Provide one summary per animal and group.")
        groups=list(tab.group.unique())
        if len(groups)<2:
            raise ValueError("Provide two study groups.")
        v=self.ask("Compare animal summaries",[("Group A",groups[0],groups),("Group B",groups[1],groups),
              ("Test","Welch",("Welch","Student","Paired")),("Correction","fdr_bh",("none","fdr_bh","holm","bonferroni"))])
        if not v:
            return
        if v[0]==v[1]:
            raise ValueError("Choose different groups.")
        def calculate():
            sets=[tab[tab.group==k].set_index("animal") for k in v[:2]]
            if v[2]=="Paired":
                ids=sets[0].index.intersection(sets[1].index)
                sets=[data.loc[ids] for data in sets]
            if min(map(len,sets))<2:
                raise ValueError("Each comparison needs at least two animals per group or two complete pairs.")
            arrays=[]
            names=None
            for data in sets:
                loaded=[]
                for filename in data.file:
                    path=Path(p).parent/filename
                    if connectivity:
                        frame=pd.read_csv(path,index_col=0)
                        if list(frame.columns)!=list(map(str,frame.index)) or (names is not None and names!=list(frame.columns)):
                            raise ValueError("FC matrix labels and order must agree.")
                        names=list(frame.columns)
                        arr=frame.to_numpy(dtype=float)
                        if np.any(abs(arr[np.isfinite(arr)])>1+1e-6) or not np.allclose(arr,arr.T,equal_nan=True):
                            raise ValueError("Expected symmetric Pearson correlation matrix.")
                        arr=np.arctanh(np.clip(arr,-1+1e-7,1-1e-7))
                    else:
                        arr=np.load(path,allow_pickle=False)
                        if arr.ndim==2:
                            arr=arr[:,:,None]
                        if arr.shape!=self.current.image.shape[:3]:
                            raise ValueError("All maps must be aligned on the active native grid.")
                    loaded.append(arr)
                arrays.append(np.stack(loaded))
            if v[2]=="Paired":
                result=stats.ttest_rel(*arrays,axis=0,nan_policy="omit")
                diff=np.nanmean(arrays[0]-arrays[1],0)
            else:
                result=stats.ttest_ind(*arrays,equal_var=v[2]=="Student",axis=0,nan_policy="omit")
                diff=np.nanmean(arrays[0],0)-np.nanmean(arrays[1],0)
            raw=result.pvalue.copy()
            valid=np.isfinite(raw)
            if connectivity:
                valid &= np.triu(np.ones(raw.shape,bool),1)
            adjusted=np.full_like(raw,np.nan)
            if valid.any():
                adjusted[valid]=raw[valid] if v[3]=="none" else multipletests(raw[valid],method=v[3])[1]
            if connectivity:
                index=np.triu_indices(len(raw),1)
                adjusted[index[1],index[0]]=adjusted[index]
            return names,{"A minus B":diff,"t statistic":result.statistic,"p uncorrected":raw,"p "+v[3]:adjusted}
        def done(result):
            names,maps=result
            if connectivity:
                for key,m in maps.items():
                    self.show_matrix(key+" · "+v[0]+" vs "+v[1],m,names)
            else:
                self.maps.update(maps)
                self.view.set("A minus B")
                self.refresh()
        self.background("Comparing animal-level datasets",calculate,done)
