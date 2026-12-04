function tests=testGroupStatistics
tests=functiontests(localfunctions);
end
function setupOnce(t)
root=fileparts(fileparts(mfilename('fullpath')));addpath(root);deConfUSIon_setup();t.TestData.root=root;
end
function testWelchStudentAndDirections(t)
x=[1;3;5;6;9];y=[-.2;1;1.5;2];T=make([x;y],[repmat("PACAP",5,1);repmat("Control",4,1)]);
for method={'welch','student'}
 for tail={'both','right','left'}
  o=struct('Method',method{1},'Tail',tail{1});r=gaStatsEngine(T,o);
  vartype='unequal';if strcmp(method{1},'student'),vartype='equal';end
  [~,p,ci,s]=ttest2(x,y,'Vartype',vartype,'Tail',tail{1});
  t.verifyEqual(r.p,p,'AbsTol',1e-12);t.verifyEqual(r.ci,ci(:)','AbsTol',1e-10);t.verifyEqual(r.t,s.tstat,'AbsTol',1e-12);
 end
end
end
function testPairedIdentityOrderAndMissing(t)
x=[1;3;6;9];y=[0;1;2;4];T=make([x;y],[repmat("PACAP",4,1);repmat("Control",4,1)]);
T.Animal=["m1";"m2";"m3";"m4";"m1";"m2";"m3";"m4"];
T=T([1:4 8 5 7 6],:);T.Value(5)=NaN;r=gaStatsEngine(T,struct('Method','paired'));
[~,p,ci]=ttest(x(1:3),y(1:3));t.verifyEqual(r.p,p,'AbsTol',1e-12);t.verifyEqual(r.ci,ci(:)','AbsTol',1e-10);
t.verifyEqual(r.pairing.nPairs,3);t.verifyEqual(r.pairing.unmatchedKeys,{'m4'});
t.verifyError(@()gaStatsEngine(T,struct('Method','welch')),'GroupAnalysis:StatsIndependence');
end
function testExplicitAggregation(t)
T=make([1;2;4;2;4;7],["A";"A";"A";"B";"B";"B"]);T=[T;T(1,:)];T.Value(end)=3;
t.verifyError(@()gaStatsEngine(T,struct('Method','welch')),'GroupAnalysis:StatsDuplicates');
r=gaStatsEngine(T,struct('Method','welch','Aggregate',true));
[~,p]=ttest2([2;2;4],[2;4;7],'Vartype','unequal');t.verifyEqual(r.p,p,'AbsTol',1e-12);
t.verifyEqual(r.inputTable.ContributingRows{1},[1 7]);
end
function testLegacyQuickTestKeepsValuesAndWarnsOnRepeatedAnimals(t)
subjects=cell(6,9);subjects(:,2)={'m1';'m1';[];'m2';'m3';'m4'};subjects(:,3)={'A';'A';'A';'B';'B';'B'};
S=struct('testType','Two-sample t-test (Welch)','testTail','both','alpha',.05,'colorMode','Auto');
x=[1;3;8;0;1;2];r=GroupAnalysis_Common('computeStats',x,subjects(:,3),S,subjects);
[~,p]=ttest2(x(1:3),x(4:6),'Vartype','unequal');t.verifyEqual(r.p,p,'AbsTol',1e-12);
t.verifyTrue(any(contains(r.warnings,'Repeated Animal IDs')));
end
function testRankMethodsAndQuickRoute(t)
x=[1;2;4;5;8];y=[0;1;2;3;4];T=make([x;y],[repmat("A",5,1);repmat("B",5,1)]);
for tail={'both','right','left'}
 r=gaStatsEngine(T,struct('Method','ranksum','Tail',tail{1}));p=ranksum(x,y,'Tail',tail{1});t.verifyEqual(r.p,p,'AbsTol',1e-12);
 P=T;P.Animal(6:10)=P.Animal(1:5);r=gaStatsEngine(P,struct('Method','signedrank','Tail',tail{1}));
 p=signrank(x,y,'Tail',tail{1});t.verifyEqual(r.p,p,'AbsTol',1e-12);
end
subjects=cell(10,9);subjects(:,2)=cellstr(T.Animal);subjects(:,3)=cellstr(T.FactorA);subjects(:,4)={''};subjects(:,5)=subjects(:,2);
S=struct('testType','Mann-Whitney U (independent)','alpha',.05,'testTail','both');
r=GroupAnalysis_Common('computeStats',T.Value,subjects(:,3),S,subjects);t.verifyEqual(r.p,ranksum(x,y),'AbsTol',1e-12);
% Right tail must follow the same PACAP-first order displayed by the GUI.
subjects(:,3)=[repmat({'Control'},5,1);repmat({'PACAP'},5,1)];S.testTail='right';
r=GroupAnalysis_Common('computeStats',T.Value,subjects(:,3),S,subjects);t.verifyEqual(r.p,ranksum(y,x,'Tail','right'),'AbsTol',1e-12);
end
function testOneSampleAndSignedRankZero(t)
T=make([1;2;3;6;8],repmat("PACAP",5,1));r=gaStatsEngine(T,struct('Method','onesample','Tail','left'));
[~,p]=ttest(T.Value,0,'Tail','left');t.verifyEqual(r.p,p,'AbsTol',1e-12);
r=gaStatsEngine(T,struct('Method','signedrank1'));t.verifyEqual(r.p,signrank(T.Value,0),'AbsTol',1e-12);
T.Value(:)=0;t.verifyError(@()gaStatsEngine(T,struct('Method','signedrank1')),'GroupAnalysis:StatsVariance');
end
function testQuickGroupsKeepConditionAsMetadata(t)
T=make([1;2;4;5;8;0;1;2;3;4],[repmat("PACAP",5,1);repmat("Control",5,1)]);
T.FactorB=[repmat("PACAP infusion",5,1);repmat("vehicle infusion",5,1)];
subjects=cell(height(T),9);subjects(:,2)=cellstr(T.Animal);subjects(:,3)=cellstr(T.FactorA);
subjects(:,4)=cellstr(T.FactorB);subjects(:,5)=subjects(:,2);before=subjects;
catalog=gaStatsCatalog();ids={'welchanova','ranksum','kruskal'};
for i=1:numel(ids)
 method=catalog(strcmp({catalog.id},ids{i}));
 S=struct('testType',method.quickLabel,'alpha',.05,'testTail','both','colorMode','Auto');
 r=GroupAnalysis_Common('computeStats',T.Value,subjects(:,3),S,subjects);
 reference=T;reference.Condition=reference.FactorB;reference.FactorB(:)="(unused)";
 expected=gaStatsEngine(reference,struct('Method',method.id));
 t.verifyEqual(r.p,expected.p,'AbsTol',1e-12);
 t.verifyEqual(r.inputTable.Condition,T.FactorB);t.verifyEqual(r.levelsB,"(unused)");
 t.verifyTrue(any(contains(r.warnings,'Quick test compares Group only')));
end
t.verifyEqual(subjects,before);
% The explicit two-factor workspace still rejects an unfiltered one-factor model.
t.verifyError(@()gaStatsEngine(T,struct('Method','ranksum')),'GroupAnalysis:StatsFactor');
% Ignoring condition as a factor must not permit pseudoreplicated animal rows.
subjects{6,2}=subjects{1,2};
S.testType='Mann-Whitney U (independent)';
t.verifyError(@()GroupAnalysis_Common('computeStats',T.Value,subjects(:,3),S,subjects),'GroupAnalysis:StatsIndependence');
end
function testQuickPairedAndRepeatedGroupsWithConditionLabels(t)
W=[1 2 4;2 3 7;4 4 8;3 5 6;6 7 10];n=size(W,1);
T=make(W(:),repelem(["low";"mid";"high"],n));T.Animal=repmat("m"+(1:n)',3,1);
subjects=cell(height(T),9);subjects(:,2)=cellstr(T.Animal);subjects(:,3)=cellstr(T.FactorA);
subjects(:,4)=cellstr(repelem(["first infusion";"second infusion";"third infusion"],n));subjects(:,5)=subjects(:,2);
for method={'Repeated-measures ANOVA (groups)','Friedman (matched groups)'}
 S=struct('testType',method{1},'alpha',.05,'testTail','both','colorMode','Auto');
 r=GroupAnalysis_Common('computeStats',T.Value,subjects(:,3),S,subjects);
 id='rm1';if contains(method{1},'Friedman'),id='friedman';end
 expected=gaStatsEngine(T,struct('Method',id));t.verifyEqual(r.p,expected.p,'AbsTol',1e-12);t.verifyEqual(r.pairing.nPairs,n);
end
subjects=subjects(1:2*n,:);values=T.Value(1:2*n);S.testType='Paired t-test (matched PairID / animal)';
for tail={'both','right','left'}
 S.testTail=tail{1};r=GroupAnalysis_Common('computeStats',values,subjects(:,3),S,subjects);
 [~,p]=ttest(W(:,1),W(:,2),'Tail',tail{1});t.verifyEqual(r.p,p,'AbsTol',1e-12);t.verifyEqual(r.pairing.nPairs,n);
end
S.testTail='both';S.testType='Wilcoxon signed-rank (paired)';
r=GroupAnalysis_Common('computeStats',values,subjects(:,3),S,subjects);
t.verifyEqual(r.p,signrank(W(:,1),W(:,2)),'AbsTol',1e-12);t.verifyEqual(r.pairing.nPairs,n);
subjects=subjects(1:n,:);subjects(:,4)={'one';'two';'one';'two';'one'};S.testType='Wilcoxon signed-rank (vs 0)';
r=GroupAnalysis_Common('computeStats',W(:,1),subjects(:,3),S,subjects);
t.verifyEqual(r.p,signrank(W(:,1),0),'AbsTol',1e-12);
end
function testOneWayAndWelchAnova(t)
x=[1;2;3;5;2;4;5;6;2;8;11;15];g=repelem(["A";"B";"C"],4);T=make(x,g);
r=gaStatsEngine(T,struct('Method','anova1'));[p,tab]=anova1(x,g,'off');t.verifyEqual(r.p,p,'AbsTol',1e-12);t.verifyEqual(r.F,tab{2,5},'AbsTol',1e-12);
r=gaStatsEngine(T,struct('Method','kruskal'));t.verifyEqual(r.p,kruskalwallis(x,g,'off'),'AbsTol',1e-12);
r=gaStatsEngine(T,struct('Method','welchanova'));
% Independently evaluated Welch (1951) formula for these groups.
means=[2.75;4.25;9];v=[35/12;35/12;30];n=[4;4;4];w=n./v;q=sum((1-w/sum(w)).^2./(n-1));
F=(sum(w.*(means-sum(w.*means)/sum(w)).^2)/2)/(1+q/4);
t.verifyEqual(r.F,F,'AbsTol',1e-10);t.verifyEqual(r.df,[2 8/(3*q)],'AbsTol',1e-10);
end
function testTwoWayIndependentAndCells(t)
T=factorial(false);r=gaStatsEngine(T,struct('Method','anova2'));
p=anovan(T.Value,{cellstr(T.FactorA),cellstr(T.FactorB)},'model','interaction','sstype',3,'display','off');
t.verifyEqual(r.terms.PValue,p,'AbsTol',1e-12);t.verifyTrue(isnan(r.p));
T=T(~(T.FactorA=="B"&T.FactorB=="high"),:);
t.verifyError(@()gaStatsEngine(T,struct('Method','anova2')),'GroupAnalysis:StatsCells');
end
function testRepeatedAnovaFriedmanAndCompleteCases(t)
W=[1 2 4;2 3 7;4 4 8;3 5 6;6 7 10];n=size(W,1);T=make(W(:),repelem(["low";"mid";"high"],n));T.Animal=repmat("m"+(1:n)',3,1);
r=gaStatsEngine(T,struct('Method','friedman'));t.verifyEqual(r.p,friedman(W,1,'off'),'AbsTol',1e-12);
r=gaStatsEngine(T,struct('Method','rm1'));
within=table(categorical(["low";"mid";"high"]),'VariableNames',{'FactorA'});
model=fitrm(array2table(W,'VariableNames',{'V001','V002','V003'}),'V001-V003 ~ 1','WithinDesign',within);
tab=ranova(model,'WithinModel','FactorA');t.verifyEqual(r.p,tab.pValueGG(3),'AbsTol',1e-12);
T=T(1:end-1,:);r=gaStatsEngine(T,struct('Method','rm1'));t.verifyEqual(r.pairing.nPairs,4);t.verifyEqual(r.pairing.unmatchedKeys,{'m5'});
end
function testTwoWayRepeatedAndMixed(t)
T=factorial(true);r=gaStatsEngine(T,struct('Method','rm2'));t.verifyEqual(height(r.terms),3);t.verifyTrue(all(isfinite(r.terms.PValue)));
% Between A, repeated B; unique animal IDs across A groups.
T=factorial(true);T.Animal=T.FactorA+T.Animal;r=gaStatsEngine(T,struct('Method','mixed'));
M=T;M.Animal=categorical(M.Animal);M.FactorA=categorical(M.FactorA);M.FactorB=categorical(M.FactorB);
m=fitlme(M,'Value ~ FactorA*FactorB + (1|Animal)','FitMethod','REML','DummyVarCoding','effects');tab=anova(m,'DFMethod','satterthwaite');
t.verifyEqual(r.terms.PValue,tab.pValue(2:end),'AbsTol',1e-10);
T.Animal(1)="other";t.verifyError(@()gaStatsEngine(T,struct('Method','mixed')),'GroupAnalysis:MixedDesign');
end
function testMultiplicityAndContrasts(t)
p=[.01 .03 NaN .04];t.verifyEqual(gaStatsAdjustP(p,'Holm'),[.04 .09 NaN .09],'AbsTol',1e-14);
t.verifyEqual(gaStatsAdjustP(p,'Bonferroni'),[.04 .12 NaN .16],'AbsTol',1e-14);
t.verifyEqual(gaStatsAdjustP(p,'Benjamini-Hochberg FDR'),[.04 4*.04/3 NaN 4*.04/3],'AbsTol',1e-14);
T=factorial(false);o=struct('Method','anova2','ContrastScope','A within each B','Correction','Holm','ContrastTest','Welch t-test');r=gaStatsEngine(T,o);c=gaStatsContrasts(r.inputTable,o);
t.verifyEqual(c.familySize,3);t.verifyEqual(c.nComputed,3);t.verifyEqual([c.comparisons.pAdjusted],gaStatsAdjustP([c.comparisons.pRaw],'Holm'));
T=factorial(true);r=gaStatsEngine(T,struct('Method','rm2'));c=gaStatsContrasts(r.inputTable,o);t.verifyEqual(c.nComputed,0);
o.ContrastTest='Paired t-test';c=gaStatsContrasts(r.inputTable,o);t.verifyEqual(c.nComputed,3);
o.ContrastTest='Wilcoxon signed-rank';c=gaStatsContrasts(r.inputTable,o);t.verifyEqual(c.nComputed,3);
first=c.comparisons(1);t.verifyEqual(first.pRaw,signrank(first.valuesLeft,first.valuesRight),'AbsTol',1e-12);
T=factorial(false);r=gaStatsEngine(T,struct('Method','anova2'));o.ContrastTest='Mann-Whitney U';c=gaStatsContrasts(r.inputTable,o);
first=c.comparisons(1);t.verifyEqual(first.pRaw,ranksum(first.valuesLeft,first.valuesRight),'AbsTol',1e-12);
D.categories=struct('key',{'a','b'},'label',{'PACAP','aCSF'},'doseM',{1e-10,NaN});
saved=struct('left','a','right','b','test','Mann-Whitney U','tail','both','show',true);
specs=gaTitrationComparisonSpecs(D,struct('titrationComparisons',saved));t.verifyEqual(specs.test,'Mann-Whitney U');
end
function testFactorGuardAndExport(t)
T=factorial(false);t.verifyError(@()gaStatsEngine(T,struct('Method','welch')),'GroupAnalysis:StatsFactor');
r=gaStatsEngine(T,struct('Method','anova2'));o=struct('ContrastScope','None');c=gaStatsContrasts(r.inputTable,o);
report=struct('endpoint','PSC plateau','options',o,'model',r,'contrasts',c);folder=tempname;
cleanup=onCleanup(@()remove(folder)); %#ok<NASGU>
gaStatsExport(report,folder);saved=load(fullfile(folder,'statistics.mat'));t.verifyEqual(saved.report,report);
t.verifyTrue(isfile(fullfile(folder,'model_effects.tsv')));t.verifyTrue(isfile(fullfile(folder,'statistics.json')));
t.verifyError(@()gaStatsExport(report,folder),'GroupAnalysis:StatsExportExists');
end
function testGuiHelpAndModelControls(t)
v=get(0,'DefaultFigureVisible');set(0,'DefaultFigureVisible','off');c=onCleanup(@()set(0,'DefaultFigureVisible',v)); %#ok<NASGU>
h=gaStatsHelp('mixed');own=onCleanup(@()delete(h)); %#ok<NASGU>
t.verifyNotEmpty(findobj(h,'Tag','GA_StatsHelpText'));
T=make([1;2;4;2;4;7],["A";"A";"A";"B";"B";"B"]);
f=gaStatsModelDialog(T,'PSC plateau');owned=onCleanup(@()delete(f)); %#ok<NASGU>
button=findobj(f,'Tag','GA_StatsModelRun');callback=get(button,'Callback');callback(button,[]);
r=getappdata(f,'GA_StatisticsReport');t.verifyEqual(r.model.method,'welch');t.verifyTrue(isfinite(r.model.p));
popup=findobj(f,'Tag','GA_StatsModelMethod');set(popup,'Value',2);cb=get(popup,'Callback');cb(popup,[]);
t.verifyFalse(isappdata(f,'GA_StatisticsReport'));t.verifyEqual(get(findobj(f,'Tag','GA_StatsModelExport'),'Enable'),'off');
end
function testActualGroupGuiStatisticsControls(t)
v=get(0,'DefaultFigureVisible');set(0,'DefaultFigureVisible','off');c=onCleanup(@()set(0,'DefaultFigureVisible',v)); %#ok<NASGU>
f=GroupAnalysis('startDir',tempdir);owned=onCleanup(@()delete(f)); %#ok<NASGU>
t.verifyNotEmpty(findobj(f,'Tag','GA_StatsHelp'));t.verifyNotEmpty(findobj(f,'Tag','GA_StatsModel'));
s=guidata(f);t.verifyEqual(get(s.hTest,'Value'),3);t.verifyEqual(s.testType,'Two-sample t-test (Student, equal var)');
end
function T=make(values,groups)
n=numel(values);T=table("m"+(1:n)',groups,repmat("(unused)",n,1),double(values(:)), ...
 'VariableNames',{'Animal','FactorA','FactorB','Value'});
end
function T=factorial(repeated)
A=repelem(["A";"B"],15);B=repmat(repelem(["low";"mid";"high"],5),2,1);animal=repmat((1:5)',6,1);
noise=[.1;-.4;.8;-.6;.3;-.2;.5;-.9;.7;.4;.6;-.3;.2;-.8;.9;-.7;.2;.5;-.1;.8;.4;-.5;.7;.2;-.6;-.1;.9;-.4;.3;-.8];
values=2*(A=="B")+3*(B=="mid")+5*(B=="high")+2*(A=="B"&B=="high")+animal+noise;
T=make(values,A);T.FactorB=B;if repeated,T.Animal="m"+animal;end
end
function remove(folder)
if ~isfolder(folder),return;end
[~,a]=fileattrib(folder);[~,b]=fileattrib(tempdir);assert(startsWith(a.Name,[b.Name filesep],'IgnoreCase',true));rmdir(folder,'s');
end
