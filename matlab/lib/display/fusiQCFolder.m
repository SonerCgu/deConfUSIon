function folder=fusiQCFolder(root,operation,run)
% One project-relative location for diagnostic figures and report data.
if nargin<3||isempty(run),run=datestr(now,'yyyymmdd_HHMMSS_FFF');end
if isempty(root),root=pwd;end
run=regexprep(char(run),'[^a-zA-Z0-9._-]+','_');
run=regexprep(run,'^[._-]+|[._-]+$','');
if isempty(run),run='recording';end
folder=fullfile(root,'QC','MATLAB',operation,run);
end
