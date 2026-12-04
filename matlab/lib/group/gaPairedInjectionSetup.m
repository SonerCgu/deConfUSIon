function varargout=gaPairedInjectionSetup(action,file,varargin)
% New opt-in setup files; restore metadata by source identity, never old values.
switch lower(action)
 case 'save'
  raw=varargin{1};pairs=varargin{2};options=varargin{3};endpoint=varargin{4};
  assert(~isfile(file)&&~isfolder(file),'GroupAnalysis:InjectionSetupExists','Choose a new setup filename; existing files are not overwritten.');
  pairedInjectionSetup=struct('version',1,'rawRows',raw,'pairSettings',pairs,'options',options,'endpoint',endpoint); %#ok<NASGU>
  parent=fileparts(file);if isempty(parent),parent=pwd;end
  staged=[tempname(parent) '.mat'];guard=onCleanup(@()cleanup(staged)); %#ok<NASGU>
  save(staged,'pairedInjectionSetup','-v7');
  assert(~isfile(file),'GroupAnalysis:InjectionSetupExists','The destination appeared during saving.');
  [ok,msg]=movefile(staged,file);assert(ok,'GroupAnalysis:InjectionSetup','%s',msg);
 case 'load'
  current=varargin{1};endpoint=varargin{2};loaded=load(file,'pairedInjectionSetup');
  assert(isfield(loaded,'pairedInjectionSetup')&&loaded.pairedInjectionSetup.version==1, ...
   'GroupAnalysis:InjectionSetup','This is not a paired-injection setup file.');
  saved=loaded.pairedInjectionSetup;old=saved.rawRows;
  assert(strcmp(saved.endpoint,endpoint)&&height(old)==height(current), ...
   'GroupAnalysis:InjectionSetupMismatch','Setup endpoint or source row count differs. Open the matching ROI analysis.');
  a=identity(current);b=identity(old);[found,index]=ismember(a,b);
  assert(all(found)&&numel(unique(index))==height(current)&&isequaln(current.Value,old.Value(index)), ...
   'GroupAnalysis:InjectionSetupMismatch','Setup sources/responses differ. Metadata were not applied; current responses are retained.');
  raw=current;
  for key={'Animal','Recording','Treatment','InjectionNumber','Dose'},name=key{1};raw.(name)=old.(name)(index,:);end
  options=saved.options;[pairs,~]=gaPairedInjectionPairs(raw,options);
  keys=table(lower(pairs.Animal),lower(pairs.Recording));previous=saved.pairSettings;
  oldKeys=table(lower(previous.Animal),lower(previous.Recording));[found,index]=ismember(keys,oldKeys);
  assert(all(found)&&height(pairs)==height(previous),'GroupAnalysis:InjectionSetupMismatch','Saved pair identities differ.');
  for key={'Include','InjectionNumber','Dose','TechnicalReason'},name=key{1};pairs.(name)=previous.(name)(index,:);end
  varargout={raw,pairs,options};
 otherwise,error('GroupAnalysis:InjectionSetup','Choose save or load.');
end
end
function keys=identity(T)
if ismember('SourceFile',T.Properties.VariableNames)&&all(strlength(T.SourceFile)>0)&&numel(unique(lower(T.SourceFile)))==height(T)
 keys=table(lower(replace(T.SourceFile,'\','/')),'VariableNames',{'Source'});
else
 keys=table(lower(T.Animal),lower(T.Recording),lower(T.Treatment),'VariableNames',{'Animal','Recording','Treatment'});
end
assert(height(unique(keys))==height(keys),'GroupAnalysis:InjectionSetupMismatch','Source identities are ambiguous; setup cannot be restored by row order.');
end
function cleanup(file),if isfile(file),delete(file);end,end
