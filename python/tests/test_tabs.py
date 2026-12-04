import subprocess
import sys
import tempfile
import time
import tkinter as tk
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch
import numpy as np
from depyconfusion.studio import Studio
from depyconfusion.model import Scan, demo
from depyconfusion import processing as pp, analysis
from depyconfusion.signal_tabs import relative
from depyconfusion.desktop import SECTIONS


class Hub(unittest.TestCase):
    def setUp(self):
        self.root=tk.Tk()
        self.studio=Studio(self.root)
        self.addCleanup(self.studio.close)
        self.errors=[]
        self.studio.error=self.errors.append
        self.root.report_callback_exception=lambda t,v,b:self.errors.append(v)
        self.root.update()

    def pump(self,until,timeout=12):
        end=time.monotonic()+timeout
        while not until() and time.monotonic()<end:
            self.root.update()
            time.sleep(.015)
        self.assertTrue(until())
        self.root.update()
        self.assertEqual(self.errors,[])

    def test_dashboard_sizes_navigation_and_playback(self):
        s=self.studio
        if sys.platform=="win32":
            self.assertEqual(self.root.state(),"zoomed")
        self.assertEqual(len(SECTIONS),10)
        s.accept(demo(),reset=True)
        self.root.update()
        self.assertEqual(s.tabs.tabs(),(str(s.dashboard),))
        cards=[w for w in s.home.pick.master.master.winfo_children() if isinstance(w,tk.Canvas)]
        for size in ("1200x720","1530x920"):
            self.root.state("normal")
            self.root.geometry(size)
            self.root.update()
            self.assertLessEqual(np.ptp([c.winfo_height() for c in cards]),1)
            self.assertLessEqual(np.ptp([c.winfo_width() for c in cards]),1)
            self.assertGreaterEqual(cards[5].winfo_x()-cards[0].winfo_x()-cards[0].winfo_width(),24)
            for card in cards:
                header=card.find_withtag("heading")
                image,title=header
                self.assertEqual(card.type(image),"image")
                self.assertEqual(card.itemcget(title,"fill"),"#f7fbff")
                self.assertLess(card.bbox(image)[2],card.bbox(title)[0])
                self.assertLessEqual(card.bbox(title)[2],card.winfo_width())
        s.show_viewer()
        self.root.update()
        canvas=s.canvas.get_tk_widget()
        start=s.z.get()
        canvas.event_generate("<MouseWheel>",delta=120,x=100,y=100)
        self.root.update()
        self.assertEqual(s.z.get(),start-1)
        s.key(SimpleNamespace(key="right"))
        self.assertEqual(s.z.get(),start)
        s.play.invoke()
        self.pump(lambda:s.frame.get()>1)
        s.play.invoke()
        paused=s.frame.get()
        self.assertIsNone(s.play_timer)
        self.assertEqual(s.play["text"],"Play")
        s.replay()
        self.assertEqual(s.frame.get(),1)
        s.tabs.select(0)
        self.root.update()
        self.assertIsNone(s.play_timer)
        s.close_tab(s.viewer)
        self.assertEqual(s.tabs.tabs(),(str(s.dashboard),))
        s.show_viewer()
        self.assertEqual(s.tabs.select(),str(s.viewer))
        self.assertGreater(paused,1)

    def test_raw_scm_video_pinned_and_existing_psc(self):
        s=self.studio
        raw=demo()
        s.accept(raw,reset=True)
        scm=s.scm()
        self.pump(lambda:scm.job is None)
        for var,v in zip(scm.windows,(2,6,12,17)):
            var.set(str(v))
        scm.apply()
        self.pump(lambda:scm.job is None)
        known=pp.psc(raw,2,6)
        np.testing.assert_allclose(scm.map,analysis.signal_map(known,12,17),atol=.00005,rtol=1e-5,equal_nan=True)
        self.assertIs(s.current,raw)
        self.assertEqual(s.current.units,"power")
        video=s.show_video()
        self.pump(lambda:video.job is None)
        for var,v in zip(video.windows,(2,6)):
            var.set(str(v))
        video.apply()
        self.pump(lambda:video.job is None)
        np.testing.assert_allclose(video.values_at(1,20),known.image[:,:,1,20],atol=.00005,rtol=1e-5,equal_nan=True)
        z=video.z.get()
        video.canvas.get_tk_widget().event_generate("<MouseWheel>",delta=120,x=90,y=150)
        self.root.update()
        self.assertEqual(video.z.get(),max(z-1,1))
        video.play.invoke()
        self.pump(lambda:video.frame.get()>1)
        s.tabs.select(0)
        self.root.update()
        self.assertIsNone(video.timer)
        s.accept(known,label="PSC stage")
        self.assertEqual(s.tabs.index("current"),0)
        self.assertIs(video.scan,raw)
        self.assertIs(scm.scan,raw)
        self.assertEqual(len(s.datasets),2)
        derived=s.scm()
        self.pump(lambda:derived.job is None)
        for var,v in zip(derived.windows,(3,6,8,12)):
            var.set(str(v))
        derived.apply()
        self.pump(lambda:derived.job is None)
        expected=relative(analysis.signal_map(known,8,12),analysis.signal_map(known,3,6),"PSC")
        np.testing.assert_allclose(derived.map,expected,rtol=1e-6,equal_nan=True)
        s.close_tab(scm.page)
        self.assertFalse(scm.page.winfo_exists())
        self.assertTrue(video.page.winfo_exists())

    def test_live_roi_psc_is_mean_of_voxel_percentages(self):
        power=np.array([[[1,1,1,3],[10,10,10,12]]],dtype="f")
        scan=Scan(power,np.arange(4.),"Single slice","ROI example")
        s=self.studio
        s.accept(scan,reset=True)
        s.show_viewer()
        s.base_start.set("0")
        s.base_end.set("1")
        s.apply_viewer_baseline()
        self.assertFalse(any(line.get_visible() and line is not s.frame_marker for line in s.trace.lines))
        s.live.set(True)
        box=s.roi_box(0,0)
        np.testing.assert_allclose(s.viewer_psc_trace(0,box),[0,0,0,110])
        s.click(SimpleNamespace(inaxes=s.ax,xdata=0,ydata=0,button=1))
        self.assertIn("Live ROI",s.rois)
        np.testing.assert_allclose(s.trace.lines[0].get_ydata(),[0,0,0,110])

    def test_video_export_uses_the_open_tabs_dataset(self):
        s=self.studio
        scan=Scan(np.arange(5*6*12,dtype="f").reshape(5,6,12)+1,np.arange(12.),
                  "Single slice","Short recording")
        s.accept(scan,reset=True)
        tab=s.show_video()
        self.pump(lambda:tab.job is None)
        s.accept(demo(),reset=True)
        with tempfile.TemporaryDirectory() as temp:
            path=Path(temp)/"video.mp4"
            with patch("tkinter.filedialog.asksaveasfilename",return_value=str(path)):
                tab.export_video()
            self.pump(lambda:s.future is None)
            self.assertGreater(path.stat().st_size,300)
            import imageio_ffmpeg as ff
            movie=subprocess.run([ff.get_ffmpeg_exe(),"-v","info","-i",str(path),
                                  "-f","rawvideo","-pix_fmt","rgb24","pipe:1"],
                                 capture_output=True,check=True)
            self.assertIn(b"6x6",movie.stderr)
            self.assertEqual(len(movie.stdout),6*6*3*12)

    def test_viewer_defaults_display_controls_and_dataset_browser(self):
        s=self.studio
        data=np.ones((4,4,1100),np.float32)
        data[1:,1:]*=2
        data[:,:,1000:]*=10
        raw=Scan(data,np.arange(1100)*.32,"Single slice","Long recording")
        s.accept(raw,reset=True)
        s.show_viewer()
        np.testing.assert_array_equal(s.baseline_plane(0),data[:,:,0])
        initial=np.array(s.ax.images[0].get_array())
        s.gamma.set(2.)
        s.contrast.set(.5)
        s.grayscale.set("hot")
        s.draw(frame_only=True)
        np.testing.assert_allclose(s.ax.images[0].get_array(),(.5*initial)**2)
        self.assertEqual(s.ax.images[0].get_cmap().name,"hot")
        s.hist_eq.set(True)
        s.draw(frame_only=True)
        self.assertTrue(np.all(np.isfinite(s.ax.images[0].get_array())))
        s.accept(demo(),label="Another stage")
        self.assertTrue(s.home.pick["values"][0].startswith("Another stage"))
        with patch("depyconfusion.studio.choose_dataset",return_value=1) as choose:
            s.browse_datasets()
        self.assertEqual(len(choose.call_args.args[1]),2)
        self.assertEqual(choose.call_args.args[1][0][0],"Another stage")
        self.assertIs(s.current,raw)
        self.assertEqual(s.active_index,0)
