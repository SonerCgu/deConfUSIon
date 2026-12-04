function b=fusiBidsPath(file)
% Recognize fUSI-BIDS paths without changing generic NIfTI/MAT imports.
b=[];file=char(file);[folder,name,ext]=fileparts(file);
if strcmpi(ext,'.gz'),[~,name,ext]=fileparts(name);end
if ~strcmpi(ext,'.nii'),return;end
[parent,datatype]=fileparts(folder);
if ~any(strcmp(datatype,{'fusi','angio'})),return;end
[ok,location]=fileattrib(file);
if ok
 file=location.Name;[folder,~,~]=fileparts(file);[parent,datatype]=fileparts(folder);
end
tokens=strsplit(name,'_');suffix=tokens{end};
if ~any(strcmp(suffix,{'pwd','timeseries'}))||~startsWith(name,'sub-'),return;end
entities=struct();
for k=1:numel(tokens)-1
 t=regexp(tokens{k},'^([a-z]+)-([A-Za-z0-9+]+)$','tokens','once');
 assert(~isempty(t),'deConfUSIon:BidsName','Invalid BIDS entity: %s',tokens{k});
 assert(~isfield(entities,t{1}),'deConfUSIon:BidsName','Repeated BIDS entity: %s',t{1});
 entities.(t{1})=t{2};
end
root=parent;
while ~isfile(fullfile(root,'dataset_description.json'))
 next=fileparts(root);
 if isempty(next)||strcmp(next,root)
  error('deConfUSIon:BidsRoot','A fUSI-BIDS file needs a dataset_description.json in its dataset root.');
 end
 root=next;
end
[~,a]=fileattrib(root);root=a.Name;
b=struct('root',root,'file',file,'stem',name,'datatype',datatype,'suffix',suffix, ...
 'entities',entities,'specification','BEP040 draft 0.0.13');
end
