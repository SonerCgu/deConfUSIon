function p=fusiBidsProvenance(data,meta)
% Keep ordered analysis settings, without serializing movies or GUI handles.
p=struct('Software','deConfUSIon','AdapterVersion','BEP040-0.0.13-v1', ...
 'Created',datestr(now,30),'Dataset',compact(data,0),'Metadata',compact(meta,0));
end
function out=compact(in,depth)
if depth>7,out=struct('Omitted','Nested state beyond seven levels');return;end
if isstruct(in)
 if ~isscalar(in),out=struct('Class','struct','Size',size(in),'Omitted','Nonscalar state');return;end
 out=struct();names=fieldnames(in);
 for k=1:numel(names)
  name=names{k};
  if any(strcmp(name,{'I','PSC','bg','I1','bids','figure','allButtons'})),continue;end
  value=in.(name);
  if isnumeric(value)||islogical(value)
   if numel(value)<=4096,out.(name)=value;
   else,out.(name)=struct('Class',class(value),'Size',size(value),'Omitted','Large array');end
  elseif isstruct(value),out.(name)=compact(value,depth+1);
  elseif ischar(value)||isstring(value),out.(name)=value;
  elseif iscell(value)&&numel(value)<=128
   try,out.(name)=cellfun(@(v)compact(v,depth+1),value,'UniformOutput',false);catch,end
  elseif istable(value)&&height(value)<=128,out.(name)=table2struct(value);
  end
 end
elseif isnumeric(in)||islogical(in)||ischar(in)||isstring(in),out=in;
else,out=class(in);
end
end
