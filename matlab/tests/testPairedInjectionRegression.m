function tests=testPairedInjectionRegression
tests=functiontests(localfunctions);
end
function setupOnce(~),addpath(fileparts(fileparts(mfilename('fullpath'))));deConfUSIon_setup();end
function testScreenshotDesignMatchesPairedTInAllDirections(t)
P=screenshotPairs();
for tail={'both','right','left'}
 O=struct('ModelStructure','auto','InjectionMode','none','DoseMode','categorical','Tail',tail{1});
 r=gaPairedInjectionModel(P,O);[~,p,ci,s]=ttest(P.Target,P.Control,'Tail',tail{1});
 t.verifyEqual(r.actualStructure,'regression');t.verifyEqual(r.nAnimals,7);t.verifyEqual(r.df,6);
 t.verifyEqual(r.p,p,'AbsTol',1e-12);t.verifyEqual(r.ci,ci(:)','AbsTol',1e-10);t.verifyEqual(r.t,s.tstat,'AbsTol',1e-10);
 t.verifyTrue(isnan(r.referenceInjection));t.verifyTrue(isnan(r.varianceComponents.animalIntercept));
 t.verifyFalse(contains(r.formula,'Animal'));
end
end
function testCategoricalAndLinearOrderMatchFitlm(t)
P=screenshotPairs();P.Difference=P.Target-P.Control;
for mode={'categorical','linear'}
 O=struct('ModelStructure','regression','InjectionMode',mode{1},'DoseMode','none','ReferenceInjection',3);
 r=gaPairedInjectionModel(P,O);
 if strcmp(mode{1},'linear')
  M=table(P.Difference,P.InjectionNumber-3,'VariableNames',{'Difference','InjectionC'});m=fitlm(M,'Difference ~ InjectionC');
 else
  M=table(P.Difference,categorical(P.InjectionNumber,[3 1 2 4],{'I3','I1','I2','I4'}),'VariableNames',{'Difference','Injection'});m=fitlm(M,'Difference ~ Injection');
 end
 t.verifyEqual(r.effect,m.Coefficients.Estimate(1),'AbsTol',1e-9);t.verifyEqual(r.p,m.Coefficients.pValue(1),'AbsTol',1e-9);
 t.verifyEqual(r.df,m.DFE);t.verifyEqual(r.diagnostics.residuals,m.Residuals.Raw,'AbsTol',1e-9);
end
end
function testOrderDoseRegressionAndInteraction(t)
P=largerPairs();O=struct('ModelStructure','regression','InjectionMode','linear','DoseMode','log10','Interaction',true, ...
 'ReferenceInjection',2,'ReferenceDoseM',1e-10);
r=gaPairedInjectionModel(P,O);dose=arrayfun(@(s)gaTitration('parse',char(s)),P.Dose);
M=table(P.Target-P.Control,P.InjectionNumber-2,log10(dose/1e-10),'VariableNames',{'Difference','InjectionC','LogDoseC'});
m=fitlm(M,'Difference ~ InjectionC*LogDoseC');
t.verifyEqual(r.coefficients.Estimate,m.Coefficients.Estimate,'AbsTol',1e-8);
t.verifyEqual(r.p,m.Coefficients.pValue(1),'AbsTol',1e-9);t.verifyEqual(height(r.modelEffects),4);
end
function testAutoMixedAndRegressionRejectRepeatedAnimals(t)
P=largerPairs();P.Animal="m"+ceil((1:height(P))'/2);
O=struct('ModelStructure','auto','InjectionMode','none','DoseMode','none');r=gaPairedInjectionModel(P,O);
t.verifyEqual(r.actualStructure,'mixed');t.verifyTrue(contains(r.formula,'(1|Animal)'));
O.ModelStructure='regression';t.verifyError(@()gaPairedInjectionModel(P,O),'GroupAnalysis:InjectionStructure');
end
function testCategoricalInteractionCodingAndPartialTests(t)
P=largerPairs();O=struct('ModelStructure','regression','InjectionMode','categorical','DoseMode','categorical', ...
 'Interaction',true,'ReferenceInjection',2,'ReferenceDoseM',1e-10);
r=gaPairedInjectionModel(P,O);m=fitlm(r.modelData,'Difference ~ Injection*Dose');
[found,index]=ismember(r.coefficients.Name,string(m.CoefficientNames));t.verifyTrue(all(found));
t.verifyEqual(r.coefficients.Estimate,m.Coefficients.Estimate(index),'AbsTol',1e-9);
t.verifyEqual(r.coefficients.SE,m.Coefficients.SE(index),'AbsTol',1e-9);
for term=["Injection","Dose","Injection:Dose"]
 names=r.coefficients.Name;
 if contains(term,':'),selected=contains(names,':');else,selected=startsWith(names,term+"_")&~contains(names,':');end
 columns=index(selected);H=zeros(numel(columns),numel(index));for j=1:numel(columns),H(j,columns(j))=1;end
 [p,F,df1]=coefTest(m,H);row=find(r.modelEffects.Term==term);
 t.verifyEqual(r.modelEffects.pValue(row),p,'AbsTol',1e-9);t.verifyEqual(r.modelEffects.FStat(row),F,'AbsTol',1e-8);
 t.verifyEqual(r.modelEffects.DF1(row),df1);t.verifyEqual(r.modelEffects.DF2(row),m.DFE);
end
end
function testExplicitMixedStillRejectsSingletonAnimals(t)
P=screenshotPairs();t.verifyError(@()gaPairedInjectionModel(P,struct('ModelStructure','mixed')),'GroupAnalysis:InjectionSamples');
t.verifyError(@()gaPairedInjectionModel(P,struct()),'GroupAnalysis:InjectionSamples');
end
function testTwoAnimalsInterceptRegression(t)
P=screenshotPairs();P=P(1:2,:);r=gaPairedInjectionModel(P,struct('ModelStructure','regression','InjectionMode','none','DoseMode','none'));
[~,p]=ttest(P.Target,P.Control);t.verifyEqual(r.df,1);t.verifyEqual(r.p,p,'AbsTol',1e-12);
end
function testRegressionStillChecksConfoundingAndQc(t)
P=largerPairs();P.Dose=string(P.InjectionNumber)+" nM";
t.verifyError(@()gaPairedInjectionModel(P,struct('ModelStructure','regression')),'GroupAnalysis:InjectionConfounding');
P=screenshotPairs();P.Include(1)=false;
t.verifyError(@()gaPairedInjectionModel(P,struct('ModelStructure','auto')),'GroupAnalysis:InjectionQC');
end
function testRegressionReportLabelsAndExport(t)
P=screenshotPairs();O=struct('ModelStructure','auto','InjectionMode','none','DoseMode','none');r=gaPairedInjectionModel(P,O);
folder=tempname;guard=onCleanup(@()cleanup(folder)); %#ok<NASGU>
report=struct('endpoint','Paired PSC','options',O,'model',r,'contrasts',struct('comparisons',struct([])));
gaStatsExport(report,folder);t.verifyTrue(isfile(fullfile(folder,'regression_coefficients.tsv')));
t.verifyTrue(isfile(fullfile(folder,'regression_covariates.tsv')));t.verifyFalse(isfile(fullfile(folder,'mixed_model_coefficients.tsv')));
t.verifyTrue(contains(fileread(fullfile(folder,'README.txt')),'Fitted structure: regression'));
end
function testGuiAutoRunsSingletonsAndDisablesUnusedReference(t)
v=get(0,'DefaultFigureVisible');set(0,'DefaultFigureVisible','off');restore=onCleanup(@()set(0,'DefaultFigureVisible',v)); %#ok<NASGU>
P=screenshotPairs();n=height(P);
S=table([P.Animal;P.Animal],[repmat("PACAP",n,1);repmat("Control",n,1)],repmat("",2*n,1),[P.Target;P.Control], ...
 [P.Recording;P.Recording],[P.InjectionNumber;P.InjectionNumber],'VariableNames',{'Animal','FactorA','FactorB','Value','Recording','InjectionNumber'});
f=gaPairedInjectionDialog(S,'Fixed interval mean',[],[P.Dose;P.Dose]);own=onCleanup(@()delete(f)); %#ok<NASGU>
structure=findobj(f,'Tag','GA_InjectionStructure');t.verifyEqual(get(structure,'Value'),1);
order=findobj(f,'Tag','GA_InjectionOrderMode');set(order,'Value',3);invoke(order);
reference=findobj(f,'Tag','GA_InjectionReferenceOrder');t.verifyEqual(get(reference,'Enable'),'off');t.verifyEmpty(get(reference,'UserData'));
invoke(findobj(f,'Tag','GA_InjectionRun'));r=getappdata(f,'GA_StatisticsReport');t.verifyNotEmpty(r);
t.verifyEqual(r.model.actualStructure,'regression');t.verifyEqual(r.model.nAnimals,7);
t.verifyTrue(contains(get(findobj(f,'Tag','GA_InjectionStatus'),'String'),'regression'));
set(order,'Value',1);invoke(order);t.verifyEqual(get(reference,'Enable'),'on');
t.verifyFalse(isappdata(f,'GA_StatisticsReport'));
end
function P=screenshotPairs()
target=[14.8020;6.9391;11.7352;8.2702;11.9449;9.7834;7.5942];control=[4.2976;5.4408;4.9220;5.4814;4.8380;3.8381;4.2994];
P=table(true(7,1),["1336";"1287";"1340";"1407";"1341";"1411";"1415"],"scan"+(1:7)',[1;4;4;3;3;2;1], ...
 repmat("100 pM",7,1),target,control,repmat("",7,1),'VariableNames',{'Include','Animal','Recording','InjectionNumber','Dose','Target','Control','TechnicalReason'});
end
function P=largerPairs()
n=24;index=(1:n)';inj=1+mod(index,4);dose=repmat("100 pM",n,1);dose(mod(ceil(index/4),2)==0)="1 nM";
D=4+.3*inj+1.2*(dose=="1 nM")+.7*sin(index*1.7);
P=table(true(n,1),"m"+index,"scan"+index,inj,dose,D+1,ones(n,1),repmat("",n,1), ...
 'VariableNames',{'Include','Animal','Recording','InjectionNumber','Dose','Target','Control','TechnicalReason'});
end
function invoke(h),cb=get(h,'Callback');cb(h,[]);end
function cleanup(folder)
if ~isfolder(folder),return;end
[~,a]=fileattrib(folder);[~,b]=fileattrib(tempdir);assert(startsWith(a.Name,[b.Name filesep],'IgnoreCase',true));rmdir(folder,'s');
end
