"""Automatic SCM on the acquired clock, with editable anatomical search areas."""
from dataclasses import dataclass
import tkinter as tk
from tkinter import ttk
import numpy as np
from matplotlib.figure import Figure
from .dialogs import BG, TEXT, TEAL, settings_fields, scroll_settings
from .processing_dialogs import popup, footer
from .review import canvas_for
from .signal_tabs import relative, scroll_canvas, underlay_image
from .processing import windows

TARGET="#ffb143"
CONTROL="#46c8ed"


@dataclass(frozen=True)
class Match:
    role: str
    z: int
    y: int
    x: int
    side: int
    score: float
    start: float
    end: float
    region: int = 0


def box_sum(plane,width):
    integral=np.pad(plane.cumsum(0,dtype=np.float64).cumsum(1),((1,0),(1,0)))
    return integral[width:,width:]-integral[:-width,width:]-integral[width:,:-width]+integral[:-width,:-width]


def search(scan,baseline,areas,slices,interval,duration,width,limits,shared=False,report=None,baseline_window=None,
           labels=None,regions=(),coverage=.75):
    """Find the largest mean PSC in each role, atlas region and eligible slice."""
    if not 1<=width<=min(scan.image.shape[:2]):
        raise ValueError("ROI width must fit inside the image.")
    if not np.isfinite([*interval,duration]).all() or interval[1]<=interval[0] or duration<0:
        raise ValueError("Enter an increasing search interval and a nonnegative plateau duration.")
    if duration>interval[1]-interval[0]+1e-8:
        raise ValueError("The plateau must fit inside the search interval.")
    if not areas:
        raise ValueError("Enable Target or Control.")
    if not .75<=coverage<=1:
        raise ValueError("Minimum atlas coverage must be between 75 and 100 percent.")
    baseline_frames=windows(scan,*baseline_window) if baseline_window is not None else None
    best={}
    common={}
    for step,z in enumerate(slices):
        if report:
            report(step/len(slices),f"Searching slice {z+1} ({step+1}/{len(slices)})")
        clock=scan.clock(z)
        if interval[1]<clock[0] or interval[0]>clock[-1] or len(clock)<2:
            continue
        if duration:
            tolerance=max(1e-9,scan.tr*1e-6)
            first=np.searchsorted(clock,interval[0]-tolerance)
            stop=np.searchsorted(clock,interval[1]+tolerance,side="right")
            selected=clock[first:stop]
            n=len(selected)
            if np.isclose(duration,interval[1]-interval[0],rtol=0,atol=tolerance):
                candidates=((0,n),) if n>=2 else ()
            else:
                right=np.searchsorted(selected,selected+duration-tolerance)
                candidates=((i,int(j)+1) for i,j in enumerate(right) if i<j<n)
        else:
            edges=(clock[1:]+clock[:-1])/2
            first,last=np.searchsorted(edges,interval,side="right")
            stop=last+1
            candidates=((0,stop-first),)
        segment=scan.image[:,:,z,first:stop]
        area=width*width
        fixed={}
        for role,mask in areas.items():
            support=(mask if mask.ndim==2 else mask[:,:,z]).copy()
            if baseline_frames is not None:
                support&=np.isfinite(scan.image[:,:,z,baseline_frames[z]]).all(axis=-1)
            eligible=box_sum(support, width)==area
            for region in regions or (0,):
                fixed[role,region]=eligible if region==0 else eligible&(
                    box_sum(labels[:,:,z]==region,width)>=np.ceil(area*coverage-1e-9))
        if not any(mask.any() for mask in fixed.values()):
            continue
        total=np.zeros(segment.shape[:2],np.float64)
        count=np.zeros(segment.shape[:2],np.int32)
        old_a=old_b=0
        def accumulate(frames,sign):
            for frame in np.moveaxis(frames,-1,0):
                good=np.isfinite(frame)
                total[:] += np.where(good,frame,0)*sign
                count[:] += good*sign
        for a,b in candidates:
            # Add and remove each frame once while the plateau slides.
            accumulate(segment[...,old_b:b],1)
            accumulate(segment[...,old_a:a],-1)
            old_a,old_b=a,b
            signal=relative(total/(b-a),baseline[:,:,z],scan.units)
            valid=np.isfinite(signal)&(count==b-a)
            score=box_sum(np.where(valid,signal,0),width)/area
            valid_box=box_sum(valid,width)==area
            for (role,region),available in fixed.items():
                values=np.where(available&valid_box,score,-np.inf)
                # MATLAB finds the first maximum in column-major order.
                x,y=np.unravel_index(values.T.argmax(),values.T.shape)
                value=values[y,x]
                if not np.isfinite(value):
                    continue
                start,end=clock[first+a],clock[first+b-1]
                match=Match(role,z,int(y),int(x),width,float(value),float(start),float(end),region)
                key=role,region,z
                if shared:
                    entry=common.setdefault(first+a,{})
                    entry[key]=match
                elif key not in best or value>best[key].score:
                    best[key]=match
    if shared and common:
        # Prefer windows with the most valid slice/role combinations, then mean PSC.
        best=max(common.values(),key=lambda d:(len(d),np.mean([m.score for m in d.values()])))
    matches=[]
    for role,limit in limits.items():
        subset=[m for m in best.values() if m.role==role]
        for region in dict.fromkeys(m.region for m in subset):
            ranked=sorted((m for m in subset if m.region==region),key=lambda m:-m.score)
            matches.extend(ranked[:limit or len(ranked)])
    return matches


def open_search(tool):
    studio=tool.studio
    scan=tool.scan
    ny,nx,nz=scan.image.shape[:3]
    win=popup(studio.root,"Automatic SCM | time and anatomical search regions",1240,880)
    win.protocol("WM_DELETE_WINDOW",win.destroy)
    ttk.Label(win,text="Automatic SCM",font=("Arial",19,"bold"),foreground=TEAL).pack(anchor="w",padx=17,pady=(12,3))
    history=tool.applied
    baseline=tool.base
    use_tissue=tool.use_mask.get() and tool.mask is not None
    tissue=tool.mask.copy() if use_tissue else None
    ttk.Label(win,text=f"{tool.label}    ·    Baseline {history[0]/60:.3g}–{history[1]/60:.3g} min"
              f"    ·    TR {scan.tr:g} s").pack(anchor="w",padx=18)
    figures=tool.under
    section=tk.IntVar(win,value=tool.z.get())
    target=tk.BooleanVar(win,value=True)
    control=tk.BooleanVar(win,value=True)
    split=tk.BooleanVar(win,value=nx>1)
    reverse=tk.BooleanVar(win)
    brush=tk.BooleanVar(win,value=True)
    action=tk.StringVar(win,value="Brush")
    info=tk.StringVar(win)
    painted=np.ones((ny,nx),bool)
    yy,xx=np.ogrid[:ny,:nx]
    body=ttk.Frame(win,padding=10)
    running=False
    def close_for(callback):
        win.destroy()
        studio.guarded(callback)()
    def start():
        nonlocal running
        if running:
            return
        try:
            v=values()
            w,lo,hi,duration,x1,x2,y1,y2,mid,z1,z2,top_a,top_b,radius,sync,atlas,percent=v
            if not (1<=w<=min(ny,nx) and 1<=x1<=x2<=nx and 1<=y1<=y2<=ny and 1<=z1<=z2<=nz):
                raise ValueError("Check the ROI size, rectangle, and slice range.")
            if min(top_a,top_b)<0 or not .75<=percent/100<=1:
                raise ValueError("Top counts must be nonnegative and atlas coverage must be 75–100%.")
            if split.get() and not 1<=mid<nx:
                raise ValueError("The midline must divide the image into two sides.")
            area=role_masks(v)
            if tissue is not None:
                area={key:mask[:,:,None]&tissue for key,mask in area.items()}
            labels=tool.labels
            regions=() if atlas=="No atlas restriction" else (atlas_regions[atlas],)
        except (ValueError,tk.TclError) as exc:
            info.set(str(exc))
            return
        running=True
        def done(matches):
            nonlocal running
            running=False
            if win.winfo_exists():
                if matches:
                    show_results(tool,matches,owner=win)
                else:
                    info.set("No complete ROI fits the selected times, slices, or search regions.")
        def failed(exc):
            nonlocal running
            running=False
            if win.winfo_exists():
                info.set(str(exc))
        baseline_window=None if tool.external else history[:2]
        studio.background("Automatic SCM search",lambda progress:search(
            scan,baseline,area,range(z1-1,z2),(lo*60,hi*60),duration*60,w,
            {"Target":top_a,"Control":top_b},sync=="Shared best start",progress,
            baseline_window,labels,regions,percent/100),done,failed,
            reportable=True,progress_title="Automatic SCM search")

    buttons=[("Load fixed protocol…",lambda:close_for(tool.run_fixed_protocol)),
             ("Use Studio ROIs",lambda:close_for(tool.import_fixed_regions))]
    if tool.labels is not None:
        buttons.append(("Rank atlas…",lambda:close_for(tool.automatic_rank)))
    footer(win,"GO / Start analysis",studio.guarded(start),buttons)
    ttk.Label(win,textvariable=info,foreground=TEAL,padding=(14,4)).pack(side="bottom",fill="x")
    body.pack(fill="both",expand=True)
    left=ttk.LabelFrame(body,text="Time and anatomical search settings",padding=7)
    left.configure(width=470,height=630)
    left.pack_propagate(False)
    left.pack(side="left",fill="y",padx=(0,8))
    right=ttk.LabelFrame(body,text="Search mask · shared XY across slices",padding=7)
    right.pack(side="left",fill="both",expand=True)
    rows=scroll_settings(left)
    atlas_regions={"No atlas restriction":0}
    if tool.labels is not None:
        for i in np.unique(tool.labels):
            if i>0:
                atlas_regions[f"{i} · {tool.region_names.get(int(i),'Region')}"]=int(i)
    search_window="Search start / end (min)"
    bounds_label="X start / end, Y start / end"
    slice_label="Slice range"
    fields=[("Square ROI width (pixels)",min(6,nx,ny)),(search_window,f"{history[2]/60:.6g} {history[3]/60:.6g}"),
            ("Plateau duration (min, 0 = full interval)",0.),(bounds_label,f"1 {nx} 1 {ny}"),("Midline X",max(1,nx//2)),
            (slice_label,f"1 {nz}"),("Top target (0 = all)",0),("Top control (0 = all)",0),
            ("Brush radius (pixels)",8),("Window selection","Best per ROI / slice",("Best per ROI / slice","Shared best start")),
            ("Atlas region","No atlas restriction",tuple(atlas_regions)),("Minimum atlas coverage (%)",75.)]
    variables={}
    read=settings_fields(rows,fields,variables=variables,compact=True)
    def numbers(value,kind,amount):
        nums=[kind(word) for word in value.replace(","," ").split()]
        if len(nums)!=amount:
            raise ValueError(f"Enter {amount} values separated by spaces.")
        return nums
    def values():
        width,win_text,duration,bounds,mid,depth,*extra=read()
        lo,hi=numbers(win_text,float,2)
        return [width,lo,hi,duration,*numbers(bounds,int,4),mid,*numbers(depth,int,2),*extra]
    controls=ttk.Frame(right)
    controls.pack(fill="x")
    for title,var in (("Search Target",target),("Search Control",control),("Split left / right",split),
                      ("Right = Target",reverse),("Brush enabled",brush)):
        ttk.Checkbutton(controls,text=title,variable=var,command=lambda:draw()).pack(side="left",padx=4)
    commands=ttk.Frame(right)
    commands.pack(fill="x",pady=4)
    def fill(value):
        painted[:]=value
        action.set("Brush")
        draw()
    def reset_rect():
        variables[bounds_label].set(f"1 {nx} 1 {ny}")
    shortcuts=(("Clear mask",lambda:fill(False)),("Fill mask",lambda:fill(True)),
               ("Draw rectangle",lambda:action.set("Rectangle")),("Reset rectangle",reset_rect),("Draw midline",lambda:action.set("Midline")))
    for i,(title,callback) in enumerate(shortcuts):
        commands.columnconfigure(i%3,weight=1)
        ttk.Button(commands,text=title,style="Control.TButton",command=callback).grid(row=i//3,column=i%3,sticky="ew",padx=3,pady=2)
    ttk.Label(right,textvariable=action,foreground=TEAL).pack(anchor="w")
    nav=ttk.Frame(right)
    nav.pack(side="bottom",fill="x",pady=5)
    ttk.Label(nav,text="Preview slice").pack(side="left")
    slider=ttk.Scale(nav,from_=1,to=max(2,nz),orient="horizontal",variable=section,
                     command=lambda pos:move(round(float(pos))))
    slider.pack(side="left",expand=True,fill="x",padx=8)
    if nz==1:
        slider.state(["disabled"])
    fig=Figure(facecolor=BG)
    fig.subplots_adjust(left=.06,right=.97,bottom=.07,top=.93)
    ax=fig.add_subplot()
    image=ax.imshow(np.zeros((ny,nx)),cmap="gray",vmin=0,vmax=1,interpolation="nearest")
    tint=ax.imshow(np.zeros((ny,nx,4)),interpolation="nearest")
    spacing=scan.spacing_um()
    if spacing is not None:
        ax.set_aspect(spacing[0]/spacing[1])
    from matplotlib.ticker import FuncFormatter
    ax.xaxis.set_major_formatter(FuncFormatter(lambda x,_:f"{x+1:g}"))
    ax.yaxis.set_major_formatter(FuncFormatter(lambda y,_:f"{y+1:g}"))
    ax.tick_params(colors=TEXT)
    canvas=canvas_for(fig,right)
    rendered_z=-1
    def role_masks(v):
        _,_,_,_,x1,x2,y1,y2,mid,*_=v
        support=painted&(xx>=x1-1)&(xx<x2)&(yy>=y1-1)&(yy<y2)
        left=xx<mid
        target_side=(~left if reverse.get() else left) if split.get() else True
        control_side=(left if reverse.get() else ~left) if split.get() else True
        return {key:support&side for key,enabled,side in (
            ("Target",target.get(),target_side),("Control",control.get(),control_side)) if enabled}
    def draw(*_):
        nonlocal rendered_z
        z=section.get()-1
        if z!=rendered_z:
            image.set_data(tool.adjust_underlay(underlay_image(figures[:,:,z],tool.standard)))
            rendered_z=z
        rgba=np.zeros((ny,nx,4))
        try:
            params=values()
            masks=role_masks(params)
            for role,color in (("Target",(1,.66,.23,.36)),("Control",(.22,.74,.92,.37))):
                if role in masks:
                    eligible=masks[role] if tissue is None else masks[role]&tissue[:,:,z]
                    atlas=params[-2]
                    if atlas!="No atlas restriction":
                        eligible=eligible&(tool.labels[:,:,z]==atlas_regions[atlas])
                    rgba[eligible]=color
            info.set(f"{np.count_nonzero(rgba[...,3]):,} eligible pixels    ·    Left adds / right erases in Brush mode")
        except (ValueError,tk.TclError):
            pass
        tint.set_data(rgba)
        ax.set_title(f"Slice {z+1} / {nz}     Target / amber     Control / cyan",color=TEXT)
        canvas.draw_idle()
    def move(z):
        section.set(int(np.clip(z,1,nz)))
        draw()
    scroll_canvas(canvas,lambda step:move(section.get()+step))
    stroke=None
    def point(e):
        return (round(e.xdata)+1,round(e.ydata)+1) if e.inaxes==ax and e.xdata is not None else None
    def dab(x,y,add):
        try:
            radius=max(1,values()[13])
        except (ValueError,tk.TclError):
            return
        painted[(xx-(x-1))**2+(yy-(y-1))**2<=radius**2]=add
    def press(e):
        nonlocal stroke
        xy=point(e)
        if xy is None:
            return
        x,y=xy
        if action.get()=="Midline" and nx>1:
            variables["Midline X"].set(int(np.clip(x,1,nx-1)))
            split.set(True);action.set("Brush");draw()
        elif action.get()=="Rectangle" and e.button==1:
            stroke=("Rectangle",x,y,True)
        elif brush.get() and e.button in (1,3):
            stroke=("Brush",x,y,e.button==1)
            dab(x,y,e.button==1);draw()
    def motion(e):
        nonlocal stroke
        xy=point(e)
        if xy is None or stroke is None or stroke[0]!="Brush":
            return
        _,x0,y0,add=stroke
        x,y=xy
        count=max(abs(x-x0),abs(y-y0))
        if count:
            for a,b in zip(np.linspace(x0,x,count+1),np.linspace(y0,y,count+1)):
                dab(round(a),round(b),add)
            stroke=("Brush",x,y,add)
            draw()
    def release(e):
        nonlocal stroke
        xy=point(e)
        if xy is not None and stroke and stroke[0]=="Rectangle":
            x,y=xy
            _,x0,y0,_=stroke
            variables[bounds_label].set(" ".join(map(str,(*sorted((x,x0)),*sorted((y,y0))))))
            action.set("Brush")
            draw()
        stroke=None
    for event,callback in (("button_press_event",press),("motion_notify_event",motion),("button_release_event",release)):
        canvas.mpl_connect(event,callback)
    for var in variables.values():
        var.trace_add("write",draw)
    draw()
    return win


def show_results(tool,matches,owner):
    win=popup(owner,"Automatic SCM results",780,470)
    columns=("role","region","slice","xy","psc","start","end")
    table=ttk.Treeview(win,columns=columns,show="headings",selectmode="extended")
    table.tag_configure("Target",foreground=TARGET)
    table.tag_configure("Control",foreground=CONTROL)
    for name,title,width in zip(columns,("Role","Atlas ID","Slice","X, Y","Mean PSC (%)","Start (min)","End (min)"),
                                (90,70,65,90,110,110,110)):
        table.heading(name,text=title)
        table.column(name,width=width,anchor="center")
    for i,m in enumerate(matches):
        table.insert("", "end",iid=str(i),values=(m.role,m.region or "",m.z+1,f"{m.x+1}, {m.y+1}",
                     f"{m.score:.3f}",f"{m.start/60:.3f}",f"{m.end/60:.3f}"),tags=(m.role,))
    def keep():
        if tool.closed:
            win.destroy()
            return
        chosen=[matches[int(i)] for i in table.selection()]
        for m in chosen:
            plane=np.zeros(tool.scan.image.shape[:2],bool)
            plane[m.y:m.y+m.side,m.x:m.x+m.side]=True
            label=f"{m.role} · {m.x+1},{m.y+1} · {m.start/60:.3g}–{m.end/60:.3g} min"
            if m.region:
                label+=f" · atlas {m.region}"
            tool.marked[m.z,label]=plane
        if chosen:
            tool.z.set(chosen[0].z+1)
            tool.last_key=None
            tool.render()
            tool.note.set(f"Added {len(chosen)} Automatic SCM ROIs")
        win.destroy()
    footer(win,"Keep selected ROIs",keep)
    bar=ttk.Scrollbar(win,orient="vertical",command=table.yview)
    bar.pack(side="right",fill="y")
    table.configure(yscrollcommand=bar.set)
    table.pack(fill="both",expand=True,padx=10,pady=12)
    table.selection_set(table.get_children())
