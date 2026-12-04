import argparse
import tkinter as tk
from . import io
from .studio import Studio
from .layout import BRAND


def main():
    parser=argparse.ArgumentParser(description=BRAND+" | fUSI Analysis Studio")
    parser.add_argument("recording",nargs="?",help="MAT, NIfTI, NPY or Studio session")
    parser.add_argument("--tr",type=float,help="fallback frame interval in seconds")
    args=parser.parse_args()
    root=tk.Tk()
    app=Studio(root)
    if args.recording:
        root.after(100,lambda:app.open_path(args.recording,args.tr))
    root.mainloop()


if __name__=="__main__":
    main()
