function folder=fusiRecordingStartFolder(studio)
% Prefer an explicitly configured raw root, then the current or last recording.
root=getenv('DECONFUSION_RAW_ROOT');
if isempty(root),root=getpref('deConfUSIon','rawRoot','');end
if ~isempty(root)
    root=fusiFindMovedDataPath(root);
    if isfolder(root)
        folder=fullfile(root,'MPI_Data');
        if ~isfolder(folder),folder=root;end
        return;
    end
end
if isstruct(studio) && isfield(studio,'loadedPath') && isfolder(studio.loadedPath)
    folder=studio.loadedPath;
    return;
end
folder=getpref('fusi_studio','lastLoadPath','');
if ~isfolder(folder),folder=pwd;end
end
