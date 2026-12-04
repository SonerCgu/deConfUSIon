"""Studio home, workflow cards, recording summary and import review."""
from pathlib import Path
import tkinter as tk
from tkinter import ttk,filedialog,messagebox,font as tkfont
from .layout import center_dialog
import math
import numpy as np
from PIL import Image,ImageTk
from .dialogs import BG,TEXT,MUTED,TEAL
from .resources import resource

CARD="#0b1c28"
BORDER="#24444f"
INSET="#091720"
SECTIONS=(
    ("Dataset","dataset","#00c7c7",(("Load fUSI Data","open_recording"),)),
    ("QC & Data Overview","qc","#8557f0",(("Full QC","qc"),("Specific QC","specific_qc"))),
    ("Recommended Processing","recommended","#33b87a",(("Motion correction","motion"),("Imregdemons","demons"),("Chop data","chop"),("Motor","motor_continuous"))),
    ("Advanced Processing","advanced","#2e8cf2",(("Temporal Interpolation","temporal_setup"),("Filtering","filter_data"),("PCA / ICA","decompose"),("Drift compensation","advanced_drift"))),
    ("Visualization","visualization","#0da394",(("Time-Course Viewer","show_viewer"),("SCM GUI","scm"),("Video GUI","show_video"),("Mask Editor","mask_editor"))),
    ("Coregistration","coreg","#29c775",(("Registration to Atlas","atlas_registration"),("Segmentation","atlas_roi"))),
    ("Advanced Analysis","analysis","#f29e29",(("Functional connectivity","matrix"),("Group analysis","group_workspace"))),
    ("SVD / Clutter Filtering","svd","#d14757",(("SVD / Clutter Filtering","svd_review"),)),
    ("Velocity Analysis","velocity","#f2c733",(("Velocity maps",None),("Flow / velocity QC",None))),
    ("Community Analysis","community","#c76bb2",(("Standardized analysis","presets"),("Placeholder Community B",None))),
)

def label(parent,text,color=TEXT,size=10,bold=False,bg=CARD,**opts):
    return tk.Label(parent,text=text,fg=color,bg=bg,anchor="w",justify="left",
                    font=("Segoe UI Semibold" if bold else "Segoe UI",size),**opts)


def button(parent,text,command,accent=None):
    return tk.Button(parent,text=text,command=command,bg=accent or "#214150",fg=BG if accent else TEXT,
                     activebackground="#bee8e5" if accent else "#305766",activeforeground=BG if accent else TEXT,
                     disabledforeground="#75909a",font=("Segoe UI Semibold",9),borderwidth=0,
                     highlightthickness=0,padx=10,pady=4,cursor="hand2",takefocus=True)


class RoundedButton(tk.Canvas):
    def __init__(self,parent,text,command,fill,font,*,foreground=TEXT,hover=None,bg=CARD,width=1,height=1,
                 edge=None,top_line=None):
        super().__init__(parent,bg=bg,width=width,height=height,bd=0,highlightthickness=0,takefocus=bool(command))
        self.title,self.command,self.fill,self.font=text,command,fill,font
        self.foreground=foreground
        self.active_fill=hover or fill
        self.edge=edge
        self.top_line=top_line
        self.hot=False
        self.bind("<Configure>",self.paint)
        self.bind("<Enter>",lambda _:self.highlight(True))
        self.bind("<Leave>",lambda _:self.highlight(False))
        self.bind("<FocusIn>",self.paint)
        self.bind("<FocusOut>",self.paint)
        self.bind("<ButtonRelease-1>",self.invoke)
        self.bind("<Return>",self.invoke)
        self.bind("<space>",self.invoke)
        self.bind("<Destroy>",lambda _:setattr(self,"command",None))
        self.configure(cursor="hand2" if command else "")
    def highlight(self,hot):
        self.hot=hot
        self.paint()
    def invoke(self,event=None):
        if self.command and self.cget("state")!="disabled":
            return self.command()
    def paint(self,event=None):
        w,h=self.winfo_width()-2,self.winfo_height()-2
        if w<4 or h<4:
            return
        r=min(12,w//3,h//3)
        self.delete("face")
        disabled=self.cget("state")=="disabled"
        fill=self.active_fill if self.hot and not disabled else self.fill
        outline="#d8eff7" if self.focus_get()==self and not disabled else self.edge or fill
        points=(r,1,w-r,1,w,1,w,r,w,h-r,w,h,w-r,h,r,h,1,h,1,h-r,1,r,1,1)
        self.create_polygon(points,smooth=True,splinesteps=12,fill=fill,outline=outline,width=1,tags="face")
        if self.top_line and not disabled:
            inset=max(9,r+1)
            self.create_line(inset,6,w-inset,6,fill=self.top_line,width=1,capstyle="round",tags="face")
        self.create_text(w/2,h/2,text=self.title,font=self.font,fill="#8ea3b1" if disabled else self.foreground,tags="face")


def shade(color,fraction):
    channels=[round((1-fraction)*int(CARD[i:i+2],16)+fraction*int(color[i:i+2],16)) for i in (1,3,5)]
    return "#%02x%02x%02x"%tuple(channels)


def paint_card(event,accent):
    card=event.widget
    w,h=event.width-2,event.height-2
    r=min(21,w//3,h//3)
    if r<1:
        return
    card.delete("surface")
    points=(r,1,w-r,1,w,1,w,r,w,h-r,w,h,w-r,h,r,h,1,h,1,h-r,1,r,1,1)
    card.create_polygon(points,smooth=True,splinesteps=12,fill=CARD,outline=shade(accent,.56),width=2.3,tags="surface")
    card.create_line(3,r+2,3,h-r-2,fill=accent,width=5,capstyle="round",tags="surface")


def icon_set():
    icons={}
    for _,name,tint,_ in SECTIONS:
        with Image.open(resource("assets/icons/"+name+".png")) as im:
            alpha=im.convert("RGBA").getchannel("A")
            alpha=alpha.crop(alpha.getbbox())
            color=Image.new("RGBA",alpha.size,tint)
            color.putalpha(alpha)
            icons[name]=color
    return icons


class Home:
    def __init__(self,parent,studio):
        self.studio=studio
        self.icons=icon_set()
        self.icon_photos={}
        self.controls=[]
        workspace=tk.Frame(parent,bg=BG)
        workspace.pack(fill="both",expand=True)
        for col,weight in enumerate((31,31,34)):
            workspace.columnconfigure(col,weight=weight,uniform="studio")
        self.heading_font=tkfont.Font(parent,family="Arial",size=-19,weight="bold")
        self.action_font=tkfont.Font(parent,family="Arial",size=-15,weight="bold")
        self.body_font=tkfont.Font(parent,family="Arial",size=-15)
        self.log_font=tkfont.Font(parent,family="Consolas",size=-16)
        def resize(event):
            factor=min(event.width/1810,event.height/820)
            self.heading_font.configure(size=-max(13,min(28,round(21*factor))))
            self.action_font.configure(size=-max(10,min(22,round(16*factor))))
            self.body_font.configure(size=-max(11,min(22,round(16*factor))))
            self.log_font.configure(size=-max(11,min(24,round(18*factor))))
        workspace.bind("<Configure>",resize)
        def paint_tile(event,heading,icon,color):
            paint_card(event,color)
            card=event.widget
            card.delete("heading")
            w,h=event.width,event.height
            if min(w,h)<50:
                return
            size=max(23,min(54,round(h*.29)))
            key=(icon,size)
            if key not in self.icon_photos:
                artwork=self.icons[icon].copy()
                artwork.thumbnail((size,size),Image.Resampling.LANCZOS)
                self.icon_photos[key]=ImageTk.PhotoImage(artwork,master=card)
            artwork=self.icon_photos[key]
            left=max(11,round(w*.035))
            top=max(5,round(h*.06))
            card.create_image(left,top,image=artwork,anchor="nw",tags="heading")
            width=self.heading_font.measure(heading)
            text_left=max(left+artwork.width()+8,(w-width)/2)
            card.create_text(text_left,round(h*.202),text=heading,font=self.heading_font,
                             fill="#f7fbff",anchor="w",tags="heading")
        for i,(name,icon,color,links) in enumerate(SECTIONS):
            row=i%5
            workspace.rowconfigure(row,weight=1,uniform="sections")
            shell=tk.Canvas(workspace,bg=BG,bd=0,highlightthickness=0,width=1,height=1)
            shell.grid(row=row,column=i//5,sticky="nsew",padx=(0,18) if i<5 else (8,10),pady=(0,5))
            shell.bind("<Configure>",lambda e,heading=f"{i+1}. {name}",art=icon,tint=color:paint_tile(e,heading,art,tint))
            tk.Frame(shell,bg=shade(color,.67)).place(relx=.06,rely=.365,relwidth=.88,height=3)
            for k,(title,fn) in enumerate(links):
                primary=fn=="open_recording"
                fill=color if primary else shade(color,.34)
                b=RoundedButton(shell,title,studio.command(fn) if fn else None,fill,self.action_font,
                                foreground=BG if primary else TEXT,hover="#a4ebdf" if primary else shade(color,.52))
                cols=min(2,len(links))
                if i==0:
                    b.place(relx=.035,rely=.45,relwidth=.265,relheight=.38)
                else:
                    rows=2 if len(links)>2 else 1
                    b.place(relx=.045+k%cols*(.92/cols),rely=.414+(k//cols)*.266,
                            relwidth=.90/cols-.012,relheight=.23 if rows==2 else .40)
                self.controls.append((b,fn))
            if i==0:
                self.pick=ttk.Combobox(shell,textvariable=studio.title,width=16,state="disabled",font=self.body_font)
                self.pick.place(relx=.316,rely=.485,relwidth=.445,relheight=.31)
                self.pick.bind("<<ComboboxSelected>>",lambda e:studio.switch_from_home())
                browse=RoundedButton(shell,"Browse all",studio.command("browse_datasets"),shade(color,.36),
                                     self.action_font,hover=shade(color,.55))
                browse.place(relx=.779,rely=.45,relwidth=.183,relheight=.38)
                self.controls.append((browse,"browse_datasets"))
                def dataset_fit(event,load=b,picker=self.pick,all_button=browse):
                    if event.width<510:
                        load.place(relx=.045,rely=.405,relwidth=.51,relheight=.24)
                        all_button.place(relx=.575,rely=.405,relwidth=.375,relheight=.24)
                        picker.place(relx=.045,rely=.685,relwidth=.905,relheight=.215)
                    else:
                        load.place(relx=.035,rely=.45,relwidth=.265,relheight=.38)
                        all_button.place(relx=.779,rely=.45,relwidth=.183,relheight=.38)
                        picker.place(relx=.316,rely=.485,relwidth=.445,relheight=.31)
                shell.bind("<Configure>",dataset_fit,add="+")
        rail=tk.Frame(workspace,bg=CARD,highlightcolor=BORDER,highlightbackground=BORDER,highlightthickness=1)
        rail.grid(row=0,column=2,rowspan=5,sticky="nsew",padx=(14,0),pady=(0,5))
        rail.grid_propagate(False)
        rail.columnconfigure(0,weight=1)
        rail.rowconfigure(6,weight=1)
        title=label(rail,"Active recording",size=13,bold=True)
        title.configure(font=self.heading_font)
        title.grid(row=0,column=0,sticky="ew",padx=13,pady=(12,3))
        self.name=label(rail,"Open a recording to begin",color=TEAL,bold=True,wraplength=233)
        self.name.grid(row=1,column=0,sticky="ew",padx=13,pady=(0,7))
        self.summary=label(rail,"",color=MUTED,wraplength=233)
        self.summary.grid(row=2,column=0,sticky="ew",padx=13)
        self.preview=tk.Button(rail,bg=INSET,activebackground=CARD,cursor="hand2",bd=0,highlightthickness=0,command=studio.command("show_viewer"))
        self.path=label(rail,"",color="#aac8ce",size=9,wraplength=233)
        self.path.grid(row=4,column=0,sticky="ew",padx=13,pady=(8,9))
        for item in (self.name,self.summary,self.path):
            item.configure(font=self.body_font)
        title=label(rail,"Studio log",bold=True,color=TEAL)
        title.configure(font=self.heading_font)
        title.grid(row=5,column=0,sticky="ew",padx=13,pady=4)
        self.log=tk.Text(rail,width=25,height=4,state="disabled",wrap="word",bg=INSET,fg="#b4d2da",
                         padx=7,pady=7,borderwidth=0,font=self.log_font)
        rail.bind("<Configure>",lambda e:[w.config(wraplength=max(100,e.width-30)) for w in (self.name,self.summary,self.path)])
        self.log.grid(row=6,column=0,sticky="nsew",padx=10,pady=(0,10))

    def update(self,scan,project):
        self.pick.configure(state="readonly" if scan else "disabled")
        for widget,name in self.controls:
            widget.configure(state="normal" if name and (scan is not None or self.studio.available_empty(name)) else "disabled")
            widget.paint()
        if scan is None:
            return
        y,x,z,n=scan.image.shape
        self.name.config(text=self.studio.datasets[self.studio.active_index][0])
        s=f"{scan.mode}   ·   {scan.units}\n{y} × {x} × {z}   ·   {n:,} frames\nTR   {scan.tr*1000:.4g} ms\n"
        s+=f"Clock   {scan.info.get('timing_source','Saved acquisition clock')}\n"
        start,end=(scan.slice_time.min(),scan.slice_time.max()) if scan.slice_time is not None else (scan.time[0],scan.time[-1])
        self.summary.config(text=s+f"Sample span   {end-start:.2f} s")
        volume=scan.power_underlay if scan.power_underlay is not None else self.studio.mean
        plane=volume[:,:,z//2]
        finite=plane[np.isfinite(plane)]
        if finite.size:
            lo,hi=np.percentile(finite,(1,99))
            pixels=np.uint8(np.clip(np.nan_to_num((plane-lo)/max(float(hi-lo),1e-10)),0,1)*255)
            image=Image.fromarray(pixels)
            scale=min(211/image.width,82/image.height)
            image=image.resize((max(1,round(scale*image.width)),max(1,round(scale*image.height))),Image.Resampling.BILINEAR)
            self.thumb=ImageTk.PhotoImage(image,master=self.preview)
            self.preview.configure(image=self.thumb)
            self.preview.grid(row=3,column=0,sticky="ew",padx=13,pady=(7,0))
        else:
            self.preview.grid_remove()
        self.path.config(text="Analysis folder\n"+str(project.folder) if project else "Synthetic demo")


def choose_dataset(root,rows,active):
    dlg=tk.Toplevel(root)
    dlg.title("Browse all datasets")
    dlg.transient(root)
    center_dialog(dlg,root,1000,620)
    dlg.configure(bg=BG)
    def place(widget,x,y,w,h):
        widget.place(relx=x,rely=y,relwidth=w,relheight=h)
        return widget
    place(label(dlg,"Search dataset name or file path",bg=BG,size=13,bold=True),.025,.025,.95,.05)
    query=tk.StringVar(dlg)
    search=place(ttk.Entry(dlg,textvariable=query),.025,.085,.95,.055)
    count=place(label(dlg,"",color=MUTED,bg=BG),.025,.145,.95,.04)
    area=place(ttk.Frame(dlg),.025,.20,.95,.55)
    listing=tk.Listbox(area,bg=INSET,fg=TEXT,selectbackground="#225761",selectforeground="white",
                       exportselection=False,font=("Segoe UI",12),activestyle="none",bd=0)
    scroll=ttk.Scrollbar(area,command=listing.yview)
    scroll.pack(side="right",fill="y")
    listing.config(yscrollcommand=scroll.set)
    listing.pack(fill="both",expand=True)
    details=place(label(dlg,"",bg=BG,wraplength=790),.025,.76,.95,.13)
    chosen=None
    visible=[]
    def select(*_):
        selection=listing.curselection()
        details.configure(text=rows[visible[selection[0]]][1] if selection else "")
    def filter_rows(*_):
        term=query.get().strip().casefold()
        visible[:]=[i for i,(name,path) in enumerate(rows) if term in (name+" "+path).casefold()]
        listing.delete(0,"end")
        for i in visible:
            listing.insert("end",rows[i][0])
        if visible:
            index=visible.index(active) if active in visible else 0
            listing.selection_set(index)
            listing.see(index)
        count.configure(text=f"{len(visible)} of {len(rows)} datasets")
        select()
    def confirm(*_):
        nonlocal chosen
        if listing.curselection():
            chosen=visible[listing.curselection()[0]]
            dlg.destroy()
    listing.bind("<<ListboxSelect>>",select)
    listing.bind("<Double-Button-1>",confirm)
    dlg.bind("<Return>",confirm)
    dlg.bind("<Escape>",lambda _:dlg.destroy())
    query.trace_add("write",filter_rows)
    place(button(dlg,"Cancel",dlg.destroy,"#9d4552"),.67,.915,.14,.055)
    place(button(dlg,"Use dataset",confirm,TEAL),.825,.915,.15,.055)
    filter_rows()
    dlg.grab_set()
    search.focus_set()
    root.wait_window(dlg)
    return chosen


def import_review(root,scan,project,initial_parent=None):
    dlg=tk.Toplevel(root)
    dlg.title("Load dataset options")
    dlg.transient(root)
    dlg.resizable(False,False)
    bg,panel,input_bg="#0e121a","#151b25","#1e2631"
    fg,muted,cyan="#e8f0fa","#a8bdd1","#38b8c7"
    dlg.configure(bg=bg)
    scale=center_dialog(dlg,root,1080,780)
    def place(w,x,y,width,height):
        w.place(relx=x/1080,rely=y/780,relwidth=width/1080,relheight=height/780)
        return w
    def font(n,bold=False):
        return ("Arial",-max(10,round(n*1.333*scale)),"bold" if bold else "normal")
    def line(text,x,y,w,h,size=13,color=fg,bold=False,background=panel,var=None):
        widget=tk.Label(dlg,text=text,textvariable=var,font=font(size,bold),fg=color,bg=background,
                        anchor="w",justify="left",wraplength=max(70,round(w*scale)-6))
        return place(widget,x,y,w,h)
    def command(text,fn,x,y,w,h,color):
        b=button(dlg,text,fn)
        b.configure(bg=color,fg=fg,font=font(13,True))
        return place(b,x,y,w,h)
    line("Load dataset options",40,19,990,43,24,bold=True,background=bg)
    y,x,z,n=scan.image.shape
    line(f"{scan.name}     ·     {y} × {x} × {z}     ·     {n:,} frames",40,67,1000,36,color=muted,background=bg)
    place(tk.Frame(dlg,bg=panel,highlightbackground=input_bg,highlightthickness=1),40,112,1000,220)
    place(tk.Frame(dlg,bg=panel,highlightbackground=input_bg,highlightthickness=1),40,354,1000,301)
    line("Probe and temporal resolution",70,129,900,33,17,bold=True)
    line("Acquisition",70,169,126,31,13,cyan,True)
    mode=tk.StringVar(value=scan.mode)
    allowed=("Single slice","Step motor","3D probe") if z==1 else ("Step motor","3D probe")
    probe=ttk.Combobox(dlg,values=allowed,textvariable=mode,state="readonly",font=font(12))
    place(probe,202,169,178,31)
    line(scan.info.get("acquisition_source","Saved recording"),395,165,607,42,12,muted)
    source=scan.info.get("timing_source","Saved acquisition clock")
    detected="Probe default" if source.startswith("Probe default") else "Detected timing"
    timing_text=f"TR   {scan.tr*1000:.7g} ms    ·    {source}"
    if "scanner_tr" in scan.info:
        timing_text+=f"    |    Scanner setting   {scan.info['scanner_tr']*1000:.7g} ms"
    line(timing_text,70,206,940,31,12)
    strategy=tk.StringVar(value=detected)
    choices=list(dict.fromkeys([detected,*(["Scanner setting"] if "scanner_tr" in scan.info else []),"Probe default","Custom interval"]))
    locked=scan.info.get("bids_clock_locked") or scan.slice_time is not None
    line("Time source",70,246,130,35,13,bold=True)
    chooser=ttk.Combobox(dlg,textvariable=strategy,values=choices,state="disabled" if locked else "readonly",font=font(12))
    place(chooser,202,246,222,34)
    ms=tk.StringVar(value=format(1000*scan.tr,".12g"))
    entry=ttk.Entry(dlg,textvariable=ms,width=12,state="readonly",font=font(13))
    place(entry,450,246,155,34)
    line("ms",615,246,60,32,13)
    hint=tk.StringVar()
    line("",70,288,935,35,11,muted,var=hint)
    def timing_changed(*_):
        option=strategy.get()
        entry.configure(state="normal" if option=="Custom interval" and not locked else "readonly")
        default=480 if mode.get()=="3D probe" else 320
        if option=="Probe default":
            ms.set(str(default))
        elif option=="Scanner setting":
            ms.set(format(scan.info["scanner_tr"]*1000,".12g"))
        elif option=="Detected timing":
            ms.set(format(scan.tr*1000,".12g"))
        elif not locked:
            entry.focus_set()
            entry.selection_range(0,"end")
        hint.set("Acquired clock is fixed for this import." if locked else
                 f"Probe default   {default} ms.  "+("Detected timing preserves the acquired timestamps." if scan.info.get("acquired_clock") else "Choose Custom interval to enter a measured TR."))
    chooser.bind("<<ComboboxSelected>>",timing_changed)
    probe.bind("<<ComboboxSelected>>",timing_changed)
    timing_changed()
    line("Output folder",70,372,920,36,17,bold=True)
    use=tk.StringVar(value="Automatic")
    parent=tk.StringVar(value=str(initial_parent) if initial_parent and Path(initial_parent).is_dir() else str(project.folder.parent))
    destination=tk.StringVar(value=str(project.folder))
    def update(*_):
        is_custom=use.get()=="Custom"
        dest=Path(parent.get())/project.name if is_custom else project.folder
        destination.set(str(dest))
        custom_entry.configure(state="normal" if is_custom else "readonly")
        browse_btn.configure(state="normal" if is_custom else "disabled")
    for pos,value,title in [(70,"Automatic","Automatic output folder"),(525,"Custom","Choose custom output parent")]:
        rb=tk.Radiobutton(dlg,text=title,value=value,variable=use,command=update,font=font(13,True),anchor="w",
                          bg=panel,fg=fg,activebackground=panel,activeforeground=cyan,selectcolor=input_bg)
        place(rb,pos,416,425,34)
    line("Dataset folder",70,463,900,25,12,muted)
    line("",70,491,910,52,11,fg,background=input_bg,var=destination)
    line("Custom parent folder",70,555,900,25,12,muted)
    custom_entry=ttk.Entry(dlg,textvariable=parent,font=font(11))
    place(custom_entry,70,582,740,34)
    def browse():
        start=next((p for p in (parent.get(),project.source.parent) if p and Path(p).is_dir()),Path.cwd())
        value=filedialog.askdirectory(parent=dlg,initialdir=str(start),title="Choose output parent")
        if value:
            parent.set(value)
    browse_btn=command("Browse…",browse,826,581,155,36,"#2966c7")
    parent.trace_add("write",update)
    update()
    result=[]
    def proceed(*_):
        try:
            tr=scan.tr if ms.get()==format(1000*scan.tr,".12g") else float(ms.get())/1000
            if not math.isfinite(tr) or tr<=0:
                raise ValueError()
        except ValueError:
            messagebox.showerror("Temporal resolution","Enter a positive finite TR in milliseconds.",parent=dlg)
            return
        custom=parent.get().strip() if use.get()=="Custom" else None
        if use.get()=="Custom" and (not custom or not Path(custom).is_absolute()):
            messagebox.showerror("Output parent","Choose an absolute output parent folder.",parent=dlg)
            return
        result.append((mode.get(),tr,Path(destination.get()),custom,strategy.get()))
        dlg.destroy()
    command("Cancel",dlg.destroy,700,682,150,51,"#85333d")
    command("Open recording",proceed,870,682,170,51,"#1f6652")
    dlg.bind("<Escape>",lambda _:dlg.destroy())
    dlg.bind("<Return>",proceed)
    dlg.grab_set()
    root.wait_window(dlg)
    return result[0] if result else None
