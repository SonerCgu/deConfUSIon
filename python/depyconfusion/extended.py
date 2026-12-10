import json
from pathlib import Path
import tkinter as tk
from tkinter import ttk,filedialog,simpledialog
import numpy as np
import pandas as pd
from matplotlib.figure import Figure
from . import spatial
from .dialogs import numbers


class Extended:
    def measure_group(self):
        paths=filedialog.askopenfilenames(initialdir=self.dialog_dir(''),title="Select regional curve CSV or MATLAB SCM ROI TXT",filetypes=[("Region curves","*.csv *.txt")])
        if not paths:
            return
        rows=[]
        for path in paths:
            p=Path(path)
            if p.suffix.lower()==".txt":
                lines=p.read_text(encoding="utf-8-sig",errors="replace").splitlines()
                start=next((i+1 for i,line in enumerate(lines) if line.lower().startswith("# columns:") and "psc" in line.lower()),None)
                if start is None:
                    raise ValueError("Missing SCM trace header in "+p.name)
                a=np.loadtxt(lines[start:],ndmin=2)
                name=next((l.partition(":")[2].strip() for l in lines if l.startswith("# ROI_LABEL:")),p.stem)
                table=pd.DataFrame(dict(time_s=a[:,0],value=a[:,2],region=name,units="PSC"))
            else:
                table=pd.read_csv(p)
                if not {"time_s","value","region","units"}<=set(table):
                    raise ValueError("Expected exported regional curve columns in "+p.name)
            names=list(table.region.unique())
            v=self.ask(p.name,[("Animal ID",""),("Group",""),("Scan ID",p.stem.replace("_","-")),
                ("Region",names[0],names),("Dose (optional)",""),("Role","Target",("Target","Control")),
                ("Injection number",1),("Signal start (s)",float(table.time_s.min())),
                ("Signal end (s)",float(table.time_s.max())),("Measure","Mean",("Mean","Peak","Minimum","AUC"))])
            if not v:
                return
            animal,group,scan,region,dose,role,injection,start,end,metric=v
            if not animal or not group or start>=end:
                raise ValueError("Animal, group and an increasing signal interval are required.")
            source=table.loc[table.region==region].sort_values("time_s")
            if start<source.time_s.min() or end>source.time_s.max():
                raise ValueError("The chosen signal window extends beyond the trace.")
            section=source.loc[source.time_s.between(start,end)]
            if section.empty or not np.isfinite(section.value).all():
                raise ValueError("The interval must contain finite regional measurements.")
            if metric=="AUC":
                value=np.trapz(section.value,section.time_s)
            else:
                value={"Mean":section.value.mean,"Peak":section.value.max,"Minimum":section.value.min}[metric]()
            rows.append(dict(animal=animal,group=group,scan=scan,region=region,dose=dose,role=role,injection=injection,
                start_s=start,end_s=end,metric=metric,value=value,units=section.units.iloc[0],source=str(p)))
        table=pd.DataFrame(rows)
        if table.units.nunique()>1 or table.metric.nunique()>1:
            raise ValueError("Use the same units and metric for a group comparison.")
        dest=filedialog.asksaveasfilename(initialdir=self.dialog_dir(''),title="Save animal measurements for Group analysis",defaultextension=".csv")
        if dest:
            table.to_csv(dest,index=False)
            self.status.set("Saved "+dest)

    def scm_txt(self):
        if self.current.units!="PSC":
            raise ValueError("Select PSC data and a regional trace first.")
        name=self.roivar.get()
        if name not in self.rois:
            raise ValueError("Select an ROI.")
        t,y=self.roi_data()[name]
        p=filedialog.asksaveasfilename(initialdir=self.dialog_dir('Visualization'),defaultextension=".txt",filetypes=[("SCM regional trace","*.txt")])
        if p:
            with open(p,"w",encoding="utf-8") as f:
                f.write(f"# ROI export from deConfUSIon-py\n# FileLabel: {self.current.name}\n# ROI_LABEL: {name}\n# TR_sec: {self.current.tr:.12g}\n")
                f.write("# columns: time_sec\ttime_min\tPSC\n")
                np.savetxt(f,np.column_stack([t,t/60,y]),delimiter="\t",fmt="%.12g")
            self.status.set("Saved "+p)

    def refine_atlas(self):
        if self.anatomy is None or self.labels is None:
            raise ValueError("Accept an initial coronal or landmark alignment first.")
        v=self.ask("Refine atlas alignment",[("Scope","Each slice",("Each slice","Volume")),
                ("Transform","Affine",("Rigid","Affine","B-spline")),("Optimizer iterations",60),
                ("B-spline mesh size (control intervals)",4)])
        if v:
            def fit():
                import SimpleITK as sitk
                native=self.mean
                labels=self.labels.copy()
                anatomy=self.anatomy.copy()
                by_plane=v[0]=="Each slice" or native.shape[2]==1
                configs=[]
                for z in range(native.shape[2] if by_plane else 1):
                    ref=native[:,:,z] if by_plane else native
                    mov=anatomy[:,:,z] if by_plane else anatomy
                    lab=labels[:,:,z] if by_plane else labels
                    if min(ref.shape)<4 or np.nanstd(ref)==0 or np.nanstd(mov)==0:
                        continue
                    f=sitk.GetImageFromArray(np.nan_to_num(ref).astype("f"))
                    m=sitk.GetImageFromArray(np.nan_to_num(mov).astype("f"))
                    if v[1]=="B-spline":
                        trans=sitk.BSplineTransformInitializer(f,[v[3]]*ref.ndim)
                    else:
                        trans=sitk.AffineTransform(ref.ndim) if v[1]=="Affine" else (sitk.Euler2DTransform() if by_plane else sitk.Euler3DTransform())
                        trans=sitk.CenteredTransformInitializer(f,m,trans,sitk.CenteredTransformInitializerFilter.GEOMETRY)
                    reg=sitk.ImageRegistrationMethod()
                    reg.SetMetricAsMattesMutualInformation(32)
                    reg.SetInterpolator(sitk.sitkLinear)
                    reg.SetOptimizerAsRegularStepGradientDescent(1.,.001,v[2])
                    reg.SetOptimizerScalesFromPhysicalShift()
                    reg.SetInitialTransform(trans,inPlace=True)
                    reg.Execute(f,m)
                    warped=sitk.GetArrayFromImage(sitk.Resample(m,f,trans,sitk.sitkLinear,0))
                    regions=sitk.GetArrayFromImage(sitk.Resample(sitk.GetImageFromArray(lab.astype("int32")),f,trans,sitk.sitkNearestNeighbor,0))
                    if by_plane:
                        anatomy[:,:,z],labels[:,:,z]=warped,regions
                    else:
                        anatomy,labels=warped,regions
                    configs.append(dict(slice=z,parameters=list(trans.GetParameters()),fixed=list(trans.GetFixedParameters())))
                if not configs:
                    raise ValueError("No informative planes with sufficient spatial coverage.")
                return labels,anatomy,configs
            self.background("Refining atlas alignment",fit,lambda r:self.review_registration(r,
                dict(initial=self.spatial_meta.get("atlas"),method=v[1],scope=v[0],transforms=r[2])))

    def render_surface(self):
        self.show_surface(self.maps.get(self.view.get(),self.mean), self.current, "Native volume")

    def show_surface(self,a,scan,title):
        from skimage.measure import marching_cubes
        if a.shape[2]<2 or min(a.shape)<2:
            raise ValueError("Open a 3D probe or motor stack.")
        v=self.ask("3D surface view",[("Intensity percentile",75.),("Mesh sampling step",2),
                  ("Native spacing Y,X,Z (optional)","")])
        if not v:
            return
        if not 0<v[0]<100 or v[1]<1:
            raise ValueError("Choose percentile 1–99 and positive sampling step.")
        spacing=numbers(v[2]) if v[2].strip() else np.linalg.norm(scan.affine[:3,:3],axis=0)[[1,0,2]]
        if len(spacing)!=3 or min(spacing)<=0:
            raise ValueError("Supply three positive spacing values.")
        def mesh():
            finite=a[np.isfinite(a)]
            if not len(finite) or finite.min()==finite.max():
                raise ValueError("The volume has no variable finite signal.")
            lo,hi=float(finite.min()),float(finite.max())
            level=.5 if a.dtype==bool else np.clip(np.percentile(finite,v[0]),np.nextafter(lo,hi),np.nextafter(hi,lo))
            sample=np.pad(np.where(np.isfinite(a),a,lo).astype("f"),1,constant_values=lo)
            step=min(v[1],max(1,min(a.shape)//2))
            while step>1:
                try:
                    return marching_cubes(sample,level,spacing=spacing,step_size=step)
                except (RuntimeError,ValueError):
                    step-=1
            return marching_cubes(sample,level,spacing=spacing)
        def plot(result):
            vertices,faces,_,_=result
            fig=Figure(figsize=(7,5),layout="constrained")
            ax=fig.add_subplot(111,projection="3d")
            y,x,z=(vertices-np.array(spacing)).T
            ax.plot_trisurf(x,z,y,triangles=faces,color="#41a997",linewidth=0,antialiased=False)
            ax.set_box_aspect((max(np.ptp(x),1),max(np.ptp(z),1),max(np.ptp(y),1)))
            ax.invert_zaxis()
            ax.set(xlabel="Lateral",ylabel="Slice",zlabel="Depth",title=title)
            self.figure_window("3D surface · drag to rotate",fig)
        self.background("Building "+title+" surface",mesh,plot)

    def presets(self):
        from .presets import NAMES,STEPS
        from .dialogs import settings_fields,scroll_settings,TEAL
        source=self.current
        lo,hi=self.window_defaults()
        page=self.result_page("Standardized analysis")
        head=ttk.Frame(page,padding=(24,18))
        head.pack(fill="x")
        ttk.Label(head,text="Standardized analysis",font=("Arial",21,"bold"),foreground=TEAL).pack(anchor="w")
        workflow=tk.StringVar(page,value=NAMES[0])
        picker=ttk.Combobox(head,textvariable=workflow,values=NAMES,state="readonly",width=46,font=("Arial",14))
        picker.pack(anchor="w",ipady=4,pady=(8,0))
        footer=ttk.Frame(page,padding=(24,12))
        footer.pack(side="bottom",fill="x")
        layout=ttk.Frame(page,padding=(24,0))
        layout.pack(fill="both",expand=True)
        layout.columnconfigure(0,weight=1)
        layout.columnconfigure(1,weight=3)
        layout.rowconfigure(0,weight=1)
        steps=ttk.Frame(layout,padding=(18,12),style="Panel.TFrame")
        steps.grid(row=0,column=0,sticky="nsew",padx=(0,12))
        params=ttk.Frame(layout,padding=(5,0))
        params.grid(row=0,column=1,sticky="nsew")
        checks=[]
        read=None
        def rebuild(*_):
            nonlocal read
            for host in (steps,params):
                for child in host.winfo_children():
                    child.destroy()
            checks.clear()
            key=workflow.get()[0]
            ttk.Label(steps,text="Processing steps",style="Panel.TLabel",foreground=TEAL,
                      font=("Arial",15,"bold")).pack(anchor="w",pady=(0,10))
            for step in STEPS[key]:
                var=tk.BooleanVar(page,value=True)
                ttk.Checkbutton(steps,text=step,variable=var).pack(anchor="w",fill="x",pady=7)
                checks.append((step,var))
            ttk.Label(params,text="Parameters",foreground=TEAL,font=("Arial",15,"bold")).pack(anchor="w",pady=5)
            body=ttk.Frame(params)
            body.pack(fill="both",expand=True)
            count=min(50 if key in "EHIJ" else 2,max(1,len(source.time)//2))
            span=hi-lo
            response={"E":[240.,960.],"H":[700.,900.],"J":[420.,840.]}.get(key,[120.,180.])
            if not lo<=response[0]<response[1]<=hi:
                response=[lo+.65*span,lo+.9*span]
            baseline=(30.,60.) if lo<=30.<60.<=hi else (lo,lo+.2*span)
            read=settings_fields(scroll_settings(body),[("Median block size (frames)",count),("Demons iterations",25),
                ("Leading PCs (when enabled)",5 if key=="J" else 1),("Low-pass cutoff (Hz)",.01),
                ("Global rejection sigma",3.),("Baseline start (s)",baseline[0]),("Baseline end (s)",baseline[1]),
                ("Signal start (s)",response[0]),("Signal end (s)",response[1])],large=True)
        picker.bind("<<ComboboxSelected>>",rebuild)
        rebuild()
        def execute():
            if self.current is not source:
                raise ValueError("Select this workflow's source recording in Studio before running.")
            chosen=[s for s,var in checks if var.get()]
            v=read()
            title=workflow.get()
            key=title[0]
            if not chosen:
                raise ValueError("Select at least one processing step.")
            if "SCM" in chosen and not (lo<=v[5]<v[6]<=hi and lo<=v[7]<v[8]<=hi):
                raise ValueError("Preset baseline and signal windows exceed this recording. Reopen with scan-specific times.")
            self.close_tab(page)
            self.tabs.select(self.dashboard)
            def advance():
                if not chosen:
                    self.status.set("Finished "+title)
                    return
                step=chosen.pop(0)
                if step in ("Motor","QC","Time course","Video","Mask","Atlas","Segmentation","FC"):
                    actions={"Motor":self.motor_continuous,"QC":self.qc,"Time course":self.show_viewer,"Video":self.show_video,
                             "Mask":self.mask_editor,"Atlas":self.coronal,"Segmentation":self.atlas_roi,"FC":self.matrix}
                    review=tk.Toplevel(self.root)
                    review.title(title+" · "+step)
                    frame=ttk.Frame(review,padding=14)
                    frame.pack()
                    ttk.Label(frame,text=step,font=("Segoe UI Semibold",14)).pack(anchor="w")
                    ttk.Button(frame,text="Open "+step,command=self.guarded(actions[step])).pack(fill="x",pady=5)
                    def next_step():
                        if self.future is not None:
                            self.status.set("Wait for the current step to finish.")
                            return
                        review.destroy()
                        advance()
                    ttk.Button(frame,text="Continue workflow",command=self.guarded(next_step)).pack(fill="x")
                    return
                self.run_preset_stage(step,key,v,lambda:self.root.after_idle(self.guarded(advance)))
            advance()
        ttk.Button(footer,text="Run checked steps",command=self.guarded(execute),style="Start.TButton").pack(side="right",padx=(8,0))
        ttk.Button(footer,text="Close tab",style="Danger.TButton",command=lambda:self.close_tab(page)).pack(side="right")

    def run_preset_stage(self,step,key,v,advance):
        from . import analysis,processing as pp
        from .presets import block_demons
        scan=self.current
        label=f"{step} · {key}"
        complete=lambda _:advance()
        if step=="Reject":
            folder=self.motion_qc_folder("FrameRejection")
            self.processed(label,lambda report:pp.reject_frames(scan,v[4],progress=report,qc_folder=folder),
                           staged=True,qc_key="frame",after_save=complete)
        elif step=="Low-pass":
            settings=("lowpass","butter",0,v[3],2,True,1,40)
            self.processed(label,lambda:self.filtered_stage(scan,settings),progress=True,qc_key="filter",after_save=complete)
        elif step=="Block demons":
            self.processed(label,lambda report:block_demons(scan,v[0],v[1],progress=report),
                           staged=True,qc_operation="Imregdemons",after_save=complete)
        elif step=="PCA":
            scope="Each slice" if scan.slice_time is not None else "All slices"
            self.processed(label,lambda:analysis.components(scan,"PCA",v[2],list(range(1,v[2]+1)),scope)[0],
                           qc_operation="PCA",after_save=complete)
        elif step=="SCM":
            def show_map(result):
                self.add_map(f"SCM {v[7]:g}–{v[8]:g} s",analysis.signal_map(result,v[7],v[8]))
                advance()
            if scan.units=="PSC":
                show_map(scan)
            else:
                self.processed(label,lambda:pp.psc(scan,v[5],v[6]),progress=True,after_save=show_map)

    def lightsuite(self,tool=None):
        path=filedialog.askdirectory(initialdir=self.dialog_dir("Registration"),title="LightSuite project or native export folder")
        if not path:
            return
        v=self.ask("LightSuite native exports",[("Registration stage","Affine + B-spline",("Affine + B-spline","Affine")),
                   ("Background","Vascular",("Vascular","Histology"))])
        if not v:
            return
        scan=self.current if tool is None else tool.scan
        def done(result):
            labels,background,names,mask=result
            if tool is not None:
                if not tool.closed:
                    tool.install_atlas(labels,background,names,mask)
                return
            self.labels,self.anatomy,self.atlas_names=labels,background,names
            if mask is not None:
                self.mask=mask
            self.spatial_meta["atlas"]=dict(lightsuite=path,stage=v[0],background=v[1])
            self.bg.set("Atlas" if background is not None else "Doppler")
            self.refresh()
        self.background("Loading native LightSuite atlas",lambda:self.read_lightsuite(path,*v,scan.image.shape[:3]),done)

    @staticmethod
    def read_lightsuite(path,stage,background,shape):
        from . import io
        import h5py
        prefix="LightSuite_Affine" if stage=="Affine" else "LightSuite"
        folder=Path(path)
        rf=folder/(prefix+"_Native_Regions.mat")
        if not rf.is_file():
            matches=sorted(folder.rglob(rf.name))
            if len(matches)!=1:
                raise ValueError(f"Choose a folder containing one {rf.name}. Found {len(matches)}.")
            rf=matches[0]
            folder=rf.parent
        fields=io._mat_fields(rf)
        def vol(path,fields,key):
            if key not in fields:
                raise ValueError("Missing native array "+key)
            data=io._value(path,fields[key])
            if data.ndim==2:
                data=data[:,:,None]
            if data.shape!=shape:
                raise ValueError("The LightSuite native grid differs from this recording.")
            return data
        lab=vol(rf,fields,"atlasRegionLabels3D")
        names={}
        if h5py.is_hdf5(rf):
            with h5py.File(rf) as f:
                acr=f.get("atlasInfoRegions/acr")
                if acr is not None and h5py.check_dtype(ref=acr.dtype):
                    for i,ref in enumerate(acr[()].T.flatten(order="F")):
                        if ref:
                            names[i+1]="".join(chr(int(c)) for c in f[ref][()].ravel() if c)
        else:
            from scipy.io import loadmat
            info=loadmat(rf,variable_names=["atlasInfoRegions"],simplify_cells=True).get("atlasInfoRegions",{})
            names={i+1:str(k).strip() for i,k in enumerate(np.atleast_1d(info.get("acr",[])))}
        bf=folder/(prefix+"_Native_Backgrounds.mat")
        bg=vol(bf,io._mat_fields(bf),background.lower()+"Image") if bf.exists() else None
        mf=folder/(prefix+"_Native_Mask.mat")
        mask=vol(mf,io._mat_fields(mf),"brainMask").astype(bool) if mf.exists() else None
        return lab,bg,names,mask
    def titration(self):
        import re
        from scipy import stats
        from statsmodels.stats.multitest import multipletests
        p=filedialog.askopenfilename(initialdir=self.dialog_dir(''),title="Measurement CSV with animal, group, dose, value and optional scan",filetypes=[("Measurements","*.csv")])
        if not p:
            return
        data=pd.read_csv(p,dtype={"animal":str})
        if not {"animal","group","dose","value"}<=set(data):
            raise ValueError("Titration requires animal, group, dose and value columns.")
        groups=data.group.dropna().unique().tolist()
        control=next((k for k in groups if str(k).lower() in ("acsf","control","vehicle")),groups[0])
        v=self.ask("Dose titration",[("Control group",control,groups),("Treatment group",next((k for k in groups if k!=control),control),groups),
            ("Test","Student",("Student","Welch","Paired")),("Tail (dose vs control)","greater",("greater","two-sided","less")),
            ("Correction","none",("none","holm","bonferroni")),("Error bars","None",("None","SEM","SD"))])
        if not v:
            return
        if v[0]==v[1]:
            raise ValueError("Choose different control and treatment groups.")
        data=data[data.group.isin(v[:2])].copy()
        if "condition" in data and data.groupby("group").condition.nunique().max()>1:
            raise ValueError("Select one condition per group before titration.")
        def dose(row):
            if row.group==v[0]:
                return 0.
            m=re.fullmatch(r"\s*(\d+(?:\.\d+)?)\s*(pM|nM|uM|µM|μM)\s*",str(row.dose),re.I)
            if not m:
                raise ValueError("Provide concentration units, for example 10 pM or 2 nM.")
            return float(m[1])*{"pm":1,"nm":1000,"um":1e6,"µm":1e6,"μm":1e6}[m[2].lower()]
        data["dose_pm"]=data.apply(dose,axis=1)
        if "scan" in data:
            data=data.groupby(["animal","dose_pm","scan"],as_index=False).value.mean()
        dots=data.groupby(["animal","dose_pm"],as_index=False).value.mean()
        doses=sorted(dots.dose_pm.unique())
        if len(doses)<2 or doses[0]!=0:
            raise ValueError("Include control animals and at least one treatment dose.")
        fig=Figure(figsize=(7,4.5),layout="constrained")
        ax=fig.subplots()
        results=[]
        control=dots[dots.dose_pm==0].set_index("animal").value
        for i,k in enumerate(doses):
            y=dots[dots.dose_pm==k].set_index("animal").value
            ax.scatter(i+np.linspace(-.08,.08,len(y)),y,alpha=.8)
            ax.plot([i-.17,i+.17],[y.mean()]*2,color="#254954",lw=2)
            if v[5]!="None" and len(y)>1:
                ax.errorbar(i,y.mean(),yerr=y.sem() if v[5]=="SEM" else y.std(),fmt="none",ecolor="black",capsize=3)
            if i:
                if v[2]=="Paired":
                    pair=pd.concat([y,control],axis=1,join="inner").dropna()
                    result=stats.ttest_rel(pair.iloc[:,0],pair.iloc[:,1],alternative=v[3])
                    n1=n0=len(pair)
                else:
                    result=stats.ttest_ind(y,control,equal_var=v[2]=="Student",alternative=v[3])
                    n1,n0=len(y),len(control)
                results.append(dict(dose_pM=k,n_dose=n1,n_control=n0,statistic=result.statistic,p=result.pvalue))
        table=pd.DataFrame(results)
        finite=np.isfinite(table.p)
        table["p_display"]=table.p
        if finite.any() and v[4]!="none":
            table.loc[finite,"p_display"]=multipletests(table.p.fillna(1),method=v[4])[1][finite]
        top=dots.value.max()
        dy=max(np.ptp(dots.value),1)*.07
        for i,prob in enumerate(table.p_display,1):
            if np.isfinite(prob):
                ax.text(i,top+dy,f"p={prob:.3g}",ha="center",fontsize=8)
        ax.set_xticks(range(len(doses)),["aCSF"]+[f"{x:g} pM" if x<1000 else f"{x/1000:g} nM" for x in doses[1:]],rotation=15)
        ax.set(ylabel="Response",title=f"{v[1]} vs {v[0]} · {v[2]} · {v[3]} · {v[4]}")
        self.figure_window("Dose titration",fig)
        self.text_window("Dose comparisons",table.to_string(index=False))

    def orient(self):
        from dataclasses import replace
        s=self.current
        v=self.ask("Reorient recording axes",[("New Y,X,Z from current axes","Y,X,Z",
                   ("Y,X,Z","Y,Z,X","X,Y,Z","X,Z,Y","Z,Y,X","Z,X,Y")),
                   ("Flip new axes (e.g. X,Z)",""),("Output modality","Auto",("Auto","Single slice","Step motor","3D probe"))])
        if not v:
            return
        perm=["YXZ".index(c) for c in v[0].split(",")]
        flip=[c.strip().upper() for c in v[1].split(",") if c.strip()]
        if any(c not in ("X","Y","Z") for c in flip) or len(set(flip))!=len(flip):
            raise ValueError("Use distinct X, Y, Z axis names.")
        if s.slice_time is not None and perm[2]!=2:
            raise ValueError("Keep the motor slice axis or resample onto a shared clock first.")
        arr=s.image.transpose(*perm,3)
        basis=np.zeros((4,4))
        basis[3,3]=1
        for new,old in enumerate(perm):
            reverse="YXZ"[new] in flip
            basis[old,new]=-1 if reverse else 1
            if reverse:
                arr=np.flip(arr,new)
                basis[old,3]=s.image.shape[old]-1
        to_xyz=np.eye(4)[[1,0,2,3]]
        affine=s.affine@to_xyz@basis@to_xyz
        sc=s.slice_time
        if sc is not None and "Z" in flip:
            sc=sc[::-1]
        mode=v[2] if v[2]!="Auto" else ("Single slice" if arr.shape[2]==1 else s.mode if s.mode=="Step motor" else "3D probe")
        result=s.derive(arr,dict(reorient=v),affine=affine,mode=mode,slice_time=sc,power_underlay=None)
        if self.rois or self.maps or self.labels is not None or self.mask is not None:
            from tkinter import messagebox
            if not messagebox.askyesno("Reorient recording","Start a new workspace on the reoriented grid? Save your current regions and maps first if needed."):
                return
        self.accept(result,reset=True,project=self.project)

    def gain(self):
        v=self.ask("Anatomy display",[("Lower percentile",self.appearance[0]),("Upper percentile",self.appearance[1]),
                    ("Gamma",self.appearance[2]),("B-mode blend (0–1)",self.appearance[3]),
                    ("Map opacity (0–1)",self.appearance[4])])
        if v:
            if not 0<=v[0]<v[1]<=100 or v[2]<=0 or not 0<=v[3]<=1 or not 0<=v[4]<=1:
                raise ValueError("Check percentile range, gamma, blend and opacity.")
            self.appearance=v
            self.draw()
