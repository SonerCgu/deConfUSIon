function tests=testPairedModelPreview
tests=functiontests(localfunctions);
end
function setupOnce(t)
addpath(fileparts(fileparts(mfilename('fullpath'))));deConfUSIon_setup();
t.TestData.visible=get(0,'DefaultFigureVisible');set(0,'DefaultFigureVisible','off');
f=GroupAnalysis('startDir',tempdir);t.TestData.settings=guidata(f);delete(f);
end
function teardownOnce(t),set(0,'DefaultFigureVisible',t.TestData.visible);end
function setup(t)
t.TestData.work=tempname;mkdir(t.TestData.work);
[t.TestData.S,t.TestData.R,t.TestData.report,t.TestData.order]=fixture(t.TestData.settings,t.TestData.work);
end
function teardown(t)
[~,a]=fileattrib(t.TestData.work);[~,b]=fileattrib(tempdir);
assert(startsWith(a.Name,[b.Name filesep],'IgnoreCase',true));rmdir(t.TestData.work,'s');
end
function testAppliedModelMatchesReportAndKeepsRawResponses(t)
[S,R,report]=data(t);S=bind(S,R,report);out=gaPairedModelPreview('resolve',R,S);
t.verifyEqual(out.stats.p,report.model.p);t.verifyEqual(out.stats.ci,report.model.ci);
t.verifyEqual(out.metricVals,R.metricVals);t.verifyEqual(out.subjTable,R.subjTable);
t.verifyEqual(out.pairedModelReport,report);t.verifyEqual(out.stats.roiPreviewSource,'Paired model');
[fresh,~]=GroupAnalysis_Common('runROITimecourseAnalysis',S,S.subj,S.cache);
t.verifyEqual(fresh.stats.p,report.model.p);t.verifyEqual(fresh.metricVals,R.metricVals);
end
function testQuickPathDoesNotChangeLegacyResult(t)
[S,R,report]=data(t);t.verifyEqual(gaPairedModelPreview('resolve',R,S),R);
S=bind(S,R,report);S.roiPValueSource='Quick test';
t.verifyEqual(gaPairedModelPreview('resolve',R,S),R);
end
function testStaleEndpointNormalizationDoseOrRowsHidesP(t)
[S,R,report]=data(t);S=bind(S,R,report);
changes={@changeWindow,@changeBaseline,@changeDose,@changeSubject};
for k=1:numel(changes)
 changed=changes{k}(S);out=gaPairedModelPreview('resolve',R,changed);
 t.verifyTrue(isnan(out.stats.p));t.verifyFalse(isfield(out,'pairedModelReport'));
 t.verifyNotEmpty(out.stats.annotationUnavailable);
end
changed=R;changed.metricName='Different endpoint';out=gaPairedModelPreview('resolve',changed,S);t.verifyTrue(isnan(out.stats.p));
changed=R;changed.metricVals(1)=changed.metricVals(1)+1;out=gaPairedModelPreview('resolve',changed,S);t.verifyTrue(isnan(out.stats.p));
end
function testChangedSourceFileInvalidatesEvenUnchangedResponse(t)
[S,R,report]=data(t);S=bind(S,R,report);file=S.subj{1,7};fid=fopen(file,'a');fprintf(fid,'\n# changed file\n');fclose(fid);
out=gaPairedModelPreview('resolve',R,S);t.verifyTrue(isnan(out.stats.p));
end
function testStaleResolvedSnapshotDoesNotRetainOldEffectTables(t)
[S,R,report]=data(t);S=bind(S,R,report);R=gaPairedModelPreview('resolve',R,S);
t.verifyTrue(isfield(R.stats,'terms'));S=changeWindow(S);R=gaPairedModelPreview('resolve',R,S);
t.verifyTrue(isnan(R.stats.p));t.verifyFalse(isfield(R.stats,'terms'));
t.verifyFalse(isfield(R.stats,'coefficients'));t.verifyFalse(isfield(R,'pairedModelReport'));
end
function testRegressionReferenceUsesIncludedAnimalPairs(t)
[S,R,report]=data(t);P=report.model.pairAudit;P.Include(2:2:end)=false;P.TechnicalReason(2:2:end)="technical QC example";
report.model=gaPairedInjectionModel(P,report.options);t.verifyEqual(report.model.actualStructure,'regression');
[~,p]=ttest(P.Target(P.Include),P.Control(P.Include),'Tail','right');
S=bind(S,R,report);R=gaPairedModelPreview('resolve',R,S);t.verifyEqual(R.stats.p,p,'AbsTol',1e-12);
f=figure('Visible','off');guard=onCleanup(@()delete(f));ax=axes(f); %#ok<NASGU>
gaDrawROISignificance(ax,R,S,[0 0 0]);text=strjoin(get(findall(ax,'Tag','GA_ROI_PLabel'),'String'),' ');
t.verifyTrue(contains(text,'Regression reference'));t.verifyTrue(contains(text,'6 animals, 6 pairs'));
end
function testApplyRefusesOtherEndpointOrResponses(t)
[S,R,report]=data(t);origin=gaPairedModelPreview('request',S,R.subjTable);
R.metricVals(1)=R.metricVals(1)+1;
t.verifyError(@()gaPairedModelPreview('bind',S,R,report,origin,'owner'),'GroupAnalysis:ModelPreviewStale');
end
function testOwnerInvalidationAndQCAudit(t)
[S,R,report]=data(t);P=report.model.pairAudit;P.Include(1)=false;P.TechnicalReason(1)="motion artifact";
report.model=gaPairedInjectionModel(P,report.options);S=bind(S,R,report);
other=gaPairedModelPreview('invalidate',S,'different window');out=gaPairedModelPreview('resolve',R,other);t.verifyEqual(out.stats.p,report.model.p);
t.verifyEqual(out.stats.nPairs,11);t.verifyEqual(out.metricVals,R.metricVals);
t.verifyEqual(out.pairedModelReport.model.pairAudit.TechnicalReason(1),"motion artifact");
changed=gaPairedModelPreview('invalidate',S,'owner');out=gaPairedModelPreview('resolve',R,changed);t.verifyTrue(isnan(out.stats.p));
end
function testModelLabelHasReferenceTailCountsAndNoQuickBracket(t)
[S,R,report]=data(t);S=bind(S,R,report);R=gaPairedModelPreview('resolve',R,S);
f=figure('Visible','off');guard=onCleanup(@()delete(f));ax=axes(f); %#ok<NASGU>
scatter(ax,ones(size(R.metricVals)),R.metricVals);ylim(ax,[0 15]);before=ylim(ax);
gaDrawROISignificance(ax,R,S,[0 0 0]);label=findall(ax,'Tag','GA_ROI_PLabel');text=strjoin(get(label,'String'),' ');
t.verifyTrue(contains(text,gaFormatPValue(report.model.p)));t.verifyTrue(contains(text,'Mixed model reference'));
t.verifyTrue(contains(text,'injection 1'));t.verifyTrue(contains(text,'100 pM'));t.verifyTrue(contains(text,'one-sided > 0'));
t.verifyTrue(contains(text,'6 animals, 12 pairs'));t.verifyEmpty(findall(ax,'Tag','GA_ROI_PBracket'));
gaPairedModelPreview('layout',ax);t.verifyEqual(ylim(ax),before);
end
function testTitrationUsesSameModelWithoutPooledPairwiseTests(t)
[S,R,report]=data(t);original=gaTitration('summarize',R,S);
S=bind(S,R,report);R=gaPairedModelPreview('resolve',R,S);f=figure('Visible','off');guard=onCleanup(@()delete(f)); %#ok<NASGU>
ax=axes(f);D=gaTitration('plot',ax,R,S,[0 0 0],[0 .4 .8],[.6 .6 .6],false);
t.verifyEqual(D.categoryMean,original.categoryMean);t.verifyEqual(D.categoryPoints,original.categoryPoints);
t.verifyEqual(D.comparisonResults.familySize,0);t.verifyEmpty(findall(ax,'Tag','GA_TitrationPValue'));
text=strjoin(get(findall(ax,'Tag','GA_ROI_PLabel'),'String'),' ');t.verifyTrue(contains(text,gaFormatPValue(report.model.p)));
end
function testPublicationRendererAndPngKeepModelLabel(t)
[S,R,report]=data(t);S=bind(S,R,report);R=gaPairedModelPreview('resolve',R,S);
f=figure('Visible','off','Position',[100 100 1000 700]);guard=onCleanup(@()delete(f)); %#ok<NASGU>
for preset=[1 3]
 ax=gaTitrationPublication('render',f,R,S,struct('preset',preset,'preview',false,'theme','Light','showLegend',false));
 text=strjoin(get(findall(ax,'Tag','GA_ROI_PLabel'),'String'),' ');t.verifyTrue(contains(text,gaFormatPValue(report.model.p)));
 t.verifyEmpty(findall(ax,'Tag','GA_TitrationBracket'));meta=getappdata(ax,'GA_TitrationPaper');t.verifyGreaterThan(meta.annotationBandPixels,0);
end
file=fullfile(t.TestData.work,'model.png');exportgraphics(f,file,'Resolution',100);t.verifyTrue(isfile(file));
end
function testStandaloneDialogCannotApplyWithoutHost(t)
[~,R,report]=data(t);T=report.sourceOriginal;T.InjectionNumber=t.TestData.order;
f=gaPairedInjectionDialog(T,R.metricName,[],repmat("100 pM",height(T),1));guard=onCleanup(@()delete(f)); %#ok<NASGU>
invoke(findobj(f,'Tag','GA_InjectionRun'));t.verifyNotEmpty(getappdata(f,'GA_StatisticsReport'));
t.verifyEqual(get(findobj(f,'Tag','GA_InjectionUsePreview'),'Enable'),'off');
end
function testActualGuiApplyInvalidateSwitchAndExportSnapshot(t)
[S,~,~]=data(t);f=GroupAnalysis('startDir',t.TestData.work);guard=onCleanup(@()delete(f)); %#ok<NASGU>
live=guidata(f);live.subj=S.subj;live.titrationAssignments=S.titrationAssignments;
t.verifyEqual(get(live.hPrevPValueLabel,'Parent'),live.hPrevInferenceControls);
t.verifyEqual(get(live.hPrevPValueLabel,'String'),'Plot p-value:');
display=cell(size(S.subj,1),10);
for i=1:size(S.subj,1)
 display(i,:)={true,S.subj{i,2},'',sprintf('scan%d',t.TestData.order(i)),S.subj{i,3},S.subj{i,4},S.subj{i,7},'',false,'Ready'};
end
set(live.hTable,'Data',display);items=get(live.hTC_Metric,'String');set(live.hTC_Metric,'Value',find(strcmp(items,'Fixed interval mean'),1));
set(live.hPlat0,'String','6');set(live.hPlat1,'String','9');guidata(f,live);
invoke(findobj(f,'Tag','GA_ROI_PairedModel'));
paired=findall(0,'Type','figure','Tag','GA_PairedInjectionWindow');own=onCleanup(@()delete(paired));t.verifyNumElements(paired,1); %#ok<NASGU>
pairs=findobj(paired,'Tag','GA_InjectionPairs');table=get(pairs,'Data');
for i=1:size(table,1),table{i,4}=mod(i-1,2)+1;table{i,5}='100 pM';end
set(pairs,'Data',table);cb=get(pairs,'CellEditCallback');cb(pairs,[]);
tail=findobj(paired,'Tag','GA_InjectionTail');set(tail,'Value',2);invoke(tail);
invoke(findobj(paired,'Tag','GA_InjectionRun'));report=getappdata(paired,'GA_StatisticsReport');t.verifyNotEmpty(report);
button=findobj(paired,'Tag','GA_InjectionUsePreview');t.verifyEqual(get(button,'Enable'),'on');invoke(button);
live=guidata(f);t.verifyEqual(live.roiPValueSource,'Paired model');plotted=getappdata(live.ax2,'GroupROIResult');
t.verifyEqual(plotted.stats.p,report.model.p);t.verifyEqual(live.lastROI.stats.p,report.model.p);
t.verifyNotEmpty(findall(live.ax2,'Tag','GA_ROI_PLabel'));t.verifyEmpty(findall(live.ax2,'Tag','GA_ROI_PBracket'));
source=live.hPrevPValueSource;set(source,'Value',1);invoke(source);live=guidata(f);
t.verifyEqual(live.roiPValueSource,'Quick test');quick=getappdata(live.ax2,'GroupROIResult');t.verifyFalse(isfield(quick.stats,'roiPreviewSource'));
set(source,'Value',2);invoke(source);set(tail,'Value',1);invoke(tail);live=guidata(f);
stale=getappdata(live.ax2,'GroupROIResult');t.verifyTrue(isnan(stale.stats.p));t.verifyEqual(get(button,'Enable'),'off');
invoke(findobj(paired,'Tag','GA_InjectionRun'));invoke(button);live=guidata(f);
set(live.hPlat1,'String','10');invoke(live.hPlat1);live=guidata(f);stale=getappdata(live.ax2,'GroupROIResult');t.verifyTrue(isnan(stale.stats.p));
end
function [S,R,report,order]=fixture(base,folder)
S=base;S.testType='None';S.roiPValueSource='Quick test';S.previewBottomView='Groups';
S.tc_metric='Plateau';S.tc_plateauMin0=6;S.tc_plateauMin1=9;S.tc_peakSearchMin0=6;S.tc_peakSearchMin1=10;
S.subj=cell(24,9);order=zeros(24,1);row=0;
for a=1:6,for scan=1:2,for side=1:2
 row=row+1;group='PACAP';if side==2,group='Control';end
 file=fullfile(folder,sprintf('RGRO_20261105_MM_B6J_%d_scan%d_%s.txt',1000+a,scan,group));
 value=2+.1*a+.02*scan;if side==1,value=value+3+.5*scan+.7*sin(a)+.2*sin(a*scan);end
 fid=fopen(file,'w');fprintf(fid,'# PSC_REBASED: 1\n# columns: time_sec time_min PSC\n');
 for minute=0:.25:20,fprintf(fid,'%.8g %.8g %.12g\n',60*minute,minute,value+.01*sin(minute));end;fclose(fid);
 S.subj(row,:)={true,sprintf('Mouse%d',a),group,'Awake',sprintf('Mouse%d',a),'',file,'','Ready'};order(row)=scan;
end,end,end
S.titrationAssignments=gaTitration('assign',cell(0,2),S.subj,1:24,'100 pM');
[R,S.cache]=GroupAnalysis_Common('runROITimecourseAnalysis',S,S.subj,S.cache);
T=gaStatsInput(R.metricVals,R.subjTable);raw=gaPairedInjectionInput(T,repmat("100 pM",24,1),R.subjTable);
T.Recording=raw.Recording;raw.InjectionNumber=order;P=gaPairedInjectionPairs(raw,struct());
O=struct('ModelStructure','auto','InjectionMode','categorical','DoseMode','categorical','Tail','right','ReferenceInjection',1,'ReferenceDoseM',1e-10);
report=struct('model',gaPairedInjectionModel(P,O),'sourceOriginal',T,'endpoint',R.metricName,'options',O);
end
function [S,R,report]=data(t),S=t.TestData.S;R=t.TestData.R;report=t.TestData.report;end
function S=bind(S,R,report),S=gaPairedModelPreview('bind',S,R,report,gaPairedModelPreview('request',S,R.subjTable),'owner');end
function S=changeWindow(S),S.tc_plateauMin1=S.tc_plateauMin1+1;end
function S=changeBaseline(S),S.tc_baseMin0=S.tc_baseMin0+.1;end
function S=changeDose(S),S.titrationAssignments{1,2}=1e-9;end
function S=changeSubject(S),S.subj{1,2}='Different animal';end
function invoke(h),cb=get(h,'Callback');cb(h,[]);end
