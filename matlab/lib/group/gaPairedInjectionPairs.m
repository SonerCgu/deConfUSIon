function [P,audit]=gaPairedInjectionPairs(T,O)
% Match bilateral measurements by Animal AND recording, never by row order.
% Injection order and dose are separate metadata, not inferred from scan IDs.
if nargin<2,O=struct();end
assert(istable(T)&&all(ismember({'Animal','Recording','Treatment','Value'},T.Properties.VariableNames)), ...
 'GroupAnalysis:InjectionInput','Rows need Animal, Recording, Treatment and Value columns.');
assert(isnumeric(T.Value)&&isreal(T.Value)&&size(T.Value,2)==1,'GroupAnalysis:InjectionInput','Responses must be real numeric scalars.');
target=string(option(O,'Target','PACAP'));control=string(option(O,'Control','Control'));
assert(isscalar(target)&&isscalar(control)&&strlength(target)>0&&strlength(control)>0&&~strcmpi(target,control), ...
 'GroupAnalysis:InjectionGroups','Choose two different target and control labels.');
for key={'Animal','Recording','Treatment'}
 name=key{1};T.(name)=strtrim(string(T.(name)));
 assert(~any(ismissing(T.(name))|strlength(T.(name))==0),'GroupAnalysis:InjectionIdentity', ...
  'Every ROI row needs %s. Set the same recording ID for the target/control from one scan.',name);
end
selected=strcmpi(T.Treatment,target)|strcmpi(T.Treatment,control);
audit=struct('ignoredRows',find(~selected),'target',char(target),'control',char(control),'sourceRows',height(T));
rows=find(selected);assert(~isempty(rows),'GroupAnalysis:InjectionGroups','No rows match the chosen target/control labels.');
keys=table(lower(T.Animal(rows)),lower(T.Recording(rows)),'VariableNames',{'Animal','Recording'});
[~,first,index]=unique(keys,'stable');n=numel(first);r=rows(first);
P=table(true(n,1),T.Animal(r),T.Recording(r),nan(n,1),repmat("",n,1), ...
 nan(n,1),nan(n,1),nan(n,1),repmat("",n,1),repmat("",n,1),cell(n,1),cell(n,1),cell(n,1), ...
 'VariableNames',{'Include','Animal','Recording','InjectionNumber','Dose','Target','Control','Difference', ...
 'TechnicalReason','Status','ContributingRows','TargetRows','ControlRows'});
for i=1:n
 in=rows(index==i);a=in(strcmpi(T.Treatment(in),target));b=in(strcmpi(T.Treatment(in),control));
 P.TargetRows{i}=a';P.ControlRows{i}=b';P.ContributingRows{i}=in';
 assert(logical(option(O,'AverageROIs',false))||numel(a)<=1&&numel(b)<=1,'GroupAnalysis:InjectionDuplicates', ...
  'More than one ROI row for animal %s, recording %s, in a side. Resolve duplicates or explicitly select averaging within each scan/side.',P.Animal(i),P.Recording(i));
 if isempty(a)||isempty(b)
  P.Include(i)=false;P.Status(i)="incomplete pair";P.TechnicalReason(i)="Missing target or control measurement";
 elseif any(~isfinite(T.Value(in)))
  P.Include(i)=false;P.Status(i)="nonfinite response";P.TechnicalReason(i)="Nonfinite target/control response";
 else
  P.Target(i)=mean(T.Value(a));P.Control(i)=mean(T.Value(b));P.Difference(i)=P.Target(i)-P.Control(i);P.Status(i)="matched";
 end
 if ismember('InjectionNumber',T.Properties.VariableNames)
  values=T.InjectionNumber(in);values=values(isfinite(values));
  assert(numel(unique(values))<=1,'GroupAnalysis:InjectionMetadata','Injection numbers disagree within animal %s, recording %s.',P.Animal(i),P.Recording(i));
  if ~isempty(values),P.InjectionNumber(i)=values(1);end
 end
 if ismember('Dose',T.Properties.VariableNames)&&~isempty(a)
  doses=string(T.Dose(a));doses=doses(~ismissing(doses)&strlength(strtrim(doses))>0);
  if ~isempty(doses)
   parsed=arrayfun(@doseValue,doses);assert(numel(unique(parsed))==1,'GroupAnalysis:InjectionMetadata', ...
    'Target doses disagree within animal %s, recording %s.',P.Animal(i),P.Recording(i));
   [~,label]=gaTitration('parse',parsed(1));P.Dose(i)=string(label);
  end
 end
end
end
function d=doseValue(s),d=gaTitration('parse',char(s));end
function v=option(s,k,d),v=d;if isfield(s,k)&&~isempty(s.(k)),v=s.(k);end,end
