"""Rebuild the small, synthetic power-Doppler recording used in the quick start."""
from pathlib import Path

import numpy as np
from scipy.io import savemat


def write_example(path):
    y,x,z=np.mgrid[-1:1:24j,-1:1:30j,-1:1:3j]
    time=np.arange(80)*0.5
    tissue=np.exp(-3*(x**2+1.4*y**2+.15*z**2))
    vessel=np.exp(-110*(x-.20*np.cos(3*y))**2)
    baseline=2+10*tissue+3*vessel*tissue
    region=np.exp(-16*((x-.32)**2+(y+.2)**2+.12*z**2))
    response=np.exp(-.5*((time-23)/2.5)**2)
    signal=baseline[...,None]*(1+.035*region[...,None]*response)
    signal+=.015*np.sin(1.7*time)+.02*np.random.default_rng(42).standard_normal(signal.shape)
    signal[...,30]*=1.8
    savemat(path,{"I":signal.astype(np.float32),"TR":.5,"tsec":time,
                  "voxelSizeUm":np.array([100.,100.,200.]),"isSynthetic":True},do_compression=True)


if __name__=="__main__":
    write_example(Path(__file__).with_name("synthetic_scan1.mat"))
