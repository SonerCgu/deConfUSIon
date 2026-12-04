function f=gaPairedInjectionDialog(source,endpoint,parent,dose,preview)
% Dedicated bilateral design; does not change the original ROI rows.
if nargin<3,parent=[];end
if nargin<4,dose=strings(height(source),1);end
if nargin<5,preview=struct();end
previewOwner=tempname;appliedToPreview=false;
raw=gaPairedInjectionInput(source,dose);P=table();report=[];ready=false;
bg=[.09 .10 .12];fg=[.94 .95 .97];edit=[.17 .18 .21];
f=figure('Name','Paired injections: mixed model or animal-level regression','NumberTitle','off', ...
 'MenuBar','none','ToolBar','none','Color',bg,'Position',[65 45 1400 900],'Tag','GA_PairedInjectionWindow');
if ~isempty(parent)&&isgraphics(parent),set(f,'Visible',get(parent,'Visible'));end
label(['Endpoint: ' endpoint],[.025 .952 .95 .03],12);
role=popup({'Treatment labels from Group','Treatment labels from Condition'},[.025 .89 .23 .045],@rolesChanged,'GA_InjectionRoleSource');
target=popup({'Target'},[.275 .89 .23 .045],@rolesChanged,'GA_InjectionTarget');
control=popup({'Control'},[.525 .89 .23 .045],@rolesChanged,'GA_InjectionControl');
button('Match scans',[.775 .89 .20 .045],@match,'GA_InjectionMatch');
label('1. Verify target/control and recording IDs.  2. Enter actual injection order and PACAP dose for each scan.  3. Review QC, then fit all eligible pairs.', ...
 [.025 .838 .95 .04],11);
structure=popup({'Model: auto by included pairs','Model: mixed (repeated scans/animal)','Model: regression (one pair/animal)'}, ...
 [.025 .80 .34 .04],@settingsChanged,'GA_InjectionStructure');
set(structure,'TooltipString','Auto uses regression for one included complete pair per animal, or a random-animal mixed model for repeated scan pairs. Injection numbers across different animals do not count as repeats.');
average=uicontrol(f,'Style','checkbox','String','Average duplicate ROI rows', ...
 'Units','normalized','Position',[.385 .80 .21 .035],'BackgroundColor',bg,'ForegroundColor',fg,'Value',0, ...
 'FontSize',11,'Callback',@sourceChanged,'Tag','GA_InjectionAverageROIs');
set(average,'TooltipString','Explicit arithmetic averaging only within each animal/recording/side; never across injection scans.');
button('Set selected pairs...',[.61 .80 .20 .04],@batchMetadata,'GA_InjectionBatch');
button('Help / examples',[.83 .80 .145 .04],@(~,~)gaStatsHelp('pairedmixed'),'GA_InjectionHelp');
inj=popup({'Order: categorical','Order: linear trend','Do not adjust for order'},[.025 .74 .26 .045],@settingsChanged,'GA_InjectionOrderMode');
dos=popup({'Dose: categorical','Dose: log10 trend','Do not adjust for dose'},[.305 .74 .26 .045],@settingsChanged,'GA_InjectionDoseMode');
interaction=uicontrol(f,'Style','checkbox','String','Order x dose interaction','Units','normalized','Position',[.59 .74 .22 .045], ...
 'BackgroundColor',bg,'ForegroundColor',fg,'FontSize',11,'Value',0,'Callback',@settingsChanged,'Tag','GA_InjectionInteraction');
label('Alpha',[.825 .75 .055 .03],11);
alpha=uicontrol(f,'Style','edit','String','0.05','Units','normalized','Position',[.89 .745 .085 .04], ...
 'BackgroundColor',edit,'ForegroundColor',fg,'FontSize',11,'Callback',@settingsChanged,'Tag','GA_InjectionAlpha');
refInj=popup({'Reference injection: enter numbers'},[.025 .68 .26 .045],@settingsChanged,'GA_InjectionReferenceOrder');
refDose=popup({'Reference dose: enter doses'},[.305 .68 .26 .045],@settingsChanged,'GA_InjectionReferenceDose');
tail=popup({'Two-sided: target ~= control','One-sided: target > control','One-sided: target < control'}, ...
 [.59 .68 .385 .045],@settingsChanged,'GA_InjectionTail');
tabs=uitabgroup(f,'Units','normalized','Position',[.025 .16 .95 .50]);
tp=uitab(tabs,'Title','Injection pairs / technical QC');tr=uitab(tabs,'Title','Source ROI rows / matching');
te=uitab(tabs,'Title','Reference contrast');tm=uitab(tabs,'Title','Order and dose effects');ta=uitab(tabs,'Title','Audit / assumptions');
pairTable=uitable(tp,'Units','normalized','Position',[0 0 1 1],'Data',{}, ...
 'ColumnName',{'Use','Animal','Recording ID','Injection #','PACAP dose','Target','Control','Difference','Technical exclusion reason / note','Pair status'}, ...
 'ColumnEditable',[true false false true true false false false true false], ...
 'ColumnFormat',{'logical','char','char','numeric','char','numeric','numeric','numeric','char','char'}, ...
 'ColumnWidth',{40 100 180 85 95 80 80 85 290 150},'FontSize',11,'CellEditCallback',@pairsChanged, ...
 'Tag','GA_InjectionPairs');
rawTable=uitable(tr,'Units','normalized','Position',[0 0 1 1],'Data',{}, ...
 'ColumnName',{'Animal (editable)','Recording ID (editable)','Treatment label (editable)','Response (fixed)','ROI source file'}, ...
 'ColumnEditable',[true true true false false],'ColumnWidth',{120 250 170 120 620}, ...
 'FontSize',11,'CellEditCallback',@sourceChanged,'Tag','GA_InjectionRawRows');
effectTable=uitable(te,'Units','normalized','Position',[0 0 1 1],'Data',{},'FontSize',11,'Tag','GA_InjectionEffects');
modelTable=uitable(tm,'Units','normalized','Position',[0 0 1 1],'Data',{},'FontSize',11,'Tag','GA_InjectionCovariates');
audit=uicontrol(ta,'Style','edit','Max',20,'Min',0,'Enable','inactive','HorizontalAlignment','left', ...
 'Units','normalized','Position',[0 0 1 1],'FontName','Consolas','FontSize',11,'String', ...
 'Only enabled ROI rows are loaded. Include all technically eligible scans; enter reasons for technical exclusions. This model cannot correct selection based on response size.');
button('Run paired model',[.025 .025 .135 .055],@run,'GA_InjectionRun');
usePreview=button('Use in ROI Preview',[.175 .025 .18 .055],@applyPreview,'GA_InjectionUsePreview');set(usePreview,'Enable','off');
set(usePreview,'TooltipString','Apply this fitted reference contrast to the ROI plot and its exports. Requires the unchanged Group Analysis source rows and endpoint.');
export=button('Export report...',[.37 .025 .125 .055],@saveReport,'GA_InjectionExport');set(export,'Enable','off');
button('Save setup...',[.51 .025 .105 .055],@saveSetup,'GA_InjectionSaveSetup');
button('Load setup...',[.63 .025 .105 .055],@loadSetup,'GA_InjectionLoadSetup');
diagnostic=button('Residual / QQ plots',[.75 .025 .135 .055],@plots,'GA_InjectionDiagnostics');set(diagnostic,'Enable','off');
button('Close',[.90 .025 .075 .055],@(~,~)delete(f),'GA_InjectionClose');
status=uicontrol(f,'Style','text','Units','normalized','Position',[.025 .093 .95 .05], ...
 'BackgroundColor',bg,'ForegroundColor',fg,'HorizontalAlignment','left','FontSize',11,'String','', ...
 'Tag','GA_InjectionStatus');
set(pairTable,'CellSelectionCallback',@(~,evt)setappdata(pairTable,'SelectedRows',unique(evt.Indices(:,1))));
showRaw();groupChoices();match();
 function label(text,pos,size)
  uicontrol(f,'Style','text','String',text,'Units','normalized','Position',pos, ...
   'BackgroundColor',bg,'ForegroundColor',fg,'HorizontalAlignment','left','FontSize',size);
 end
 function h=popup(items,pos,callback,tag)
  h=uicontrol(f,'Style','popupmenu','String',items,'Units','normalized','Position',pos,'FontSize',11, ...
   'BackgroundColor',edit,'ForegroundColor',fg,'Callback',callback,'Tag',tag);
 end
 function h=button(text,pos,callback,tag),h=buttonIn(f,text,pos,callback,tag);end
 function h=buttonIn(parent,text,pos,callback,tag)
  h=uicontrol(parent,'Style','pushbutton','String',text,'Units','normalized','Position',pos,'FontSize',11,'Callback',callback,'Tag',tag);
 end
 function showRaw(),set(rawTable,'Data',[cellstr(raw.Animal),cellstr(raw.Recording),cellstr(raw.Treatment),num2cell(raw.Value),cellstr(raw.SourceFile)]);end
 function readRaw()
  data=get(rawTable,'Data');raw.Animal=string(data(:,1));raw.Recording=string(data(:,2));raw.Treatment=string(data(:,3));
 end
 function groupChoices()
  groups=cellstr(unique(raw.Treatment,'stable'));groups=groups(~cellfun(@isempty,groups));if isempty(groups),groups={'Not assigned'};end
  set(target,'String',groups,'Value',1);set(control,'String',groups,'Value',min(2,numel(groups)));
  a=find(~cellfun(@isempty,regexpi(groups,'PACAP|Target')),1);b=find(~cellfun(@isempty,regexpi(groups,'Control|Vehicle|aCSF|Ctrl')),1);
  if ~isempty(a),set(target,'Value',a);end;if ~isempty(b),set(control,'Value',b);end
 end
 function rolesChanged(src,varargin) %#ok<INUSD>
  readRaw();if isequal(src,role)
   if get(role,'Value')==1,raw.Treatment=string(source.FactorA);else,raw.Treatment=string(source.FactorB);end
   showRaw();groupChoices();
  end
  ready=false;invalidate();set(status,'String','Treatment mapping changed. Click Match scans to review the new pairs.');
 end
 function sourceChanged(varargin) %#ok<INUSD>
  oldTarget=selected(target);oldControl=selected(control);readRaw();
  groups=cellstr(unique(raw.Treatment,'stable'));groups=groups(~cellfun(@isempty,groups));
  if ~isequal(get(target,'String'),groups),groupChoices();select(target,oldTarget);select(control,oldControl);end
  ready=false;invalidate();set(status,'String','Source matching/averaging changed. Click Match scans before fitting.');
 end
 function O=options()
  im={'categorical','linear','none'};dm={'categorical','log10','none'};tails={'both','right','left'};models={'auto','mixed','regression'};
  O=struct('Method','pairedmixed','Target',selected(target),'Control',selected(control), ...
   'InjectionMode',im{get(inj,'Value')},'DoseMode',dm{get(dos,'Value')},'Interaction',logical(get(interaction,'Value')), ...
   'Alpha',str2double(get(alpha,'String')),'Tail',tails{get(tail,'Value')},'AverageROIs',logical(get(average,'Value')), ...
   'RoleSource',selected(role),'ModelStructure',models{get(structure,'Value')});
  values=get(refInj,'UserData');if ~isempty(values),O.ReferenceInjection=values(get(refInj,'Value'));end
  values=get(refDose,'UserData');if ~isempty(values),O.ReferenceDoseM=values(get(refDose,'Value'));end
 end
 function match(varargin) %#ok<INUSD>
  readPairs();previous=P;oldRoles=getappdata(f,'GA_InjectionMatchedRoles');invalidate();readRaw();
  try
   O=options();[P,matchAudit]=gaPairedInjectionPairs(raw,O);
   if ~isempty(previous)&&isequal(oldRoles,{O.Target,O.Control})
    [found,index]=ismember(table(lower(P.Animal),lower(P.Recording)),table(lower(previous.Animal),lower(previous.Recording)));
    for key={'Include','InjectionNumber','Dose','TechnicalReason'}
     name=key{1};P.(name)(found,:)=previous.(name)(index(found),:);
    end
   end
   setappdata(f,'GA_InjectionMatchedRoles',{O.Target,O.Control});ready=true;showPairs();updateReferences();
   setappdata(f,'GA_InjectionMatchAudit',matchAudit);
   set(status,'String',sprintf('%d paired scan identities; %d incomplete/nonfinite pairs. Enter injection numbers and doses before fitting.',height(P),sum(~P.Include)));
  catch ME
   ready=false;set(status,'String',ME.message);set(tabs,'SelectedTab',tr);
  end
 end
 function showPairs()
  set(pairTable,'Data',[num2cell(P.Include),cellstr(P.Animal),cellstr(P.Recording),num2cell(P.InjectionNumber),cellstr(P.Dose), ...
   num2cell(P.Target),num2cell(P.Control),num2cell(P.Difference),cellstr(P.TechnicalReason),cellstr(P.Status)]);
  setappdata(pairTable,'SelectedRows',[]);
 end
 function readPairs()
  if isempty(P),return;end
  data=get(pairTable,'Data');P.Include=cellfun(@logical,data(:,1));
  P.InjectionNumber=cellfun(@number,data(:,4));P.Dose=string(data(:,5));P.TechnicalReason=string(data(:,9));
 end
 function pairsChanged(varargin) %#ok<INUSD>
  readPairs();invalidate();updateReferences();
 end
 function settingsChanged(varargin) %#ok<INUSD>
  invalidate();readPairs();updateReferences();
 end
 function invalidate()
  if appliedToPreview&&isfield(preview,'invalidateFcn')&&isa(preview.invalidateFcn,'function_handle')
   preview.invalidateFcn(previewOwner);appliedToPreview=false;
  end
  set(usePreview,'Enable','off');
  report=[];set(export,'Enable','off');set(diagnostic,'Enable','off');set(effectTable,'Data',{});set(modelTable,'Data',{});
  if isappdata(f,'GA_StatisticsReport'),rmappdata(f,'GA_StatisticsReport');end
  set(status,'String','Settings changed. Run the model to obtain current results.');
 end
 function updateReferences()
  if isempty(P),return;end
  numbers=unique(P.InjectionNumber(P.Include&isfinite(P.InjectionNumber)));labels=cellstr("Reference injection: "+string(numbers));
  choices(refInj,labels,numbers,'Reference injection: enter numbers');
  if get(inj,'Value')==3,set(refInj,'Enable','off','String',{'Injection order not modelled'},'Value',1,'UserData',[]);
  else,set(refInj,'Enable','on');end
  doses=[];for s=P.Dose(P.Include)'
   try,v=gaTitration('parse',char(s));if isfinite(v),doses(end+1)=v;end,catch,end %#ok<AGROW>
  end
  doses=unique(doses);labels=cell(numel(doses),1);
  for i=1:numel(doses),[~,labelText]=gaTitration('parse',doses(i));labels{i}=['Reference: ' labelText];end
  choices(refDose,labels,doses,'Reference dose: enter doses');
  if get(dos,'Value')==3,set(refDose,'Enable','off','String',{'Dose not modelled'},'Value',1,'UserData',[]);
  else,set(refDose,'Enable','on');end
 end
 function batchMetadata(varargin) %#ok<INUSD>
  if isempty(P),return;end
  rows=getappdata(pairTable,'SelectedRows');if isempty(rows),errordlg('Select one or more injection-pair rows first.','Set metadata');return;end
  answer=inputdlg({'Injection number (blank: leave unchanged)','PACAP dose with units (blank: leave unchanged)'}, ...
   'Metadata for selected scans',[1 75],{'',''});if isempty(answer),return;end
  readPairs();if ~isempty(strtrim(answer{1})),P.InjectionNumber(rows)=str2double(answer{1});end
  if ~isempty(strtrim(answer{2})),P.Dose(rows)=string(answer{2});end
  showPairs();pairsChanged();
 end
 function run(varargin) %#ok<INUSD>
  invalidate();
  try
   assert(ready,'GroupAnalysis:InjectionIdentity','Click Match scans after editing the source rows or treatment mapping.');
   readPairs();O=options();model=gaStatsEngine(P,O);P.Status=model.pairAudit.Status;showPairs();
   report=struct('endpoint',endpoint,'created',datestr(now,30),'options',O,'model',model, ...
    'rawRows',raw,'pairSettings',P,'sourceOriginal',source,'experimentalUnit','Animal; paired target-control difference per injection scan', ...
    'contrasts',struct('comparisons',struct([]),'note','Primary adjusted contrast at the selected dose/injection; no independent pairwise tests.'));
   setTable(effectTable,model.terms);setTable(modelTable,model.modelEffects);
   messages={model.desc;model.formula;['Primary contrast: ' model.effectLabel]; ...
    sprintf('%d independent animals; %d included injection pairs.',model.nAnimals,model.nPairs); ...
    ['Fit: ' model.type ' (' model.fitMethod ')'];model.aggregation;model.diagnostics.note;model.selectionNote;model.multiplicity};
   matchAudit=getappdata(f,'GA_InjectionMatchAudit');
   if ~isempty(matchAudit)&&~isempty(matchAudit.ignoredRows),messages{end+1}=sprintf('%d ROI rows outside the selected treatment labels were not paired.',numel(matchAudit.ignoredRows));end
   messages=[messages;model.warnings(:)];set(audit,'String',messages);
   setappdata(f,'GA_StatisticsReport',report);set(export,'Enable','on');set(diagnostic,'Enable','on');
   if isfield(preview,'applyFcn')&&isa(preview.applyFcn,'function_handle'),set(usePreview,'Enable','on');end
   set(status,'String',sprintf('%s: %d animals, %d pairs. Reference difference %.5g; p = %.6g.',model.type,model.nAnimals,model.nPairs,model.effect,model.p));
   set(tabs,'SelectedTab',te);
  catch ME,set(status,'String',ME.message);errordlg(ME.message,'Paired injection model');end
 end
 function applyPreview(varargin)
  if isempty(report),return;end
  try
   preview.applyFcn(report,preview.request,previewOwner);appliedToPreview=true;
   set(status,'String','Fitted reference contrast applied to ROI Preview and figure exports. Plot statistics can be switched back to Quick test.');
  catch ME,set(status,'String',ME.message);errordlg(ME.message,'ROI Preview');end
 end
 function saveReport(varargin) %#ok<INUSD>
  if isempty(report),return;end
  folder=uigetdir(gaGroupAnalysisFolder(),'Choose parent for a new paired-injection report');if isequal(folder,0),return;end
  path=fullfile(folder,['paired_injections_' datestr(now,'yyyymmdd_HHMMSS')]);
  try,gaStatsExport(report,path);set(status,'String',['Saved: ' path]);catch ME,errordlg(ME.message,'Export');end
 end
 function saveSetup(varargin) %#ok<INUSD>
  if ~ready,errordlg('Match scans first.','Save setup');return;end
  [file,path]=uiputfile('*_paired_injections.mat','Save a NEW paired-injection setup', ...
   fullfile(gaGroupAnalysisFolder(),['setup_' datestr(now,'yyyymmdd_HHMMSS') '_paired_injections.mat']));if isequal(file,0),return;end
  try,readPairs();gaPairedInjectionSetup('save',fullfile(path,file),raw,P,options(),endpoint);set(status,'String','Pairing, dose/order and technical QC setup saved.');catch ME,errordlg(ME.message,'Save setup');end
 end
 function loadSetup(varargin) %#ok<INUSD>
  [file,path]=uigetfile('*.mat','Load paired-injection setup',gaGroupAnalysisFolder());if isequal(file,0),return;end
  try
   readRaw();[raw,P,O]=gaPairedInjectionSetup('load',fullfile(path,file),raw,endpoint);showRaw();groupChoices();
   if isfield(O,'RoleSource'),select(role,O.RoleSource);end
   mode='mixed';if isfield(O,'ModelStructure'),mode=O.ModelStructure;end
   selectMode(structure,mode,{'auto','mixed','regression'});
   select(target,O.Target);select(control,O.Control);selectMode(inj,O.InjectionMode,{'categorical','linear','none'});
   selectMode(dos,O.DoseMode,{'categorical','log10','none'});selectMode(tail,O.Tail,{'both','right','left'});
   set(interaction,'Value',O.Interaction);set(average,'Value',O.AverageROIs);set(alpha,'String',num2str(O.Alpha));
   ready=true;showPairs();updateReferences();
   for entry={refInj,'ReferenceInjection';refDose,'ReferenceDoseM'}'
    h=entry{1};key=entry{2};values=get(h,'UserData');if isfield(O,key),k=find(values==O.(key),1);if ~isempty(k),set(h,'Value',k);end,end
   end
   invalidate();set(status,'String','Matching setup restored by source identity; current responses retained. Run model to recompute.');
  catch ME,errordlg(ME.message,'Load setup');end
 end
 function plots(varargin) %#ok<INUSD>
  if isempty(report),return;end
  d=report.model.diagnostics;r=d.residuals(:);x=d.fitted(:);g=figure('Name','Paired injection diagnostics','NumberTitle','off','Position',[100 100 1100 500]);
  ax=subplot(1,2,1,'Parent',g);scatter(ax,x,r,35,'filled');yline(ax,0);xlabel(ax,'Conditional fitted difference');ylabel(ax,'Residual');title(ax,'Check variance and systematic patterns');
  ax=subplot(1,2,2,'Parent',g);n=numel(r);q=sqrt(2)*erfinv(2*((1:n)'-.5)/n-1);scatter(ax,q,sort(r),35,'filled');xlabel(ax,'Normal quantile');ylabel(ax,'Sorted residual');title(ax,'QQ plot');
 end
end
function value=selected(h),items=get(h,'String');value=items{get(h,'Value')};end
function select(h,text),items=get(h,'String');i=find(strcmp(items,text),1);if ~isempty(i),set(h,'Value',i);end,end
function selectMode(h,value,items),i=find(strcmp(items,value),1);if ~isempty(i),set(h,'Value',i);end,end
function value=number(v),value=NaN;if isnumeric(v)&&isscalar(v),value=v;elseif ischar(v)||isstring(v),value=str2double(v);end,end
function choices(h,labels,values,placeholder)
old=get(h,'UserData');selectedValue=[];if ~isempty(old),selectedValue=old(get(h,'Value'));end
if isempty(labels),set(h,'String',{placeholder},'Value',1,'UserData',[]);return;end
set(h,'String',labels,'Value',1,'UserData',values);
if ~isempty(selectedValue),i=find(values==selectedValue,1);if ~isempty(i),set(h,'Value',i);end,end
end
function setTable(h,T)
data=table2cell(T);for i=1:numel(data),if isstring(data{i}),data{i}=char(data{i});end,end
for j=1:width(T)
 if contains(lower(T.Properties.VariableNames{j}),'pvalue')
  for i=1:height(T),data{i,j}=sprintf('%.8g',data{i,j});end
 end
end
widths=repmat({115},1,width(T));widths{1}=430;set(h,'Data',data,'ColumnName',T.Properties.VariableNames,'ColumnWidth',widths);
end
