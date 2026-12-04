function yes=fusiBidsIsProcessed(data)
% Conservative classification: processed results may never be exported as raw.
yes=false;
if isfield(data,'inputIsPSC')&&isequal(data.inputIsPSC,true),yes=true;end
if isfield(data,'bids')&&isstruct(data.bids)&&isfield(data.bids,'isDerivative')&&data.bids.isDerivative,yes=true;end
if isfield(data,'sourceDatasetKey')&&~isempty(data.sourceDatasetKey),yes=true;end
if isfield(data,'transformed')&&isequal(data.transformed,true),yes=true;end
if isfield(data,'preprocessing')&&~isempty(data.preprocessing)
 label=char(data.preprocessing);yes=yes||~any(strcmpi(strtrim(label),{'raw','none','unprocessed'}));
end
for key={'pcaStats','icaStats','imregdemons','driftStats','scrubbingStats','chop','temporalSmoothing','resampling'}
 if isfield(data,key{1})&&~isempty(data.(key{1})),yes=true;end
end
end
