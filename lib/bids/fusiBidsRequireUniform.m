function fusiBidsRequireUniform(data)
% Existing analyses use one TR. Never replace BIDS irregular timing silently.
if ~isfield(data,'bids')||~isstruct(data.bids)||~isfield(data.bids,'specification'),return;end
assert(isfield(data,'tsec')&&numel(data.tsec)==size(data.I,ndims(data.I)), ...
 'deConfUSIon:BidsTiming','BIDS timestamps no longer match the selected result.');
dt=diff(double(data.tsec(:)));tr=median(dt);
assert(all(dt>0)&&max(abs(dt-tr))<=max(1e-6,tr*1e-5), ...
 'deConfUSIon:BidsIrregularAnalysis', ...
 'This BIDS scan has irregular acquisition times. Use BIDS > Resample to uniform timing before running Studio analyses. The original samples remain available.');
end
