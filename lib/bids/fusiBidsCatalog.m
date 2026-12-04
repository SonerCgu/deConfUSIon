function files=fusiBidsCatalog(root)
% Browse raw acquisitions, excluding sourcedata and derivatives by default.
assert(isfile(fullfile(root,'dataset_description.json')),'deConfUSIon:BidsRoot','Select the folder containing dataset_description.json.');
all=dir(fullfile(root,'sub-*','**','*.nii*'));files={};
for k=1:numel(all)
 file=fullfile(all(k).folder,all(k).name);b=fusiBidsPath(file);
 if isempty(b)||~strcmpi(b.root,root)||~strcmp(b.datatype,'fusi'),continue;end
 info=niftiinfo(file);
 if numel(info.ImageSize)>=4&&info.ImageSize(4)>=2,files{end+1}=file;end %#ok<AGROW>
end
files=sort(files);
end
