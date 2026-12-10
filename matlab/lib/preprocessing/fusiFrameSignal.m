function signal=fusiFrameSignal(I,indices,progress,rows)
% Finite full-volume means, with optional selection of changed frames.
n=size(I,ndims(I));
if nargin<2, indices=1:n; end
if nargin<3, progress=[]; end
flat=reshape(I,[],n);
if nargin<4, rows=1:size(flat,1); end
signal=nan(numel(indices),1);
chunk=max(1,floor(32*1024^2/(8*numel(rows))));
for first=1:chunk:numel(indices)
    last=min(numel(indices),first+chunk-1);
    block=double(flat(rows,indices(first:last)));
    valid=isfinite(block);
    block(~valid)=0;
    count=sum(valid,1);
    values=sum(block,1)./max(1,count);
    values(count==0)=NaN;
    signal(first:last)=values;
    if ~isempty(progress),progress(last/numel(indices));end
end
end
