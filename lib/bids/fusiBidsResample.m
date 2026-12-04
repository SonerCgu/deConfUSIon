function out=fusiBidsResample(data,targetTR)
% Explicit, non-extrapolating linear interpolation into a NEW dataset.
assert(isfield(data,'bids')&&isstruct(data.bids),'deConfUSIon:BidsData','Select a BIDS dataset.');
validateattributes(targetTR,{'numeric'},{'scalar','finite','positive'});
t=double(data.tsec(:));T=size(data.I,ndims(data.I));
assert(numel(t)==T&&all(isfinite(t))&&all(diff(t)>0),'deConfUSIon:BidsTiming','Invalid source timestamps.');
assert(targetTR<=min(diff(t))*(1+1e-5),'deConfUSIon:BidsResample', ...
 'Use a target interval no larger than the shortest acquired interval. This interpolation does not provide anti-alias filtering for downsampling.');
grid=t(1)+(0:floor((t(end)-t(1))/targetTR+1e-9))*targetTR;
grid=grid(grid<=t(end)+1e-9);assert(numel(grid)>=2,'deConfUSIon:BidsResample','The target grid has fewer than two samples.');
shape=size(data.I);A=reshape(data.I,[],T);B=zeros(size(A,1),numel(grid),'single');
block=max(1,floor(32*1024^2/(8*max(T,numel(grid)))));
for first=1:block:size(A,1)
 rows=first:min(size(A,1),first+block-1);
 B(rows,:)=single(interp1(t,double(A(rows,:)'),grid,'linear')');
end
out=data;shape(end)=numel(grid);out.I=reshape(B,shape);
for field={'PSC','bg','I1','deconfPscKey','deconfPscDatasetKey','baselineFrames','baselineWindowSec'}
 if isfield(out,field{1}),out=rmfield(out,field{1});end
end
out.sourceTsec=t';out.tsec=grid;out.TR=double(targetTR);out.regularSampling=true;
out.nVols=numel(grid);out.sampleSpanSec=grid(end)-grid(1);out.TotalTimeSec=out.nVols*out.TR;
out.TotalTimeMin=out.TotalTimeSec/60;out.totalTime=out.TotalTimeSec;out.totalTimeMin=out.TotalTimeMin;
out.resampling=struct('method','linear; no extrapolation','sourceTimeSec',t', ...
 'targetTRSec',targetTR,'sourceFrameCount',T,'targetFrameCount',numel(grid));
out.bids.importTR=out.TR;out.bids.isDerivative=true;out.bids.eventsTimeOriginUnchanged=true;
prior='';if isfield(data,'preprocessing'),prior=char(data.preprocessing);end
out.preprocessing=strtrim([prior ' bidsResampleLinear']);
end
