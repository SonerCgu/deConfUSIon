function f=gaStatsModelDialog(source,endpoint,parent,dose,preview)
% Separate, nonmodal statistical workspace; source analyses remain intact.
if nargin<3,parent=[];end
if nargin<4,dose=strings(height(source),1);end
if nargin<5,preview=struct();end
C=gaStatsCatalog();bg=[.09 .10 .12];fg=[.94 .95 .97];edit=[.16 .17 .20];report=[];previousMethod=1;
f=figure('Name','Animal-level statistics: treatment, dose and repeated measurements','NumberTitle','off', ...
 'MenuBar','none','ToolBar','none','Color',bg,'Position',[75 40 1360 900],'Tag','GA_StatsModelWindow');
if ~isempty(parent)&&isgraphics(parent),set(f,'Visible',get(parent,'Visible'));end
uicontrol(f,'Style','text','String',['Endpoint: ' endpoint],'Units','normalized','Position',[.025 .95 .95 .035], ...
 'BackgroundColor',bg,'ForegroundColor',fg,'HorizontalAlignment','left','FontSize',12,'FontWeight','bold');
method=popup({C.label},[.025 .89 .56 .045],@methodChanged);set(method,'Tag','GA_StatsModelMethod');
uicontrol(f,'Style','pushbutton','String','Which test? Maths + examples','Units','normalized', ...
 'Position',[.61 .89 .365 .045],'Callback',@(~,~)gaStatsHelp(C(get(method,'Value')).id));
hint=uicontrol(f,'Style','text','String','','Units','normalized','Position',[.025 .835 .95 .045], ...
 'BackgroundColor',bg,'ForegroundColor',[.65 .84 1],'HorizontalAlignment','left','FontSize',11,'Tag','GA_StatsModelHint');
label('Factor A source (e.g. treatment)',[.025 .805 .44 .025]);label('Factor B source (e.g. dose)',[.515 .805 .46 .025]);
sourceA=popup({'Group','Condition','Assigned dose'},[.025 .76 .46 .045],@rebuild);
sourceB=popup({'Ignore B (one factor)','Condition','Group','Assigned dose'},[.515 .76 .46 .045],@rebuild);
filterA=popup({'All A levels'},[.025 .70 .46 .045],@invalidate);filterB=popup({'All B levels'},[.515 .70 .46 .045],@invalidate);
aggregate=uicontrol(f,'Style','checkbox','String','Average repeated scans/ROIs within each Animal x A x B cell', ...
 'Units','normalized','Position',[.025 .655 .49 .035],'Value',0,'BackgroundColor',bg,'ForegroundColor',fg,'Callback',@invalidate);
label('Alpha',[.53 .655 .045 .035]);alpha=uicontrol(f,'Style','edit','String','0.05','Units','normalized', ...
 'Position',[.575 .655 .055 .035],'BackgroundColor',edit,'ForegroundColor',fg,'Callback',@invalidate);
tail=popup({'Two-sided','One-sided: first A > second A','One-sided: first A < second A'},[.65 .655 .325 .04],@invalidate);
input=uitable(f,'Units','normalized','Position',[.025 .425 .95 .22],'Data',{}, ...
 'ColumnName',{'Use','Animal ID','A label (editable)','B label (editable)','Response (fixed)'}, ...
 'ColumnEditable',[true true true true false],'ColumnWidth',{50 180 330 330 170}, ...
 'CellEditCallback',@edited,'Tag','GA_StatsModelInput','FontSize',11);
scope=popup({'No pairwise tests','A within each B','B within each A','All cells'},[.025 .365 .21 .045],@invalidate);
pairTest=popup({'Welch t-test','Student t-test','Paired t-test','Mann-Whitney U','Wilcoxon signed-rank'},[.245 .365 .24 .045],@invalidate);
correction=popup({'Holm','Bonferroni','Benjamini-Hochberg FDR','None'},[.50 .365 .24 .045],@invalidate);
pairTail=popup({'Pairwise: two-sided','Pairwise: Left > Right','Pairwise: Left < Right'},[.755 .365 .22 .045],@invalidate);
set(correction,'TooltipString','Adjustment across all requested pairwise comparisons. This family does not include other endpoints or omnibus effects.');
tabs=uitabgroup(f,'Units','normalized','Position',[.025 .105 .95 .25]);
t1=uitab(tabs,'Title','Model effects');t2=uitab(tabs,'Title','Pairwise comparisons');t3=uitab(tabs,'Title','Audit and assumptions');
effects=uitable(t1,'Units','normalized','Position',[0 0 1 1],'Data',{},'Tag','GA_StatsModelEffects','FontSize',11);
pairs=uitable(t2,'Units','normalized','Position',[0 0 1 1],'Data',{},'Tag','GA_StatsModelPairs','FontSize',10);
audit=uicontrol(t3,'Style','edit','Max',10,'Min',0,'Enable','inactive','Units','normalized','Position',[0 0 1 1], ...
 'FontSize',11,'HorizontalAlignment','left','String','Run a model to see the animal-level audit.');
uicontrol(f,'Style','pushbutton','String','Run model','Units','normalized','Position',[.025 .025 .14 .055], ...
 'BackgroundColor',[.20 .65 .47],'FontWeight','bold','Callback',@run,'Tag','GA_StatsModelRun');
export=uicontrol(f,'Style','pushbutton','String','Export report...','Units','normalized','Position',[.18 .025 .15 .055], ...
 'Enable','off','Callback',@saveReport,'Tag','GA_StatsModelExport');
diagnostic=uicontrol(f,'Style','pushbutton','String','Residual / QQ plots','Units','normalized','Position',[.345 .025 .17 .055], ...
 'Enable','off','Callback',@plots);
set([aggregate,alpha,export,diagnostic],'FontSize',11);
status=uicontrol(f,'Style','text','String','Choose factors and verify Animal IDs. Level order follows the first included rows.', ...
 'Units','normalized','Position',[.535 .02 .44 .065],'BackgroundColor',bg,'ForegroundColor',fg,'HorizontalAlignment','left','Tag','GA_StatsModelStatus');
rebuild();methodChanged();
 function h=popup(items,pos,callback)
  h=uicontrol(f,'Style','popupmenu','String',items,'Units','normalized','Position',pos, ...
   'BackgroundColor',edit,'ForegroundColor',fg,'FontSize',11,'Callback',callback);
 end
 function label(text,pos),uicontrol(f,'Style','text','String',text,'Units','normalized','Position',pos, ...
   'BackgroundColor',bg,'ForegroundColor',fg,'FontSize',11,'HorizontalAlignment','left');end
 function methodChanged(varargin) %#ok<INUSD>
  c=C(get(method,'Value'));
  if strcmp(c.id,'pairedmixed')
   gaPairedInjectionDialog(source,endpoint,f,dose,preview);set(method,'Value',previousMethod);return;
  end
  previousMethod=get(method,'Value');set(hint,'String',c.summary);
  if c.factors==2&&get(sourceB,'Value')==1,set(sourceB,'Value',2);rebuild();end
  canTail=any(strcmp(c.id,{'welch','student','paired','onesample','ranksum','signedrank','signedrank1'}));
  enable='off';if canTail,enable='on';end;set(tail,'Enable',enable);invalidate();
 end
 function values=column(which,whichSource)
  choicesA={'FactorA','FactorB','Dose'};choicesB={'Ignore','FactorB','FactorA','Dose'};
  if which==1,key=choicesA{whichSource};else,key=choicesB{whichSource};end
  if strcmp(key,'Ignore'),values=repmat("(unused)",height(source),1);
  elseif strcmp(key,'Dose'),values=dose;else,values=source.(key);end
 end
 function rebuild(varargin) %#ok<INUSD>
  A=column(1,get(sourceA,'Value'));B=column(2,get(sourceB,'Value'));
  cells=[num2cell(true(height(source),1)),cellstr(source.Animal),cellstr(A),cellstr(B),num2cell(source.Value)];
  set(input,'Data',cells);updateFilters(cells);invalidate();
 end
 function updateFilters(cells)
  for item={filterA,filterB}
   control=item{1};col=3;if control==filterB,col=4;end
   names=unique(string(cells(:,col)),'stable');names=names(~ismissing(names)&strlength(names)>0);
   set(control,'String',[{'All levels'};cellstr(names)],'Value',1);
  end
 end
 function edited(varargin) %#ok<INUSD>
  cells=get(input,'Data');updateFilters(cells);invalidate();
 end
 function invalidate(varargin) %#ok<INUSD>
  report=[];set(export,'Enable','off');set(diagnostic,'Enable','off');set(effects,'Data',{});set(pairs,'Data',{});
  if isappdata(f,'GA_StatisticsReport'),rmappdata(f,'GA_StatisticsReport');end
  set(status,'String','Settings changed. Run model to obtain current results.');
 end
 function run(varargin) %#ok<INUSD>
  invalidate();
  try
   cells=get(input,'Data');T=source;T.Animal=string(cells(:,2));T.FactorA=string(cells(:,3));T.FactorB=string(cells(:,4));
   keep=cellfun(@logical,cells(:,1));
   for item={filterA,filterB}
    control=item{1};values=T.FactorA;if control==filterB,values=T.FactorB;end
    if get(control,'Value')>1,items=get(control,'String');keep=keep&strcmp(values,items{get(control,'Value')});end
   end
   T=T(keep,:);tails={'both','right','left'};scopes={'None','A within each B','B within each A','All cells'};
   O=struct('Method',C(get(method,'Value')).id,'Alpha',str2double(get(alpha,'String')), ...
    'Tail',tails{get(tail,'Value')},'Aggregate',logical(get(aggregate,'Value')), ...
    'ContrastScope',scopes{get(scope,'Value')},'ContrastTest',selected(pairTest),'Correction',selected(correction),'ContrastTail',tails{get(pairTail,'Value')}, ...
    'FactorASource',selected(sourceA),'FactorBSource',selected(sourceB),'FilterA',selected(filterA),'FilterB',selected(filterB));
   model=gaStatsEngine(T,O);contrasts=gaStatsContrasts(model.inputTable,O);
   report=struct('endpoint',endpoint,'created',datestr(now,30),'options',O,'model',model, ...
    'contrasts',contrasts,'sourceInput',T,'sourceOriginal',source,'includedSourceRows',find(keep), ...
    'experimentalUnit','Animal; one response per animal and cell');
   setTable(effects,model.terms);
   if ~isempty(contrasts.comparisons)
    P=struct2table(contrasts.comparisons);setTable(pairs,P(:,{'leftLabel','rightLabel','test','tail','nLeft','nRight','nPairs','effect','pRaw','pAdjusted','status'}));
   end
   lines={model.desc;['A level order: ' strjoin(cellstr(model.levelsA),', ')];['B level order: ' strjoin(cellstr(model.levelsB),', ')]; ...
    model.aggregation;model.diagnostics.note;model.multiplicity;contrasts.note};
   if isfield(model,'correction'),lines{end+1}=model.correction;end
   if isfield(model,'pairing'),lines{end+1}=sprintf('%d complete animals/pairs. Omitted: %s',model.pairing.nPairs,strjoin(model.pairing.unmatchedKeys,', '));end
   lines=[lines;model.warnings(:)];set(audit,'String',lines);
   set(export,'Enable','on');if ~isempty(model.diagnostics.residuals),set(diagnostic,'Enable','on');end
   setappdata(f,'GA_StatisticsReport',report);
   set(status,'String',sprintf('%d animal/cell values; %d model effects; %d/%d contrasts computed. See audit tab.',height(model.inputTable),height(model.terms),contrasts.nComputed,contrasts.familySize));
  catch ME,set(status,'String',ME.message);errordlg(ME.message,'Statistical model');end
 end
 function saveReport(varargin) %#ok<INUSD>
  if isempty(report),return;end
  parentFolder=uigetdir(gaGroupAnalysisFolder(),'Select parent folder for a NEW statistics report');if isequal(parentFolder,0),return;end
  folder=fullfile(parentFolder,['deConfUSIon_statistics_' datestr(now,'yyyymmdd_HHMMSS')]);
  try,gaStatsExport(report,folder);set(status,'String',['Saved: ' folder]);catch ME,errordlg(ME.message,'Statistics export');end
 end
 function plots(varargin) %#ok<INUSD>
  if isempty(report),return;end
  d=report.model.diagnostics;r=d.residuals(:);x=d.fitted(:);keep=isfinite(r)&isfinite(x);r=r(keep);x=x(keep);
  g=figure('Name','Statistical model diagnostics','NumberTitle','off','Position',[100 100 1100 500]);
  ax=subplot(1,2,1,'Parent',g);scatter(ax,x,r,35,'filled');xlabel(ax,'Fitted response');ylabel(ax,'Residual');yline(ax,0);title(ax,'Check variance and systematic patterns');
  ax=subplot(1,2,2,'Parent',g);n=numel(r);q=sqrt(2)*erfinv(2*((1:n)'-.5)/n-1);scatter(ax,q,sort(r),35,'filled');xlabel(ax,'Theoretical normal quantile');ylabel(ax,'Sorted residual');title(ax,'QQ plot: departures from a straight line');
 end
end
function value=selected(control),items=get(control,'String');value=items{get(control,'Value')};end
function setTable(control,T)
data=table2cell(T);for i=1:numel(data),if isstring(data{i})||iscategorical(data{i}),data{i}=char(string(data{i}));end,end
names=T.Properties.VariableNames;
for col=1:numel(names)
 if startsWith(names{col},'P')||any(strcmp(names{col},{'pRaw','pAdjusted'}))
  for row=1:height(T)
   value=data{row,col};if isnumeric(value)&&isscalar(value)
    if isfinite(value),data{row,col}=sprintf('%.7g',value);else,data{row,col}='unavailable';end
   end
  end
 end
end
widths=repmat({125},1,numel(names));if ~isempty(widths),widths{1}=250;end
if any(strcmp(names,'leftLabel')),widths{1}=185;widths{2}=185;widths{3}=165;end
set(control,'Data',data,'ColumnName',names,'ColumnWidth',widths);
end
