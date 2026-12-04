function T=gaPairedInjectionInput(source,dose,subjects)
% Prepare editable metadata; scan identity is not an injection-order estimate.
n=height(source);if nargin<2||isempty(dose),dose=strings(n,1);end
assert(numel(dose)==n,'GroupAnalysis:InjectionInput','Dose labels and source rows must match.');
files=repmat("",n,1);if ismember('SourceFile',source.Properties.VariableNames),files=string(source.SourceFile);end
T=table(string(source.Animal),repmat("",n,1),string(source.FactorA),source.Value,nan(n,1),string(dose(:)),files, ...
 'VariableNames',{'Animal','Recording','Treatment','Value','InjectionNumber','Dose','SourceFile'});
for i=1:n
 candidates={char(files(i))};
 if nargin>=3&&size(subjects,1)==n
  candidates={text(subjects{i,6}),text(subjects{i,7}),text(subjects{i,8})};
 elseif ismember('SourceDataFile',source.Properties.VariableNames)
  candidates=[{char(source.SourceDataFile(i))} candidates];
 end
 identity=gaRecordingIdentity(candidates);
 if ~isempty(identity.scanID),T.Recording(i)=string(identity.key);
 elseif ~isempty(candidates{1})&&numel(candidates)>1,T.Recording(i)=string(candidates{1});end
end
if ismember('Recording',source.Properties.VariableNames),T.Recording=string(source.Recording);end
if ismember('InjectionNumber',source.Properties.VariableNames),T.InjectionNumber=source.InjectionNumber;end
end
function s=text(v),s='';if ~isempty(v),s=char(string(v));end,end
