import tkinter as tk
from tkinter import ttk,messagebox
from .layout import center_dialog,desktop_bounds

BG="#050e16"
PANEL="#132530"
TEXT="#f0faff"
MUTED="#9bb9cb"
TEAL="#00c7c7"


def settings_fields(box,fields,*,large=False,variables=None,compact=False):
    """Populate a settings form and return a reader for its typed values."""
    box.columnconfigure(1,weight=1)
    values=[]
    width=18 if compact else 28
    spacing=4 if compact else 8
    for i,(label,default,*choices) in enumerate(fields):
        ink=("#cfe8f3","#b2d8e6")[i%2]
        ttk.Label(box,text=label,wraplength=235 if compact else 390,foreground=ink,
                  font=("Arial",13 if large else 12,"bold")).grid(row=i,column=0,sticky="w",padx=(0,12 if compact else 22),pady=spacing)
        var=tk.StringVar(box,value=f"{default:.10g}" if isinstance(default,float) else str(default))
        if variables is not None:
            variables[label]=var
        if choices:
            item=ttk.Combobox(box,textvariable=var,values=choices[0],state="readonly",width=width,font=("Arial",13))
        else:
            item=ttk.Entry(box,textvariable=var,width=width,font=("Arial",13))
        item.grid(row=i,column=1,sticky="ew",pady=spacing,ipady=3 if compact else 4)
        values.append((var,default))
    def read():
        try:
            return [type(default)(var.get()) for var,default in values]
        except ValueError as exc:
            raise ValueError("Check the numeric settings.") from exc
    return read


def scroll_settings(parent):
    canvas=tk.Canvas(parent,bg=PANEL,highlightthickness=0)
    scroll=ttk.Scrollbar(parent,orient="vertical",command=canvas.yview)
    canvas.configure(yscrollcommand=scroll.set)
    canvas.pack(side="left",fill="both",expand=True)
    scroll.pack(side="right",fill="y")
    box=ttk.Frame(canvas,padding=(24,12))
    window=canvas.create_window(0,0,anchor="nw",window=box)
    box.bind("<Configure>",lambda _:canvas.configure(scrollregion=canvas.bbox("all")))
    canvas.bind("<Configure>",lambda e:canvas.itemconfigure(window,width=e.width))
    canvas.bind("<MouseWheel>",lambda e:canvas.yview_scroll(-int(e.delta/120),"units"))
    return box


def form(parent,title,fields):
    dialog=tk.Toplevel(parent)
    dialog.title(title)
    dialog.configure(bg=BG)
    dialog.transient(parent)
    dialog.resizable(True,True)
    header=ttk.Frame(dialog,padding=(27,18,24,12))
    header.pack(fill="x")
    ttk.Label(header,text=title,font=("Arial",21,"bold"),foreground=TEAL).pack(anchor="w")
    actions=ttk.Frame(dialog,padding=(22,12))
    actions.pack(side="bottom",fill="x")
    body=ttk.Frame(dialog)
    body.pack(fill="both",expand=True)
    box=scroll_settings(body)
    read=settings_fields(box,fields,large=True)
    result=[]
    def submit(*_):
        try:
            result[:]=read()
        except ValueError as exc:
            messagebox.showerror(title,str(exc),parent=dialog)
            return
        dialog.destroy()
    ttk.Button(actions,text="Apply",command=submit,style="Start.TButton").pack(side="right",padx=(8,0))
    ttk.Button(actions,text="Cancel",style="Danger.TButton",command=dialog.destroy).pack(side="right")
    dialog.bind("<Return>",submit)
    dialog.bind("<Escape>",lambda e:dialog.destroy())
    dialog.update_idletasks()
    center_dialog(dialog,parent,max(820,box.winfo_reqwidth()+55),max(470,min(800,box.winfo_reqheight()+155)))
    dialog.grab_set()
    dialog.focus_set()
    parent.wait_window(dialog)
    return result or None


def numbers(s,cast=float):
    return [cast(v.strip()) for v in s.replace(";",",").split(",") if v.strip()]


def theme(root):
    root.configure(bg=BG)
    style=ttk.Style(root)
    style.theme_use("clam")
    normal=12 if desktop_bounds(root)[3]>=900 else 10
    style.configure(".",background=BG,foreground=TEXT,font=("Arial",normal),fieldbackground=PANEL)
    style.configure("TButton",background=PANEL,foreground=TEXT,padding=(10,5),borderwidth=0)
    style.map("TButton",background=[("active","#30475b")])
    style.configure("Accent.TButton",background=TEAL,foreground=BG,font=("Arial",normal,"bold"))
    style.map("Accent.TButton",background=[("active","#9de8d9")])
    for name,color,active in (("Danger","#873642","#ad4d58"),("Start","#176d4d","#258c65")):
        style.configure(name+".TButton",background=color,foreground="#ffffff",font=("Arial",normal,"bold"),padding=(13,9))
        style.map(name+".TButton",background=[("active",active),("disabled","#324752")])
    style.configure("Control.TButton",font=("Arial",normal+1,"bold"),padding=(11,9))
    style.configure("StudioHeader.TButton",font=("Arial",normal+1,"bold"),padding=(11,11))
    style.configure("Panel.TFrame",background="#152a39")
    style.configure("Panel.TLabel",background="#152a39",foreground="#e9f8ff")
    style.configure("Panel.TCheckbutton",background="#152a39",foreground="#e9f8ff",font=("Arial",normal+1))
    style.map("Panel.TCheckbutton",background=[("active","#1b3444")])
    style.configure("Studio.Horizontal.TScale",sliderlength=26,sliderthickness=18,background="#2d9eae",troughcolor="#243f52")
    style.configure("TCombobox",fieldbackground=PANEL,arrowcolor=TEAL)
    style.map("TCombobox",fieldbackground=[("readonly",PANEL)],foreground=[("readonly",TEXT)])
    root.option_add("*TCombobox*Listbox.background",PANEL)
    root.option_add("*TCombobox*Listbox.foreground",TEXT)
    style.configure("TNotebook",background=BG,borderwidth=0)
    style.configure("TNotebook.Tab",padding=(12,6),background=PANEL,borderwidth=0)
    style.map("TNotebook.Tab",background=[("selected","#28515e")],foreground=[("selected","#c3ffef"),("disabled","#79929a")])
    style.configure("Horizontal.TProgressbar",background=TEAL,troughcolor=PANEL,borderwidth=0)
    style.configure("Treeview",fieldbackground=PANEL,background=PANEL,foreground=TEXT)
    style.map("Treeview",background=[("selected","#365968")])
