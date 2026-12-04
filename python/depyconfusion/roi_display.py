"""Retained ROI colors and a small blitted hover layer shared by the viewers."""
import numpy as np
from matplotlib.patches import Rectangle
from matplotlib.transforms import Bbox

ROI_COLORS=("#ff6869","#66e087","#83a3ff","#ffd65d","#ffac55","#65e2ec","#e387f0")


def roi_color(colors,key):
    if key not in colors:
        colors[key]=next((color for color in ROI_COLORS if color not in colors.values()),
                         ROI_COLORS[len(colors)%len(ROI_COLORS)])
    return colors[key]


class HoverTrace:
    def __init__(self,canvas,image_axis,trace_axis):
        self.canvas,self.image,self.trace=canvas,image_axis,trace_axis
        self.background=None
        self.rect=self.line=None
        self.last_rect=None
        canvas.mpl_connect("draw_event",self.capture)

    def attach(self):
        self.background=None
        self.last_rect=None
        self.rect=self.image.add_patch(Rectangle((0,0),0,0,fill=False,lw=1.5,animated=True,visible=False,zorder=8))
        self.line,=self.trace.plot([],[],lw=1,animated=True,visible=False,zorder=8,scalex=False,scaley=False)

    def capture(self,_):
        if self.rect is not None:
            self.background=tuple(self.canvas.copy_from_bbox(a.bbox) for a in (self.image,self.trace))
            self.paint(blit=False)

    def paint(self,blit=True):
        if self.background is None:
            return
        current=None
        if self.rect.get_visible():
            extent=self.rect.get_window_extent(self.canvas.get_renderer())
            current=Bbox.from_extents(extent.x0-4,extent.y0-4,extent.x1+4,extent.y1+4)
        dirty=[bbox for bbox in (self.last_rect,current) if bbox is not None]
        if blit:
            self.canvas.restore_region(self.background[0])
        if current is not None:
            self.image.draw_artist(self.rect)
        if blit and dirty:
            crop=Bbox.intersection(Bbox.union(dirty),self.image.bbox)
            if crop is not None and crop.width>=1 and crop.height>=1:
                self.canvas.blit(crop)
        self.last_rect=current
        if blit:
            self.canvas.restore_region(self.background[1])
        if self.line.get_visible():
            self.trace.draw_artist(self.line)
        if blit:
            self.canvas.blit(self.trace.bbox)

    def update(self,box=None,t=None,y=None,color="#f7ca63"):
        if self.rect is None:
            return
        self.rect.set_visible(box is not None)
        self.line.set_visible(box is not None)
        reset=False
        if box is not None:
            row,col=box
            self.rect.set_bounds(col.start-.5,row.start-.5,col.stop-col.start,row.stop-row.start)
            self.rect.set_edgecolor(color)
            self.line.set_data(t,y)
            self.line.set_color(color)
        # Fit to the currently visible traces, including the cursor trace.
        series=[np.asarray(line.get_ydata(),dtype=float) for line in self.trace.lines if line.get_visible()
                and line.get_label()!="_frame_marker"]
        finite=[values[np.isfinite(values)] for values in series if values.size]
        finite=[values for values in finite if values.size]
        if finite:
            a=min(values.min() for values in finite)
            b=max(values.max() for values in finite)
            pad=max(.07*(b-a),.015*max(abs(a),abs(b)),.005)
            lo,hi=self.trace.get_ylim()
            desired=(a-pad,b+pad)
            if a<lo or b>hi or (desired[1]-desired[0])<.80*(hi-lo) or (hi-lo)<.85*(desired[1]-desired[0]):
                self.trace.set_ylim(*desired,auto=None)
                reset=True
        if reset:
            self.background=None
            self.canvas.draw_idle()
            return
        self.paint()


def roi_box(y,x,width,shape):
    y=int(np.clip(y,0,shape[0]-1));x=int(np.clip(x,0,shape[1]-1))
    w=max(1,int(width))
    return (slice(max(0,y-w//2),min(shape[0],y+(w+1)//2)),
            slice(max(0,x-w//2),min(shape[1],x+(w+1)//2)))


def style_time_axis(ax,text="#eef6ff"):
    ax.set_facecolor("#09131d")
    ax.tick_params(which="both",color="#aebfce",labelcolor=text,labelsize=9)
    for spine in ax.spines.values():
        spine.set_visible(True)
        spine.set_color("#91a4b7")
        spine.set_linewidth(.8)
    ax.grid(color="#72879d",alpha=.32,linewidth=.7)
