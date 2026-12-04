function fusiBidsWriteTSV(file,T)
% BIDS missing values are n/a, including numeric NaN (not literal NaN).
assert(istable(T),'deConfUSIon:BidsTSV','Expected a table.');
fid=fopen(file,'w','n','UTF-8');assert(fid>=0,'deConfUSIon:BidsWrite','Cannot write %s',file);
c=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',strjoin(T.Properties.VariableNames,sprintf('\t')));
for row=1:height(T)
 values=cell(1,width(T));
 for col=1:width(T)
  column=T.(T.Properties.VariableNames{col});v=column(row,:);
  if iscell(v),v=v{1};end
  if isnumeric(v)||islogical(v)
   assert(isscalar(v),'deConfUSIon:BidsTSV','Each TSV value must be scalar.');
   if isnan(v),s='n/a';else,s=sprintf('%.17g',double(v));end
  else
   v=string(v);assert(isscalar(v),'deConfUSIon:BidsTSV','Each TSV value must be scalar.');
   if ismissing(v),s='n/a';else,s=char(v);end
  end
  assert(~any(ismember(s,[sprintf('\t') sprintf('\n') sprintf('\r')])),'deConfUSIon:BidsTSV','TSV values cannot contain tabs or line breaks.');
  values{col}=s;
 end
 fprintf(fid,'%s\n',strjoin(values,sprintf('\t')));
end
end
