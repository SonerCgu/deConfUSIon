function [value,files]=fusiBidsSidecar(b,suffix,extension)
% Apply BIDS inheritance from root to run, retaining unknown metadata fields.
if nargin<2,suffix=b.suffix;end
if nargin<3,extension='.json';end
folders={fileparts(b.file)};
while ~strcmpi(folders{end},b.root)
 next=fileparts(folders{end});assert(~isempty(next),'deConfUSIon:BidsRoot','Invalid dataset root.');
 folders{end+1}=next; %#ok<AGROW>
end
folders=fliplr(folders);files={};value=struct();
for d=1:numel(folders)
 candidates=dir(fullfile(folders{d},['*' suffix extension]));matches={};
 for k=1:numel(candidates)
  name=candidates(k).name;stem=name(1:end-numel(extension));parts=strsplit(stem,'_');
  if ~strcmp(parts{end},suffix),continue;end
  applies=true;
  for j=1:numel(parts)-1
   t=regexp(parts{j},'^([a-z]+)-([A-Za-z0-9+]+)$','tokens','once');
   if isempty(t)||~isfield(b.entities,t{1})||~strcmp(b.entities.(t{1}),t{2}),applies=false;break;end
  end
  if applies,matches{end+1}=fullfile(folders{d},name);end %#ok<AGROW>
 end
 assert(numel(matches)<=1,'deConfUSIon:BidsInheritance', ...
  'More than one applicable %s%s file at the same level: %s',suffix,extension,folders{d});
 if isempty(matches),continue;end
 files{end+1}=matches{1}; %#ok<AGROW>
 if strcmp(extension,'.json')
  next=jsondecode(fileread(matches{1}));
  assert(isstruct(next)&&isscalar(next),'deConfUSIon:BidsJSON','Sidecar must contain a JSON object: %s',matches{1});
  names=fieldnames(next);for j=1:numel(names),value.(names{j})=next.(names{j});end
 end
end
end
