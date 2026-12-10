function folder=gaGroupAnalysisFolder(fallback)
% Start group lists, statistical setups and reports in the shared project folder.
folder=getpref('deConfUSIon','groupRoot','');
if isfolder(folder),return;end
if nargin>0&&~isempty(fallback)&&isfolder(fallback)
    folder=fallback;
else
    folder=pwd;
end
end
