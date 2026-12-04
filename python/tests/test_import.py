import json
import os
import tempfile
import time
import tkinter as tk
import unittest
from pathlib import Path
from tkinter import ttk
from unittest.mock import patch

import h5py
import nibabel as nib
import numpy as np
from scipy.io import savemat

from depyconfusion import io, resources
from depyconfusion.paths import STUDIO_DIRS, existing_location, project_for, recording_start
from depyconfusion.studio import Studio


class ImportRules(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name)

    def test_matlab_toolbox_resolution(self):
        names=("deConfUSIon_setup.m","deConfUSIon_LightSuite.m")
        checkout=self.root/"checkout"
        python_package=checkout/"python"/"depyconfusion"/"resources.py"
        paired=checkout/"matlab"
        separate=self.root/"other"
        for folder in (paired,separate):
            folder.mkdir(parents=True)
            for name in names:
                (folder/name).touch()
        with patch.object(resources,"__file__",str(python_package)),patch.dict(os.environ,DECONFUSION_MATLAB_ROOT=""):
            self.assertEqual(resources.matlab_toolbox(),paired.resolve())
            with patch.dict(os.environ,DECONFUSION_MATLAB_ROOT=str(separate)):
                self.assertEqual(resources.matlab_toolbox(),separate.resolve())
            with patch.dict(os.environ,DECONFUSION_MATLAB_ROOT=str(self.root/"missing")):
                with self.assertRaisesRegex(ValueError,"DECONFUSION_MATLAB_ROOT"):
                    resources.matlab_toolbox()

    def test_start_folder_and_legacy_results(self):
        raw=self.root/"RawData"
        last=self.root/"last"
        last.mkdir()
        self.assertEqual(recording_start(last,raw),last)
        raw.mkdir()
        self.assertEqual(recording_start(last,raw),raw)
        (raw/"MPI_Data").mkdir()
        self.assertEqual(recording_start(last,raw),raw/"MPI_Data")
        source=raw/"MPI_Data"/"mouse"/"test run.nii.gz"
        nested=self.root/"AnalysedData"/"MPI_Data"/"mouse"/"test_run"
        legacy=self.root/"AnalysedData"/"test_run"
        project=project_for(source)
        self.assertEqual(project.folder,nested)
        project.prepare()
        (legacy/"P").mkdir(parents=True)
        old=legacy/"P"/"stage.mat"
        old.touch()
        self.assertEqual(project_for(source).folder,nested)
        old.write_bytes(b"data")
        self.assertEqual(project_for(source).folder,legacy)
        (nested/"Preprocessing"/"stage.mat").write_bytes(b"data")
        self.assertEqual(project_for(source).folder,nested)

    def test_moved_scan_resolves_complete_project_suffix(self):
        original=self.root/"old"/"Study"/"RawData"/"MPI_Data"/"RGRO_260409_mouse_scan1.mat"
        project=self.root/"new"/"Study"
        moved=project/"RawData"/"MPI_Data"/"RGRO_260409_mouse"/original.name
        moved.parent.mkdir(parents=True)
        moved.touch()
        self.assertEqual(existing_location(original,[project]),moved)
        self.assertEqual(existing_location(original,[]),original)

    def test_bids_folder_and_locked_clock(self):
        dataset=self.root/"study"
        source=dataset/"sub-01"/"ses-02"/"fusi"/"sub-01_ses-02_task-rest_pwd.nii.gz"
        source.parent.mkdir(parents=True)
        (dataset/"dataset_description.json").write_text("{}")
        (dataset/"pwd.json").write_text(json.dumps({"VolumeTiming":[0,.4,.9,1.3],"ProbeType":"matrix"}))
        nib.save(nib.Nifti1Image(np.ones((4,5,1,4),np.float32),np.eye(4)),source)
        stages=[]
        scan=io.load(source,progress=lambda f,s:stages.append((f,s)))
        self.assertEqual(scan.mode,"3D probe")
        self.assertTrue(scan.info["bids_clock_locked"])
        np.testing.assert_array_equal(scan.time,[0,.4,.9,1.3])
        self.assertTrue(any("volumes" in s for _,s in stages))
        self.assertEqual(project_for(source).folder,self.root/"study_deConfUSIon"/"sub-01"/"ses-02"/source.name[:-7])

    def test_motor_log_with_measured_and_nominal_timing(self):
        p=self.root/"run.mat"
        savemat(p,dict(I=np.ones((5,7,5)),md={"time":[10,10.4,10.85,11.3,11.7]}))
        p.with_suffix(".txt").write_text("Scan information\nMAT file: path\\run.mat\n[Acquisition]\nTR (s): 0.32\n[Step Motor]\nEnabled: ON\nFrames per position: 188\n")
        scan=io.load(p)
        self.assertEqual(scan.mode,"Step motor")
        self.assertIn("run.txt",scan.info["acquisition_source"])
        self.assertIn("md.time",scan.info["timing_source"])
        self.assertEqual(scan.info["scanner_tr"],.32)
        np.testing.assert_allclose(scan.time,[0,.4,.85,1.3,1.7])
        p.with_suffix(".txt").write_text("Scan information\nMAT file: different.mat\n[Step Motor]\nEnabled: ON\n")
        self.assertEqual(io.load(p).mode,"Single slice")

    def test_mat_units_and_defaults(self):
        p=self.root/"a.mat"
        for meta,dt,field in (({"TR_ms":215},.215,"TR_ms"),({"frameRateHz":5},.2,"frameRateHz")):
            savemat(p,dict(I=np.ones((4,3,6)),md=meta))
            scan=io.load(p)
            self.assertAlmostEqual(scan.tr,dt)
            self.assertIn(field,scan.info["timing_source"])
        for shape,dt in (((4,3,6),.32),((4,3,2,6),.48)):
            savemat(p,dict(I=np.ones(shape)))
            with self.assertRaises(io.MissingTiming):
                io.load(p)
            scan=io.load(p,probe_default=True)
            self.assertAlmostEqual(scan.tr,dt)
            self.assertIn("Probe default",scan.info["timing_source"])
        with h5py.File(p,"w") as f:
            f.create_dataset("I",data=np.ones((8,2,3,4)))
            f.create_dataset("TR",data=[[.48]])
        events=[]
        scan=io.load(p,progress=lambda f,s:events.append((f,s)))
        self.assertEqual(scan.image.shape,(4,3,2,8))
        self.assertEqual(sorted(f for f,_ in events),[f for f,_ in events])
        self.assertIn("Reading /I",[s for _,s in events])


def descendants(widget):
    for child in widget.winfo_children():
        yield child
        yield from descendants(child)


class ImportDesktop(unittest.TestCase):
    def test_picker_review_saved_stages_cancel_and_progress(self):
        with tempfile.TemporaryDirectory() as temp,patch.dict(os.environ,LOCALAPPDATA=temp):
            tmp=Path(temp)
            source=tmp/"RawData"/"mouse"/"experiment.mat"
            source.parent.mkdir(parents=True)
            savemat(source,dict(I=np.ones((6,7,5)),TR_ms=220))
            project=project_for(source)
            (project.folder/"Preprocessing").mkdir(parents=True)
            stage=project.folder/"Preprocessing"/"motor.mat"
            savemat(stage,dict(displayNameShort="Motor reconstruction",newData={"I":np.ones((4,5,2,8)),"TR":.4,"isStepMotor":True}))
            root=tk.Tk()
            app=Studio(root)
            try:
                self.assertIsNone(app.current)
                errors=[]
                app.error=errors.append
                def pump():
                    deadline=time.monotonic()+12
                    while app.future is not None and time.monotonic()<deadline:
                        root.update()
                        time.sleep(.01)
                    self.assertIsNone(app.future)
                    self.assertEqual(errors,[])
                def accept_dialog():
                    for win in root.winfo_children():
                        if isinstance(win,tk.Toplevel) and win.title()=="Load dataset options":
                            btn=next(w for w in descendants(win) if isinstance(w,tk.Button) and w["text"]=="Open recording")
                            btn.invoke()
                            return
                    root.after(10,accept_dialog)
                root.after(10,accept_dialog)
                with patch("depyconfusion.studio.recording_start",return_value=source.parent),patch("tkinter.filedialog.askopenfilename",return_value=str(source)) as pick:
                    app.open_recording()
                    self.assertEqual(Path(pick.call_args.kwargs["initialdir"]),source.parent)
                    self.assertTrue(any(isinstance(w,tk.Toplevel) and w.title()=="Loading recording" for w in root.winfo_children()))
                    pump()
                self.assertEqual(app.project.folder,project.folder)
                self.assertTrue(all((project.folder/k).is_dir() for k in STUDIO_DIRS))
                self.assertEqual(app.dialog_dir("Visualization"),str(project.folder/"Visualization"))
                self.assertAlmostEqual(app.current.tr,.22)
                self.assertEqual(app.tabs.index("current"),0)
                self.assertIn("Motor reconstruction",app.home.pick["values"][0])
                app.home.pick.current(0)
                app.switch_from_home()
                pump()
                self.assertEqual(app.current.mode,"Step motor")
                self.assertEqual(app.current.image.shape,(4,5,2,8))
                self.assertFalse(app.saved_results)
                prior=app.current
                other=source.with_name("another.mat")
                savemat(other,dict(I=np.ones((2,3,4))))
                with patch("depyconfusion.studio.import_review",return_value=None):
                    app.open_path(other)
                    pump()
                self.assertIs(app.current,prior)
                self.assertFalse(project_for(other).folder.exists())
                app.open_path(source)
                dlg=next(w for w in root.winfo_children() if isinstance(w,tk.Toplevel) and w.title()=="Loading recording")
                next(b for b in descendants(dlg) if isinstance(b,ttk.Button) and b["text"]=="Cancel").invoke()
                pump()
                self.assertIs(app.current,prior)
            finally:
                app.close()

    def test_explicit_clock_and_unavailable_output_retry(self):
        with tempfile.TemporaryDirectory() as temp,patch.dict(os.environ,LOCALAPPDATA=temp):
            root=tk.Tk()
            app=Studio(root)
            self.addCleanup(app.close)
            source=Path(temp)/"mouse.mat"
            original=np.array([0,.31,.8,1.3])
            savemat(source,dict(I=np.ones((4,5,4)),md={"time":original}))
            unavailable=Path(temp)/"unavailable"
            unavailable.write_text("file")
            def choose(parent,scan,project,last):
                return scan.mode,.25,unavailable/"mouse",None,"Custom interval"
            with patch("depyconfusion.studio.import_review",side_effect=choose),patch.object(io,"load",wraps=io.load) as reads, \
                 patch("tkinter.messagebox.askyesno",return_value=True),patch("tkinter.filedialog.askdirectory",return_value=temp):
                app.open_path(source)
                until=time.monotonic()+15
                while app.future and time.monotonic()<until:
                    root.update()
                    time.sleep(.01)
                self.assertIsNone(app.future)
                self.assertEqual(reads.call_count,1)
            np.testing.assert_array_equal(app.current.info["source_times_s"],original)
            np.testing.assert_allclose(app.current.time,[0,.25,.5,.75])
            self.assertEqual(app.project.folder,Path(temp)/"mouse")
