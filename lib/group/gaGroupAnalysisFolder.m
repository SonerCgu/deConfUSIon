function folder=gaGroupAnalysisFolder(fallback)
% Start group lists, statistical setups and reports in the shared project folder.
folder='Z:\fUS\Project_PACAP_AVATAR_SC\Group_Analysis';
if isfolder(folder),return;end
if nargin>0&&~isempty(fallback)&&isfolder(fallback)
    folder=fallback;
else
    folder=pwd;
end
end
