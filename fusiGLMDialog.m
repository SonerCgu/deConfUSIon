function cfg=fusiGLMDialog(defaults)
% Task-design setup for source-timed OLS; no default statistical threshold.
if nargin<1,defaults=struct();end
cfg=struct('cancelled',true);T=100;TR=1;
if isfield(defaults,'nFrames'),T=double(defaults.nFrames);end
if isfield(defaults,'TR'),TR=double(defaults.TR(end));end
clock=(0:T-1)'*TR;clockLabel='Scalar TR clock. Confirm regular sampling, or load actual sample times.';
if isfield(defaults,'timeSeconds')&&~isempty(defaults.timeSeconds)
 clock=double(defaults.timeSeconds(:));clockLabel='Actual supplied sample times (seconds); retained without resampling.';
end
nuisance=[];roi=[];
if isfield(defaults,'brainMask'),roi=defaults.brainMask;end
C=deConfUSIon_ui('palette');
f=figure('Name','Task GLM design','Tag','FUSITaskGLMDialog','NumberTitle','off','MenuBar','none','ToolBar','none', ...
 'Color',C.background,'Units','pixels','Position',[90 55 1220 840],'WindowStyle','modal','CloseRequestFcn',@cancel);
guard=onCleanup(@()deleteTaskGLMFigure(f)); %#ok<NASGU>
label('Task GLM using acquired times',[.025 .93 .95 .04],17);
clockText=label(clockLabel,[.025 .885 .95 .035],10);
ax=axes(f,'Units','normalized','Position',[.48 .40 .48 .41],'Color','white', ...
 'XColor',C.text,'YColor',C.text);
label('Onsets in seconds',[.025 .80 .21 .035],11);onsets=edit('180',[.24 .80 .20 .04]);onsets.Tag='TaskGLMOnsets';
label('Train duration in seconds',[.025 .73 .21 .035],11);duration=edit('40',[.24 .73 .20 .04]);duration.Tag='TaskGLMDuration';
label('Task basis',[.025 .66 .21 .035],11);basis=popup({'Boxcar','FIR bins'},[.24 .66 .20 .04]);basis.Tag='TaskGLMBasis';
label('FIR bin width and horizon s',[.025 .59 .21 .035],11);bin=edit('5',[.24 .59 .09 .04]);horizon=edit('60',[.35 .59 .09 .04]);
label('Drift family',[.025 .52 .21 .035],11);drift=popup({'Polynomial','DCT','None'},[.24 .52 .20 .04]);drift.Tag='TaskGLMDrift';
label('Polynomial order 0 to 3',[.025 .45 .21 .035],11);order=edit('1',[.24 .45 .20 .04]);
label('DCT minimum period s',[.025 .38 .21 .035],11);period=edit('180',[.24 .38 .20 .04]);
label('Baseline start and end s',[.025 .31 .21 .035],11);
base0=edit(num2str(clock(1)),[.24 .31 .09 .04]);base1=edit(num2str(min(180,clock(1)+(clock(end)-clock(1))/4)),[.35 .31 .09 .04]);
button('Load sample times CSV',[.025 .23 .20 .05],@loadClock,'TaskGLMLoadTimes');
button('Load nuisance CSV',[.24 .23 .20 .05],@loadNuisance,'TaskGLMLoadNuisance');
status=label('',[.67 .22 .29 .11],10);status.Tag='TaskGLMStatus';
label({'Choose a basis that describes your experiment. Joint fitting does not prove that nuisance and physiology are separable.'; ...
 'The adjusted movie retains task terms and subtracts baseline-centred drift/custom nuisance only.'; ...
 'OLS is used without serial-noise prewhitening. No p-value map or significance threshold is produced by this dialog.'},[.025 .07 .95 .12],10);
button('Preview design',[.48 .23 .17 .05],@preview,'TaskGLMPreview');
button('Cancel',[.71 .015 .11 .045],@cancel,'TaskGLMCancel');
button('Use this design',[.84 .015 .135 .045],@apply,'TaskGLMApply');
preview();setappdata(f,'FUSITaskGLMReady',true);uiwait(f);
deleteTaskGLMFigure(f);
 function h=label(text,position,size)
  h=uicontrol(f,'Style','text','String',text,'Units','normalized','Position',position,'FontSize',size, ...
   'BackgroundColor',C.background,'ForegroundColor',C.text,'HorizontalAlignment','left');
 end
 function h=edit(text,position)
  h=uicontrol(f,'Style','edit','String',text,'Units','normalized','Position',position,'FontSize',11,'Callback',@preview);
 end
 function h=popup(text,position)
  h=uicontrol(f,'Style','popupmenu','String',text,'Units','normalized','Position',position,'FontSize',11,'Callback',@preview);
 end
 function h=button(text,position,callback,tag)
  h=uicontrol(f,'Style','pushbutton','String',text,'Units','normalized','Position',position,'Callback',callback,'Tag',tag,'FontSize',11);
 end
 function numbers=parse(text)
  chunks=regexp(strtrim(char(text)),'[,;\s]+','split');numbers=str2double(chunks);
  assert(~isempty(numbers)&&all(isfinite(numbers)),'deConfUSIon:GLMEntry','Enter finite numbers separated by spaces or commas.');
 end
 function o=options()
  families={'polynomial','dct','none'};bases={'boxcar','fir'};
  o=struct('cancelled',false,'method','taskglm','onsetsSec',parse(onsets.String), ...
   'durationsSec',parse(duration.String),'taskBasis',bases{basis.Value}, ...
   'drift',families{drift.Value},'polyOrder',str2double(order.String), ...
   'cutoffSec',str2double(period.String),'timeSeconds',clock,'nuisance',nuisance, ...
   'baselineSec',[str2double(base0.String),str2double(base1.String)]);
  step=str2double(bin.String);endTime=str2double(horizon.String);
  assert(isfinite(step)&&step>0&&isfinite(endTime)&&endTime>=step,'deConfUSIon:GLMFIR','FIR width and horizon must be positive.');
  o.firEdgesSec=0:step:endTime;if o.firEdgesSec(end)<endTime,o.firEdgesSec(end+1)=endTime;end
  if ~isempty(roi),o.mask=roi;end
 end
 function preview(~,~)
  try
   o=options();[X,d]=fusiGLMDesign(clock,o);
   valid=clock>=o.baselineSec(1)&clock<o.baselineSec(2);
   assert(diff(o.baselineSec)>0&&nnz(valid)>=2,'deConfUSIon:GLMBaseline','Baseline requires at least two samples.');
   imagesc(ax,clock,1:size(X,2),X');ax.XColor=C.text;ax.YColor=C.text;
   xlabel(ax,'Sample time (s)','Color',C.text);ylabel(ax,'Design column','Color',C.text);
   title(ax,'Intercept, drift, task and custom nuisance','Color',C.text);
   status.String=sprintf('Rank %d | residual df %d | condition %.3g\n%d task columns. Max task/nuisance correlation %.3f.',d.rank,d.residualDOF,d.conditionNumber,numel(d.taskColumns),max([0;d.taskNuisanceCorrelation(:)]));
   status.ForegroundColor=C.text;
  catch ME,status.String=ME.message;status.ForegroundColor=[1 .4 .3];end
 end
 function loadClock(~,~)
  [name,path]=uigetfile('*.csv','Sample timestamps in seconds, one numeric column');if isequal(name,0),return;end
  try
   value=readmatrix(fullfile(path,name));assert(isvector(value)&&numel(value)==T&&all(isfinite(value))&&all(diff(value)>0),'deConfUSIon:GLMTime','Need one strictly increasing numeric timestamp per image.');
   clock=value(:);clockText.String=['CSV clock in seconds: ' name];preview();
  catch ME,errordlg(ME.message,'Sample times');end
 end
 function loadNuisance(~,~)
  [name,path]=uigetfile('*.csv','Nuisance regressors: one row per image');if isequal(name,0),return;end
  try
   value=readmatrix(fullfile(path,name));assert(size(value,1)==T&&all(isfinite(value(:))),'deConfUSIon:GLMNuisance','Need finite columns with one row per image.');
   nuisance=value;preview();
  catch ME,errordlg(ME.message,'Nuisance regressors');end
 end
 function apply(~,~)
  try,candidate=options();fusiGLMDesign(clock,candidate);assert(nnz(clock>=candidate.baselineSec(1)&clock<candidate.baselineSec(2))>=2,'deConfUSIon:GLMBaseline','Baseline needs at least two samples.');
  catch ME,errordlg(ME.message,'Review design');return;end
  cfg=candidate;uiresume(f);
 end
 function cancel(~,~),cfg=struct('cancelled',true);uiresume(f);end
end
function deleteTaskGLMFigure(fig)
if isgraphics(fig),delete(fig);end
end
