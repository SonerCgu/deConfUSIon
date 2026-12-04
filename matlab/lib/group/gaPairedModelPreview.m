function varargout=gaPairedModelPreview(action,varargin)
% Explicit, validated bridge between fitted paired models and ROI figures.
switch lower(action)
 case 'selected'
  S=varargin{1};varargout{1}=isfield(S,'roiPValueSource')&&strcmp(S.roiPValueSource,'Paired model');
 case 'request'
  varargout{1}=request(varargin{:});
 case 'bind'
  S=varargin{1};R=varargin{2};report=varargin{3};origin=varargin{4};owner=varargin{5};
  checkReport(report,R);assert(isequaln(origin,request(S,R.subjTable)), ...
   'GroupAnalysis:ModelPreviewStale','ROI data, endpoint settings or dose assignments changed. Reopen the model, fit and apply again.');
  S.roiPValueSource='Paired model';
  S.roiPairedModel=struct('report',report,'request',origin,'owner',owner,'valid',true,'reason','');
  varargout{1}=S;
 case 'invalidate'
  S=varargin{1};owner=varargin{2};
  if isfield(S,'roiPairedModel')&&isfield(S.roiPairedModel,'owner')&&strcmp(S.roiPairedModel.owner,owner)
   S.roiPairedModel.valid=false;S.roiPairedModel.reason='The applied model settings changed. Fit and apply again.';
  end
  varargout{1}=S;
 case 'resolve'
  varargout{1}=resolve(varargin{:});
 case 'draw'
  drawLabel(varargin{:});
 case 'layout'
  layout(varargin{:});
 otherwise
  error('GroupAnalysis:ModelPreviewAction','Unknown paired-model preview action: %s',action);
end
end

function Q=request(S,subjects)
names={'tc_computePSC','tc_baseMin0','tc_baseMin1','tc_injMin0','tc_injMin1', ...
 'tc_plateauMin0','tc_plateauMin1','tc_plateauWinMin','tc_peakSearchMin0', ...
 'tc_peakSearchMin1','tc_peakWinMin','tc_trimPct','tc_metric','titrationAssignments'};
Q=struct('subjects',{gaSyncAnimalPairIDs(subjects)},'settings',struct());
if isfield(S,'subj'),Q.subjectList=S.subj;end
for k=1:numel(names)
 if isfield(S,names{k}),Q.settings.(names{k})=S.(names{k});end
end
files={};
for column=[6 7]
 if size(subjects,2)>=column
  for row=1:size(subjects,1)
   value=strtrim(char(string(subjects{row,column})));if ~isempty(value),files{end+1}=value;end %#ok<AGROW>
  end
 end
end
files=unique(files,'stable');stamps=cell(numel(files),3);
for k=1:numel(files)
 d=dir(files{k});d=d(~[d.isdir]);stamps{k,1}=files{k};
 if numel(d)==1,stamps{k,2}=d.bytes;stamps{k,3}=d.datenum;else,stamps{k,2}=NaN;stamps{k,3}=NaN;end
end
Q.fileStamps=stamps;
end

function checkReport(report,R)
assert(isstruct(report)&&isfield(report,'model')&&isfield(report.model,'method')&&strcmp(report.model.method,'pairedmixed') ...
 &&isfield(report.model,'actualStructure')&&isscalar(report.model.p)&&isfinite(report.model.p), ...
 'GroupAnalysis:ModelPreviewReport','Fit a paired-injection model with a defined reference p-value first.');
assert(isfield(report,'sourceOriginal')&&istable(report.sourceOriginal)&&strcmp(report.endpoint,R.metricName), ...
 'GroupAnalysis:ModelPreviewStale','The model endpoint differs from the ROI preview. Reopen the model, fit and apply again.');
T=gaStatsInput(R.metricVals,R.subjTable);original=report.sourceOriginal;
names={'Animal','FactorA','FactorB','Value','PairID','SourceFile'};
for k=1:numel(names)
 name=names{k};
 assert(ismember(name,original.Properties.VariableNames)&&ismember(name,T.Properties.VariableNames)&&isequaln(original.(name),T.(name)), ...
  'GroupAnalysis:ModelPreviewStale','The model source rows or responses differ from the ROI preview. Reopen the model, fit and apply again.');
end
end

function R=resolve(R,S)
if ~gaPairedModelPreview('selected',S),return;end
reason='Fit a paired-injection model and click Use in ROI Preview.';
try
 assert(isfield(S,'roiPairedModel')&&isstruct(S.roiPairedModel)&&isfield(S.roiPairedModel,'report'), ...
  'GroupAnalysis:ModelPreviewStale','%s',reason);
 bound=S.roiPairedModel;
 if ~bound.valid,reason=bound.reason;error('GroupAnalysis:ModelPreviewStale','%s',reason);end
 checkReport(bound.report,R);
 assert(isequaln(bound.request,request(S,R.subjTable)), ...
  'GroupAnalysis:ModelPreviewStale','ROI data, endpoint settings or dose assignments changed. Reopen the model, fit and apply again.');
 R.stats=bound.report.model;R.pairedModelReport=bound.report;
 R.stats.roiPreviewSource='Paired model';R.stats.annotationUnavailable='';
 R.stats.plotDescription='Raw input responses are plotted; the reference contrast uses the included injection pairs and fitted covariates.';
catch ME
 if ~startsWith(ME.identifier,'GroupAnalysis:ModelPreview'),rethrow(ME);end
 % Replace the result, including coefficient/effect tables from a previously
 % resolved snapshot, so exports cannot retain hidden old inference.
 alpha=.05;if isfield(S,'alpha'),alpha=S.alpha;end
 R.stats=struct('p',NaN,'t',NaN,'F',NaN,'df',NaN,'effect',NaN,'ci',[NaN NaN], ...
  'type','Paired model (refit required)','desc',ME.message,'warnings',{{ME.message}}, ...
  'alpha',alpha,'confidenceLevel',1-alpha,'effectLabel','No current model contrast', ...
  'tail','none','tailLabel','Paired model: refit required','alternative','Unavailable', ...
  'multiplicity','No current fitted inference','roiPreviewSource','Paired model','annotationUnavailable',ME.message);
 if isfield(R,'pairedModelReport'),R=rmfield(R,'pairedModelReport');end
end
R.stats.pReport=gaFormatPValue(R.stats.p);
end

function drawLabel(ax,R,S,color)
st=R.stats;
if isfield(st,'annotationUnavailable')&&~isempty(st.annotationUnavailable)
 lines=[{'Paired model: refit and apply required'} wrap(st.annotationUnavailable,45)];
else
 heading='Mixed model reference';if strcmp(st.actualStructure,'regression'),heading='Regression reference';end
 label=gaSignificanceStars(st.p);
 if ~isfield(S,'showPText')||S.showPText,label=[label '  ' gaFormatPValue(st.p)];end
 tails=struct('both','two-sided','right','one-sided > 0','left','one-sided < 0');
 lines=[wrap([heading ': ' label],45) wrap(st.effectLabel,45) ...
  {sprintf('%s; %d animals, %d pairs',tails.(st.tail),st.nAnimals,st.nPairs)} ...
  {'Raw responses; inference uses fitted pairs'}];
end
text(ax,.5,1.03,lines,'Units','normalized','Color',color,'FontName','Arial','FontSize',10, ...
 'FontWeight','bold','Interpreter','none','HorizontalAlignment','center','VerticalAlignment','bottom', ...
 'Clipping','off','HandleVisibility','off','Tag','GA_ROI_PLabel');
setappdata(ax,'GA_ROI_PValueSource','Paired model');
end

function lines=wrap(value,limit)
words=strsplit(char(value));lines={};line='';
for k=1:numel(words)
 candidate=strtrim([line ' ' words{k}]);
 if numel(candidate)>limit&&~isempty(line),lines{end+1}=line;line=words{k};else,line=candidate;end %#ok<AGROW>
end
if ~isempty(line),lines{end+1}=line;end
end

function layout(ax,viewport)
if nargin<2,viewport=[.095 .06 .85 .245];end
parent=getpixelposition(get(ax,'Parent'));box=viewport.*[parent(3:4) parent(3:4)];
set(ax,'Units','pixels','Position',box);labels=findall(ax,'Tag','GA_ROI_PLabel');
if isempty(labels),set(ax,'Units','normalized');return;end
drawnow nocallbacks;height=0;
for label=labels(:)'
 units=get(label,'Units');set(label,'Units','pixels');extent=get(label,'Extent');set(label,'Units',units);height=max(height,extent(4));
end
band=height+12;dataHeight=max(50,box(4)-band);
set(ax,'Position',[box(1:3) dataHeight]);
for label=labels(:)',set(label,'Units','normalized','Position',[.5 1+8/dataHeight 0]);end
lg=get(ax,'Legend');
if ~isempty(lg)&&isgraphics(lg),set(lg,'Location','southeast');end
set(ax,'Units','normalized');setappdata(ax,'GA_PairedModelAnnotationPixels',band);
end
