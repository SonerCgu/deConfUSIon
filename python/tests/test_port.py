import tempfile
import unittest
from pathlib import Path
import h5py
import numpy as np
import pandas as pd
from scipy.io import savemat
from depyconfusion import io,analysis,processing as pp,spatial,motor,bids,group
from depyconfusion.model import Scan,demo
from depyconfusion.drift import compensate


class MatlabReference(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with np.load(Path(__file__).with_name("matlab_r2023b.npz")) as f:
            cls.ref=dict(f)
        cls.scan=Scan(cls.ref["I"],np.arange(80)*.5,"3D probe","MATLAB reference")

    def test_interpolated_psc(self):
        actual=pp.psc(self.scan,0,8,factor=2)
        np.testing.assert_array_equal(actual.time,np.arange(159)*.25)
        np.testing.assert_allclose(actual.image,self.ref["PSC"],atol=3e-5,rtol=0,equal_nan=True)

    def test_mad_despiking(self):
        np.testing.assert_array_equal(pp.despike(self.scan,5).image,self.ref["despiked"])

    def test_frame_rejection_uses_legacy_matlab_thresholds_and_frame_indices(self):
        from depyconfusion.frame_qc import frame_limits

        values=np.array([200,10,10,10,11,220,15,12,12,300],dtype=np.float32)
        clock=np.array([0,.5,1.3,1.8,2.,2.2,5.,6.,7.,12.])
        image=np.broadcast_to(values,(2,3,2,values.size)).copy()
        scan=Scan(image,clock,"3D probe","Irregular frame clock")
        med,low,high,flagged=frame_limits(values)
        self.assertEqual(med,12.)
        spread=np.sqrt(13)/24
        np.testing.assert_allclose([low,high],[1-3*spread,1+3*spread],atol=1e-14)
        np.testing.assert_array_equal(np.flatnonzero(flagged),[0,5,9])
        result=pp.reject_frames(scan)
        np.testing.assert_array_equal(result.time,clock)
        np.testing.assert_array_equal(result.image[0,0,0],[10,10,10,10,11,13,15,12,12,12])
        scrubbed=pp.scrub(scan,0,"Interpolate",[6])
        self.assertAlmostEqual(scrubbed.image[0,0,0,5],11+(15-11)*.2/3,places=5)

    def test_glm_and_task_coefficients(self):
        y,maps,_=analysis.glm(self.scan,[10,22],5,[0,8])
        np.testing.assert_array_equal(y.image,self.ref["glm"])
        np.testing.assert_allclose(maps["Task 1 beta"],self.ref["betas"],atol=1e-6)

    def test_undefined_correlations(self):
        np.testing.assert_allclose(analysis.fc(self.ref["C"]),self.ref["R"],atol=1e-13,equal_nan=True)

    def test_pacap_model(self):
        from depyconfusion.pacap import estimate
        out,maps=estimate(self.scan,[0,8],10,23)
        np.testing.assert_allclose(out.image,self.ref["pc"],atol=1e-5,rtol=0)
        good=np.isfinite(maps["Early amplitude (%)"])
        for key,field in [("Early amplitude (%)","early"),("Delayed amplitude (%)","late")]:
            np.testing.assert_allclose(maps[key][good],self.ref[field][good],atol=1e-6,rtol=0)


class Workflows(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.folder=Path(self.temp.name)
        self.addCleanup(self.temp.cleanup)
        self.a=np.arange(4*5*58,dtype="f").reshape(4,5,58)+100
        self.s=Scan(self.a,np.arange(58)*.5,"Single slice","motor test")

    def test_motor_trim_and_reference(self):
        for correction in ("Raw","Additive","Scalar PSC"):
            s=motor.continuous(self.s,2,6,4,1,correction)
            self.assertEqual(s.image.shape,(4,5,2,16))
            self.assertEqual(s.info["trailing_frames_discarded"],2)
            np.testing.assert_array_equal(s.clock(1)[:4],np.arange(15,19)*.5)
            if correction=="Raw":
                np.testing.assert_array_equal(s.image[:,:,1,:4],self.a[...,15:19])
            elif correction=="Scalar PSC":
                ref=np.median(self.a[...,5:7].mean((0,1)))
                np.testing.assert_allclose(s.image[:,:,1,:4],100*(self.a[...,15:19]-ref)/ref,rtol=2e-6)
            else:
                self.assertAlmostEqual(np.median(s.image[:,:,1,:4].mean((0,1))),s.info["baseline_scalar"][1],places=4)
            self.assertFalse(s.uniform())
            self.assertTrue(pp.resample(s,.5,True).uniform())

    def test_split_motor(self):
        for z in range(2):
            for j in range(3):
                savemat(self.folder/f"slice{z+1}_t{j+1:03}.mat",dict(I=self.a[...,j*12+z*6:j*12+(z+1)*6],TR=.5))
        s=motor.split(self.folder,baseline=1,trim=1)
        np.testing.assert_array_equal(s.image[:,:,1,:4],self.a[...,19:23])
        np.testing.assert_array_equal(s.clock(1)[:4],np.arange(19,23)*.5)
        (self.folder/"slice2_t002.mat").unlink()
        with self.assertRaises(ValueError):
            motor.split(self.folder)

    def test_single_frame_motor_files(self):
        for z in range(2):
            for k in range(3):
                savemat(self.folder/f"slice{z+1}_t{k+1}.mat",dict(I=self.a[...,2*k+z],TR=.5,globalFrameStart=1+4*k+z))
        s=motor.split(self.folder)
        np.testing.assert_array_equal(s.clock(1),[.5,2.5,4.5])
        np.testing.assert_array_equal(s.image[:,:,0,2],self.a[...,4])

    def test_mat73_reversed_axes(self):
        path=self.folder/"movie.mat"
        with h5py.File(path,"w") as f:
            g=f.create_group("newData")
            g.create_dataset("I",data=self.a.T)
            g.create_dataset("TR",data=[[.5]])
        actual=io.load(path)
        np.testing.assert_array_equal(actual.image[:,:,0],self.a)
        np.testing.assert_array_equal(actual.time,self.s.time)

    def test_sessions_and_interchange(self):
        s=motor.continuous(self.s,2,6,4,1,"Scalar PSC")
        for ext in (".npz",".mat",".nii.gz"):
            path=self.folder/("scan"+ext)
            io.export(path,s)
            other=io.load(path)
            np.testing.assert_array_equal(other.image,s.image)
            np.testing.assert_allclose(other.slice_time,s.slice_time)
            self.assertEqual(other.units,"PSC")

    def test_filters_and_clocks(self):
        for method in ["butter","cheby1","cheby2","ellip","fft"]:
            for kind in ["lowpass","highpass","bandpass","bandstop"]:
                out=pp.filtering(self.s,kind,method,.02,.2,2)
                np.testing.assert_allclose(out.image.mean(-1),self.s.image.mean(-1),rtol=1e-6)
        for method in ["Sliding mean","Block mean","Block median"]:
            out=pp.smooth(self.s,2,method)
            self.assertEqual(out.image.shape[-1],58 if method.startswith("Sliding") else 14)
        rejected=pp.scrub(self.s,0,"Remove",[2,3])
        self.assertEqual(rejected.time[1],1.5)
        interpolated=pp.scrub(self.s,0,"Interpolate",[1,6])
        np.testing.assert_allclose(interpolated.image[...,0],self.s.image[...,1])
        np.testing.assert_allclose(interpolated.image[...,5],self.s.image[...,5])
        with self.assertRaises(ValueError):
            pp.filtering(rejected,"lowpass","butter",0,.1)
        self.assertEqual(pp.reject_frames(self.s).image.shape,self.s.image.shape)

    def test_analysis_modes(self):
        for mode in ("Single slice","Step motor","3D probe"):
            s=demo(mode)
            if mode=="Step motor":
                s=pp.resample(s,.5,True)
            start=s.time[0]
            m=pp.psc(s,start,start+3)
            z=m.image.shape[2]//2
            roi=analysis.auto_square(m,start+10,start+15,3,z)
            self.assertEqual(roi.sum(),9)
            seed=analysis.seed_map(m,roi)
            self.assertTrue(np.isfinite(seed[roi]).all())
            self.assertEqual(seed.shape,m.image.shape[:3])

    def test_components_and_drift(self):
        rng=np.random.default_rng(42)
        s=Scan(100+rng.normal(size=(8,9,2,80)),np.arange(80)*.5,"3D probe","fixture")
        for method in ("PCA","ICA","SVD"):
            clean,review=analysis.components(s,method,3,[1],"Selected slice")
            np.testing.assert_array_equal(clean.image[:,:,1],s.image[:,:,1])
            self.assertEqual(review[0][2].shape,(3,80))
        for method in ("Polynomial","DCT","Robust spline","Robust polynomial","CompCor","Baseline only","Anchor",
                       "Vehicle subtraction","Injection GLM","Reference ROI"):
            clean=compensate(s,method,[0,7],[30,39],period=12,reference=np.ones(s.image.shape[:3],bool),
                             injection=10,duration=8,vehicle=s if method=="Vehicle subtraction" else None)
            np.testing.assert_allclose(clean.image[...,:15].mean(-1),s.image[...,:15].mean(-1),atol=3e-5)

    def test_atlas_and_motion(self):
        s=demo()
        labels,bg=spatial.coronal(s.image.shape[:3],100,120)
        self.assertEqual(labels.shape,bg.shape)
        self.assertGreater(len(np.unique(labels)),5)
        m=pp.psc(s,0,5)
        rows=analysis.rank_regions(m,labels,10,17,"Mean","Increase")
        self.assertGreater(len(rows),1)
        self.assertGreaterEqual(rows[0]["score"],rows[-1]["score"])
        small=Scan(s.image[:12,:12,0,:4],np.arange(4.),"Single slice","motion")
        for method in ("Translation","Demons"):
            self.assertEqual(spatial.motion(small,method,2,2).image.shape,small.image.shape)

    def test_group_matching(self):
        d=pd.DataFrame(dict(animal=["b","a","a","b","a","c"],group=["A","A","B","B","A","A"],
                            value=[4,2,7,9,4,2]))
        dots,report=group.summarize(d,"Paired t")
        self.assertEqual(len(dots),5)
        self.assertIn("2 / 2",report)
        self.assertAlmostEqual(dots.loc[(dots.group=="A")&(dots.animal=="a"),"value"].item(),3)

    def test_paired_injection_regression(self):
        data=[]
        for n in range(10):
            for role,diff in [("Target",2+n%3),("Control",0)]:
                data.append(dict(animal=str(n),group="drug",scan=str(n),injection=1+n%2,dose="10 pM",
                                 role=role,value=100+n+diff))
        pairs,report=group.summarize(pd.DataFrame(data),"Paired injection regression")
        self.assertEqual(len(pairs),10)
        np.testing.assert_array_equal(pairs.difference,2+np.arange(10)%3)
        self.assertIn("C(injection_c)",report)

    def test_bids_readback(self):
        dest=self.folder/"dataset"
        bids.export(self.s,dest,"01","","test","01","n/a",dict(AffineXYZmm=np.diag([.1,.2,.3,1]).tolist()))
        p=next(dest.rglob("*.nii.gz"))
        self.assertEqual(io.load(p).info["sidecar"]["TaskName"],"test")
        np.testing.assert_allclose(io.load(p).image,self.s.image)
        with self.assertRaises(ValueError):
            bids.export(self.s,dest,"01","","test","01","n/a",{})
