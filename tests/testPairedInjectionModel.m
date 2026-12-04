function tests=testPairedInjectionModel
tests=functiontests(localfunctions);
end
function setupOnce(t)
addpath(fileparts(fileparts(mfilename('fullpath'))));deConfUSIon_setup();
end
function setup(t)
t.TestData.work=tempname;mkdir(t.TestData.work);t.TestData.rng=rng;rng(27);
[t.TestData.raw,t.TestData.pairs]=fixture();
end
function teardown(t)
rng(t.TestData.rng);[~,a]=fileattrib(t.TestData.work);[~,b]=fileattrib(tempdir);
assert(startsWith(a.Name,[b.Name filesep],'IgnoreCase',true));rmdir(t.TestData.work,'s');
end
function testMatchingUsesAnimalAndScanNotRows(t)
T=t.TestData.raw;T=T(randperm(height(T)),:);[P,audit]=gaPairedInjectionPairs(T,struct('Target','PACAP','Control','Control'));
t.verifyEqual(height(P),32);t.verifyTrue(all(P.Include));t.verifyEmpty(audit.ignoredRows);
for i=1:height(P)
 a=T.Value(strcmpi(T.Animal,P.Animal(i))&strcmpi(T.Recording,P.Recording(i))&T.Treatment=="PACAP");
 b=T.Value(strcmpi(T.Animal,P.Animal(i))&strcmpi(T.Recording,P.Recording(i))&T.Treatment=="Control");
 t.verifyEqual(P.Difference(i),a-b,'AbsTol',1e-12);
end
end
function testInputDoesNotGuessInjectionNumberFromScan(t)
source=table(["m1";"m1"],["PACAP";"Control"],repmat("",2,1),[5;2], ...
 ["C:/animal/scan5_ROI_Target.txt";"C:/animal/scan5_ROI_Control.txt"], ...
 'VariableNames',{'Animal','FactorA','FactorB','Value','SourceFile'});
R=gaPairedInjectionInput(source,["100 pM";""]);t.verifyEqual(R.Recording(1),R.Recording(2));
t.verifyTrue(all(isnan(R.InjectionNumber)));t.verifyEqual(R.Dose,["100 pM";""]);
end
function testDuplicatesNeedExplicitAveraging(t)
T=t.TestData.raw;extra=T(1,:);extra.Value=extra.Value+2;T=[T;extra];
t.verifyError(@()gaPairedInjectionPairs(T,struct()),'GroupAnalysis:InjectionDuplicates');
[P,~]=gaPairedInjectionPairs(T,struct('AverageROIs',true));
t.verifyEqual(P.Target(1),t.TestData.pairs.Target(1)+1,'AbsTol',1e-12);
t.verifyEqual(numel(P.TargetRows{1}),2);
end
function testIncompleteAndNonfinitePairsAreAudited(t)
T=t.TestData.raw;T(2,:)=[];T.Value(5)=NaN;
[P,~]=gaPairedInjectionPairs(T,struct());t.verifyEqual(height(P),32);t.verifyEqual(sum(~P.Include),2);
t.verifyTrue(all(strlength(P.TechnicalReason(~P.Include))>0));
end
function testCategoricalReferenceAndAllTailsAgainstMatlab(t)
P=t.TestData.pairs;o=struct('ReferenceInjection',3,'ReferenceDoseM',1e-9);
M=table(categorical(P.Animal),P.Target-P.Control,categorical(P.InjectionNumber,[3 1 2 4],{'I3','I1','I2','I4'}), ...
 categorical(P.Dose,["1 nM","100 pM"],{'D1','D2'}),'VariableNames',{'Animal','Difference','Injection','Dose'});
reference=fitlme(M,'Difference ~ Injection + Dose + (1|Animal)','FitMethod','REML','DummyVarCoding','reference');
[b,~,s]=fixedEffects(reference,'DFMethod','satterthwaite');
for tail={'both','right','left'}
 o.Tail=tail{1};r=gaPairedInjectionModel(P,o);
 t.verifyEqual(r.effect,b(1),'AbsTol',1e-8);t.verifyEqual(r.df,s.DF(1),'AbsTol',1e-6);
 t.verifyEqual(r.nAnimals,8);t.verifyEqual(r.nPairs,32);
 p=2*tcdf(-abs(s.tStat(1)),s.DF(1));
 if strcmp(tail{1},'right'),p=tcdf(-s.tStat(1),s.DF(1));elseif strcmp(tail{1},'left'),p=tcdf(s.tStat(1),s.DF(1));end
 t.verifyEqual(r.p,p,'AbsTol',1e-8);
end
end
function testLinearAndLogDoseAgainstMatlab(t)
P=t.TestData.pairs;o=struct('InjectionMode','linear','DoseMode','log10','ReferenceInjection',2,'ReferenceDoseM',1e-10);
r=gaStatsEngine(P,withMethod(o));dose=arrayfun(@(s)gaTitration('parse',char(s)),P.Dose);
M=table(categorical(P.Animal),P.Difference,P.InjectionNumber-2,log10(dose/1e-10), ...
 'VariableNames',{'Animal','Difference','InjectionC','LogDoseC'});
model=fitlme(M,'Difference ~ InjectionC + LogDoseC + (1|Animal)','FitMethod','REML','DummyVarCoding','reference');
[b,~,stats]=fixedEffects(model,'DFMethod','satterthwaite');
t.verifyEqual(r.effect,b(1),'AbsTol',1e-8);t.verifyEqual(r.p,stats.pValue(1),'AbsTol',1e-8);
t.verifyEqual(r.ci,[stats.Lower(1) stats.Upper(1)],'AbsTol',1e-7);
end
function testTechnicalExclusionsNeedReasonAndPreservePairs(t)
P=t.TestData.pairs;before=P;P.Include(1)=false;
t.verifyError(@()gaPairedInjectionModel(P,struct()),'GroupAnalysis:InjectionQC');
P.TechnicalReason(1)="Motion before infusion";r=gaPairedInjectionModel(P,struct());
t.verifyEqual(r.nPairs,31);t.verifyEqual(height(r.pairAudit),32);
t.verifyEqual(r.pairAudit.TechnicalReason(1),"Motion before infusion");
t.verifyEqual(P.Target,before.Target);t.verifyEqual(P.Control,before.Control);
end
function testConfoundedDoseOrderCannotBeSeparated(t)
P=t.TestData.pairs;P.Dose=""+string(P.InjectionNumber)+" nM";
t.verifyError(@()gaPairedInjectionModel(P,struct()),'GroupAnalysis:InjectionConfounding');
end
function testInteractionAndMissingCells(t)
P=t.TestData.pairs;r=gaPairedInjectionModel(P,struct('Interaction',true));
t.verifyTrue(contains(r.formula,'Injection*Dose'));t.verifyTrue(isfinite(r.p));
P=P(~(P.InjectionNumber==4&P.Dose=="100 pM"),:);
t.verifyError(@()gaPairedInjectionModel(P,struct('Interaction',true)),'GroupAnalysis:InjectionConfounding');
end
function testRequiredMetadataAndReferences(t)
P=t.TestData.pairs;P.InjectionNumber(1)=NaN;
t.verifyError(@()gaPairedInjectionModel(P,struct()),'GroupAnalysis:InjectionNumber');
P=t.TestData.pairs;P.Dose(1)="";
t.verifyError(@()gaPairedInjectionModel(P,struct()),'GroupAnalysis:InjectionDose');
P=t.TestData.pairs;t.verifyError(@()gaPairedInjectionModel(P,struct('ReferenceInjection',9)),'GroupAnalysis:InjectionReference');
t.verifyError(@()gaPairedInjectionModel(P,struct('ReferenceDoseM',1e-6)),'GroupAnalysis:InjectionReference');
end
function testConstantCovariatesAndNoRepeatedAnimals(t)
P=t.TestData.pairs;P.Dose(:)="100 pM";P.InjectionNumber(:)=1;r=gaPairedInjectionModel(P,struct());
t.verifyTrue(contains(r.formula,'~ 1 +'));t.verifyTrue(any(contains(r.warnings,'constant')));
P=t.TestData.pairs;P=P(P.InjectionNumber==1,:);
t.verifyError(@()gaPairedInjectionModel(P,struct()),'GroupAnalysis:InjectionSamples');
end
function testDoseAliasesAndDisagreement(t)
T=t.TestData.raw;T.Dose(1)="0.1 nM";[P,~]=gaPairedInjectionPairs(T,struct());
t.verifyEqual(P.Dose(1),"100 pM");
extra=T(1,:);extra.Dose="10 nM";T=[T;extra];
t.verifyError(@()gaPairedInjectionPairs(T,struct('AverageROIs',true)),'GroupAnalysis:InjectionMetadata');
end
function testSetupRestoresMetadataByIdentityAndKeepsCurrentValues(t)
T=t.TestData.raw;P=t.TestData.pairs;file=fullfile(t.TestData.work,'setup.mat');o=struct('Target','PACAP','Control','Control');
gaPairedInjectionSetup('save',file,T,P,o,'Fixed window PSC');
order=randperm(height(T));current=T(order,:);[raw,pairs,options]=gaPairedInjectionSetup('load',file,current,'Fixed window PSC');
t.verifyEqual(raw.Value,current.Value);t.verifyEqual(options,o);t.verifyEqual(sort(pairs.Difference),sort(P.Difference));
t.verifyError(@()gaPairedInjectionSetup('save',file,T,P,o,'Fixed window PSC'),'GroupAnalysis:InjectionSetupExists');
current.Value(1)=current.Value(1)+1;t.verifyError(@()gaPairedInjectionSetup('load',file,current,'Fixed window PSC'),'GroupAnalysis:InjectionSetupMismatch');
end
function testReportExportsAuditAndModel(t)
P=t.TestData.pairs;r=gaPairedInjectionModel(P,struct());
report=struct('endpoint','PSC difference','model',r,'rawRows',t.TestData.raw,'options',struct(), ...
 'contrasts',struct('comparisons',struct([])));
folder=fullfile(t.TestData.work,'report');gaStatsExport(report,folder);
t.verifyTrue(isfile(fullfile(folder,'injection_pair_audit.tsv')));t.verifyTrue(isfile(fullfile(folder,'mixed_model_covariates.tsv')));
loaded=load(fullfile(folder,'statistics.mat'));t.verifyEqual(loaded.report,report);
end
function testRealGuiEditsMetadataAndFits(t)
v=get(0,'DefaultFigureVisible');set(0,'DefaultFigureVisible','off');restore=onCleanup(@()set(0,'DefaultFigureVisible',v)); %#ok<NASGU>
T=t.TestData.raw;S=table(T.Animal,T.Treatment,repmat("",height(T),1),T.Value,T.Recording,T.SourceFile,T.InjectionNumber, ...
 'VariableNames',{'Animal','FactorA','FactorB','Value','Recording','SourceFile','InjectionNumber'});
f=gaPairedInjectionDialog(S,'Fixed window PSC',[],T.Dose);own=onCleanup(@()delete(f)); %#ok<NASGU>
hPairs=findobj(f,'Tag','GA_InjectionPairs');data=get(hPairs,'Data');t.verifyEqual(size(data,1),32);
for i=1:size(data,1)
 ix=find(t.TestData.pairs.Animal==string(data{i,2})&t.TestData.pairs.Recording==string(data{i,3}),1);
 data{i,4}=t.TestData.pairs.InjectionNumber(ix);data{i,5}=char(t.TestData.pairs.Dose(ix));
end
set(hPairs,'Data',data);cb=get(hPairs,'CellEditCallback');cb(hPairs,[]);
invoke(findobj(f,'Tag','GA_InjectionRun'));report=getappdata(f,'GA_StatisticsReport');
t.verifyNotEmpty(report);t.verifyEqual(report.model.nPairs,32);t.verifyEqual(report.model.nAnimals,8);
invoke(findobj(f,'Tag','GA_InjectionMatch'));data=get(hPairs,'Data');t.verifyTrue(all(cellfun(@isfinite,data(:,4))));
t.verifyFalse(isappdata(f,'GA_StatisticsReport'));
end
function testGeneralModelPickerOpensPairedWorkflow(t)
v=get(0,'DefaultFigureVisible');set(0,'DefaultFigureVisible','off');restore=onCleanup(@()set(0,'DefaultFigureVisible',v)); %#ok<NASGU>
T=t.TestData.raw;S=table(T.Animal,T.Treatment,repmat("",height(T),1),T.Value,T.Recording,T.SourceFile, ...
 'VariableNames',{'Animal','FactorA','FactorB','Value','Recording','SourceFile'});
f=gaStatsModelDialog(S,'Fixed window PSC');own=onCleanup(@()delete(f)); %#ok<NASGU>
popup=findobj(f,'Tag','GA_StatsModelMethod');c=gaStatsCatalog();set(popup,'Value',find(strcmp({c.id},'pairedmixed')));invoke(popup);
paired=findall(0,'Type','figure','Tag','GA_PairedInjectionWindow');owned=onCleanup(@()delete(paired)); %#ok<NASGU>
t.verifyNotEmpty(paired);t.verifyEqual(get(popup,'Value'),1);
end
function testActualGroupEntryLoadsRepeatedScanRoiFiles(t)
v=get(0,'DefaultFigureVisible');set(0,'DefaultFigureVisible','off');restore=onCleanup(@()set(0,'DefaultFigureVisible',v)); %#ok<NASGU>
f=GroupAnalysis('startDir',t.TestData.work);own=onCleanup(@()delete(f)); %#ok<NASGU>
s=guidata(f);subjects=cell(12,9);display=cell(12,10);row=0;expected=zeros(12,1);
for animal=1:3,for scan=1:2,for side=1:2
 row=row+1;group='PACAP';if side==2,group='Control';end
 file=fullfile(t.TestData.work,sprintf('RGRO_20261105_MM_B6J_%d_scan%d_%s.txt',1000+animal,scan,group));
 expected(row)=10+animal+scan+side;fid=fopen(file,'w');fprintf(fid,'# PSC_REBASED: 1\n# columns: time_sec time_min PSC\n');
 for minute=0:.25:20,fprintf(fid,'%.8g %.8g %.12g\n',60*minute,minute,expected(row));end;fclose(fid);
 subjects(row,:)={true,sprintf('Mouse%d',animal),group,'Awake',sprintf('Mouse%d',animal),'',file,'','Ready'};
 display(row,:)={true,sprintf('Mouse%d',animal),'',sprintf('scan%d',scan),group,'Awake',file,'',false,'Ready'};
end,end,end
s.subj=subjects;set(s.hTable,'Data',display);items=get(s.hTC_Metric,'String');set(s.hTC_Metric,'Value',find(strcmp(items,'Fixed interval mean'),1));
set(s.hPlat0,'String','6');set(s.hPlat1,'String','9');guidata(f,s);
invoke(findobj(f,'Tag','GA_StatsModel'));
general=findall(0,'Type','figure','Tag','GA_StatsModelWindow');owned=onCleanup(@()delete(general)); %#ok<NASGU>
t.verifyNumElements(general,1);c=gaStatsCatalog();popup=findobj(general,'Tag','GA_StatsModelMethod');
set(popup,'Value',find(strcmp({c.id},'pairedmixed')));invoke(popup);
paired=findall(0,'Type','figure','Tag','GA_PairedInjectionWindow');owns=onCleanup(@()delete(paired)); %#ok<NASGU>
t.verifyNumElements(paired,1);data=get(findobj(paired,'Tag','GA_InjectionPairs'),'Data');t.verifyEqual(size(data,1),6);
source=get(findobj(paired,'Tag','GA_InjectionRawRows'),'Data');t.verifyEqual(cell2mat(source(:,4)),expected,'AbsTol',1e-10);
t.verifyEqual(guidata(f).subj(:,7),subjects(:,7));
end
function [T,P]=fixture()
n=32;animal=repelem((1:8)',4);inj=repmat((1:4)',8,1);doseIndex=1+mod(animal+inj,2);
dose=repmat("100 pM",n,1);dose(doseIndex==2)="1 nM";
difference=3+.5*inj+2*(doseIndex-1)+sin(animal)+.3*randn(n,1);control=2+.2*animal+.1*sin(inj);
T=table(repelem("m"+animal,2),repelem("scan"+inj,2),repmat(["PACAP";"Control"],n,1), ...
 reshape([control+difference control]',[],1),repelem(inj,2),repelem(dose,2), ...
 "C:/roi/file"+(1:2*n)'+".txt",'VariableNames',{'Animal','Recording','Treatment','Value','InjectionNumber','Dose','SourceFile'});
[P,~]=gaPairedInjectionPairs(T,struct());
end
function O=withMethod(O),O.Method='pairedmixed';end
function invoke(h),cb=get(h,'Callback');cb(h,[]);end
