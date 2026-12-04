function out=gaPairedInjectionModel(P,O)
% Target-control differences adjusted for order/dose; random animal if repeated.
% P is the audited one-row-per-animal/scan table from gaPairedInjectionPairs.
if nargin<2,O=struct();end
required={'Include','Animal','Recording','InjectionNumber','Dose','Target','Control','TechnicalReason'};
assert(istable(P)&&all(ismember(required,P.Properties.VariableNames)),'GroupAnalysis:InjectionInput','Prepare matched injection pairs first.');
alpha=option(O,'Alpha',.05);tail=char(option(O,'Tail','both'));
validateattributes(alpha,{'numeric'},{'scalar','finite','>',0,'<',1});
assert(any(strcmp(tail,{'both','right','left'})),'GroupAnalysis:TestTail','Choose both, right or left.');
injectionMode=char(option(O,'InjectionMode','categorical'));doseMode=char(option(O,'DoseMode','categorical'));
assert(any(strcmp(injectionMode,{'categorical','linear','none'}))&&any(strcmp(doseMode,{'categorical','log10','none'})), ...
 'GroupAnalysis:InjectionModel','Choose a listed injection-number and dose model.');
assert(isnumeric(P.Target)&&isnumeric(P.Control)&&isnumeric(P.InjectionNumber),'GroupAnalysis:InjectionInput','Responses and injection numbers must be numeric.');
assert(islogical(P.Include)||isnumeric(P.Include)&&all(ismember(P.Include,[0 1])),'GroupAnalysis:InjectionInput','Include must be true or false.');
for key={'Animal','Recording','Dose','TechnicalReason'},name=key{1};P.(name)=strtrim(string(P.(name)));end
assert(~any(ismissing(P.Animal)|strlength(P.Animal)==0|ismissing(P.Recording)|strlength(P.Recording)==0), ...
 'GroupAnalysis:InjectionIdentity','Every pair needs an Animal and recording ID.');
identity=table(lower(P.Animal),lower(P.Recording));
assert(height(unique(identity))==height(P),'GroupAnalysis:InjectionDuplicates','Duplicate animal/recording pairs must be resolved before fitting.');
P.Include=logical(P.Include);P.Difference=P.Target-P.Control;
assert(~any(~P.Include&(ismissing(P.TechnicalReason)|strlength(P.TechnicalReason)==0)), ...
 'GroupAnalysis:InjectionQC','Document a reason for every excluded injection pair.');
finite=isfinite(P.Target)&isfinite(P.Control);use=P.Include&finite;
P.Status=repmat("included",height(P),1);P.Status(~P.Include)="excluded: see technical reason";
P.Status(P.Include&~finite)="omitted: nonfinite response";
assert(any(use),'GroupAnalysis:InjectionSamples','No complete included injection pairs remain.');
T=P(use,:);[~,first,index]=unique(lower(T.Animal),'stable');T.Animal=T.Animal(first(index));
animals=unique(T.Animal,'stable');counts=arrayfun(@(a)sum(T.Animal==a),animals);
requested=char(option(O,'ModelStructure','mixed'));
assert(any(strcmp(requested,{'auto','mixed','regression'})),'GroupAnalysis:InjectionStructure','Choose auto, mixed or regression.');
structure=requested;if strcmp(structure,'auto'),structure='regression';if any(counts>1),structure='mixed';end,end
assert(numel(animals)>=2,'GroupAnalysis:InjectionSamples','At least two independent animals are required.');
if strcmp(structure,'mixed')
 assert(any(counts>1),'GroupAnalysis:InjectionSamples', ...
  'There is only one included scan pair per animal. Injection numbers 1/2/3/4 across different animals are not repeated measurements within animals. Choose Model: auto or regression to adjust the animal-level paired differences, or load additional eligible scans per animal.');
else
 assert(all(counts==1),'GroupAnalysis:InjectionStructure','Regression requires one included pair per animal. Use the mixed model or Auto when animals contribute repeated scan pairs.');
end
warnings={};if numel(animals)<5,warnings{end+1}=sprintf('Only %d animals: small-sample estimates need cautious interpretation.',numel(animals));end
if any(~use),warnings{end+1}=sprintf('%d excluded/incomplete injection pairs are retained in the audit, not fitted.',sum(~use));end
if any(P.Include&~finite),warnings{end+1}='Included rows with nonfinite responses were omitted; inspect the pair audit.';end
M=table(categorical(T.Animal),T.Difference,'VariableNames',{'Animal','Difference'});
terms={};blocks={};injectionReference=NaN;doseReference=NaN;
if ~strcmp(injectionMode,'none')
 v=T.InjectionNumber;assert(all(isfinite(v)&v>=1&v==fix(v)),'GroupAnalysis:InjectionNumber', ...
  'Enter the actual positive integer injection number for every included scan. Scan numbering is not inferred to be injection order.');
 levels=unique(v);injectionReference=option(O,'ReferenceInjection',levels(1));
 assert(isscalar(injectionReference)&&isfinite(injectionReference)&&ismember(injectionReference,levels), ...
  'GroupAnalysis:InjectionReference','Reference injection must be one of the included injection numbers.');
 if numel(levels)==1
  warnings{end+1}='Injection number is constant; no injection-number coefficient is estimable or fitted.';
 elseif strcmp(injectionMode,'linear')
  M.InjectionC=v-injectionReference;terms{end+1}='InjectionC';blocks{end+1}=M.InjectionC;
 else
  levels=[injectionReference;levels(levels~=injectionReference)];names=cellstr("I"+string(levels));
  M.Injection=categorical(v,levels,names);terms{end+1}='Injection';blocks{end+1}=dummy(M.Injection);
 end
end
if ~strcmp(doseMode,'none')
 dose=arrayfun(@doseValue,T.Dose);
 assert(all(isfinite(dose)&dose>0),'GroupAnalysis:InjectionDose','Enter a positive PACAP dose with units for every included pair, for example 100 pM.');
 levels=unique(dose);doseReference=option(O,'ReferenceDoseM',levels(1));
 if ischar(doseReference)||isstring(doseReference),doseReference=doseValue(string(doseReference));end
 assert(isscalar(doseReference)&&isfinite(doseReference)&&any(abs(levels-doseReference)<=max(1e-30,doseReference*1e-10)), ...
  'GroupAnalysis:InjectionReference','Reference dose must be one of the included PACAP doses.');
 [~,k]=min(abs(levels-doseReference));doseReference=levels(k);
 if numel(levels)==1
  warnings{end+1}='PACAP dose is constant; no dose coefficient is estimable or fitted.';
 elseif strcmp(doseMode,'log10')
  M.LogDoseC=log10(dose/doseReference);terms{end+1}='LogDoseC';blocks{end+1}=M.LogDoseC;
 else
  levels=[doseReference;levels(levels~=doseReference)];names=cellstr("D"+string((1:numel(levels))'));
  M.Dose=categorical(dose,levels,names);terms{end+1}='Dose';blocks{end+1}=dummy(M.Dose);
 end
 T.DoseM=dose;
else,T.DoseM=nan(height(T),1);end
X=ones(height(M),1);for i=1:numel(blocks),X=[X blocks{i}];end %#ok<AGROW>
interaction=logical(option(O,'Interaction',false));
if interaction
 assert(numel(terms)==2,'GroupAnalysis:InjectionInteraction','An order x dose interaction needs two varying predictors.');
 cross=[];for a=1:size(blocks{1},2),for b=1:size(blocks{2},2),cross(:,end+1)=blocks{1}(:,a).*blocks{2}(:,b);end,end %#ok<AGROW>
 X=[X cross];fixed=[terms{1} '*' terms{2}];
else,fixed=strjoin(terms,' + ');end
if isempty(fixed),fixed='1';end
assert(rank(X)==size(X,2),'GroupAnalysis:InjectionConfounding', ...
 'Injection number and dose effects cannot be separated in these data (or interaction cells are missing). Check whether each dose always occurs at one injection number. Choose a scientifically justified simpler model; the software does not drop predictors automatically.');
minimum=size(X,2)+double(strcmp(structure,'mixed'));
assert(height(M)>minimum,'GroupAnalysis:InjectionSamples', ...
 'Too few complete injection pairs for the selected fixed effects and residual variance. Reduce model complexity only with scientific justification.');
if strcmp(structure,'mixed')
 assert(exist('fitlme','file')==2,'GroupAnalysis:StatsToolbox','Mixed models require Statistics and Machine Learning Toolbox.');
 formula=['Difference ~ ' fixed ' + (1|Animal)'];
 [oldMessage,oldID]=lastwarn;restore=onCleanup(@()lastwarn(oldMessage,oldID));lastwarn(''); %#ok<NASGU>
 model=fitlme(M,formula,'FitMethod','REML','DummyVarCoding','reference');
 [modelWarning,~]=lastwarn;if ~isempty(modelWarning),warnings{end+1}=['MATLAB model warning: ' modelWarning];end
 [beta,names,coefficients]=fixedEffects(model,'DFMethod','satterthwaite','Alpha',alpha);
 if ~istable(coefficients),coefficients=dataset2table(coefficients);end
 modelEffects=anova(model,'DFMethod','satterthwaite');if ~istable(modelEffects),modelEffects=dataset2table(modelEffects);end
 [psi,mse]=covarianceParameters(model);variance=struct('animalIntercept',psi{1}(1),'residual',mse);
 kind='Paired-difference mixed model';fitMethod='REML; Satterthwaite';
 description='Matched target-control differences, fixed order/dose effects and random animal intercept.';
 aggregation='One difference per animal/recording; repeated injections remain separate and share an animal random intercept.';
 fittedValues=fitted(model);residualValues=residuals(model);
 note='Random-intercept covariance and common residual variance are assumed; inspect residual/QQ plots. Injection number is not a complete measure of prior exposure or carry-over.';
 if psi{1}(1)<=max(mse,eps)*1e-6,warnings{end+1}='Animal-intercept variance is near the boundary (zero); inspect model stability.';end
else
 assert(exist('fitlm','file')==2,'GroupAnalysis:StatsToolbox','Paired-difference regression requires Statistics and Machine Learning Toolbox.');
 formula=['Difference ~ ' fixed];
 [model,beta,names,coefficients,modelEffects]=gaPairedInjectionRegression(M,X,terms,blocks,interaction,alpha);
 variance=struct('animalIntercept',NaN,'residual',model.MSE);kind='Paired-difference regression';fitMethod='Ordinary least squares';
 description='One target-control difference per independent animal, adjusted for selected order/dose predictors.';
 aggregation='One difference per animal; no random-animal variance is fitted because each animal contributes one pair.';
 fittedValues=model.Fitted;residualValues=model.Residuals.Raw;
 note='Regression assumes independent animal differences, approximately normal errors and common residual variance. Between-animal injection-number associations do not establish within-animal carry-over effects.';
end
index=find(strcmp(names.Name,'(Intercept)'),1);assert(~isempty(index),'GroupAnalysis:InjectionModel','Reference intercept is unavailable.');
estimate=beta(index);se=coefficients.SE(index);df=coefficients.DF(index);statistic=estimate/se;
assert(isfinite(se)&&se>0&&isfinite(df)&&df>0,'GroupAnalysis:InjectionModel','The model has no defined standard error/degrees of freedom for the reference contrast.');
if strcmp(tail,'right'),p=tcdf(-statistic,df);critical=tinv(1-alpha,df);ci=[estimate-critical*se Inf];
elseif strcmp(tail,'left'),p=tcdf(statistic,df);critical=tinv(1-alpha,df);ci=[-Inf estimate+critical*se];
else,p=2*tcdf(-abs(statistic),df);critical=tinv(1-alpha/2,df);ci=estimate+[-1 1]*critical*se;end
target=char(option(O,'Target','PACAP'));control=char(option(O,'Control','Control'));label=[target ' minus ' control];
reference=label;
if isfinite(injectionReference),reference=[reference sprintf('; injection %g',injectionReference)];else,reference=[reference '; order not modelled'];end
if isfinite(doseReference),[~,doseLabel]=gaTitration('parse',doseReference);reference=[reference '; ' doseLabel];else,reference=[reference '; dose not modelled'];end
alternatives=struct('both','Reference mean difference ~= 0','right','Reference mean difference > 0','left','Reference mean difference < 0');
T.Value=T.Difference;T.FactorA=repmat(string(label),height(T),1);T.FactorB=T.Dose;
if ~ismember('ContributingRows',T.Properties.VariableNames),T.ContributingRows=num2cell(find(use));end
out=struct('type',kind,'method','pairedmixed','alpha',alpha,'p',p,'t',statistic,'F',NaN,'df',df, ...
 'desc',description,'requestedStructure',requested,'actualStructure',structure,'fitMethod',fitMethod, ...
 'effect',estimate,'effectLabel',reference,'ci',ci,'confidenceLevel',1-alpha,'tail',tail,'tailLabel',[label ': ' tail], ...
 'alternative',alternatives.(tail),'warnings',{warnings},'formula',formula, ...
 'referenceInjection',injectionReference,'referenceDoseM',doseReference, ...
 'multiplicity','One selected reference contrast; no correction across doses, reference choices, endpoints or ROIs.', ...
 'aggregation',aggregation, ...
 'groupNames',{{target,control}},'n',[height(T) height(T)],'nMissing',[sum(~use) sum(~use)], ...
 'nAnimals',numel(animals),'nPairs',height(T),'animalCounts',table(animals,counts,'VariableNames',{'Animal','IncludedInjections'}), ...
 'inputTable',T,'pairAudit',P,'modelData',M,'coefficients',coefficients, ...
 'terms',table(string(reference),estimate,se,statistic,df,ci(1),ci(2),p,'VariableNames',{'Effect','Estimate','SE','t','DF','CILower','CIUpper','PValue'}), ...
 'modelEffects',modelEffects, ...
 'diagnostics',struct('fitted',fittedValues,'residuals',residualValues,'note',note));
out.varianceComponents=variance;out.designMatrix=X;
out.selectionNote='Technical QC reasons are retained. Neither model corrects selection based on PACAP response or target-control difference; use all technically eligible injections.';
end
function X=dummy(c)
levels=categories(c);X=zeros(numel(c),numel(levels)-1);for i=2:numel(levels),X(:,i-1)=c==levels{i};end
end
function d=doseValue(s)
assert(~ismissing(s)&&strlength(strtrim(s))>0,'GroupAnalysis:InjectionDose','Each included pair needs its PACAP dose with units.');
d=gaTitration('parse',char(s));
end
function v=option(s,k,d),v=d;if isfield(s,k)&&~isempty(s.(k)),v=s.(k);end,end
