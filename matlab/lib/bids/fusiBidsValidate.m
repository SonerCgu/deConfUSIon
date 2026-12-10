function t=fusiBidsValidate(b,info)
% Validate interpreted BEP040 v0.0.13 fields, never invent acquisition metadata.
m=b.metadata;dims=double(info.ImageSize);n=1;if numel(dims)>=4,n=dims(4);end
t=struct('TR',NaN,'tsec',[],'volumeOnsetsSec',[],'regularSampling',true,'warnings',{{}});
if strcmp(b.datatype,'fusi')
 assert(isfield(b.entities,'task'),'deConfUSIon:BidsTask','Missing task entity.');
 if isfield(m,'TaskName')
  assert(ischar(m.TaskName)&&strcmp(regexprep(m.TaskName,'[^A-Za-z0-9]',''),b.entities.task), ...
   'deConfUSIon:BidsTask','TaskName does not match the filename task label.');
 else
  t.warnings{end+1}=['TaskName is absent. Filename task label: ' b.entities.task];
 end
 hasTR=isfield(m,'RepetitionTime');hasVT=isfield(m,'VolumeTiming');
 assert(xor(hasTR,hasVT),'deConfUSIon:BidsTiming','Define exactly one of RepetitionTime or VolumeTiming.');
 if hasTR
  positive(m.RepetitionTime,'RepetitionTime');t.TR=double(m.RepetitionTime);
  scale=timeScale(info.TimeUnits);
  assert(numel(info.PixelDimensions)>=4&&~isempty(scale),'deConfUSIon:BidsTiming','NIfTI needs explicit time units and pixdim[4].');
  assert(abs(double(info.PixelDimensions(4))*scale-t.TR)<=max(1e-6,t.TR*1e-5), ...
   'deConfUSIon:BidsTiming','Sidecar RepetitionTime disagrees with the NIfTI header.');
  assert(~isfield(m,'FrameAcquisitionDuration'),'deConfUSIon:BidsTiming','FrameAcquisitionDuration and RepetitionTime are mutually exclusive.');
  t.volumeOnsetsSec=(0:n-1)*t.TR;
  if isfield(b.entities,'chunk')
   assert(isfield(m,'DelayAfterTrigger'),'deConfUSIon:BidsTiming','A chunk with RepetitionTime requires DelayAfterTrigger.');
  end
 else
  v=m.VolumeTiming;
  assert(isnumeric(v)&&isvector(v)&&numel(v)==n&&all(isfinite(v))&&all(v>=0)&&all(diff(v(:))>0), ...
   'deConfUSIon:BidsTiming','VolumeTiming must have one finite, nonnegative, strictly increasing onset per volume.');
  assert(~isfield(m,'DelayTime'),'deConfUSIon:BidsTiming','VolumeTiming and DelayTime are mutually exclusive.');
  assert(isfield(m,'SliceTiming')||isfield(m,'FrameAcquisitionDuration'), ...
   'deConfUSIon:BidsTiming','VolumeTiming needs SliceTiming or FrameAcquisitionDuration.');
  t.volumeOnsetsSec=double(v(:)');
  if n>1,t.TR=median(diff(t.volumeOnsetsSec));else,t.TR=NaN;end
  if n>1,t.regularSampling=max(abs(diff(t.volumeOnsetsSec)-t.TR))<=max(1e-6,t.TR*1e-5);end
 end
 t.tsec=t.volumeOnsetsSec-t.volumeOnsetsSec(1);
end
for key={'DelayTime','DelayAfterTrigger'}
 if isfield(m,key{1}),nonnegative(m.(key{1}),key{1});end
end
for key={'FrameAcquisitionDuration','ClutterFilterWindowDuration','ClutterFilterWindowStride', ...
 'PowerDopplerIntegrationDuration','ProbeCenterFrequency','TransmitFrequency', ...
 'PulseRepetitionFrequency','CompoundSamplingFrequency','BeamformingSoundVelocity'}
 if isfield(m,key{1}),positive(m.(key{1}),key{1});end
end
if isfield(m,'PlaneWaveAngles')&&isfield(m,'VirtualSources')
 error('deConfUSIon:BidsMetadata','PlaneWaveAngles and VirtualSources are mutually exclusive.');
end
if isfield(m,'SliceEncodingDirection')
 assert(ischar(m.SliceEncodingDirection)&&any(strcmp(m.SliceEncodingDirection,{'i','j','k','i-','j-','k-'})), ...
  'deConfUSIon:BidsTiming','Invalid SliceEncodingDirection.');
end
if isfield(m,'SliceTiming')
 v=m.SliceTiming;axis=3;
 if isfield(m,'SliceEncodingDirection'),axis=find('ijk'==m.SliceEncodingDirection(1));end
 sz=dims;sz(end+1:3)=1;
 assert(isnumeric(v)&&isvector(v)&&numel(v)==sz(axis)&&all(isfinite(v))&&all(v>=0), ...
  'deConfUSIon:BidsTiming','SliceTiming must match the NIfTI slice axis and contain nonnegative seconds.');
end
if isfield(b.entities,'chunk')
 assert(~isempty(regexp(b.entities.chunk,'^\d+$','once')),'deConfUSIon:BidsChunk','chunk must be a nonnegative integer.');
 assert(isfield(info,'raw')&&any(double(info.raw.qform_code)==[1 2]), ...
  'deConfUSIon:BidsGeometry','Each chunk requires qform_code 1 or 2 describing its physical probe pose.');
end
recommended={'Manufacturer','ManufacturersModelName','ProbeManufacturer','ProbeType','ProbeModel', ...
 'TransmitFrequency','PulseRepetitionFrequency','CompoundSamplingFrequency','BeamformingMethod', ...
 'ClutterFilters','ClutterFilterWindowDuration','PowerDopplerIntegrationDuration'};
for k=1:numel(recommended)
 if ~isfield(m,recommended{k}),t.warnings{end+1}=['Missing recommended metadata: ' recommended{k}];end %#ok<AGROW>
end
if isfield(info,'raw')&&info.raw.qform_code==0&&info.raw.sform_code==0
 t.warnings{end+1}='NIfTI has no physical qform/sform; spatial correspondence is unconfirmed.';
end
end
function positive(v,name)
assert(isnumeric(v)&&isscalar(v)&&isfinite(v)&&v>0,'deConfUSIon:BidsMetadata','%s must be a positive number.',name);
end
function nonnegative(v,name)
assert(isnumeric(v)&&isscalar(v)&&isfinite(v)&&v>=0,'deConfUSIon:BidsMetadata','%s must be a nonnegative number.',name);
end
function s=timeScale(unit)
s=[];switch lower(char(unit)),case 'second',s=1;case 'millisecond',s=.001;case 'microsecond',s=1e-6;end
end
