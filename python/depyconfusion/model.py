"""Native recording coordinates are (depth, lateral, slice, sample)."""
from dataclasses import dataclass, field, replace
import numpy as np


@dataclass
class Scan:
    image: np.ndarray
    time: np.ndarray
    mode: str
    name: str
    units: str = "power"
    affine: np.ndarray = field(default_factory=lambda: np.eye(4))
    info: dict = field(default_factory=dict)
    slice_time: np.ndarray = None
    power_underlay: np.ndarray = None

    def __post_init__(self):
        if np.iscomplexobj(self.image):
            raise ValueError("Reconstruct complex IQ into real Doppler power first.")
        a = np.asarray(self.image, dtype=np.float32)
        self.image = a[:, :, None, :] if a.ndim == 3 else a
        if self.image.ndim != 4 or min(self.image.shape) < 1:
            raise ValueError("Expected Y × X × time or Y × X × slices × time.")
        self.time = np.asarray(self.time, dtype=float).reshape(-1)
        if self.time.size != self.image.shape[-1] or not np.isfinite(self.time).all() or np.any(np.diff(self.time) <= 0):
            raise ValueError("The acquired clock must have one increasing timestamp per frame.")
        if self.slice_time is not None:
            self.slice_time = np.asarray(self.slice_time, dtype=float)
            if self.slice_time.shape != self.image.shape[2:] or not np.isfinite(self.slice_time).all() or np.any(np.diff(self.slice_time) <= 0):
                raise ValueError("Invalid slice-specific acquisition timestamps.")
        if self.mode not in ("Single slice", "Step motor", "3D probe"):
            raise ValueError("Unknown acquisition mode.")
        if self.mode == "Single slice" and self.image.shape[2] != 1:
            raise ValueError("A single-slice recording must contain one plane.")
        if self.units not in ("power","PSC"):
            raise ValueError("Units must be power or PSC.")
        self.affine = np.asarray(self.affine, dtype=float)
        if self.affine.shape != (4,4) or not np.isfinite(self.affine).all():
            raise ValueError("Invalid NIfTI affine.")
        if self.power_underlay is not None and np.shape(self.power_underlay)!=self.image.shape[:3]:
            raise ValueError("Doppler underlay must match the spatial grid.")

    @property
    def tr(self):
        return float(np.median(np.diff(self.time))) if len(self.time) > 1 else float(self.info.get("TR", 1))

    def spacing_um(self):
        """Return calibrated array-order Y, X, Z sampling in micrometers."""
        if self.info.get("geometry")=="NIfTI":
            spacing = self.info.get("native_spacing_xyz")
            if spacing is not None:
                scale = {"meter": 1e6, "mm": 1000, "micron": 1}.get(self.info.get("spatial_unit"))
                if scale is not None:
                    return np.asarray(spacing)[[1,0,2]] * scale
            return np.linalg.norm(self.affine[:3,:3],axis=0)[[1,0,2]]*1000
        metadata=self.info.get("acquisition_metadata",{})
        nodes={}
        for path,value in metadata.items():
            parent,_,key=path.rpartition(".")
            nodes.setdefault(parent,{})[key.casefold()]=value
        scales={"um":1,"micron":1,"microns":1,"micrometer":1,"micrometers":1,
                "mm":1000,"millimeter":1000,"millimeters":1000,"m":1e6,"meter":1e6,"meters":1e6}
        for node in nodes.values():
            unit="um" if "voxelsizeum" in node else next((str(node[key]).strip().lower() for key in
                ("voxelsizeunit","voxelsizeunits","spatialunits","spaceunits") if key in node),"")
            spacing=node.get("voxelsizeum",node.get("voxelsize"))
            if not isinstance(spacing,(list,tuple)):
                continue
            try:
                values=np.asarray(spacing,dtype=float).ravel()
            except (TypeError,ValueError):
                continue
            if len(values)<3 or not np.isfinite(values[:3]).all() or min(values[:3])<=0:
                continue
            if unit in scales:
                return values[:3]*scales[unit]
            shape=self.image.shape[:3]
            dims=np.asarray(node.get("imagesize",[])).ravel()
            matrix_header={"imagedim","imagesize","imagetype","origen","voxelsize"}
            if not unit and matrix_header<=node.keys() and str(node["imagetype"]).casefold()=="doppler" and (
                shape[1:]==(64,54) and np.array_equal(dims[:3],shape) and
                np.allclose(values[:3],[.1,.15,.15],rtol=0,atol=1e-9)):
                return 1000*values[:3]
        return None

    def clock(self, z):
        return self.time if self.slice_time is None else self.slice_time[z]

    def uniform(self):
        clocks = [self.time] if self.slice_time is None else self.slice_time
        return all(len(t) > 1 and np.allclose(np.diff(t), self.tr, rtol=.01, atol=1e-6) for t in clocks)

    def derive(self, image, step, **changes):
        info = dict(self.info)
        info["history"] = [*info.get("history", []), step]
        return replace(self, image=image, info=info, **changes)


def demo(mode="3D probe"):
    rng = np.random.default_rng(42)
    z = 1 if mode == "Single slice" else 7
    y, x, s = np.ogrid[-1:1:52j, -1:1:72j, 0:z]
    r = (x/.95)**2 + (y/.78)**2 + ((s-(z-1)/2)/max(z,1))**2
    tissue = r < 1
    vessels = np.exp(-1000*(x - .35*np.sin(4*y+s*.15))**2)
    anatomy = (65 + 30*(1-r) + 32*vessels)*tissue
    t = np.arange(120)*.5
    clocks = np.array([t] * z) if mode != "Step motor" else np.array([
        ((np.arange(120)//5)*5*z + k*5 + np.arange(120)%5)*.5 for k in range(z)])
    img = np.empty((*r.shape, len(t)), np.float32)
    for k in range(z):
        response = ((clocks[k]%30 >= 10) & (clocks[k]%30 < 18))
        spot = np.exp(-((x+.4)**2 + (y+.13)**2)/.06)[:,:,0]
        img[:,:,k] = anatomy[:,:,k,None]*(1 + .10*spot[:,:,None]*response) + rng.normal(0,.8,(52,72,len(t)))*tissue[:,:,k,None]
    return Scan(img,t,mode,"Demo · "+mode,info={"synthetic":True,"TR":.5,"timing_source":"Synthetic sample clock","acquisition_source":"Demo selection"},
                slice_time=clocks if mode=="Step motor" else None)
