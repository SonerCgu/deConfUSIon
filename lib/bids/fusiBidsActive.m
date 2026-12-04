function [data,meta]=fusiBidsActive(fig)
% Resolve only the selected dataset; exporting never rewrites it.
s=guidata(fig);
assert(isstruct(s)&&isfield(s,'activeDataset')&&isfield(s.datasets,s.activeDataset), ...
 'deConfUSIon:BidsNoDataset','Load and select a dataset first.');
data=s.datasets.(s.activeDataset);meta=struct();if isfield(s,'meta'),meta=s.meta;end
if isfield(data,'isLazy')&&data.isLazy
 assert(isfield(data,'lazyFile')&&isfile(data.lazyFile),'deConfUSIon:BidsNoDataset','Saved analysis file is unavailable.');
 loaded=load(data.lazyFile,'newData');assert(isfield(loaded,'newData'),'deConfUSIon:BidsNoDataset','Expected a saved newData result.');
 data=loaded.newData;
end
end
