function [I,onsets,sliceTimes,spacing,matrices] = fusiReadIconeus(file,progress)
% Read reconstructed Iconeus power without interpolation. Array order is depth, X, plane, time.
d=h5info(file,'/Data');sz=double(d.Dataspace.Size);
assert(numel(sz)==6 && sz(4)==1 && sz(6)>1,'deConfUSIon:IconeusLayout', ...
    'Expected a reconstructed time series with one block per pose.');
nx=sz(1);ny=sz(2);nz=sz(3);poses=sz(5);frames=sz(6);
voxel=h5read(file,'/acqMetaData/voxelsToProbe')';
pose=permute(h5read(file,'/acqMetaData/probeToLab'),[2 1 3]);
matrices=zeros(4,4,poses);
positions=zeros(1,poses);
for k=1:poses
    matrices(:,:,k)=pose(:,:,k)*voxel;
    basis=matrices(1:3,1:3,1);
    assert(norm(matrices(1:3,1:3,k)-basis,'fro')<1e-8,'Rotated poses require spatial reconstruction.');
    offset=basis\(matrices(1:3,4,k)-matrices(1:3,4,1));
    assert(max(abs(offset([1 3])))<=.05,'Off-axis poses require spatial reconstruction.');
    positions(k)=offset(2);
end
locations=(0:ny-1)'+positions;
[ordered,index]=sort(locations(:));steps=diff(ordered);step=1;
if ~isempty(steps)
    step=median(steps);
    assert(all(steps>0) && all(abs(steps-step)<=.03*step),'Acquired planes do not form a regular grid.');
end
times=reshape(double(h5read(file,'/acqMetaData/time')),poses,frames);
onsets=min(times,[],1);sliceTimes=times(ceil(index/ny),:);
assert(all(isfinite(times(:))) && all(all(diff(sliceTimes,1,2)>0)),'Invalid Iconeus acquisition timestamps.');
scale=sqrt(sum(basis.^2,1))*1e6;
spacing=[scale(3) scale(1) scale(2)*step];
I=zeros(nz,nx,numel(index),frames,'single');
for t=1:frames
    raw=h5read(file,'/Data',[1 1 1 1 1 t],[nx ny nz 1 poses 1]);
    planes=reshape(permute(raw,[3 1 2 5 4]),nz,nx,[]);
    I(:,:,:,t)=planes(:,:,index);
    if ~isempty(progress),progress(.04+.74*t/frames,'Reading Iconeus power Doppler volumes');end
end
end
