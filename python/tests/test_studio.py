import tempfile
import time
import unittest
from pathlib import Path
from unittest.mock import patch
import tkinter as tk
import numpy as np
from depyconfusion.model import demo
from depyconfusion.studio import Studio


class Desktop(unittest.TestCase):
    def test_modes_through_session_roundtrip(self):
        root=tk.Tk()
        root.withdraw()
        app=Studio(root)
        self.addCleanup(app.close)
        errors=[]
        app.error=errors.append
        def wait():
            until=time.monotonic()+30
            while app.future is not None and time.monotonic()<until:
                root.update()
                time.sleep(.02)
            self.assertIsNone(app.future)
            self.assertEqual(errors,[])
        with tempfile.TemporaryDirectory() as tmp,patch.dict("os.environ",LOCALAPPDATA=tmp):
            p=str(Path(tmp)/"session.npz")
            for mode in ("Single slice","Step motor","3D probe"):
                app.accept(demo(mode),reset=True)
                lo,hi=app.window_defaults()
                with patch.object(app,"ask",return_value=["Current recording",lo,lo+(hi-lo)*.2,1,0.,0,1.,0,0.]):
                    app.compute_psc()
                    wait()
                with patch.object(app,"ask",return_value=[lo+.4*(hi-lo),lo+.6*(hi-lo)]):
                    app.scm()
                app.draw_spec=(False,"Rectangle","Target",False,0)
                app.points=[(21,19),(28,26)]
                app.finish_draw()
                trace=app.roi_data()["Target"][1].copy()
                with patch("tkinter.filedialog.asksaveasfilename",return_value=p):
                    app.save_session()
                    wait()
                app.open_path(p)
                wait()
                self.assertEqual(app.current.mode,mode)
                self.assertEqual(app.current.units,"PSC")
                self.assertEqual(len(app.maps),1)
                self.assertIn("SCM",app.view.get())
                self.assertEqual(app.roivar.get(),"Target")
                np.testing.assert_array_equal(trace,app.roi_data()["Target"][1])
                self.assertTrue((Path(tmp)/"session.npz").is_file())
