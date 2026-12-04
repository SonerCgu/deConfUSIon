"""Native-grid brush and outline editor for separate brain and signal masks."""
from pathlib import Path
import tkinter as tk
from tkinter import ttk, filedialog
import numpy as np
from scipy import ndimage as ndi
from scipy.io import savemat
from matplotlib.figure import Figure
from matplotlib.backends.backend_tkagg import FigureCanvasTkAgg
from .dialogs import BG, TEXT, TEAL
from .layout import sidebar, center_dialog
from .signal_tabs import underlay_image, scroll_canvas, release_canvas
from . import spatial, io, adaptive_mask


class MaskEditor:
    def __init__(self, studio, tool=None):
        self.studio = studio
        self.tool = tool
        self.scan = studio.current if tool is None else tool.scan
        self.grid = studio.spatial_grid(self.scan)
        self.session = studio.workspace_id
        self.shape = self.scan.image.shape[:3]
        self.spacing=self.scan.spacing_um()
        self.aspect=1 if self.spacing is None else self.spacing[0]/self.spacing[1]
        self.mean=self.scan.power_underlay
        if self.mean is None:
            self.mean=studio.mean if tool is None else tool.mean
        self.underlays = {"Standardized Doppler": self.mean, "Mean Doppler": self.mean}
        anatomy = (("B-mode", studio.bmode), ("LightSuite / Atlas", studio.anatomy)) if tool is None else tuple(
            (key,value) for key,value in tool.underlays.items() if value is not None)
        for name, value in anatomy:
            if value is not None:
                self.underlays[name] = value
        self.masks = {key: value.copy() if value is not None else np.zeros(self.shape, bool)
                      for key, value in (("Brain",studio.mask if tool is None else tool.brain_mask),
                                         ("Overlay",studio.overlay_mask if tool is None else tool.mask))}
        self.page = studio.result_page("Mask Editor")
        pane = self.page
        pane.columnconfigure(0, weight=1)
        pane.rowconfigure(0, weight=1)
        side, footer = sidebar(pane, BG, column=1, fraction=.35, panel=True, fixed_footer=True)
        ttk.Label(side, text="Mask Editor", foreground=TEAL, font=("Arial", 19, "bold")).pack(anchor="w")
        tabs = ttk.Notebook(side)
        tabs.pack(fill="x", pady=10)
        mask_tab, under_tab = ttk.Frame(tabs, padding=10), ttk.Frame(tabs, padding=10)
        tabs.add(mask_tab, text="Mask")
        tabs.add(under_tab, text="Underlay")
        self.target = tk.StringVar(value="Brain" if tool is None else "Overlay")
        self.mode = tk.StringVar(value="Round")
        self.brush = tk.IntVar(value=4)
        self.z = tk.IntVar(value=studio.z.get() if tool is None else tool.z.get())
        self.only_mask = tk.BooleanVar()
        self.visible = tk.BooleanVar(value=True)
        self.alpha = tk.DoubleVar(value=.42)
        self.outline = tk.BooleanVar()
        self.all_slices = tk.BooleanVar()
        self.outline_points = []
        self.source = tk.StringVar(value="Standardized Doppler")
        self.note = tk.StringVar(value="Left drag adds · Right or Shift+left erases · F fills the slice")
        self.stroke = None
        self.image_key = self.image_plane = None
        self.undo_state = None
        self._default_seed=None
        self.figure = Figure(facecolor=BG)
        self.ax = self.figure.add_subplot()
        self.figure.subplots_adjust(left=.025, right=.975, top=.93, bottom=.08)
        self.ax.set_axis_off()
        self.back = self.ax.imshow(np.zeros(self.shape[:2]), cmap="gray", vmin=0, vmax=1, interpolation="nearest")
        self.tint = self.ax.imshow(np.zeros((*self.shape[:2], 4)), interpolation="nearest")
        self.ax.set_aspect(self.aspect)
        self.line, = self.ax.plot([], [], color="#ffd771")
        self.canvas = FigureCanvasTkAgg(self.figure, master=pane)
        widget = self.canvas.get_tk_widget()
        widget.grid(row=0, column=0, sticky="nsew")
        widget.bind("<Destroy>", lambda _: release_canvas(self.canvas), add="+")
        for ev, fn in (("button_press_event", self.press), ("motion_notify_event", self.move),
                       ("button_release_event", self.release), ("key_press_event", self.key)):
            self.canvas.mpl_connect(ev, fn)
        scroll_canvas(self.canvas, self.change_slice)
        nav = ttk.Frame(pane, padding=5)
        nav.grid(row=1, column=0, sticky="ew")
        ttk.Label(nav, text="Slice").pack(side="left")
        tk.Scale(nav, from_=1, to=self.shape[2], orient="horizontal", variable=self.z, command=lambda _: self.draw(),
                 bg=BG, fg=TEXT, highlightthickness=0).pack(side="left", fill="x", expand=True)
        mode = ttk.LabelFrame(mask_tab,text="Mode",padding=9)
        mode.pack(fill="x",pady=(0,8))
        target = ttk.Frame(mode)
        target.pack(fill="x")
        for name, label in (("Brain", "Brain / underlay"), ("Overlay", "Overlay / signal")):
            ttk.Radiobutton(target, text=label, value=name, variable=self.target,
                            command=self.draw).pack(side="left",padx=(0,12),pady=3)
        for label, variable in (("Show mask tint", self.visible), ("Preview masked underlay", self.only_mask)):
            ttk.Checkbutton(mode, text=label, variable=variable, command=self.draw).pack(anchor="w", pady=3)
        ttk.Scale(mode, from_=0, to=1, variable=self.alpha, command=lambda _: self.draw()).pack(fill="x", pady=5)
        tools = ttk.LabelFrame(mask_tab,text="Tools",padding=9)
        tools.pack(fill="x")
        self.choice(tools, "Brush shape", self.mode, ("Round", "Square", "Pen", "Diamond"))
        ttk.Label(tools, text="Brush radius (px)",foreground=TEAL).pack(anchor="w", pady=(8, 3))
        ttk.Spinbox(tools, from_=1, to=max(12, min(self.shape[:2])//2), textvariable=self.brush,
                    font=("Arial",13),width=8).pack(anchor="w",ipady=3)
        for label, variable in (("Draw filled freehand outline", self.outline), ("Outline / smooth across all slices", self.all_slices)):
            ttk.Checkbutton(tools, text=label, variable=variable, command=self.draw).pack(anchor="w", pady=4)
        self.buttons(tools, (("Fill slice", lambda: self.fill(True)), ("Clear slice", lambda: self.fill(False)),
                             ("Fill all", lambda: self.fill(True, True)), ("Clear mask", lambda: self.fill(False, True)),
                             ("Slice → all", self.copy_slice), ("Smooth", self.smooth), ("Undo", self.undo),
                             ("Load bundle…", self.load)))
        fit=ttk.LabelFrame(tools,text="Fit or refine",padding=5)
        fit.pack(fill="x",pady=(7,2))
        ttk.Button(fit,text="Auto Mask",style="Start.TButton",command=studio.guarded(self.auto_mask)).pack(fill="x",pady=4)
        self.buttons(fit,(("Brain outline",self.brain_outline),("Refine outline…",self.refine_outline)))
        self.source_box = self.choice(under_tab, "Doppler / anatomy", self.source, tuple(self.underlays), self.draw)
        self.buttons(under_tab, (("Load external underlay…", self.load_underlay),))
        saving=ttk.LabelFrame(side,text="Apply and save",padding=9)
        saving.pack(fill="x")
        self.buttons(saving, (("Use brain", lambda: self.use("Brain")), ("Use overlay", lambda: self.use("Overlay")),
                            ("Use both", lambda: self.use("Both")), ("Save both…", self.save),
                            ("Save brain…",lambda:self.save("Brain")),("Save overlay…",lambda:self.save("Overlay"))))
        ttk.Label(side, textvariable=self.note, wraplength=275, foreground=TEAL).pack(fill="x", pady=8)
        ttk.Button(footer,text="Close",style="Danger.TButton",command=lambda: studio.close_tab(self.page)).pack(side="right")
        self.draw()

    def choice(self, parent, label, var, values, callback=None):
        ttk.Label(parent, text=label, foreground=TEAL).pack(anchor="w", pady=(8, 2))
        box = ttk.Combobox(parent, textvariable=var, values=values, state="readonly",font=("Arial",13))
        box.pack(fill="x",ipady=3)
        if callback:
            box.bind("<<ComboboxSelected>>", lambda _: callback())
        return box

    def buttons(self, parent, items):
        box = ttk.Frame(parent)
        box.pack(fill="x", pady=6)
        for i, (name, action) in enumerate(items):
            box.columnconfigure(i % 2, weight=1, uniform="mask")
            style="Start.TButton" if name.startswith(("Save","Use")) else "Danger.TButton" if name.startswith("Clear") else "Control.TButton"
            ttk.Button(box,text=name,command=self.studio.guarded(action),style=style).grid(
                row=i//2,column=i%2,sticky="ew",padx=3,pady=3,ipady=2)

    @property
    def plane(self):
        return self.z.get()-1

    def change_slice(self, step):
        self.z.set(int(np.clip(self.z.get()+step, 1, self.shape[2])))
        self.draw()

    def remember(self):
        key = self.target.get()
        self.undo_state = key, self.masks[key].copy()

    def undo(self):
        if self.undo_state:
            key, mask = self.undo_state
            self.masks[key] = mask
            self.undo_state = None
            self.draw()

    def fill(self, value, all_slices=False):
        self.remember()
        index = slice(None) if all_slices else self.plane
        self.masks[self.target.get()][:, :, index] = value
        self.draw()

    def copy_slice(self):
        self.remember()
        mask = self.masks[self.target.get()]
        mask[:] = mask[:, :, self.plane, None].copy()
        self.draw()

    def smooth(self):
        self.remember()
        mask = self.masks[self.target.get()]
        index = slice(None) if self.all_slices.get() else slice(self.plane, self.plane+1)
        mask[:, :, index] = ndi.gaussian_filter(mask[:, :, index].astype("f"), (1.3,1.3,0)) >= .5
        self.draw()

    def anatomy_source(self):
        return self.underlays.get("External underlay",self.mean) if self.source.get()=="External underlay" else self.mean

    def outline_seeds(self,raw,sensitivity=.4):
        if sensitivity==.4 and self._default_seed is not None and self._default_seed[0] is raw:
            return self._default_seed[1:]
        seed,valid=adaptive_mask.doppler_envelope(raw,sensitivity,self.spacing)
        if self.shape[2]==1 and not seed.any():
            seed[:,:,0]=adaptive_mask.doppler_seed(raw[:,:,0],sensitivity)
            valid[0]=seed.any()
        if sensitivity==.4:
            self._default_seed=(raw,seed,valid)
        return seed,valid

    def mask_preview(self,title):
        popup=tk.Toplevel(self.page)
        popup.withdraw()
        popup.title(title)
        popup.transient(self.studio.root)
        center_dialog(popup,self.studio.root,1080,720)
        popup.columnconfigure(0,weight=1)
        popup.rowconfigure(0,weight=1)
        fig=Figure(facecolor=BG)
        ax=fig.add_subplot()
        fig.subplots_adjust(left=.045,right=.97,top=.92,bottom=.07)
        ax.set_axis_off()
        back=ax.imshow(np.zeros(self.shape[:2]),cmap="gray",vmin=0,vmax=1,interpolation="nearest")
        ax.set_aspect(self.aspect)
        canvas=FigureCanvasTkAgg(fig,master=popup)
        widget=canvas.get_tk_widget()
        widget.grid(row=0,column=0,sticky="nsew")
        widget.bind("<Destroy>",lambda _:release_canvas(canvas),add="+")
        rail=ttk.Frame(popup,padding=16)
        rail.grid(row=0,column=1,sticky="ns")
        return popup,ax,back,canvas,rail

    def preview_plane(self,plane):
        finite=np.isfinite(plane)
        lo,hi=np.percentile(plane[finite],[2,99.5],method="hazen") if finite.any() else (0,1)
        return np.sqrt(np.where(finite,np.clip((plane-lo)/max(np.finfo(float).eps,hi-lo),0,1),0))

    def show_mask_preview(self,popup,rail,apply):
        ttk.Button(rail,text="Apply mask",style="Start.TButton",command=apply).pack(fill="x",pady=4)
        ttk.Button(rail,text="Cancel",style="Danger.TButton",command=popup.destroy).pack(fill="x",pady=4)
        popup.bind("<Escape>",lambda _:popup.destroy())
        popup.deiconify()
        popup.grab_set()
        popup.focus_set()

    def auto_mask(self):
        return self.preview_auto_mask("Rectangle" if self.target.get()=="Brain" else "Ellipse")

    def brain_outline(self):
        return self.preview_auto_mask("Brain outline")

    def preview_auto_mask(self,shape):
        from matplotlib.widgets import RectangleSelector
        target=self.target.get()
        raw=self.anatomy_source()
        scope_all=self.shape[2]>1
        geometric=shape!="Brain outline"
        reference=self.masks["Brain"] if target=="Overlay" and self.masks["Brain"].any() else None
        popup,ax,back,canvas,rail=self.mask_preview(f"{shape} · {target.lower()} mask preview")
        ax_overlay=ax.imshow(np.zeros((*self.shape[:2],4)),interpolation="nearest")
        ax.set_aspect(self.aspect)
        section=tk.IntVar(popup,value=self.z.get())
        margin=tk.DoubleVar(popup,value=-2. if target=="Overlay" and geometric else 0.)
        scope=tk.StringVar(popup,value="All slices" if scope_all and geometric else "Current slice")
        follow=tk.BooleanVar(popup,value=target=="Overlay" and scope_all)
        restrict=tk.BooleanVar(popup,value=reference is not None)
        use_drawn=tk.BooleanVar(popup,value=False)
        sensitivity=tk.DoubleVar(popup,value=.4)
        message=tk.StringVar(popup)
        seed_cache={}
        images={}
        outline_cache={}
        transform=np.array([1.,1.,0.,0.])
        full=np.array([0,self.shape[1]-1,0,self.shape[0]-1])
        fixed=None
        selector=None

        def anatomy():
            value=sensitivity.get()
            if not np.isfinite(value) or not .05<=value<=2.5:
                raise ValueError("Use Doppler sensitivity between 0.05 and 2.5.")
            if value not in seed_cache:
                seed,valid=self.outline_seeds(raw,value)
                by_slice=adaptive_mask.slice_bounds(seed,valid)
                aggregate=adaptive_mask.slice_bounds(seed.any(axis=2)[...,None],[True])[0]
                shared=aggregate if np.isfinite(aggregate).all() else full
                by_slice[~np.isfinite(by_slice).all(axis=1)]=shared
                seed_cache[value]=seed,valid,by_slice,shared
            return seed_cache[value]

        def bounds(z):
            _,_,per_slice,shared=anatomy()
            if follow.get():
                original=per_slice[z].reshape(2,2)
                scale=transform[:2]
                center=original.mean(axis=1)*scale+transform[2:]
                half=np.maximum(0,((np.ptp(original,axis=1)+1)*scale-1)/2)
                edges=np.column_stack([center-half,center+half]).ravel()
                return np.clip(edges,0,full[[1,1,3,3]])
            return shared if fixed is None else fixed

        def candidate(z):
            pixels=margin.get()
            if not np.isfinite(pixels) or abs(pixels)>20:
                raise ValueError("Use a margin between -20 and 20 pixels.")
            limit=reference[:,:,z] if reference is not None else None
            constraint=limit if restrict.get() else None
            seed,valid,_,_=anatomy()
            if geometric:
                if not valid[z]:
                    return None,limit
                return adaptive_mask.geometric_mask(self.shape[:2],bounds(z),shape,pixels,constraint),limit
            if use_drawn.get() and limit is not None:
                outline=limit
            else:
                key=z,sensitivity.get()
                if key not in outline_cache:
                    outline_cache[key]=adaptive_mask.refine_doppler_outline(raw[:,:,z],seed[:,:,z])
                outline=outline_cache[key]
            return adaptive_mask.fit_outline(outline,"Brain outline",pixels,restriction=constraint),limit

        def render(*_):
            z=section.get()-1
            if z not in images:
                images[z]=self.preview_plane(raw[:,:,z])
            back.set_data(images[z])
            ax.set_title(f"{shape}   ·   Slice {z+1} / {self.shape[2]}",color=TEXT)
            rgba=np.zeros((*self.shape[:2],4))
            try:
                mask,limit=candidate(z)
                if mask is not None:
                    rgba[mask]=(.15,1.,.51,.22)
                    edge=mask&~ndi.binary_erosion(mask,np.ones((3,3),bool))
                    rgba[edge]=(.22,1.,.57,.95)
                if limit is not None and limit.any():
                    rgba[limit&~ndi.binary_erosion(limit)]=(1.,.73,.30,.8)
                if selector is not None:
                    b=bounds(z)
                    selector.extents=tuple(b+[-.5,.5,-.5,.5])
                message.set(f"{mask.sum():,} proposed pixels" if mask is not None and mask.any() else
                            "No outline on this slice. Adjust the mask with Refine outline or the brush.")
            except (ValueError,tk.TclError) as exc:
                message.set(str(exc))
            ax_overlay.set_data(rgba)
            canvas.draw_idle()

        def move_bounds(_start,_end):
            nonlocal fixed
            z=section.get()-1
            edit=np.round(np.array(selector.extents)+[.5,-.5,.5,-.5])
            edit=np.clip(edit,0,full[[1,1,3,3]])
            edit[[1,3]]=np.maximum(edit[[0,2]],edit[[1,3]])
            if follow.get():
                original=anatomy()[2][z].reshape(2,2)
                adjusted=edit.reshape(2,2)
                scale=(np.ptp(adjusted,axis=1)+1)/(np.ptp(original,axis=1)+1)
                transform[:] = [*scale,*(adjusted.mean(1)-original.mean(1)*scale)]
            else:
                fixed=edit
            render()

        def move(step):
            section.set(int(np.clip(section.get()+step,1,self.shape[2])))
            render()

        def apply():
            indices=range(self.shape[2]) if scope.get()=="All slices" else [section.get()-1]
            try:
                updates=[(z,candidate(z)[0]) for z in indices]
            except (ValueError,tk.TclError) as exc:
                message.set(str(exc))
                return
            updates=[(z,mask) for z,mask in updates if mask is not None and mask.any()]
            if not updates:
                message.set("No valid outline to apply. Use Refine outline to draw one.")
                return
            self.remember()
            for z,mask in updates:
                self.masks[target][:,:,z]=mask
            self.z.set(section.get())
            self.note.set(f"{shape} applied to {len(updates)} slice(s). Use Refine outline or the brush to edit.")
            popup.destroy()
            self.draw()

        ttk.Label(rail,text=shape,foreground=TEAL,font=("Arial",17,"bold")).pack(anchor="w",pady=(0,8))
        if geometric:
            selector=RectangleSelector(ax,move_bounds,useblit=True,button=[1],interactive=True,
                                       props=dict(edgecolor="#49c8fa",facecolor="none",linewidth=1.5))
            ttk.Label(rail,text="Drag the blue box or its handles.",wraplength=265).pack(anchor="w",pady=6)
            if scope_all:
                ttk.Checkbutton(rail,text="Fit each slice to its own bounds",variable=follow,command=lambda:move_bounds(None,None)).pack(anchor="w",pady=6)
        else:
            ttk.Label(rail,text="Fits the boundary using local Doppler contrast.",wraplength=265).pack(anchor="w",pady=6)
        knobs=[("Edge margin (negative = shrink)",margin,-20,20,1)]
        if not geometric:
            knobs.append(("Doppler sensitivity",sensitivity,.05,2.5,.05))
        for title,var,lo,hi,step in knobs:
            ttk.Label(rail,text=title).pack(anchor="w",pady=(9,3))
            field=ttk.Spinbox(rail,from_=lo,to=hi,increment=step,textvariable=var,width=9,
                              font=("Arial",13),command=render)
            field.pack(anchor="w",ipady=3)
            field.bind("<Return>",render)
            field.bind("<FocusOut>",render)
        if reference is not None:
            ttk.Checkbutton(rail,text="Keep inside underlay mask",variable=restrict,command=render).pack(anchor="w",pady=6)
            if not geometric:
                ttk.Checkbutton(rail,text="Use existing brain mask as outline",variable=use_drawn,
                                command=render).pack(anchor="w",pady=4)
        if scope_all:
            self.choice(rail,"Apply to",scope,("Current slice","All slices"))
            ttk.Label(rail,text="Preview slice").pack(anchor="w",pady=(10,0))
            tk.Scale(rail,from_=1,to=self.shape[2],orient="horizontal",variable=section,command=render,
                     bg=BG,fg=TEXT,highlightthickness=0).pack(fill="x")
            scroll_canvas(canvas,move)
        ttk.Label(rail,textvariable=message,wraplength=265,foreground=TEAL).pack(anchor="w",pady=(12,6))
        render()
        self.show_mask_preview(popup,rail,apply)
        return popup

    def refine_outline(self):
        from matplotlib.widgets import PolygonSelector
        target=self.target.get()
        z=self.plane
        raw=self.anatomy_source()
        initial=self.masks[target][:,:,z]
        if not initial.any():
            seed,_=self.outline_seeds(raw)
            initial=adaptive_mask.refine_doppler_outline(raw[:,:,z],seed[:,:,z])
        vertices=adaptive_mask.editable_vertices(initial)
        popup,ax,back,canvas,rail=self.mask_preview("Refine outline")
        back.set_data(self.preview_plane(raw[:,:,z]))
        ax.set_title(f"{target}   ·   Slice {z+1} / {self.shape[2]}",color=TEXT)
        ttk.Label(rail,text="Refine outline",foreground=TEAL,font=("Arial",17,"bold")).pack(anchor="w")
        ttk.Label(rail,text="Drag a handle to move the edge. For a new outline, click the image to place "
                          "vertices, then click the first point to close it.",wraplength=275).pack(anchor="w",pady=9)
        message=tk.StringVar(popup)
        scope=tk.StringVar(popup,value="Current slice")
        mode=tk.StringVar(popup,value="Replace")
        brain=self.masks["Brain"] if target=="Overlay" and self.masks["Brain"].any() else None
        restrict=tk.BooleanVar(popup,value=brain is not None)
        ready=False
        def completed(points):
            nonlocal ready
            ready=len(points)>=3
            message.set("Outline ready to apply.")
        polygon=PolygonSelector(ax,completed,useblit=True,props=dict(color="#6debf8",linewidth=1.65))
        def restore():
            nonlocal ready
            polygon.clear()
            ready=len(vertices)>=3
            if ready:
                polygon.verts=vertices.tolist()
                message.set("Drag the handles to refine the outline.")
            else:
                message.set("Click to place vertices or use the brush in the editor.")
        def start_new():
            nonlocal ready
            polygon.clear()
            ready=False
            message.set("Click to start drawing.")
        self.buttons(rail,(("Reset outline",restore),("Draw new",start_new)))
        if self.shape[2]>1:
            self.choice(rail,"Apply to",scope,("Current slice","All slices (same outline)"))
        self.choice(rail,"Operation",mode,("Replace","Add","Erase"))
        if brain is not None:
            ttk.Checkbutton(rail,text="Keep inside underlay mask",variable=restrict).pack(anchor="w",pady=8)
        ttk.Label(rail,textvariable=message,wraplength=270,foreground=TEAL).pack(anchor="w",pady=10)
        def apply():
            if not ready:
                message.set("Close the outline before applying.")
                return
            try:
                raster=spatial.drawn(self.shape,polygon.verts,z,"Polygon",False)[:,:,z]
            except ValueError as exc:
                message.set(str(exc))
                return
            if not raster.any():
                message.set("The outline does not cover any pixels.")
                return
            self.remember()
            dest=self.masks[target]
            indices=range(self.shape[2]) if scope.get()!="Current slice" else (z,)
            updated=0
            for index in indices:
                region=raster&brain[:,:,index] if restrict.get() else raster
                if not region.any():
                    continue
                if mode.get()=="Add":
                    dest[:,:,index]|=region
                elif mode.get()=="Erase":
                    dest[:,:,index]&=~region
                else:
                    dest[:,:,index]=region
                updated+=1
            if not updated:
                message.set("The outline does not intersect the underlay mask.")
                return
            popup.destroy()
            self.note.set(f"Applied outline to {updated} slice(s). Use the brush or Undo for further edits.")
            self.draw()
        restore()
        self.show_mask_preview(popup,rail,apply)
        return popup

    def draw(self):
        z = self.plane
        mode = self.source.get()
        key=(z,mode,id(self.underlays[mode]))
        if self.image_key!=key:
            self.image_plane=underlay_image(self.underlays[mode][:, :, z],mode=="Standardized Doppler")
            self.image_key=key
        plane=self.image_plane
        if self.only_mask.get():
            plane = np.where(self.masks[self.target.get()][:, :, z], plane, 0)
        self.back.set_data(plane)
        img = np.zeros((*self.shape[:2],4))
        if self.visible.get():
            for key, color in (("Brain",(.15, .95, .75)), ("Overlay",(1., .48, .3))):
                img[self.masks[key][:, :, z]] = (*color, self.alpha.get())
        self.tint.set_data(img)
        self.ax.set_title(f"{self.target.get()} mask   ·   Slice {z+1} / {self.shape[2]}", color=TEXT)
        self.canvas.draw_idle()

    def press(self, event):
        if event.inaxes != self.ax or event.button not in (1, 3):
            return
        self.canvas.get_tk_widget().focus_set()
        self.remember()
        erase = event.button == 3 or "shift" in (event.key or "")
        self.stroke = (event.xdata, event.ydata, erase)
        if self.outline.get():
            self.outline_points = [(event.xdata, event.ydata)]
        else:
            self.paint(event.xdata, event.ydata, erase)
            self.draw()

    def move(self, event):
        if self.stroke is None or event.inaxes != self.ax:
            return
        x, y, erase = self.stroke
        point = event.xdata, event.ydata
        if self.outline.get():
            self.outline_points.append(point)
            px, py = zip(*self.outline_points)
            self.line.set_data(px, py)
        else:
            count = max(1, int(np.ceil(np.hypot(point[0]-x, point[1]-y))))
            for xx, yy in zip(np.linspace(x, point[0], count+1), np.linspace(y, point[1], count+1)):
                self.paint(xx, yy, erase)
        self.stroke = (*point, erase)
        self.draw()

    def release(self, event):
        if self.stroke is None:
            return
        erase = self.stroke[2]
        self.stroke = None
        if len(self.outline_points)>=3:
            try:
                mask = spatial.drawn(self.shape, self.outline_points, self.plane, "Polygon", self.all_slices.get())
                self.masks[self.target.get()][mask] = not erase
            except ValueError as exc:
                self.note.set(str(exc))
        self.outline_points = []
        self.line.set_data([], [])
        self.draw()

    def paint(self, x, y, erase):
        y, x = round(y), round(x)
        try:
            radius = max(1,min(150,self.brush.get()))
        except tk.TclError:
            radius = 4
        mode = self.mode.get()
        if mode == "Pen":
            radius = 0
        ys = slice(max(0,y-radius),min(self.shape[0],y+radius+1))
        xs = slice(max(0,x-radius),min(self.shape[1],x+radius+1))
        dy, dx = np.ogrid[ys, xs]
        dist = dy-y, dx-x
        region = (abs(dist[0])+abs(dist[1]) <= radius if mode=="Diamond" else
                  dist[0]**2+dist[1]**2 <= radius**2 if mode=="Round" else
                  np.ones((len(dy),dx.size),bool))
        self.masks[self.target.get()][ys, xs, self.plane][region] = not erase

    def key(self, event):
        if event.key == "f":
            self.fill(True)
        elif event.key == "escape":
            self.studio.close_tab(self.page)
        elif event.key in ("left","right"):
            self.change_slice(1 if event.key=="right" else -1)

    def use(self, mode):
        if self.tool is not None:
            if self.tool.closed:
                raise ValueError("Reopen the source tool before applying its mask.")
            if mode in ("Brain","Both"):
                self.tool.brain_mask=self.masks["Brain"].copy()
                if mode=="Brain":
                    self.tool.mask=self.tool.brain_mask
            if mode in ("Overlay","Both"):
                self.tool.mask=self.masks["Overlay"].copy()
            self.tool.use_mask.set(True)
            self.tool.apply()
            self.note.set(f"{mode} mask applied to {self.tool.kind}")
            self.studio.tabs.select(self.tool.page)
            return
        if self.session != self.studio.workspace_id or self.grid != self.studio.spatial_grid(self.studio.current):
            raise ValueError("Select the source recording's native grid in Studio before applying these masks.")
        if mode in ("Brain","Both"):
            self.studio.mask = self.masks["Brain"].copy()
        if mode in ("Overlay","Both"):
            self.studio.overlay_mask = self.masks["Overlay"].copy()
        self.studio.refresh()
        self.note.set(f"{mode} mask applied to the active recording grid")

    def save(self,mode="Both"):
        path = filedialog.asksaveasfilename(parent=self.page, initialdir=self.studio.dialog_dir("Visualization"),
                                          defaultextension=".mat", filetypes=[("MAT mask bundle","*.mat")])
        if path:
            brain, overlay = self.masks["Brain"], self.masks["Overlay"]
            aliases = brain if mode=="Brain" or mode=="Both" and not overlay.any() else overlay
            fields=dict(mask=aliases,loadedMask=aliases)
            if mode in ("Both","Brain"):
                fields.update(brainMask=brain,underlayMask=brain)
            if mode in ("Both","Overlay"):
                fields.update(overlayMask=overlay,signalMask=overlay)
            savemat(path,fields,do_compression=True)
            self.note.set("Saved " + Path(path).name)

    def load(self):
        path = filedialog.askopenfilename(parent=self.page, initialdir=self.studio.dialog_dir("Visualization"),
                                         filetypes=[("MAT mask bundle","*.mat")])
        if not path:
            return
        fields = io._mat_fields(Path(path))
        loaded = {}
        legacy=() if any(k in fields for k in ("overlayMask","signalMask")) else ("mask","loadedMask")
        for target, keys in (("Brain",("brainMask","underlayMask",*legacy)),
                             ("Overlay",("overlayMask","signalMask"))):
            key = next((key for key in keys if key in fields),None)
            if key:
                a = io._value(Path(path),fields[key])
                if a.ndim==2:
                    a = a[:,:,None]
                if a.shape!=self.shape:
                    raise ValueError("The mask bundle does not match the recording's native grid.")
                loaded[target] = np.isfinite(a)&(a!=0)
        if not loaded:
            raise ValueError("No compatible masks found in the bundle.")
        self.masks.update(loaded)
        self.draw()

    def load_underlay(self):
        arr,path = self.studio._spatial_file("Native underlay",scan=self.scan)
        if path:
            if arr.shape != self.shape:
                raise ValueError("The underlay does not match the recording's native grid.")
            self.underlays["External underlay"] = arr
            self.source_box.configure(values=list(self.underlays))
            self.source.set("External underlay")
            self.draw()
