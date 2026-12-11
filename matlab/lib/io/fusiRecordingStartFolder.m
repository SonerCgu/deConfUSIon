function folder=fusiRecordingStartFolder(studio)
% Use an explicit raw root, then the active or last recording's folder.
configured={getenv('DECONFUSION_RAW_ROOT'),getpref('deConfUSIon','rawRoot','')};
for k=1:numel(configured)
    folder=rawFolder(configured{k});
    if ~isempty(folder),folder=preferMPIData(folder);return;end
end
recent={getpref('fusi_studio','lastLoadPath','')};
if isstruct(studio) && isfield(studio,'loadedPath')
    recent=[{studio.loadedPath} recent];
end
for k=1:numel(recent)
    folder=rawFolder(recent{k});
    if ~isempty(folder),return;end
end
% An unavailable last recording (e.g. a temporary folder) need not send
% the picker back to the installation directory.
roots=getpref('deConfUSIon','dataRoots',{});
if ischar(roots)||isstring(roots),roots=cellstr(roots);end
for k=1:numel(roots)
    folder=rawFolder(fullfile(roots{k},'RawData'));
    if ~isempty(folder),folder=preferMPIData(folder);return;end
end
folder=pwd;
end

function folder=rawFolder(folder)
if isempty(folder),return;end
folder=fusiFindMovedDataPath(folder);
normalized=strrep(folder,char(92),'/');
[start,stop]=regexp(normalized,'/AnalysedData(?=/|$)','once','ignorecase');
if ~isempty(start)
    root=strrep([normalized(1:start) 'RawData'],'/',filesep);
    relative=normalized(stop+1:end);
    candidate=strrep([strrep(root,char(92),'/') relative],'/',filesep);
    while ~isfolder(candidate) && numel(candidate)>numel(root)
        candidate=fileparts(candidate);
    end
    folder=candidate;
end
if ~isfolder(folder),folder='';end
end

function folder=preferMPIData(folder)
candidate=fullfile(folder,'MPI_Data');
if isfolder(candidate),folder=candidate;end
end
