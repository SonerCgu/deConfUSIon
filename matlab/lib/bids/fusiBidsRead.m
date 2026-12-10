function b=fusiBidsRead(file,info)
% Read one physical BIDS acquisition. Sparse chunks are NEVER concatenated.
b=fusiBidsPath(file);if isempty(b),return;end
if nargin<2,info=niftiinfo(file);end
b.datasetDescription=jsondecode(fileread(fullfile(b.root,'dataset_description.json')));
assert(isfield(b.datasetDescription,'Name')&&isfield(b.datasetDescription,'BIDSVersion'), ...
 'deConfUSIon:BidsDescription','dataset_description.json requires Name and BIDSVersion.');
[b.metadata,b.sidecarFiles]=fusiBidsSidecar(b);
assert(~isempty(b.sidecarFiles),'deConfUSIon:BidsSidecar','No applicable power-Doppler sidecar JSON was found.');
if strcmp(b.suffix,'timeseries')
 assert(isfield(b.metadata,'DeconfusionSignalType')&&strcmp(b.metadata.DeconfusionSignalType,'PercentSignalChange'), ...
  'deConfUSIon:BidsDerivative','The timeseries suffix is supported only for documented deConfUSIon PSC derivatives.');
end
b.nifti=info;b.timing=fusiBidsValidate(b,info);b.originalImageSize=double(info.ImageSize);
b.sourceTsec=b.timing.tsec;
b.events=table();b.eventsMetadata=struct();b.eventsFile='';
[~,eventFiles]=fusiBidsSidecar(b,'events','.tsv');
if ~isempty(eventFiles)
 b.eventsFile=eventFiles{end};
 b.events=readtable(b.eventsFile,'FileType','text','Delimiter','\t','TextType','string','TreatAsMissing','n/a','VariableNamingRule','preserve');
 b.events=fusiBidsEvents(b.events);
end
[b.eventsMetadata,b.eventsSidecarFiles]=fusiBidsSidecar(b,'events','.json');
b.participant=table();p=fullfile(b.root,'participants.tsv');
if isfile(p)
 opts=detectImportOptions(p,'FileType','text','Delimiter','\t','VariableNamingRule','preserve');
 if ismember('participant_id',opts.VariableNames),opts=setvartype(opts,'participant_id','string');end
 participants=readtable(p,opts);
 assert(ismember('participant_id',participants.Properties.VariableNames),'deConfUSIon:BidsParticipant','participants.tsv needs participant_id.');
 ids=regexprep(string(participants.participant_id),'^sub-','');assert(numel(unique(ids))==numel(ids),'deConfUSIon:BidsParticipant','Duplicate participant_id.');
 b.participant=participants(ids==string(b.entities.sub),:);
 assert(height(b.participant)==1,'deConfUSIon:BidsParticipant','The selected subject must occur once in participants.tsv.');
end
siblings=dir(fullfile(fileparts(file),'sub-*.nii*'));b.chunkFiles={};
for k=1:numel(siblings)
 other=fullfile(siblings(k).folder,siblings(k).name);c=fusiBidsPath(other);
 if isempty(c)||~isfield(c.entities,'chunk'),continue;end
 a=b.entities;d=c.entities;if isfield(a,'chunk'),a=rmfield(a,'chunk');end;d=rmfield(d,'chunk');
 if isequal(orderfields(a),orderfields(d)),b.chunkFiles{end+1}=other;end %#ok<AGROW>
end
b.isDerivative=isfield(b.datasetDescription,'DatasetType')&&strcmp(b.datasetDescription.DatasetType,'derivative');
end
