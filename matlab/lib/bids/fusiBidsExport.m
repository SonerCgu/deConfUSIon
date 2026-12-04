function report=fusiBidsExport(data,meta,destination,options)
% Export one scan, optionally adding new runs to a deConfUSIon export dataset.
% Existing scan files are never overwritten. Original MAT/source files stay put.
deConfUSIon_setup();if nargin<2||isempty(meta),meta=struct();end
if nargin<4,options=struct();end
assert(isstruct(data)&&isfield(data,'I')&&isreal(data.I)&&~isempty(data.I), ...
 'deConfUSIon:BidsData','Export requires a reconstructed real-valued image array.');
assert(all(isfinite(data.I(:))),'deConfUSIon:BidsData','Resolve nonfinite image values before export; they are never silently replaced.');
destination=char(destination);assert(~isempty(destination),'deConfUSIon:BidsPath','Choose an export dataset folder.');
[parent,leaf]=fileparts(destination);if isempty(parent),parent=pwd;destination=fullfile(parent,leaf);end
assert(isfolder(parent),'deConfUSIon:BidsPath','The export parent folder must exist.');
derived=fusiBidsIsProcessed(data);
if isfield(options,'Derivative')
 assert(~derived||logical(options.Derivative),'deConfUSIon:BidsRaw','An analysed dataset cannot be exported as raw.');
 derived=logical(options.Derivative);
end
datatype=get(options,'Datatype','fusi');assert(any(strcmp(datatype,{'fusi','angio'})),'deConfUSIon:BidsDatatype','Choose fusi or angio.');
signal=get(options,'SignalType','PowerDoppler');
assert(any(strcmp(signal,{'PowerDoppler','PercentSignalChange'})),'deConfUSIon:BidsSignal','Unsupported signal representation.');
if strcmp(signal,'PercentSignalChange'),derived=true;end
suffix='pwd';if strcmp(signal,'PercentSignalChange'),suffix='timeseries';end
entities=struct();names={'sub','ses','task','acq','proc','run','chunk'};
for k=1:numel(names)
 name=names{k};value=get(options,name,'');
 if isnumeric(value)&&isscalar(value),value=num2str(value);end
 if isstring(value)&&isscalar(value),value=char(value);end
 if ~isempty(value)
  assert(ischar(value)&&~isempty(regexp(value,'^[A-Za-z0-9+]+$','once')), ...
   'deConfUSIon:BidsName','%s must be an alphanumeric BIDS label.',name);
  if any(strcmp(name,{'run','chunk'})),assert(~isempty(regexp(value,'^\d+$','once')),'deConfUSIon:BidsName','%s must be an integer.',name);end
  entities.(name)=value;
 end
end
assert(isfield(entities,'sub'),'deConfUSIon:BidsName','A subject label is required.');
m=struct();b=[];if isfield(data,'bids')&&isstruct(data.bids)&&isfield(data.bids,'metadata'),b=data.bids;m=b.metadata;end
if isfield(options,'Metadata')
 extra=options.Metadata;assert(isstruct(extra)&&isscalar(extra),'deConfUSIon:BidsJSON','Metadata must be a scalar struct.');
 keys=fieldnames(extra);for k=1:numel(keys),m.(keys{k})=extra.(keys{k});end
end
if strcmp(datatype,'fusi')
 assert(isfield(entities,'task'),'deConfUSIon:BidsTask','Functional export requires task.');
 m.TaskName=get(options,'TaskName',get(m,'TaskName',entities.task));
 assert(strcmp(regexprep(m.TaskName,'[^A-Za-z0-9]',''),entities.task),'deConfUSIon:BidsTask','TaskName and task label disagree.');
 T=size(data.I,ndims(data.I));assert(T>=2,'deConfUSIon:BidsData','Functional export requires at least two time points.');
 tr=get(data,'TR',NaN);assert(isfinite(tr)&&isscalar(tr)&&tr>0,'deConfUSIon:BidsTiming','A positive current TR is required.');
 times=(0:T-1)*tr;
 if isfield(data,'tsec'),times=double(data.tsec(:)');end
 assert(numel(times)==T&&all(isfinite(times))&&all(diff(times)>0),'deConfUSIon:BidsTiming','Current timestamps must match the image series.');
 dt=diff(times);regular=max(abs(dt-median(dt)))<=max(1e-6,median(dt)*1e-5);
 preserveSourceVolumeTiming=~derived&&~isempty(b)&&isfield(b.metadata,'VolumeTiming')&& ...
  isfield(b,'sourceTsec')&&isequal(times,b.sourceTsec);
 if preserveSourceVolumeTiming
  m=remove(m,{'RepetitionTime','DelayTime'});m.VolumeTiming=b.timing.volumeOnsetsSec;
 elseif regular
  assert(abs(tr-median(dt))<=max(1e-6,tr*1e-5),'deConfUSIon:BidsTiming','Current TR and timestamps disagree.');
  m=remove(m,{'VolumeTiming','FrameAcquisitionDuration'});m.RepetitionTime=tr;
 else
  m=remove(m,{'RepetitionTime','DelayTime'});m.VolumeTiming=times-times(1);
  if ~derived&&~isempty(b)&&isfield(b,'sourceTsec')&&isequal(times,b.sourceTsec)
   m.VolumeTiming=b.timing.volumeOnsetsSec; % Preserve the original acquisition origin.
  end
  assert(isfield(m,'SliceTiming')||isfield(m,'FrameAcquisitionDuration'), ...
   'deConfUSIon:BidsTiming','Irregular timing needs a known FrameAcquisitionDuration or SliceTiming.');
 end
 if ndims(data.I)==3,V=permute(reshape(data.I,size(data.I,1),size(data.I,2),1,T),[2 1 3 4]);
 elseif ndims(data.I)==4,V=permute(data.I,[2 1 3 4]);
 else,error('deConfUSIon:BidsData','Expected [Y X T] or [Y X Z T].');end
else
 assert(ndims(data.I)<=3,'deConfUSIon:BidsData','Angiography export requires a static [Y X Z] image.');
 V=permute(data.I,[2 1 3]);tr=1;
 m=remove(m,{'RepetitionTime','VolumeTiming','SliceTiming','FrameAcquisitionDuration','DelayTime','DelayAfterTrigger','SliceEncodingDirection'});
end
if ~derived
 assert(~any(V(:)<0),'deConfUSIon:BidsRaw','Raw power Doppler values cannot be negative; use a derivative for normalized/processed signals.');
end
if derived
 entities.desc=get(options,'desc','preproc');
 assert(~isempty(regexp(entities.desc,'^[A-Za-z0-9+]+$','once')),'deConfUSIon:BidsName','Invalid derivative description.');
end
parts={};for key=[names {'desc'}],if isfield(entities,key{1}),parts{end+1}=[key{1} '-' entities.(key{1})];end,end %#ok<AGROW>
stem=[strjoin(parts,'_') '_' suffix];relative=['sub-' entities.sub];
if isfield(entities,'ses'),relative=fullfile(relative,['ses-' entities.ses]);end
relative=fullfile(relative,datatype);scanRelative=fullfile(relative,[stem '.nii.gz']);
description=struct('Name',get(options,'DatasetName',leaf),'BIDSVersion','1.11.2', ...
 'DatasetType','raw','BEP040Version','0.0.13','GeneratedBy',struct('Name','deConfUSIon','Version','BEP040-adapter-1'));
if derived,description.DatasetType='derivative';end
species=get(options,'Species','n/a');assert(ischar(species)&&~contains(species,{sprintf('\t'),sprintf('\n'),sprintf('\r')}),'deConfUSIon:BidsParticipant','Invalid species value.');
participants=table(string(['sub-' entities.sub]),string(species),'VariableNames',{'participant_id','species'});
oldDescription='';oldParticipants='';existing=isfolder(destination);
if existing
 descriptor=fullfile(destination,'dataset_description.json');
 assert(isfile(descriptor),'deConfUSIon:BidsDestination','Choose a new folder or a dataset exported by deConfUSIon.');
 oldDescription=fileread(descriptor);present=jsondecode(oldDescription);
 assert(isfield(present,'GeneratedBy')&&any(strcmp({present.GeneratedBy.Name},'deConfUSIon'))&& ...
  isfield(present,'BEP040Version')&&strcmp(present.BEP040Version,'0.0.13'), ...
  'deConfUSIon:BidsDestination','Appending is limited to deConfUSIon-created BEP040 0.0.13 exports.');
 assert(strcmp(present.DatasetType,description.DatasetType),'deConfUSIon:BidsDestination','Raw and derivative datasets need separate export roots.');
 description=present;
 participantFile=fullfile(destination,'participants.tsv');
 assert(isfile(participantFile),'deConfUSIon:BidsParticipant','Existing export is missing participants.tsv.');
 oldParticipants=fileread(participantFile);
 old=readtable(participantFile,'FileType','text','Delimiter','\t','TextType','string','VariableNamingRule','preserve');
 row=find(string(old.participant_id)==participants.participant_id);
 if ~isempty(row)
  previous=string(old.species(row));previous(ismissing(previous)|previous=="NaN")="n/a";
  assert(isscalar(row)&&previous==participants.species,'deConfUSIon:BidsParticipant','Conflicting species for this subject.');
  participants=old;
 else,participants=[old;participants];end
end
stage=tempname(parent);mkdir(stage);cleanup=onCleanup(@()discard(stage,parent)); %#ok<NASGU>
folder=fullfile(stage,relative);mkdir(folder);
writeJSON(fullfile(stage,'dataset_description.json'),description);
fusiBidsWriteTSV(fullfile(stage,'participants.tsv'),participants);
original=[];
if isfield(options,'NiftiHeader'),original=options.NiftiHeader;
elseif ~isempty(b)&&isfield(b,'nifti')
 native=double(b.originalImageSize);current=size(V);native(end+1:4)=1;current(end+1:4)=1;
 if isequal(native(1:3),current(1:3))&&~(isfield(data,'transformed')&&data.transformed),original=b.nifti;end
end
affine=get(options,'VoxelToScanner',[]);
assert(~isempty(original)||~isempty(affine),'deConfUSIon:BidsGeometry', ...
 'A confirmed original NIfTI grid or explicit VoxelToScanner is required. Changed spatial grids need a new transform.');
if isempty(affine)
 assert(strcmpi(char(original.SpaceUnits),'Millimeter')&& ...
  (original.raw.qform_code>0||original.raw.sform_code>0),'deConfUSIon:BidsGeometry', ...
  'Export needs confirmed scanner geometry in millimeters. Supply VoxelToScanner for unlocated or differently scaled grids.');
end
file=fullfile(folder,[stem '.nii.gz']);info=fusiBidsWriteNifti(V,file,tr,original,affine);
m.DeconfusionSignalType=signal;
if derived,m.DeconfusionProcessing=fusiBidsProvenance(data,meta);end
if ~isempty(b)
 m.DeconfusionSource=struct('Dataset',b.datasetDescription.Name,'RelativeFile',strrep(b.file(numel(b.root)+2:end),'\','/'));
elseif isfield(data,'sourceFile'),m.DeconfusionSource=struct('File',data.sourceFile);end
writeJSON(fullfile(folder,[stem '.json']),m);
events=[];eventMeta=struct();
if ~isempty(b),events=b.events;eventMeta=b.eventsMetadata;end
if isfield(options,'Events'),events=options.Events;end
if isfield(options,'EventsMetadata'),eventMeta=options.EventsMetadata;end
if ~isempty(events)
 events=fusiBidsEvents(events);eventStem=regexprep(stem,['_' suffix '$'],'_events');
 if isfield(options,'EventTimeOriginSec')
  shift=options.EventTimeOriginSec;validateattributes(shift,{'numeric'},{'scalar','finite'});events.onset=events.onset-shift;
 elseif derived&&~isfield(options,'Events')&&~isempty(b)&& ...
   ~isequal(times,b.sourceTsec)&&~(isfield(b,'eventsTimeOriginUnchanged')&&b.eventsTimeOriginUnchanged)
  error('deConfUSIon:BidsEvents','Changed sampling needs an explicit EventTimeOriginSec, mapped Events table, or an empty Events table to omit events.');
 end
 fusiBidsWriteTSV(fullfile(folder,[eventStem '.tsv']),events);
 writeJSON(fullfile(folder,[eventStem '.json']),eventMeta);
end
writeText(fullfile(stage,'README'),sprintf(['Exported with deConfUSIon; targets BEP040 draft 0.0.13.\n' ...
 'NIfTI arrays retain physical signal values; no display contrast or image resampling is applied by export.\n' ...
 'DeconfusionSignalType, DeconfusionProcessing and DeconfusionSource are documented application metadata.\n' ...
 'The timeseries NIfTI suffix for PSC derivatives is an application convention, not a BEP040 raw suffix.\n' ...
 'Participant species n/a means unknown. Event synchronization precision is supplied by the experimenter.\n']));
verified=fusiBidsRead(file,info);actual=readFMRINifti(file);
assert(isequaln(actual,single(V)),'deConfUSIon:BidsVerify','Exported signal values differ from the selected dataset.');
if ~existing
 assert(~isfolder(destination)&&~isfile(destination),'deConfUSIon:BidsExists','Destination appeared during export; choose a different folder.');
 [ok,msg]=movefile(stage,destination);assert(ok,'deConfUSIon:BidsPublish','%s',msg);
else
 % A run is published only after every staged file and value is verified.
 new=dir(fullfile(folder,'*'));new=new(~[new.isdir]);targets=cellfun(@(n)fullfile(destination,relative,n),{new.name},'UniformOutput',false);
 assert(~any(cellfun(@isfile,targets)),'deConfUSIon:BidsExists','This run/chunk/description already exists. Choose another identity; existing files are unchanged.');
 assert(strcmp(fileread(fullfile(destination,'dataset_description.json')),oldDescription)&& ...
  strcmp(fileread(fullfile(destination,'participants.tsv')),oldParticipants),'deConfUSIon:BidsConcurrentExport','Dataset metadata changed during export. Retry.');
 targetFolder=fullfile(destination,relative);if ~isfolder(targetFolder),mkdir(targetFolder);end
 published={};
 try
  for k=1:numel(new)
   [ok,msg]=movefile(fullfile(folder,new(k).name),targets{k});assert(ok,'deConfUSIon:BidsPublish','%s',msg);published{end+1}=targets{k}; %#ok<AGROW>
  end
  atomicText(fullfile(destination,'participants.tsv'),fileread(fullfile(stage,'participants.tsv')));
 catch ME
  for k=1:numel(published),if isfile(published{k}),delete(published{k});end,end
  rethrow(ME);
 end
end
report=struct('file',fullfile(destination,scanRelative),'datasetRoot',destination,'derivative',derived, ...
 'specification','BEP040 draft 0.0.13','warnings',{verified.timing.warnings}, ...
 'signalType',signal,'verifiedValues',true,'geometryVerified',true);
end
function v=get(s,key,default),v=default;if isfield(s,key)&&~isempty(s.(key)),v=s.(key);end,end
function s=remove(s,names),s=rmfield(s,intersect(fieldnames(s),names));end
function writeJSON(file,value),writeText(file,jsonencode(value,'PrettyPrint',true));end
function writeText(file,text)
fid=fopen(file,'w','n','UTF-8');assert(fid>=0,'deConfUSIon:BidsWrite','Cannot write %s',file);c=onCleanup(@()fclose(fid));fprintf(fid,'%s',text); %#ok<NASGU>
end
function atomicText(file,text)
tmp=[tempname(fileparts(file)) '.tmp'];writeText(tmp,text);c=onCleanup(@()deleteIfExists(tmp)); %#ok<NASGU>
[ok,msg]=movefile(tmp,file,'f');assert(ok,'deConfUSIon:BidsPublish','%s',msg);
end
function deleteIfExists(file),if isfile(file),delete(file);end,end
function discard(stage,parent)
if isfolder(stage)
 [~,a]=fileattrib(stage);[~,p]=fileattrib(parent);
 assert(strcmpi(fileparts(a.Name),p.Name),'deConfUSIon:BidsCleanup','Unexpected staging path.');
 rmdir(a.Name,'s');
end
end
