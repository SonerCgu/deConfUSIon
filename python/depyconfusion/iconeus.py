"""Read reconstructed Iconeus multi-array HDF5 scans on their acquired plane grid."""
import h5py
import numpy as np


def read_scan(path, progress=None):
    with h5py.File(path, "r") as source:
        acquisition = source["acqMetaData"]
        data = source["Data"]
        if data.ndim != 6 or data.shape[2] != 1 or data.shape[0] < 2:
            raise ValueError("This reader requires a reconstructed time series with one block per pose.")
        frames, poses, _, depth, elements, width = data.shape
        transforms = np.asarray(acquisition["probeToLab"]).reshape(poses, 4, 4)
        matrices = transforms @ np.asarray(acquisition["voxelsToProbe"])
        basis = matrices[0, :3, :3]
        if not np.allclose(matrices[:, :3, :3], basis, rtol=1e-5, atol=1e-9):
            raise ValueError("Rotated probe poses require spatial reconstruction.")
        positions = np.linalg.solve(basis, (matrices[:, :3, 3] - matrices[0, :3, 3]).T).T
        if np.max(np.abs(positions[:, [0, 2]])) > 0.05:
            raise ValueError("Off-axis probe shifts require spatial reconstruction.")
        locations = positions[:, 1, None] + np.arange(elements)
        order = np.argsort(locations.ravel())
        steps = np.diff(locations.ravel()[order])
        if steps.size and (np.min(steps) <= 0 or not np.allclose(steps, np.median(steps), rtol=.03)):
            raise ValueError("The acquired planes do not form a regular grid.")
        times = np.asarray(acquisition["time"]).reshape(frames, poses)
        onsets = times.min(axis=1)
        slice_times = times[:, order // elements].T
        if not np.isfinite(times).all() or np.any(np.diff(slice_times, axis=1) <= 0):
            raise ValueError("Invalid acquisition timestamps in Iconeus scan.")
        image = np.empty((depth, width, order.size, frames), dtype=np.float32)
        for t in range(frames):
            block = data[t, :, 0].transpose(1, 3, 0, 2).reshape(depth, width, -1)
            image[..., t] = block[:, :, order]
            if progress:
                progress(.04 + .74*(t+1)/frames, "Reading Iconeus power Doppler volumes")
        scale = np.linalg.norm(basis, axis=0)*1e6
        spacing = [scale[2], scale[0], scale[1]*(np.median(steps) if steps.size else 1)]
        # Map (lateral, depth, plane) indices to lab millimetres.
        affine = np.eye(4)
        affine[:3, :3] = 1000*basis[:, [0, 2, 1]]
        affine[:3, 2] *= np.median(steps) if steps.size else 1
        affine[:3, 3] = 1000*(matrices[0, :3, 3] + basis[:, 1]*locations.min())
        return image, onsets, slice_times, spacing, matrices.tolist(), affine
