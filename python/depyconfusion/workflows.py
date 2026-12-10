import json
import os
from pathlib import Path
import tkinter as tk
from tkinter import ttk,filedialog,simpledialog,messagebox
import numpy as np
import pandas as pd
from matplotlib.figure import Figure
from PIL import Image
from .dialogs import numbers
from . import io,analysis,spatial,processing as pp,group,bids
from .extended import Extended


class Workflows(Extended):
    def _spatial_file(self,title,want_labels=False,area="Registration",scan=None,folder=None):
        scan=self.current if scan is None else scan
        p=filedialog.askopenfilename(initialdir=str(folder) if folder else self.dialog_dir(area),title=title,filetypes=[("Spatial data","*.npy *.nii *.nii.gz *.mat *.npz *.png *.tif *.tiff *.jpg")])
        if not p:
            return None,None
        path=Path(p)
        if p.lower().endswith((".nii",".nii.gz")):
            import nibabel as nib
            obj=nib.load(p)
            a=obj.get_fdata(dtype=np.float32).swapaxes(0,1)
            if scan.info.get("geometry")=="NIfTI" and not np.allclose(obj.affine,scan.affine):
                raise ValueError("Image and recording affines differ. Register onto the native grid first.")
        elif path.suffix==".npz":
            with np.load(path,allow_pickle=False) as f:
                keys=[k for k in f.files if f[k].ndim in (2,3,4)]
                v=self.ask(title,[("Array",keys[0],keys)]) if keys else None
                if not v:
                    return None,None
                a=f[v[0]]
        elif path.suffix==".mat":
            fields=io._mat_fields(path)
            keys=[k for k,v in fields.items() if 2<=len(io._shape(v))<=4 and min(io._shape(v)[:2])>1]
            if not keys:
                raise ValueError("No spatial arrays in the selected file.")
            v=self.ask(title,[("MAT variable",keys[0],keys)])
            if not v:
                return None,None
            a=io._value(path,fields[v[0]])
        elif path.suffix==".npy":
            a=np.load(p,allow_pickle=False)
        else:
            a=np.asarray(Image.open(p).convert("F"))
        if a.ndim==4 and not want_labels:
            a=np.nanmean(a,axis=-1)
        if a.ndim==2:
            a=a[:,:,None]
        return a,p

    def load_roi(self):
        a,p=self._spatial_file("Native ROI / mask",area="Visualization")
        if a is None:
            return
        if a.shape!=self.current.image.shape[:3]:
            raise ValueError("Mask dimensions must match the recording's native Y,X,Z grid.")
        v=self.ask("Load mask",[("Use as","ROI",("ROI","Tissue mask")),("Name",Path(p).stem)])
        mask=np.isfinite(a)&(a!=0)
        if not mask.any():
            raise ValueError("Mask is empty.")
        if v:
            if v[0]=="ROI":
                self.add_roi(v[1],mask)
            else:
                self.mask=mask
                self.add_map("Tissue mask",mask.astype(float))

    def load_labels(self):
        a,p=self._spatial_file("Registered integer region labels",True)
        if a is None:
            return
        if a.shape!=self.current.image.shape[:3] or not np.isfinite(a).all() or np.any(a<0) or not np.all(a==np.floor(a)):
            raise ValueError("Labels must be nonnegative integers on the native Y,X,Z grid.")
        self.labels=a.astype(np.int32)
        self.atlas_names={}
        self.spatial_meta["atlas"]={"registered_labels":p}
        self.draw()

    def atlas_registration(self):
        from .processing_dialogs import choices
        choice=choices(self.root,"Registration to Atlas",(
            ("Existing registration","Open the established coronal, landmark and registered-label workflows."),
            ("LightSuite (beta)","Open the MATLAB workspace or work with native atlas data in Python.")))
        if choice=="LightSuite (beta)":
            route=choices(self.root,"LightSuite (beta)",(
                ("MATLAB LightSuite","Open the original fitting and export workspace in MATLAB."),
                ("Python registration","Fit 3D landmarks and refine an atlas alignment in Python."),
                ("Import native exports","Open completed LightSuite labels, metadata and anatomy in Python.")),
                default="MATLAB LightSuite")
            if route:
                {"MATLAB LightSuite":self.launch_lightsuite,"Python registration":self.python_atlas_registration,
                 "Import native exports":self.lightsuite}[route]()
        elif choice:
            route=self.ask("Existing atlas registration",[("Method","Coronal alignment",
                            ("Coronal alignment","3D landmark registration","Refine current alignment","Load registered labels"))])
            if route:
                {"Coronal alignment":self.coronal,"3D landmark registration":self.landmarks,
                 "Refine current alignment":self.refine_atlas,"Load registered labels":self.load_labels}[route[0]]()

    def python_atlas_registration(self):
        from .processing_dialogs import choices
        route=choices(self.root,"Python atlas registration",(
            ("Fit 3D landmarks","Map the reference atlas onto corresponding native anatomy points."),
            ("Refine current alignment","Refine an atlas already mapped to the recording grid."),
            ("Import native exports","Use an exported native-grid LightSuite registration.")),default="Fit 3D landmarks")
        if route:
            {"Fit 3D landmarks":self.landmarks,"Refine current alignment":self.refine_atlas,
             "Import native exports":self.lightsuite}[route]()

    def launch_lightsuite(self):
        import shutil
        import subprocess
        import tempfile
        from scipy.io import savemat
        from .resources import matlab_toolbox
        matlab=shutil.which("matlab")
        if not matlab:
            raise ValueError("Add MATLAB to PATH to open the MATLAB LightSuite workspace.")
        root=matlab_toolbox()
        if self.current.mode!="3D probe" or self.current.image.shape[2]<2:
            raise ValueError("Open a simultaneous volumetric recording for LightSuite fitting.")
        if self.current.units=="PSC" and self.current.power_underlay is None:
            raise ValueError("Open the corresponding Doppler power recording to supply LightSuite anatomy.")
        if self.project:
            output=self.project.folder/"Registration"/"LightSuite"
        else:
            folder=filedialog.askdirectory(parent=self.root,title="Choose the LightSuite output folder")
            if not folder:
                return
            output=Path(folder)
        underlay=self.current.power_underlay if self.current.power_underlay is not None else self.mean
        spacing=self.current.spacing_um()
        meta={"voxelSizeMm":spacing/1000} if spacing is not None else {}
        name=self.current.name
        def start():
            with tempfile.NamedTemporaryFile(suffix=".mat",delete=False) as handle:
                path=Path(handle.name)
            quote=lambda value:str(value).replace("'","''")
            try:
                # Supply the bounded anatomy preview as two identical time points.
                savemat(str(path),{"I":np.repeat(underlay[:,:,:,None],2,axis=3),"meta":meta,
                                    "cfg":{"outputFolder":str(output),"name":name}})
                code=f"deConfUSIon_setup; d=load('{quote(path)}'); delete('{quote(path)}'); deConfUSIon_LightSuite('gui',struct('I',d.I),d.meta,d.cfg); clear d"
                return subprocess.Popen([matlab,"-r",code],cwd=str(root))
            except Exception:
                path.unlink(missing_ok=True)
                raise
        self.background("Opening MATLAB LightSuite",start,lambda _:self.status.set("Opened LightSuite (beta) in MATLAB"))

    def coronal(self):
        n=self.current.image.shape[2]
        prev=self.spatial_meta.get("atlas",{}).get("coronal",[130,130 if n==1 else 130+n-1,0.,0.,1.,1.,0.,"No","Histology"])
        v=self.ask("Allen atlas · coronal alignment",[("First acquired slice → atlas AP (1–264)",prev[0]),
            ("Last acquired slice → atlas AP (1–264)",prev[1]),("Shift right (pixels)",prev[2]),("Shift down (pixels)",prev[3]),
            ("Horizontal scale",prev[4]),("Vertical scale",prev[5]),("Rotation (degrees)",prev[6]),
            ("Mirror left/right",prev[7],("No","Yes")),("Underlay",prev[8],("Histology","Vascular"))])
        if v:
            self.background("Mapping coronal atlas",lambda:spatial.coronal(self.current.image.shape[:3],*v[:7],v[7]=="Yes",v[8]),
                            lambda result:self.review_registration(result,{"coronal":v}))

    def review_registration(self,result,metadata):
        labels,bg=result[:2]
        z=self.z.get()-1
        fig=Figure(figsize=(8,4),layout="constrained")
        axes=fig.subplots(1,2)
        from skimage.segmentation import find_boundaries
        def render(k):
            k=int(float(k))-1
            for ax,img,title in zip(axes,(self.mean[:,:,k],bg[:,:,k]),("Native recording","Atlas underlay")):
                ax.clear()
                ax.imshow(img,cmap="gray")
                edges=find_boundaries(labels[:,:,k])
                overlay=np.zeros((*edges.shape,4))
                overlay[edges]=[1,.64,.14,.8]
                ax.imshow(overlay)
                ax.set(title=title)
                ax.axis("off")
            fig.canvas.draw_idle()
        win=self.figure_window("Review atlas alignment",fig)
        s=self.current
        render(z+1)
        bar=tk.Scale(win,from_=1,to=labels.shape[2],orient="horizontal",label="Acquired slice",command=render)
        bar.set(z+1)
        bar.pack(fill="x")
        from .signal_tabs import scroll_canvas
        scroll_canvas(fig.canvas,lambda step:bar.set(int(np.clip(bar.get()+step,1,labels.shape[2]))))
        def apply():
            if self.current is not s:
                raise ValueError("Reopen the registration on the intended dataset.")
            self.labels,self.anatomy=labels,bg
            self.spatial_meta["atlas"]=metadata
            self.atlas_names={i+1:str(t) for i,t in enumerate(spatial.atlas()["acronym"])}
            self.draw()
            win.destroy()
        ttk.Button(win,text="Accept registration",command=self.guarded(apply)).pack(pady=5)

    def landmarks(self):
        p=filedialog.askopenfilename(initialdir=self.dialog_dir('Registration'),title="CSV: native_y,native_x,native_z,atlas_ap,atlas_dv,atlas_lr (all 1-based)",filetypes=[("CSV","*.csv")])
        if p:
            df=pd.read_csv(p)
            native=df[["native_y","native_x","native_z"]].to_numpy()-1
            atlas=df[["atlas_ap","atlas_dv","atlas_lr"]].to_numpy()-1
            self.background("Fitting 3D atlas landmarks",lambda:spatial.landmark_warp(self.current.image.shape[:3],native,atlas),
                            lambda r:self.review_registration(r,{"landmarks":p,"native_to_atlas":r[2].tolist()}))

    def atlas_roi(self):
        if self.labels is None:
            raise ValueError("Align or import registered atlas labels first.")
        ids=np.unique(self.labels)
        options=[f"{n}   {self.atlas_names.get(int(n),'')}" for n in ids if n>0]
        if not options:
            raise ValueError("No named labels on this grid.")
        v=self.ask("Extract labelled region",[("Region",options[0],options),("Scope","All slices",("All slices","Current slice")),
                 ("Side","Both",("Both","Image left","Image right"))])
        if v:
            roi=self.labels==int(v[0].split()[0])
            if v[1]=="Current slice":
                roi &= np.arange(roi.shape[2])==self.z.get()-1
            if v[2]!="Both":
                left=np.arange(roi.shape[1])[None,:,None]<roi.shape[1]/2
                roi &= left if v[2]=="Image left" else ~left
            if not roi.any():
                raise ValueError("No voxels in this selection.")
            self.add_roi(v[0]+" "+v[2],roi)

    def rank(self):
        if self.labels is None:
            raise ValueError("Align or import integer atlas labels first.")
        lo,hi=self.window_defaults()
        width=self.labels.shape[1]
        v=self.ask("Atlas regional ranking",[("Start (s)",lo+.4*(hi-lo)),("End (s)",lo+.65*(hi-lo)),
             ("Score","Mean",("Mean","Peak")),("Direction","Increase",("Increase","Decrease","Absolute")),
             ("Split image sides","Yes",("Yes","No")),("Minimum coverage",.75),
             ("Midline (columns from left)",width/2),("Number to display (0 = all)",20)])
        if not v:
            return
        s=self.current
        original_labels=self.labels
        def show(rows):
            if not rows:
                raise ValueError("No regions meet the coverage requirement.")
            tab=pd.DataFrame([{k:v for k,v in r.items() if k!="trace"} for r in rows])
            tab["acronym"]=[self.atlas_names.get(i,"") for i in tab.label]
            win=tk.Toplevel(self.root)
            win.title("Atlas ranking · select rows to keep as ROIs")
            cols=list(tab.columns)
            tree=ttk.Treeview(win,columns=cols,show="headings",height=18)
            for k in cols:
                tree.heading(k,text=k)
                tree.column(k,width=95)
            for i,r in tab.head(v[7] or len(tab)).iterrows():
                tree.insert("","end",iid=str(i),values=[f"{x:.4g}" if isinstance(x,float) else x for x in r])
            tree.pack(fill="both",expand=True)
            def keep():
                if self.current is not s or self.labels is not original_labels:
                    raise ValueError("Reopen ranking for the current scan and atlas.")
                for i in tree.selection():
                    r=rows[int(i)]
                    roi=np.abs(self.labels)==r["label"]
                    if r["side"]!="combined":
                        left=np.arange(width)[None,:,None]<v[6]
                        roi &= left if r["side"]=="image left" else ~left
                    sl=(s.time>=v[0])&(s.time<=v[1])
                    roi &= np.isfinite(s.image[...,sl]).all(-1)
                    self.add_roi(f"{r['label']} {r['side']}",roi)
            def export():
                p=filedialog.asksaveasfilename(initialdir=self.dialog_dir('Visualization'),defaultextension=".csv",parent=win)
                if p:
                    tab.to_csv(p,index=False)
                    pd.DataFrame({"time_s":s.time,**{f"{r['label']}_{r['side']}":r["trace"] for r in rows}}).to_csv(Path(p).with_suffix(".curves.csv"),index=False)
            ttk.Button(win,text="Keep selected regions",command=self.guarded(keep)).pack(side="left",padx=4,pady=4)
            ttk.Button(win,text="Export ranking and curves…",command=export).pack(side="left")
        import re
        excluded=[]
        if self.atlas_names and "lightsuite" not in self.spatial_meta.get("atlas",{}):
            excluded=[i+1 for i,name in enumerate(spatial.atlas()["name"]) if
                      name.lower() in ("root","background","outside","unlabeled","unlabelled") or
                      re.search(r"\bventricles?\b|ventricular (system|space|cavity)|cerebral aqueduct|choroid plexus",name,re.I)]
        self.background("Ranking atlas regions",lambda:analysis.rank_regions(s,np.abs(original_labels),*v[:4],v[4]=="Yes",v[5],v[6],excluded),show)

    def load_bmode(self):
        a,p=self._spatial_file("B-mode anatomy or montage",area="Registration2D")
        if a is None:
            return
        shape=self.current.image.shape[:3]
        if a.shape!=shape:
            v=self.ask("Map B-mode panels",[("Montage rows",1),("Montage columns",1),
                ("Destination slices (1-based, 0 skips)",",".join(str(i+1) for i in range(min(shape[2],a.shape[2]))))])
            if not v:
                return
            rows,cols,ids=v[0],v[1],numbers(v[2],int)
            if min(rows,cols)<1 or len(ids)!=rows*cols*a.shape[2] or any(i<0 or i>shape[2] for i in ids) or len(set(i for i in ids if i))!=sum(i>0 for i in ids):
                raise ValueError("Provide one unique destination per panel. Use 0 for skipped panels.")
            mapped=self.mean.copy()
            panels=[piece for k in range(a.shape[2]) for row in np.array_split(a[:,:,k],rows,axis=0) for piece in np.array_split(row,cols,axis=1)]
            for idx,panel in zip(ids,panels):
                if idx:
                    mapped[:,:,idx-1]=Image.fromarray(panel.astype("f")).resize((shape[1],shape[0]),Image.Resampling.BILINEAR)
            a=mapped
        self.bmode=a
        self.bg.set("B-mode")
        self.spatial_meta["bmode"]=p
        self.draw()

    def underlay_changed(self):
        if self.bg.get() in ("Blend","B-mode") and self.bmode is None:
            self.bg.set("Doppler")
            self.load_bmode()
        elif self.bg.get()=="Atlas" and self.anatomy is None:
            self.bg.set("Doppler")
            self.coronal()
        else:
            self.draw()

    def volume(self):
        z=self.z.get()-1
        k=self.frame.get()-1
        a=self.maps.get(self.view.get(),self.current.image[...,k])
        units=self.current.units
        fig=Figure(figsize=(9,4),layout="constrained")
        axes=fig.subplots(1,3)
        win=self.figure_window("Orthogonal volume viewer",fig)
        pos=[tk.IntVar(value=a.shape[0]//2),tk.IntVar(value=a.shape[1]//2),tk.IntVar(value=z)]
        def show(*_):
            y,x,z=[v.get() for v in pos]
            for ax,plane,name in zip(axes,[a[:,:,z],a[:,x,:],a[y,:,:].T],["Coronal","Sagittal","Transverse"]):
                ax.clear()
                ax.imshow(plane,cmap="RdBu_r" if units=="PSC" else "gray",aspect="auto",interpolation="nearest")
                ax.set_title(name)
                ax.axis("off")
            fig.canvas.draw_idle()
        for i,name in enumerate(("Depth","Lateral","Slice")):
            tk.Scale(win,label=name,from_=0,to=a.shape[i]-1,variable=pos[i],orient="horizontal",command=show).pack(fill="x")
        from .signal_tabs import scroll_canvas
        def move(step):
            pos[2].set(int(np.clip(pos[2].get()+step,0,a.shape[2]-1)))
            show()
        scroll_canvas(fig.canvas,move)
        show()

    def plate(self):
        a=self.maps.get(self.view.get(),self.mean)
        n=a.shape[2]
        step=max(1,int(np.ceil(n/24)))
        indices=list(range(0,n,step))
        cols=min(6,len(indices))
        fig=Figure(figsize=(10,max(3,1.9*np.ceil(len(indices)/cols))),layout="constrained")
        axes=fig.subplots(int(np.ceil(len(indices)/cols)),cols,squeeze=False).flat
        lim=np.nanpercentile(a,[2,98])
        for i,ax in enumerate(axes):
            ax.axis("off")
            if i<len(indices):
                z=indices[i]
                ax.imshow(a[:,:,z],cmap="RdBu_r" if self.view.get() in self.maps else "gray",vmin=lim[0],vmax=lim[1])
                ax.set_title(f"Slice {z+1}",fontsize=9)
        self.figure_window("Coronal plate",fig)

    def limits(self):
        style=self.map_style
        v=self.ask("Map display limits",[("Lower limit",-5.),("Upper limit",5.),("Range","Manual",("Manual","Automatic")),
            ("Display sign",style[0],("Signed","Positive","Negative")),("Color palette",style[1],list(self.palettes)),
            ("Opacity ramp begins at |value|",style[2]),("Opacity ramp ends (0 disables)",style[3])])
        if v:
            if v[0]>=v[1]:
                raise ValueError("Lower limit must be below upper limit.")
            self.color_range=v[:2] if v[2]=="Manual" else None
            self.map_style=v[3:]
            self.draw()

    def events(self):
        v=self.ask("Event-aligned response",[("Onsets (s, comma-separated)","10,40"),("Pre-event (s)",5.),
                    ("Post-event (s)",15.),("Subtract pre-event mean","Yes",("Yes","No"))])
        if not v:
            return
        if min(v[1:3])<=0:
            raise ValueError("Pre- and post-event windows must be positive.")
        t,y=self.selected_trace(self.z.get()-1)
        rel=np.arange(-v[1],v[2]+self.current.tr*.001,self.current.tr)
        curves=[]
        for onset in numbers(v[0]):
            if onset+rel[0]>=t[0] and onset+rel[-1]<=t[-1]:
                trace=np.interp(onset+rel,t,y)
                if v[3]=="Yes":
                    base=(t>=onset-v[1])&(t<onset)
                    if not base.any():
                        continue
                    trace-=np.nanmean(y[base])
                curves.append(trace)
        if not curves:
            raise ValueError("No complete event window within this trace.")
        fig=Figure(figsize=(7,4),layout="constrained")
        ax=fig.subplots()
        ax.plot(rel,np.asarray(curves).T,color=".7",lw=.8)
        ax.plot(rel,np.nanmean(curves,0),color="#007f77",lw=2)
        ax.axvline(0,color=".4",ls="--")
        ax.set(xlabel="Time from onset (s)",ylabel=self.current.units,title=f"{self.roivar.get()} · {len(curves)} complete events")
        self.figure_window("Event-aligned signals",fig)

    def dynamic_fc(self):
        names,t,curves=self.common_curves()
        v=self.ask("Sliding window FC",[("Window (s)",round(len(t)*self.current.tr/3,3)),("Step (s)",self.current.tr)])
        if not v:
            return
        size,step=[round(n/self.current.tr) for n in v]
        if size<3 or size>len(t) or step<1:
            raise ValueError("Window needs 3 or more acquired frames and must fit the scan.")
        a=np.array([analysis.fc(curves[i:i+size]) for i in range(0,len(t)-size+1,step)])
        fig=Figure(figsize=(6,5),layout="constrained")
        ax=fig.subplots()
        im=ax.imshow(a[0],cmap="RdBu_r",vmin=-1,vmax=1)
        fig.colorbar(im,ax=ax)
        ax.set_xticks(range(len(names)),names,rotation=70)
        ax.set_yticks(range(len(names)),names)
        win=self.figure_window("Sliding-window FC",fig)
        def show(k):
            i=int(float(k))-1
            im.set_data(a[i])
            ax.set_title(f"{t[i*step]:g} – {t[i*step+size-1]:g} s")
            fig.canvas.draw_idle()
        tk.Scale(win,label="Window",from_=1,to=len(a),orient="horizontal",command=show).pack(fill="x")
        show(1)

    def compare_fc(self):
        paths=filedialog.askopenfilenames(initialdir=self.dialog_dir(''),title="Choose exactly two exported FC CSVs",filetypes=[("FC matrix","*.csv")])
        if not paths:
            return
        if len(paths)!=2:
            raise ValueError("Select exactly two matrices.")
        a,b=[pd.read_csv(p,index_col=0) for p in paths]
        if not a.index.equals(b.index) or not a.columns.equals(b.columns):
            raise ValueError("The region order must match in both matrices.")
        self.show_matrix("FC difference · first minus second",(a-b).to_numpy(),list(a.columns))

    def group_stats(self):
        p=filedialog.askopenfilename(initialdir=self.dialog_dir(''),title="Measurements CSV with animal, group, value (optional scan, dose, role, injection)",filetypes=[("Measurements","*.csv *.tsv")])
        if not p:
            return
        v=self.ask("Animal-level analysis",[("Method","Welch",group.METHODS),("Tail","two-sided",("two-sided","greater","less")),
              ("Pairwise correction","holm",("none","holm","bonferroni","fdr_bh")),("Group by","group",("group","dose"))])
        if v:
            data=pd.read_csv(p,sep="\t" if p.endswith(".tsv") else ",",dtype={"animal":str})
            if v[3]=="dose":
                data["group"]=data["dose"].astype(str)
            opts=[]
            if v[0].startswith("Paired injection"):
                spec=self.ask("Paired target minus control",[("Injection order","categorical",("categorical","linear","none")),
                    ("Dose effect","categorical",("categorical","log10","none")),("Include order × dose","No",("No","Yes"))])
                if not spec:
                    return
                opts=[spec[0],spec[1],spec[2]=="Yes"]
            def show(result):
                dots,report=result
                self.text_window("Group statistics",report)
                fig=Figure(figsize=(7,4),layout="constrained")
                ax=fig.subplots()
                if "group" in dots:
                    names=list(dots.group.unique())
                    if v[3]=="dose":
                        try:
                            names=sorted(names,key=float)
                        except ValueError:
                            pass
                    for i,k in enumerate(names):
                        y=dots.loc[dots.group==k,"value"]
                        ax.scatter(i+np.linspace(-.08,.08,len(y)),y,alpha=.8)
                        ax.plot([i-.17,i+.17],[y.mean()]*2,color="#254954",lw=2)
                    ax.set_xticks(range(len(names)),names,rotation=20)
                    ax.set(ylabel="Response",xlabel=v[3],title="Animal means")
                    self.figure_window("Group response",fig)
            self.background("Calculating animal-level statistics",lambda:group.summarize(data,*v[:3],*opts),show)

    def group_maps(self,fc=False):
        paths=filedialog.askopenfilenames(initialdir=self.dialog_dir(''),title="Select aligned matrices" if fc else "Select aligned native NPY maps, one per animal",
                                         filetypes=[("FC CSV","*.csv")] if fc else [("Maps","*.npy")])
        if not paths:
            return
        if fc:
            frames=[pd.read_csv(p,index_col=0) for p in paths]
            if any(not f.index.equals(frames[0].index) or not f.columns.equals(frames[0].columns) for f in frames[1:]):
                raise ValueError("FC region order must match.")
            arrays=np.stack([f.to_numpy() for f in frames])
            m=np.tanh(np.nanmean(np.arctanh(np.clip(arrays,-.999999,.999999)),0))
            np.fill_diagonal(m,np.where(np.isfinite(np.diag(m)),1,np.nan))
            self.show_matrix("Group FC · Fisher z mean",m,list(frames[0].columns))
        else:
            arrays=np.stack([np.load(p,allow_pickle=False) for p in paths])
            m=np.nanmean(arrays,axis=0)
            if m.ndim==2:
                m=m[:,:,None]
            if m.shape!=self.current.image.shape[:3]:
                raise ValueError("Group maps must be aligned on the active native grid.")
            self.add_map("Group mean",m)

    def recipe(self):
        lo,hi=self.window_defaults()
        v=self.ask("Run processing recipe in displayed order",[("Despike Z (0 skips)",0.),("Low-pass cutoff Hz (0 skips)",0.),
               ("DVARS threshold (0 skips)",0.),("Leading PCs to remove per slice",0),("Demons iterations (0 skips)",0),
               ("Convert to PSC","Yes",("Yes","No")),("Baseline start (s)",lo),("Baseline end (s)",lo+.2*(hi-lo))])
        if not v:
            return
        if min(v[:5])<0:
            raise ValueError("Processing parameters must be nonnegative.")
        from .qc import record_stage_qc
        source,project=self.current,self.project
        scrub_qc=self.motion_qc_folder("Scrubbing") if v[2] else None
        reports=[]
        def remember_report(scan,key,operation):
            for kind in ("saved","error"):
                message=scan.info.get(f"{key}_qc_{kind}")
                if message:
                    reports.append({"operation":operation,"status":kind,"detail":message})
            return scan
        def stage(operation,previous,result):
            if project:
                record_stage_qc(project.folder,operation,previous,result)
                remember_report(result,"preprocessing",operation)
            return result
        def run(report):
            s=source
            if v[0]:
                report(None,"Despiking")
                s=stage("Despiking",s,pp.despike(s,v[0]))
            if v[1]:
                report(None,"Filtering")
                s=remember_report(self.filtered_stage(s,("lowpass","butter",0,v[1],2,True,1,40)),"filter","Filtering")
            if v[2]:
                s=remember_report(pp.scrub(s,v[2],"Interpolate",progress=report,qc_folder=scrub_qc),"frame","Scrubbing")
            if v[3]:
                report(None,"Removing selected principal components")
                s=stage("PCA",s,analysis.components(s,"PCA",v[3],list(range(1,1+v[3])),"Each slice")[0])
            if v[4]:
                report(None,"Registering frames")
                s=stage("Imregdemons",s,spatial.motion(s,"Demons",min(5,len(s.time)),v[4]))
            if v[5]=="Yes":
                s=pp.psc(s,*v[6:])
            if reports:
                s.info["recipe_qc"]=reports
            return s
        def completed(_):
            for item in reports:
                self.log_event(f"{item['operation']} QC {item['status']} · {item['detail']}")
        self.processed("Processing recipe",run,staged=True,after_save=completed)

    def bids_open(self):
        p=filedialog.askdirectory(initialdir=self.dialog_dir('raw'),title="BIDS dataset containing dataset_description.json")
        if not p:
            return
        root=Path(p)
        if not (root/"dataset_description.json").exists():
            raise ValueError("Choose a BIDS dataset root.")
        paths=sorted(str(f.relative_to(root)) for f in root.rglob("*.nii*") if f.name.endswith(("_pwd.nii","_pwd.nii.gz","_timeseries.nii","_timeseries.nii.gz")))
        if not paths:
            raise ValueError("No reconstructed pwd or timeseries recording in this dataset.")
        v=self.ask("Select BIDS run or chunk",[("Recording",paths[0],paths)])
        if v:
            self.open_path(root/v[0])

    def bids_export(self):
        p=filedialog.askdirectory(initialdir=self.dialog_dir(''),title="Parent directory for a new BIDS dataset")
        if not p:
            return
        v=self.ask("Export single-recording fUSI-BIDS dataset",[("New folder name","depy-export"),("Subject","01"),
               ("Session (optional)",""),("Task","rest"),("Run","01"),("Species","n/a"),
               ("Acquisition metadata JSON path","")])
        if v:
            if Path(v[0]).name!=v[0] or v[0] in ("",".",".."):
                raise ValueError("Choose a folder name within the selected parent.")
            meta=json.loads(Path(v[6]).read_text(encoding="utf-8-sig")) if v[6] else {}
            self.background("Writing and verifying dataset",lambda:bids.export(self.current,Path(p)/v[0],*v[1:6],meta),
                            lambda path:self.status.set("Saved "+str(path)))

    def export_data(self):
        p=filedialog.asksaveasfilename(initialdir=self.dialog_dir("PSC" if self.current.units=="PSC" else "Preprocessing"),defaultextension=".mat",filetypes=[("MATLAB volume","*.mat"),("NIfTI","*.nii.gz"),("Native session","*.npz")])
        if p:
            self.background("Exporting recording",lambda:io.export(p,self.current),lambda _:self.status.set("Saved "+p))

    def export_spatial(self):
        choices=dict(self.maps)
        choices.update({"ROI "+k:v for k,v in self.rois.items()})
        if self.mask is not None:
            choices["Tissue mask"]=self.mask
        if self.labels is not None:
            choices["Registered atlas labels"]=self.labels
        if not choices:
            raise ValueError("Create a map, mask or ROI first.")
        v=self.ask("Export native spatial array",[("Array",next(iter(choices)),list(choices))])
        if v:
            p=filedialog.asksaveasfilename(initialdir=self.dialog_dir('Visualization'),defaultextension=".npy",filetypes=[("NumPy native Y,X,Z","*.npy"),("NIfTI X,Y,Z","*.nii.gz")])
            if p:
                arr=choices[v[0]]
                if p.endswith((".nii",".nii.gz")):
                    import nibabel as nib
                    nib.save(nib.Nifti1Image(arr.astype("f").swapaxes(0,1),self.current.affine),p)
                else:
                    np.save(p,arr)
                self.status.set("Saved "+p)

    def snapshot(self):
        p=filedialog.asksaveasfilename(initialdir=self.dialog_dir('Visualization'),defaultextension=".png",filetypes=[("PNG image","*.png"),("PDF figure","*.pdf"),("SVG","*.svg")])
        if p:
            self.figure.savefig(p,dpi=240,facecolor=self.figure.get_facecolor())
            self.status.set("Saved "+p)

    def movie(self):
        v=self.ask("Export active slice movie",[("First frame",1),("Last frame",len(self.current.time)),
                   ("Frame stride",1),("Playback frames/s",15.)])
        if not v:
            return
        a,b,step,fps=v
        if not 1<=a<=b<=len(self.current.time) or step<1 or fps<=0:
            raise ValueError("Check movie frame range, stride and rate.")
        p=filedialog.asksaveasfilename(initialdir=self.dialog_dir('Visualization'),defaultextension=".mp4",filetypes=[("MP4 video","*.mp4")])
        if not p:
            return
        s=self.current
        z=self.z.get()-1
        def encode():
            import imageio_ffmpeg as ff
            from matplotlib import colormaps
            import tempfile
            source=s.image[:,:,z,a-1:b:step]
            finite=source[np.isfinite(source)]
            if not len(finite):
                raise ValueError("This slice has no finite samples.")
            lo,hi=np.percentile(finite,[1,99])
            if s.units=="PSC":
                hi=max(abs(lo),abs(hi),.01)
                lo=-hi
            cmap=colormaps["RdBu_r" if s.units=="PSC" else "gray"]
            ny,nx=source.shape[:2]
            scale=min(8,max(1,480//max(nx,ny)))
            size=(max(2,nx*scale//2*2),max(2,ny*scale//2*2))
            with tempfile.TemporaryDirectory(dir=Path(p).parent) as tmp:
                out=Path(tmp)/"movie.mp4"
                writer=ff.write_frames(str(out),size,fps=fps,codec="libx264",macro_block_size=1)
                writer.send(None)
                try:
                    for k in range(source.shape[-1]):
                        image=cmap(np.clip((source[:,:,k]-lo)/max(1e-8,hi-lo),0,1),bytes=True)[...,:3]
                        writer.send(np.asarray(Image.fromarray(image).resize(size)).tobytes())
                finally:
                    writer.close()
                if not out.exists() or out.stat().st_size==0:
                    raise ValueError("Video encoding failed.")
                out.replace(p)
        self.background("Encoding slice movie",encode,lambda _:self.status.set("Saved "+p))

    def guide(self):
        from .resources import resource
        path=resource("docs/Quick-start.pdf")
        if os.name=="nt":
            os.startfile(path)
        else:
            import webbrowser
            webbrowser.open(path.as_uri())
