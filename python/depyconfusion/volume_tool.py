"""Native 3D anatomy and PSC view, opened on the Video tab's recording."""
from tkinter import ttk, filedialog
import tkinter as tk
import numpy as np
from matplotlib.figure import Figure
from mpl_toolkits.mplot3d.art3d import Poly3DCollection
from skimage.measure import marching_cubes
from .dialogs import BG, TEXT, MUTED, TEAL
from .review import canvas_for
from .signal_tabs import underlay_image, overlay, scroll_canvas


def open_volume(tool):
    studio=tool.studio
    scan=tool.scan
    shape=scan.image.shape[:3]
    image=tool.under
    under=np.stack([tool.adjust_underlay(underlay_image(image[:,:,z],tool.standard))
                    for z in range(shape[2])],axis=2)
    brain=tool.brain_mask
    if brain is None or not brain.any():
        brain=tool.labels>0 if tool.labels is not None else (image>np.nanpercentile(image,68))
    if not brain.any():
        brain=np.isfinite(image)
    spacing=np.linalg.norm(scan.affine[:3,:3],axis=0)[[1,0,2]]
    spacing=np.where(spacing>0,spacing,1)
    padded=np.pad(brain,1).astype("f")
    try:
        verts,faces,_,_=marching_cubes(padded,.5,step_size=1 if min(shape)<10 else 2)
    except (ValueError,RuntimeError):
        verts,faces,_,_=marching_cubes(padded,.5)
    vertices=(verts-1)*spacing
    sign,limit,threshold,ramp,opacity=tool.display_settings()
    low=tool.display_min if tool.display_min is not None else -limit if sign=="Positive + negative" else 0
    if low>=limit:
        raise ValueError("Check the Video display minimum and maximum.")
    table=tool.signal_cmap(sign)
    page=studio.result_page("3D Model · "+tool.label[:24])
    motion=ttk.Frame(page,padding=(11,6))
    motion.pack(side="bottom",fill="x")
    panel=ttk.Frame(page)
    panel.pack(fill="both",expand=True)
    fig=Figure(figsize=(10,6),facecolor=BG,layout="constrained")
    grid=fig.add_gridspec(2,3,width_ratios=(1,1,1.35))
    axes=[fig.add_subplot(grid[0,0]),fig.add_subplot(grid[0,1]),fig.add_subplot(grid[1,:2])]
    model=fig.add_subplot(grid[:,2],projection="3d",facecolor=BG)
    surface=Poly3DCollection(vertices[faces][:,:,[1,2,0]],facecolor="#8ba7bd",linewidth=0,alpha=.19)
    model.add_collection3d(surface)
    pts=model.scatter([],[],[],s=6,depthshade=False)
    ydim,xdim,zdim=(np.array(shape)-1)*spacing
    model.set(xlim=(0,xdim),ylim=(0,zdim),zlim=(ydim,0),xlabel="Lateral",ylabel="Slice",zlabel="Depth",
              title="Native anatomy and PSC")
    model.set_box_aspect((max(1,xdim),max(1,zdim),max(1,ydim)))
    model.title.set_color(TEXT)
    model.tick_params(colors=MUTED,labelsize=7)
    for axis in (model.xaxis,model.yaxis,model.zaxis):
        axis.label.set_color(TEXT)
        axis.pane.set_facecolor("#142432")
    slice_var=tk.IntVar(page,value=tool.z.get()-1)
    frame_var=tk.IntVar(page,value=tool.frame.get()-1)
    cross=[shape[0]//2,shape[1]//2]
    canvas=canvas_for(fig,panel)
    ims=[]
    for ax,dims in zip(axes,((shape[0],shape[1]),(shape[0],shape[2]),(shape[1],shape[2]))):
        ims.append(ax.imshow(np.zeros((*dims,3)),interpolation="nearest",aspect="equal"))
        ax.set_axis_off()
    maps={}
    def render(*_):
        k=frame_var.get()
        z=slice_var.get()
        if k not in maps:
            raw=np.stack([tool.values_at(n,k) for n in range(shape[2])],axis=2)
            signal,alpha=overlay(raw,sign,threshold,ramp,opacity)
            color=table(np.clip((signal-low)/(limit-low),0,1))[...,:3]
            rgb=under[...,None]*(1-alpha[...,None])+color*alpha[...,None]
            landmarks=np.argwhere(alpha>.1)
            if len(landmarks)>3000:
                landmarks=landmarks[::int(np.ceil(len(landmarks)/3000))]
            selection=tuple(landmarks.T)
            maps.clear()
            maps[k]=(rgb,landmarks*spacing,color[selection])
        rgb,xyz,colors=maps[k]
        row,col=cross
        for ax,im,data,title in zip(axes,ims,(rgb[:,:,z],rgb[:,col,:],rgb[row,:,:]),
                                  (f"Coronal · slice {z+1}",f"Sagittal · column {col+1}",f"Horizontal · row {row+1}")):
            im.set_data(data)
            ax.set_title(title,color=TEXT)
        pts._offsets3d=(xyz[:,1],xyz[:,2],xyz[:,0])
        pts.set_facecolors(colors)
        caption.set(f"Frame {k+1} / {shape_t}   ·   {scan.clock(z)[k]:.2f} s   ·   Slice {z+1} / {shape[2]}")
        canvas.draw_idle()
    def click(event):
        if event.xdata is None:
            return
        if event.inaxes==axes[0]:
            cross[:]=[int(np.clip(round(event.ydata),0,shape[0]-1)),int(np.clip(round(event.xdata),0,shape[1]-1))]
        elif event.inaxes in axes[1:]:
            slice_var.set(int(np.clip(round(event.xdata),0,shape[2]-1)))
        else:
            return
        render()
    def move(step):
        slice_var.set(int(np.clip(slice_var.get()+step,0,shape[2]-1)))
        render()
    def save():
        path=filedialog.asksaveasfilename(parent=page,initialdir=studio.dialog_dir("Visualization"),
                                          defaultextension=".png",filetypes=[("PNG image","*.png")])
        if path:
            fig.savefig(path,dpi=220,facecolor=BG)
    shape_t=scan.image.shape[-1]
    caption=tk.StringVar(page)
    ttk.Label(motion,textvariable=caption,foreground=TEAL).pack(side="left",padx=8)
    for name,var,length in (("Slice",slice_var,shape[2]),("Frame",frame_var,shape_t)):
        ttk.Label(motion,text=name).pack(side="left",padx=(8,2))
        tk.Scale(motion,from_=0,to=length-1,variable=var,showvalue=False,command=render,orient="horizontal",
                 bg=BG,troughcolor="#315768",fg=TEXT,highlightthickness=0).pack(side="left",fill="x",expand=True)
    ttk.Button(motion,text="Save image…",command=studio.guarded(save)).pack(side="left",padx=5)
    ttk.Button(motion,text="Close",style="Danger.TButton",command=lambda:studio.close_tab(page)).pack(side="left")
    canvas.mpl_connect("button_press_event",click)
    scroll_canvas(canvas,move)
    render()
    return page
