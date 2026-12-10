"""Interactive review of a fitted component basis and candidate drift correction."""
import tkinter as tk
from tkinter import ttk
import numpy as np
from matplotlib.figure import Figure
from matplotlib.backends.backend_tkagg import FigureCanvasTkAgg
from .dialogs import BG, TEXT, MUTED, TEAL
from .signal_tabs import release_canvas


def canvas_for(figure, parent):
    canvas=FigureCanvasTkAgg(figure,master=parent)
    widget=canvas.get_tk_widget()
    widget.pack(fill="both",expand=True)
    widget.bind("<Destroy>",lambda _:release_canvas(canvas),add="+")
    return canvas


def component_review(studio, scan, method, count, scope, z, center, result):
    from .analysis import apply_components
    page=studio.result_page(f"{method} components")
    main=ttk.Frame(page,padding=6)
    main.pack(side="left",expand=True,fill="both")
    rail=ttk.Frame(page,padding=13,width=330)
    rail.pack(side="right",fill="y")
    title=tk.StringVar()
    ttk.Label(main,textvariable=title,font=("Arial",14,"bold"),foreground=TEAL).pack(anchor="w")
    preview=Figure(figsize=(3.1,2.4),facecolor=BG,layout="constrained")
    map_ax,trace_ax=preview.subplots(2,1)
    fig=Figure(figsize=(7,5),facecolor=BG)
    fig.subplots_adjust(left=.055,right=.99,top=.95,bottom=.07,wspace=.31,hspace=.61)
    ncols=min(5,max(1,count))
    axes=fig.subplots(5,ncols,squeeze=False).ravel()
    canvas=canvas_for(fig,main)
    prefix={"PCA":"PC","ICA":"IC","SVD":"SV"}[method]
    scope_label=f"Slice {z+1} only" if scope=="Selected slice" else scope
    ttk.Label(rail,text="Selection and slice scope",font=("Arial",15,"bold"),foreground=TEAL).pack(anchor="w")
    ttk.Label(rail,text=scope_label).pack(anchor="w",pady=4)
    selector=tk.IntVar(value=z+1)
    if scope!="Selected slice" and scan.image.shape[2]>1:
        ttk.Label(rail,text="Preview slice").pack(anchor="w")
        ttk.Spinbox(rail,from_=1,to=scan.image.shape[2],textvariable=selector,width=6,
                    command=lambda:render()).pack(anchor="w",pady=4)
    def change_scope():
        if studio.future is not None:
            return
        scopes=("Each slice","Selected slice") if scan.slice_time is not None else ("All slices","Selected slice","Each slice")
        settings=studio.ask(f"{method} component input",[
            ("Scope",scope,scopes),("Selected slice",selector.get()),
            ("Number of components",count),("Center each voxel","Yes" if center else "No",("Yes","No"))])
        if settings:
            new_scope,sl,n,level=settings
            if not 1<=sl<=scan.image.shape[2] or n<1:
                raise ValueError("Choose a valid slice and a positive component count.")
            studio.compute_components(scan,method,n,new_scope,sl-1,level=="Yes",page)
    ttk.Button(rail,text="Change input scope…",style="Control.TButton",
               command=studio.guarded(change_scope)).pack(fill="x",pady=4)
    status=tk.StringVar(value="Selected: none")
    ttk.Label(rail,textvariable=status,foreground="#f2bc86",wraplength=280).pack(fill="x",pady=6)
    nav=ttk.Frame(rail)
    nav.pack(fill="x",pady=5)
    pc=canvas_for(preview,ttk.Frame(rail))
    pc.get_tk_widget().master.pack(fill="both",expand=True)
    selected=set()
    grid_page=0
    preview_index=0
    per=len(axes)
    def set_page(step):
        nonlocal grid_page,preview_index
        grid_page=int(np.clip(grid_page+step,0,(count-1)//per))
        preview_index=grid_page*per
        render()
    prev=ttk.Button(nav,text="‹ Previous",command=lambda:set_page(-1))
    prev.pack(side="left")
    next_button=ttk.Button(nav,text="Next ›",command=lambda:set_page(1))
    next_button.pack(side="left",padx=4)
    ttk.Button(rail,text="Clear selection",command=lambda:(selected.clear(),render())).pack(fill="x",pady=3)
    def apply():
        if not selected:
            return
        if studio.current is not scan:
            raise ValueError("Select the source dataset in Studio before applying component removal.")
        indices=sorted(selected)
        studio.close_tab(page)
        studio.tabs.select(studio.dashboard)
        studio.processed(method+" component removal",lambda:apply_components(scan,method,result,indices,scope,center),
                         qc_operation=method)
    apply_btn=ttk.Button(rail,text="Apply & Close",style="Accent.TButton",command=studio.guarded(apply))
    apply_btn.pack(fill="x",pady=4)
    ttk.Button(rail,text="Cancel",style="Danger.TButton",command=lambda:studio.close_tab(page)).pack(fill="x",pady=4)
    def render():
        try:
            plane=int(np.clip(selector.get()-1,0,scan.image.shape[2]-1))
        except tk.TclError:
            return
        ix=plane if scope=="Each slice" else 0
        sl,weights,traces,energy=result[ix]
        clock=scan.clock(plane)/60
        stride=max(1,len(clock)//2000)
        first=grid_page*per
        title.set(f"{method} components {first+1}–{min(first+per,count)} of {count}   ·   Click a trace to select it")
        for i,ax in enumerate(axes,first):
            ax.clear()
            ax.set_visible(i<count)
            if i>=count:
                continue
            red=i+1 in selected
            ax.set_facecolor("#231b28" if red else "#0e1e29")
            ax.plot(clock[::stride],traces[i,::stride],color="#ef7469" if red else "#57cec1",lw=.8)
            ax.set_title(f"{prefix}{i+1}  ·  {energy[i]:.2f}%",color="#ff9488" if red else TEXT,fontsize=9)
            ax.tick_params(colors=MUTED,labelsize=7)
            ax.set_yticks([])
            for spine in ax.spines.values():
                spine.set_color("#f77970" if red else "#385265")
        component=preview_index
        for ax in (map_ax,trace_ax):
            ax.clear()
            ax.set_facecolor(BG)
            ax.tick_params(colors=MUTED,labelsize=8)
        m=weights[:,:,plane if sl.start is None else 0,component]
        magnitude=max(1e-12,float(np.nanmax(abs(m),initial=0)))
        map_ax.imshow(m,cmap="RdBu_r",vmin=-magnitude,vmax=magnitude)
        map_ax.set_axis_off()
        map_ax.set_title(f"{prefix}{component+1} spatial weight",color=TEXT)
        trace_ax.plot(clock[::stride],traces[component,::stride],color=TEAL)
        trace_ax.set_xlabel("Acquisition time (min)",color=MUTED)
        status.set("Selected: "+(", ".join(f"{prefix}{i}" for i in sorted(selected)) if selected else "none"))
        apply_btn.configure(state="normal" if selected else "disabled")
        prev.configure(state="normal" if first else "disabled")
        next_button.configure(state="normal" if first+per<count else "disabled")
        canvas.draw_idle()
        pc.draw_idle()
    def click(event):
        nonlocal preview_index
        if event.inaxes not in axes:
            return
        index=list(axes).index(event.inaxes)+grid_page*per
        if index>=count:
            return
        preview_index=index
        if index+1 in selected:
            selected.remove(index+1)
        elif event.button==1:
            selected.add(index+1)
        render()
    canvas.mpl_connect("button_press_event",click)
    canvas.mpl_connect("scroll_event",lambda event:set_page(-1 if event.step>0 else 1))
    selector.trace_add("write",lambda *_:render())
    render()


def drift_review(studio, source, corrected, label, z, before, after):
    fig=Figure(figsize=(9,5),layout="constrained")
    axes=fig.subplots(2,1,sharex=True)
    t=source.clock(z)
    axes[0].plot(t,before,label="Original",color="#526a8e",alpha=.85)
    axes[0].plot(t,after,label="Corrected",color="#007e72")
    axes[0].legend()
    axes[0].set_ylabel(f"Mean signal ({source.units})")
    axes[1].plot(t,before-after,color="#bd5649")
    axes[1].set(xlabel="Acquisition time (s)",ylabel=f"Removed change ({source.units})")
    for ax in axes:
        ax.grid(alpha=.22)
    fig.suptitle(f"{label} · slice {z+1}")
    page=studio.figure_window("Drift compensation review",fig)
    def apply():
        if studio.current is not source:
            raise ValueError("Select the source dataset in Studio before applying this correction.")
        studio.close_tab(page)
        studio.tabs.select(studio.dashboard)
        studio.processed(label,lambda:corrected,qc_operation="DriftCompensation")
    ttk.Button(page,text="Apply correction",style="Accent.TButton",command=studio.guarded(apply)).pack(side="bottom",pady=5)
