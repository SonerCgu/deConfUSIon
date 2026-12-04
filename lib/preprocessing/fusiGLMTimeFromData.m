function [t,source]=fusiGLMTimeFromData(data)
% Return only an explicitly matching recording clock; never resize timestamps.
t=[];source='No matching timestamp vector; scalar TR requires confirmation.';
if ~isstruct(data)||~isfield(data,'I'),return;end
n=size(data.I,ndims(data.I));
for name={'timeSeconds','tSec','timeSec','sourceTimeSeconds'}
 if isfield(data,name{1})
  value=data.(name{1});
  if isnumeric(value)&&isvector(value)&&numel(value)==n&&all(isfinite(value))&&all(diff(value)>0)
   t=double(value(:));source=['Explicit ' name{1} ' clock (seconds)'];return;
  end
 end
end
if isfield(data,'meta')&&isstruct(data.meta)&&isfield(data.meta,'rawMetadata')
 m=data.meta.rawMetadata;
 if isfield(m,'sourceTimestamps')&&isfield(m,'timestampScaleToSeconds')
  value=double(m.sourceTimestamps(:))*double(m.timestampScaleToSeconds);
  if numel(value)==n&&all(isfinite(value))&&all(diff(value)>0)
   t=value;source='Matching source timestamps with recorded conversion to seconds';
  end
 end
end
end
