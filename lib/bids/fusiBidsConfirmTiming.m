function data=fusiBidsConfirmTiming(data,chosenTR)
% A scalar GUI override cannot replace recorded BIDS acquisition timestamps.
if ~isfield(data,'bids')||~isstruct(data.bids)||~isfield(data.bids,'importTR'),return;end
tr=data.bids.importTR;
assert(abs(chosenTR-tr)<=max(1e-9,tr*1e-6),'deConfUSIon:BidsTimingOverride', ...
 'BIDS acquisition timing is preserved. Keep its recorded TR/median interval; use BIDS > Resample to change the sampling grid explicitly.');
end
