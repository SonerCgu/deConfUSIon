function fusiBidsExportDialog(fig)
% Explicit export parameters, never guessed probe coordinates or overwrites.
try
 [data,meta]=fusiBidsActive(fig);b=[];m=struct();e=struct();species='n/a';
 if isfield(data,'bids')
  b=data.bids;m=b.metadata;e=b.entities;
  if ~isempty(b.participant)&&ismember('species',b.participant.Properties.VariableNames)
   s=string(b.participant.species(1));if ~ismissing(s),species=char(s);end
  end
 end
 fields={'sub','ses','task','run','acq','proc','chunk'};defaults=cellfun(@(k)get(e,k,''),fields,'UniformOutput',false);
 if isempty(defaults{3}),defaults{3}='rest';end
 defaults=[defaults {species,jsonencode(m,'PrettyPrint',true),'PowerDoppler',''}];
 labels={'Subject label (without sub-)','Session label (optional)','Task label (letters/numbers)', ...
  'Run number (optional)','Acquisition label (optional)','On-device processing label (optional)', ...
  'Chunk number for this physical pose (optional)','Species (NCBI binomial name, or n/a if unknown)', ...
  'Additional acquisition JSON metadata (preserved; timing follows the current dataset)', ...
  'SignalType: PowerDoppler or PercentSignalChange', ...
  'Event time origin shift in seconds (blank: omit events; 0: unchanged acquisition origin)'};
 sizes=repmat([1 95],numel(labels),1);sizes(9,1)=5;
 values=inputdlg(labels,'Export fUSI-BIDS draft 0.0.13',sizes,defaults);
 if isempty(values),return;end
 options=struct();for k=1:7,options.(fields{k})=strtrim(values{k});end
 options.Species=strtrim(values{8});options.Metadata=jsondecode(values{9});options.SignalType=strtrim(values{10});
 options.TaskName=options.task;
 if isfield(options.Metadata,'TaskName')&&strcmp(regexprep(options.Metadata.TaskName,'[^A-Za-z0-9]',''),options.task)
  options.TaskName=options.Metadata.TaskName;
 end
 if isempty(strtrim(values{11})),options.Events=table();else,options.EventTimeOriginSec=str2double(values{11});end
 if strcmp(options.SignalType,'PercentSignalChange')&&~(isfield(data,'inputIsPSC')&&data.inputIsPSC)
  assert(isfield(data,'PSC')&&~isempty(data.PSC),'deConfUSIon:BidsSignal','The selected dataset has no computed PSC. Run SCM/PSC or select a saved PSC dataset.');
  data.I=data.PSC;data.inputIsPSC=true;
 end
 shape=size(data.I);if numel(shape)==3,shape=[shape(1:2) 1 shape(3)];end
 originalGrid=~isempty(b)&&isequal(shape(1:3),double(b.originalImageSize([2 1 3])))&& ...
  ~(isfield(data,'transformed')&&data.transformed);
 if ~originalGrid
  answer=inputdlg({'4x4 VoxelToScanner matrix in millimeters. Maps zero-based EXPORTED NIfTI indices [column row slice] to [azimuth elevation axial]. Supply measured coordinates; no default is assumed:'}, ...
   'Confirm BIDS spatial geometry',[5 100],{''});
  if isempty(answer),return;end
  text=regexprep(answer{1},'[\[\];]',' ');numbers=sscanf(text,'%f');
  assert(numel(numbers)==16,'deConfUSIon:BidsGeometry','Enter all 16 matrix elements, row by row.');options.VoxelToScanner=reshape(numbers,4,4)';
 end
 parent=uigetdir(pwd,'Choose export parent folder');if isequal(parent,0),return;end
 answer=inputdlg({'Dataset folder name (existing deConfUSIon exports may receive new runs)'},'BIDS export destination',1,{'fusi_bids_export'});
 if isempty(answer),return;end
 assert(~isempty(regexp(answer{1},'^[A-Za-z0-9_.-]+$','once'))&&~any(strcmp(answer{1},{'.','..'})), ...
  'deConfUSIon:BidsPath','Use a folder name without path separators.');
 report=fusiBidsExport(data,meta,fullfile(parent,answer{1}),options);
 fusiExportSavedDialog({report.file,fullfile(report.datasetRoot,'dataset_description.json')},[]);
 if ~isempty(report.warnings),fprintf('BIDS recommended-field report:\n%s\n',strjoin(report.warnings,newline));end
catch ME,errordlg(ME.message,'fUSI-BIDS export');end
end
function v=get(s,k,d),v=d;if isfield(s,k),v=s.(k);end,end
