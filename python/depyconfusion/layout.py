"""Screen-aware geometry for the desktop Studio and MATLAB-sized dialogs."""
import sys
import tkinter as tk
from tkinter import ttk

BRAND="deConfUSIon for Python"


def sidebar(parent,bg,width=266,*,column=0,fraction=.20,panel=False,fixed_footer=False):
    host=tk.Frame(parent,bg="#152a39" if panel else bg,highlightthickness=2 if panel else 0,
                  highlightbackground="#416176")
    host.grid(row=0,column=column,sticky="ns",padx=(10,0) if column else (0,10))
    viewport=host
    footer=None
    if fixed_footer:
        footer=ttk.Frame(host,style="Panel.TFrame",padding=(13,5,13,9))
        footer.pack(side="bottom",fill="x")
        viewport=tk.Frame(host,bg=bg)
        viewport.pack(fill="both",expand=True)
    canvas=tk.Canvas(viewport,width=width,height=1,bg=bg,highlightthickness=0)
    canvas.pack(side="left",fill="both",expand=True)
    def fit_width(event):
        desired=max(265,min(590,round(event.width*fraction)))
        if int(canvas.cget("width"))!=desired:
            canvas.configure(width=desired)
    parent.bind("<Configure>",fit_width,add="+")
    scroll=ttk.Scrollbar(viewport,orient="vertical",command=canvas.yview)
    canvas.configure(yscrollcommand=scroll.set)
    body=ttk.Frame(canvas,padding=(19,17),style="Panel.TFrame" if panel else "TFrame")
    window=canvas.create_window(0,0,anchor="nw",window=body)
    def layout(*_):
        if not body.winfo_exists():
            return
        h=body.winfo_reqheight()
        canvas.itemconfigure(window,width=canvas.winfo_width(),height=max(h,canvas.winfo_height()))
        canvas.configure(scrollregion=(0,0,canvas.winfo_width(),max(h,canvas.winfo_height())))
        if h>canvas.winfo_height():
            scroll.pack(side="right",fill="y")
        else:
            scroll.pack_forget()
    canvas.bind("<Configure>",layout)
    canvas.bind("<MouseWheel>",lambda e: canvas.yview_scroll(-int(e.delta/120),"units"))
    body.bind("<MouseWheel>",lambda e: canvas.yview_scroll(-int(e.delta/120),"units"))
    body.bind("<Configure>",layout)
    return (body,footer) if fixed_footer else body


def desktop_bounds(window):
    if sys.platform=="win32":
        import ctypes
        from ctypes import wintypes
        class MonitorInfo(ctypes.Structure):
            _fields_=[("size",wintypes.DWORD),("monitor",wintypes.RECT),("work",wintypes.RECT),("flags",wintypes.DWORD)]
        user=ctypes.windll.user32
        user.MonitorFromWindow.argtypes=[wintypes.HWND,wintypes.DWORD]
        user.MonitorFromWindow.restype=wintypes.HANDLE
        user.GetMonitorInfoW.argtypes=[wintypes.HANDLE,ctypes.POINTER(MonitorInfo)]
        info=MonitorInfo()
        info.size=ctypes.sizeof(info)
        if user.GetMonitorInfoW(user.MonitorFromWindow(window.winfo_id(),2),ctypes.byref(info)):
            r=info.work
            return r.left,r.top,r.right-r.left,r.bottom-r.top
    return 0,0,window.winfo_screenwidth(),window.winfo_screenheight()


def maximize(root):
    try:
        root.state("zoomed")
    except tk.TclError:
        try:
            root.attributes("-zoomed",True)
        except tk.TclError:
            x,y,w,h=desktop_bounds(root)
            root.geometry(f"{w}x{h}{x:+d}{y:+d}")


def center_dialog(window,parent,width,height):
    x,y,w,h=desktop_bounds(parent)
    scale=min(1.,(w-24)/width,(h-60)/height)
    width,height=round(width*scale),round(height*scale)
    cx=parent.winfo_rootx()+parent.winfo_width()//2 if parent.winfo_viewable() else x+w//2
    cy=parent.winfo_rooty()+parent.winfo_height()//2 if parent.winfo_viewable() else y+h//2
    left=max(x+4,min(cx-width//2,x+w-width-8))
    top=max(y+24,min(cy-height//2,y+h-height-12))
    window.geometry(f"{width}x{height}{left:+d}{top:+d}")
    return scale
