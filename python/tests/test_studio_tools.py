"""Regression checks for the MATLAB-style Studio tools."""
from pathlib import Path
from types import SimpleNamespace
import tempfile
import time
import tkinter as tk
import unittest
from unittest.mock import patch
import numpy as np
from scipy.io import savemat, loadmat
from depyconfusion import analysis, qc, adaptive_mask
from depyconfusion.mask_editor import MaskEditor
from depyconfusion.model import Scan
from depyconfusion.paths import Project
from depyconfusion.studio import Studio


class StudioTools(unittest.TestCase):
    def setUp(self):
        rng=np.random.default_rng(42)
        image=rng.uniform(1,4,(10,12,3,44)).astype("f")
        self.scan=Scan(image,np.arange(44)*.5,"3D probe","Recording with a long identifying name and a distinctive suffix")
        self.root=tk.Tk()
        self.studio=Studio(self.root)
        self.addCleanup(self.studio.close)
        self.errors=[]
        self.studio.error=self.errors.append
        self.root.report_callback_exception=lambda t,v,b:self.errors.append(v)
        self.studio.accept(self.scan,reset=True)

    def wait(self,condition):
        end=time.monotonic()+15
        while time.monotonic()<end:
            self.root.update()
            self.assertEqual(self.errors,[])
            if condition():
                return
            time.sleep(.025)
        self.fail("Studio operation timed out.")

    def test_qc_and_scm_auto_export_to_animal_folder(self):
        app=self.studio
        with tempfile.TemporaryDirectory() as temp:
            path=Path(temp)
            source=path/"1407_scan8.mat"
            project=Project(source,"1407_scan8",path/"AnalysedData")
            app.accept(self.scan,reset=True,project=project)
            app.qc(("Temporal",))
            self.wait(lambda:app.future is None)
            self.assertTrue((project.folder/"QC/raw/png/QC_temporal.png").is_file())
            scm=app.scm()
            self.wait(lambda:scm.map is not None)
            self.assertFalse(scm.line.get_visible())
            plane=np.zeros(self.scan.image.shape[:2],bool)
            plane[1:4,1:4]=True
            scm.marked[0,"Target"]=plane
            scm.export_regions()
            scm.save_figure()
            scm.export_ppt()
            self.assertEqual(len(list((project.folder/"ROI").rglob("*.txt"))),1)
            self.assertEqual(len(list((project.folder/"SCM/Images").glob("*.png"))),1)
            from pptx import Presentation
            deck=next((project.folder/"SCM/Series").glob("*.pptx"))
            self.assertEqual(len(Presentation(deck).slides),1)

    def test_automatic_scm_has_separate_target_control_windows(self):
        from depyconfusion.automatic_scm import search
        data=np.ones((8,12,2,14),np.float32)*10
        data[1:4,1:4,0,5:8]=14
        data[1:4,7:10,0,8:11]=12
        data[2:5,1:4,1,7:10]=16
        data[2:5,7:10,1,10:13]=13
        scan=Scan(data,np.arange(14.),"3D probe","Search test")
        left=np.zeros(data.shape[:2],bool)
        left[:,:6]=True
        roles={"Target":left,"Control":~left}
        limits={"Target":1,"Control":1}
        base=data[...,0]
        hits=search(scan,base,roles,range(2),(4,13),2,3,limits,baseline_window=(0,2))
        self.assertEqual([(m.z,m.x,m.start,m.score) for m in hits],[(1,1,7,60),(1,7,10,30)])
        shared=search(scan,base,roles,range(2),(4,13),2,3,limits,shared=True,baseline_window=(0,2))
        self.assertEqual(len({m.start for m in shared}),1)

    def test_doppler_refinement_follows_contour_independent_of_gain(self):
        y,x=np.ogrid[:70,:80]
        brain=((y-36)/22)**2+((x-40)/26)**2<1
        brain&=~(((x-53)/8)**2+((y-19)/8)**2<1)
        plane=np.where(brain,10.,.15)
        seed=((y-36)/24)**2+((x-40)/28)**2<1
        refined=adaptive_mask.refine_doppler_outline(plane,seed)
        self.assertLess(np.count_nonzero(refined^brain),.6*np.count_nonzero(seed^brain))
        np.testing.assert_array_equal(refined,adaptive_mask.refine_doppler_outline(40*plane+4,seed))
        self.assertLessEqual(len(adaptive_mask.editable_vertices(refined)),32)
        blank=np.zeros(seed.shape,bool)
        self.assertFalse(adaptive_mask.refine_doppler_outline(np.ones(seed.shape),blank).any())

    def test_editable_outline_can_apply_and_undo(self):
        editor=MaskEditor(self.studio)
        editor.masks["Brain"][2:8,2:9,0]=True
        editor.target.set("Overlay")
        editor.masks["Overlay"][3:7,3:8,0]=True
        before=editor.masks["Overlay"].copy()
        editor.z.set(1)
        popup=editor.refine_outline()
        self.root.update()
        def controls(pane):
            for widget in pane.winfo_children():
                yield widget
                yield from controls(widget)
        actions={w.cget("text"):w for w in controls(popup) if w.winfo_class()=="TButton"}
        actions["Draw new"].invoke()
        actions["Apply mask"].invoke()
        self.assertTrue(popup.winfo_exists())
        np.testing.assert_array_equal(editor.masks["Overlay"],before)
        actions["Reset outline"].invoke()
        actions["Apply mask"].invoke()
        self.assertFalse(popup.winfo_exists())
        self.assertTrue(editor.masks["Overlay"][:,:,0].any())
        editor.undo()
        np.testing.assert_array_equal(editor.masks["Overlay"],before)

    def test_doppler_rectangle_follows_native_volume_and_blank_slice(self):
        y,x,z=np.ogrid[:50,:60,:9]
        support=((x-30-z*.5)/19)**2+((y-24)/17)**2<1
        power=np.where(support,20,1).astype("f")
        power[:,:,4]=1
        power[3,:,:]=30
        seed,valid=adaptive_mask.doppler_envelope(power)
        bounds=adaptive_mask.slice_bounds(seed,valid)
        self.assertFalse(valid[4])
        self.assertTrue(np.all(np.isnan(bounds[4])))
        plain=adaptive_mask.geometric_mask(power.shape[:2],bounds[2],"Rectangle")
        inset=adaptive_mask.geometric_mask(power.shape[:2],bounds[2],"Rectangle",-2)
        self.assertGreater(plain.sum(),inset.sum())
        self.assertFalse(inset[3].any())

    def test_mask_drag_undo_separate_targets_and_mat_bundle(self):
        app=self.studio
        editor=MaskEditor(app)
        self.assertNotEqual(editor.page, app.viewer)
        ev=SimpleNamespace(inaxes=editor.ax,button=1,key=None,xdata=3.,ydata=3.)
        editor.brush.set(2)
        editor.press(ev)
        editor.move(SimpleNamespace(inaxes=editor.ax,xdata=9.,ydata=3.))
        editor.release(ev)
        self.assertTrue(editor.masks["Brain"][3,6,editor.plane])
        self.assertFalse(editor.masks["Overlay"].any())
        editor.target.set("Overlay")
        editor.fill(True)
        editor.undo()
        self.assertFalse(editor.masks["Overlay"].any())
        editor.use("Brain")
        self.assertTrue(app.mask[3,6,editor.plane])
        with tempfile.TemporaryDirectory() as tmp:
            p=Path(tmp)/"masks.mat"
            with patch("tkinter.filedialog.asksaveasfilename",return_value=str(p)):
                editor.save()
            bundle=loadmat(p)
            np.testing.assert_array_equal(bundle["brainMask"],app.mask)
            self.assertFalse(bundle["signalMask"].any())

    def test_adaptive_mask_outline_margin_and_hull(self):
        y,x=np.ogrid[:48,:56]
        seed=((y-23)/14)**2+((x-29)/20)**2<=1
        seed[(y<30)&(x>31)&(x<40)]=False
        seed[26,20]=False
        np.testing.assert_array_equal(adaptive_mask.fit_outline(seed,"Brain outline"),seed)
        smooth=adaptive_mask.fit_outline(seed,"Smoothed contour")
        self.assertTrue(smooth[26,20])
        hull=adaptive_mask.fit_outline(seed,"Convex hull")
        self.assertGreater(hull.sum(),seed.sum())
        expanded=adaptive_mask.fit_outline(seed,"Brain outline",margin=2)
        shrunk=adaptive_mask.fit_outline(seed,"Brain outline",margin=-2)
        self.assertTrue(expanded[seed].all())
        self.assertTrue(seed[shrunk].all())
        self.assertGreater(expanded.sum(),seed.sum())
        self.assertLess(shrunk.sum(),seed.sum())
        np.testing.assert_array_equal(adaptive_mask.fit_outline(seed,"Convex hull",margin=2,restriction=seed),seed)
        self.assertFalse(adaptive_mask.doppler_seed(np.ones(seed.shape)).any())
        self.assertTrue(adaptive_mask.doppler_seed(seed.astype(float)).any())

    def test_adaptive_mask_preview_preserves_unedited_slices_and_undo(self):
        editor=MaskEditor(self.studio)
        default=editor.auto_mask()
        self.assertIn("Rectangle",default.title())
        default.destroy()
        editor.target.set("Overlay")
        editor.auto_mask()
        self.root.update()
        default=next(w for w in editor.page.winfo_children() if isinstance(w,tk.Toplevel))
        self.assertIn("Ellipse",default.title())
        default.destroy()
        brain=editor.masks["Brain"]
        brain[2:8,2:9,0]=True
        brain[2:8,4:11,1]=True
        brain[2:4,6:9,0]=False
        editor.masks["Overlay"][3,6,2]=True
        initial=editor.masks["Overlay"].copy()
        editor.z.set(1)
        def widgets(w):
            for item in w.winfo_children():
                yield item
                yield from widgets(item)
        editor.brain_outline()
        self.root.update()
        popup=next(w for w in editor.page.winfo_children() if isinstance(w,tk.Toplevel))
        np.testing.assert_array_equal(editor.masks["Overlay"],initial)
        next(w for w in widgets(popup) if w.winfo_class()=="TButton" and w.cget("text")=="Cancel").invoke()
        np.testing.assert_array_equal(editor.masks["Overlay"],initial)
        editor.brain_outline()
        self.root.update()
        popup=next(w for w in editor.page.winfo_children() if isinstance(w,tk.Toplevel))
        next(w for w in widgets(popup) if w.winfo_class()=="TCheckbutton" and
             w.cget("text")=="Use existing brain mask as outline").invoke()
        scope=next(w for w in widgets(popup) if w.winfo_class()=="TCombobox" and w.get()=="Current slice")
        scope.set("All slices")
        margin=next(w for w in widgets(popup) if w.winfo_class()=="TSpinbox")
        margin.delete(0,"end")
        margin.insert(0,"-1")
        next(w for w in widgets(popup) if w.winfo_class()=="TButton" and w.cget("text")=="Apply mask").invoke()
        for z in range(2):
            expected=adaptive_mask.fit_outline(brain[:,:,z],"Brain outline",margin=-1)
            np.testing.assert_array_equal(editor.masks["Overlay"][:,:,z],expected)
        np.testing.assert_array_equal(editor.masks["Overlay"][:,:,2],initial[:,:,2])
        editor.undo()
        np.testing.assert_array_equal(editor.masks["Overlay"],initial)
        self.assertEqual(self.errors,[])

    def test_lightsuite_nested_export_scm_trace_and_atlas_fc(self):
        app=self.studio
        raw=self.scan.image
        labels=np.ones(raw.shape[:3],np.int16)
        labels[:,6:]=2
        with tempfile.TemporaryDirectory() as tmp:
            folder=Path(tmp)/"Registration"/"Exports"
            folder.mkdir(parents=True)
            savemat(folder/"LightSuite_Native_Regions.mat",
                    dict(atlasRegionLabels3D=labels,atlasInfoRegions=dict(acr=["VISp","MOs"])))
            savemat(folder/"LightSuite_Native_Backgrounds.mat",dict(vascularImage=raw.mean(-1)))
            atlas=app.read_lightsuite(tmp,"Affine + B-spline","Vascular",labels.shape)
            self.assertEqual(atlas[2],{1:"VISp",2:"MOs"})
        tool=app.scm()
        self.wait(lambda:tool.job is None)
        tool.install_atlas(*atlas)
        self.wait(lambda:tool.job is None)
        tool.roi=(4,4)
        tool.select_region()
        self.assertEqual(tool.reg_name,"VISp")
        self.assertTrue(np.isfinite(tool.line.get_ydata()).all())
        tool.mark_roi()
        self.assertEqual(len(tool.marked),1)
        with tempfile.TemporaryDirectory() as tmp:
            path=Path(tmp)/"VISp.txt"
            measurements=Path(tmp)/"measurements.csv"
            with patch("tkinter.filedialog.asksaveasfilename",return_value=str(path)):
                tool.export_trace()
            app.group_workspace()
            self.assertIn("Group Analysis",app.tabs.tab(app.tabs.select(),"text"))
            fields=["Mouse01","Control","Scan01","VISp","","Target",1,2.,5.,"Mean"]
            with patch.object(app,"ask",return_value=fields),patch("tkinter.filedialog.askopenfilenames",return_value=(str(path),)),patch("tkinter.filedialog.asksaveasfilename",return_value=str(measurements)):
                app.measure_group()
            self.assertIn("Mouse01,Control,Scan01,VISp",measurements.read_text())
        tool.clear_regions()
        self.assertEqual(tool.marked_artists,[])
        app.labels,app.anatomy,app.atlas_names,_=atlas
        app.matrix()
        self.wait(lambda:app.future is None)
        self.assertIn("Atlas functional connectivity",app.tabs.tab(app.tabs.select(),"text"))

    def test_verified_stage_and_publication_flag(self):
        app=self.studio
        self.assertIn("…",app.pick.get())
        self.assertIn("suffix",app.pick.get())
        with tempfile.TemporaryDirectory() as tmp:
            project=Project(Path(tmp)/"recording.mat","recording",Path(tmp)/"analysis")
            project.prepare()
            app.accept(self.scan,reset=True,project=project)
            app.processed("Verified check",lambda:self.scan)
            self.wait(lambda:app.future is None)
            self.assertTrue(app.stage_files[1].is_file())
            self.assertTrue(app.save_badge.get().endswith("verified"))
            with patch.object(app,"ask",return_value=["Yes","reviewed"]):
                app.publication_ready()
            self.assertIn("Note: reviewed",(project.folder/"PUBLICATION_READY_YES.txt").read_text())

    def test_named_scan_and_processing_setup_popups(self):
        app=self.studio
        with tempfile.TemporaryDirectory() as tmp:
            source=Path(tmp)/"20261102_B6J_1407_scan08_20261102_152201.mat"
            source.touch()
            project=Project(source,"1407_scan8",Path(tmp)/"analysis")
            app.accept(self.scan,reset=True,project=project,label=source.stem)
            self.assertRegex(app.home.pick.get(),r"^1407_scan8_raw \| \d\d/\d\d/\d\d$")
            self.assertIn("1407",app.animal_badge.get())
            self.assertIn("SCAN  /  8",app.active_badge.get())
        app.accept(self.scan,reset=True)
        for method,title in ((app.filter_data,"Temporal Filtering Setup"),
                             (app.temporal_setup,"Temporal Interpolation"),
                             (app.advanced_drift,"Signal Drift Compensation"),
                             (app.decompose,"Choose decomposition mode")):
            seen=[]
            def cancel_popup():
                for widget in self.root.winfo_children():
                    if isinstance(widget,tk.Toplevel):
                        seen.append(widget.title())
                        widget.destroy()
            self.root.after(200,cancel_popup)
            method()
            self.assertIn(title,seen)
            self.assertEqual(app.tabs.select(),str(app.dashboard))
        with patch("depyconfusion.processing_dialogs.choices",return_value="PCA"):
            app.decompose()
        self.wait(lambda:app.future is None)
        self.assertIn("PCA components",app.tabs.tab(app.tabs.select(),"text"))
        for mode,method in (("Frame rejection","reject_frames"),("Scrubbing","scrub"),("Despiking","despike")):
            with patch("depyconfusion.processing_dialogs.choices",return_value=mode),patch.object(app,method) as called:
                app.motion()
                called.assert_called_once()

    def test_hover_roi_click_and_remove_in_viewer_and_scm(self):
        app=self.studio
        app.show_viewer()
        app.live.set(True)
        def click(ax,button,x,y):
            return SimpleNamespace(inaxes=ax,button=button,xdata=x,ydata=y)
        app.click(click(app.ax,1,3,4))
        app.click(click(app.ax,1,8,4))
        self.assertEqual(len(app.rois),2)
        app.click(click(app.ax,3,8,4))
        self.assertEqual(list(app.rois),["Live ROI"])
        scm=app.scm()
        self.wait(lambda:scm.job is None)
        scm.click(click(scm.ax,1,3,4))
        scm.click(click(scm.ax,1,8,4))
        self.assertEqual(len(scm.marked),2)
        scm.click(click(scm.ax,3,8,4))
        self.assertEqual(len(scm.marked),1)
        self.assertTrue(any("ROI (4, 5)" in key[1] for key in scm.marked))

    def test_scm_live_windows_hover_colors_and_automatic_roi(self):
        app=self.studio
        scm=app.scm()
        self.wait(lambda:scm.job is None)
        scm.range_inputs["Baseline window (s)"].set("1–4")
        scm.range_inputs["Signal window (s)"].set("8-12")
        self.wait(lambda:scm.applied==(1.,4.,8.,12.))
        with patch.object(app,"ask",return_value=[3,"Increase","Both"]):
            scm.automatic_peak()
        self.assertEqual(len(scm.marked),1)
        scm.roi_width.set(2)
        scm.click(SimpleNamespace(inaxes=scm.ax,button=1,xdata=3.,ydata=4.))
        self.assertEqual(len(scm.marked),2)
        colors=[item.get_color() for item in scm.marked_artists if hasattr(item,"get_color")]
        self.assertEqual(len(set(colors)),2)
        lines=[id(item) for item in scm.marked_artists]
        with patch.object(scm,"render",wraps=scm.render) as render:
            scm.hover(SimpleNamespace(inaxes=scm.ax,xdata=6.,ydata=4.))
            self.wait(lambda:scm.hover_timer is None)
            render.assert_not_called()
        self.assertEqual(lines,[id(item) for item in scm.marked_artists])
        self.assertTrue(scm.hover_trace.line.get_visible())
        scm.flip_hover()
        self.assertFalse(scm.hover_trace.line.get_visible())
        self.assertTrue(all(x.get_visible() for x in scm.trace.spines.values()))

    def test_matlab_fixed_protocol_coordinates_and_psc(self):
        from depyconfusion.fixed_protocol import protocol_curves
        from depyconfusion.signal_tabs import relative
        protocol={"name":"Test","referenceSizeYXZ":[10,12,3],"roiSizeYX":[2,4],
                  "targetXYZ":[4,4,2],"controlXYZ":[9,4,2],"baselineSec":[0.,3.],"signalSec":[5.,9.]}
        marks,curves=protocol_curves(protocol,self.scan,relative)
        roi=marks[(1,"Target")]
        points=np.argwhere(roi)
        np.testing.assert_array_equal(points.min(0),[3,2])
        np.testing.assert_array_equal(points.max(0),[4,5])
        values=self.scan.image[:,:,1,:][roi]
        baseline=values[:,:7].mean(axis=1,keepdims=True)
        np.testing.assert_allclose(curves[1,"Target"][1],np.mean(100*(values-baseline)/baseline,axis=0),atol=2e-5)

    def test_video_volume_and_atlas_route(self):
        app=self.studio
        scm=app.scm()
        self.wait(lambda:scm.job is None)
        app.accept(self.scan.derive(self.scan.image.copy(),"Different stage"),label="Other stage")
        video=app.open_tool("Video GUI",scm)
        self.wait(lambda:video.job is None)
        self.assertIs(video.scan,self.scan)
        page=video.surface()
        self.assertIn("3D Model",app.tabs.tab(page,"text"))
        self.wait(lambda:True)
        with patch("depyconfusion.processing_dialogs.choices",side_effect=["LightSuite (beta)","Import native exports"]) as choose, patch.object(app,"lightsuite") as load:
            app.atlas_registration()
        load.assert_called_once()
        self.assertEqual(choose.call_args.kwargs["default"],"MATLAB LightSuite")

    def test_video_opens_mask_editor_on_its_own_recording(self):
        app=self.studio
        video=app.show_video()
        self.wait(lambda:video.job is None)
        other=self.scan.derive(self.scan.image.copy(),"Different stage")
        app.accept(other,label="Different stage")
        editor=MaskEditor(app,video)
        self.assertIs(editor.scan,self.scan)
        editor.masks["Overlay"][:,:,editor.plane]=True
        editor.use("Overlay")
        self.wait(lambda:video.job is None)
        self.assertTrue(video.mask[:,:,editor.plane].all())
        self.assertIsNone(app.overlay_mask)
        self.assertEqual(app.tabs.select(),str(video.page))

    def test_diagnostics_and_subtract_reviewed_basis(self):
        result=qc.measure(self.scan,None,qc.MODULES)
        for module in qc.MODULES:
            self.assertGreaterEqual(len(qc.plot(module,result,self.scan).axes),2,module)
        for method in ("PCA","ICA"):
            _,review=analysis.components(self.scan,method,3,scope="Selected slice",z=1,review_only=True)
            actual=analysis.apply_components(self.scan,method,review,[2],"Selected slice",True)
            expected=analysis.components(self.scan,method,3,[2],scope="Selected slice",z=1)[0]
            np.testing.assert_allclose(actual.image,expected.image,atol=2e-6)


if __name__=="__main__":
    unittest.main()
