function studio=fusiRebaseMovedStudioFiles(studio)
% Update small path fields only; image arrays and save-queue state stay intact.
if ~isstruct(studio)||~isscalar(studio),return;end
resolved=containers.Map('KeyType','char','ValueType','char');
studio=fields(studio,resolved);
if isfield(studio,'meta')&&isstruct(studio.meta)&&isscalar(studio.meta),studio.meta=fields(studio.meta,resolved);end
if isfield(studio,'datasets')&&isstruct(studio.datasets)
    for name=fieldnames(studio.datasets)'
        d=studio.datasets.(name{1});if isstruct(d)&&isscalar(d),studio.datasets.(name{1})=fields(d,resolved);end
    end
end
end
function s=fields(s,resolved)
for name=fieldnames(s)'
    value=s.(name{1});
    if ~(ischar(value)&&isrow(value)||isstring(value)&&isscalar(value)),continue;end
    key=char(value);
    if isempty(regexp(key,'^([A-Za-z]:[\\/]|[\\/])|(^|[\\/])(RawData|AnalysedData)([\\/]|$)','once','ignorecase')),continue;end
    if ~isKey(resolved,key),resolved(key)=fusiFindMovedDataPath(key);end
    s.(name{1})=resolved(key);
end
end
