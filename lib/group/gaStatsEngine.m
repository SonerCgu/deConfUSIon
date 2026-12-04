function out=gaStatsEngine(T,O)
% Animal-level statistics. Explicit averaging and complete-case rules only.
% T: Animal, FactorA, FactorB (optional), Value; PairID optional for two-level tests.
if nargin<2,O=struct();end
C=gaStatsCatalog();id=char(opt(O,'Method','welch'));hit=find(strcmp({C.id},id),1);
assert(~isempty(hit),'GroupAnalysis:StatsMethod','Choose a listed statistical method.');c=C(hit);
if strcmp(id,'pairedmixed'),out=gaPairedInjectionModel(T,O);return;end
alpha=opt(O,'Alpha',.05);tail=char(opt(O,'Tail','both'));
assert(isscalar(alpha)&&isfinite(alpha)&&alpha>0&&alpha<1,'GroupAnalysis:Alpha','Alpha must be between 0 and 1.');
assert(any(strcmp(tail,{'both','right','left'})),'GroupAnalysis:TestTail','Choose both, right or left.');
assert(istable(T)&&all(ismember({'Animal','FactorA','Value'},T.Properties.VariableNames)), ...
 'GroupAnalysis:StatsRows','Input needs Animal, FactorA and Value columns.');
if ~ismember('FactorB',T.Properties.VariableNames),T.FactorB=repmat("(unused)",height(T),1);end
if ~ismember('PairID',T.Properties.VariableNames),T.PairID=T.Animal;end
assert(isnumeric(T.Value)&&isreal(T.Value)&&size(T.Value,2)==1,'GroupAnalysis:StatsValues','Responses must be real numeric scalars.');
for name={'Animal','FactorA','FactorB','PairID'}
 key=name{1};T.(key)=strtrim(string(T.(key)));
end
assert(~any(ismissing(T.Animal)|strlength(T.Animal)==0),'GroupAnalysis:AnimalID','Every row needs an Animal ID.');
assert(~any(ismissing(T.FactorA)|strlength(T.FactorA)==0),'GroupAnalysis:StatsFactor','Factor A is required in every row.');
if c.factors==2
 assert(~any(ismissing(T.FactorB)|strlength(T.FactorB)==0),'GroupAnalysis:StatsFactor','Factor B is required for a two-factor model.');
else
 % One-factor tests must not silently pool doses or conditions.
 b=unique(lower(T.FactorB(~ismissing(T.FactorB)&strlength(T.FactorB)>0)));
 assert(numel(b)<=1,'GroupAnalysis:StatsFactor','This one-factor test spans several B levels. Filter to one B level, or use a two-factor model.');
 T.FactorB(:)="(unused)";
end
out=struct('type',c.label,'alpha',alpha,'p',NaN,'t',NaN,'F',NaN,'df',NaN,'desc',c.summary, ...
 'effect',NaN,'effectLabel','','ci',[NaN NaN],'confidenceLevel',1-alpha, ...
 'warnings',{{}},'tail','upper (omnibus)','tailLabel','Omnibus test','alternative','At least one tested effect differs', ...
 'multiplicity','Omnibus effect p-values are unadjusted across effects/endpoints; pairwise families are handled separately.', ...
 'method',id,'terms',table(),'omittedRows',find(~isfinite(T.Value)), ...
 'aggregation','One row per animal and factorial cell; no automatic averaging.', ...
 'diagnostics',struct('fitted',[],'residuals',[],'note',''));
T.OriginalRow=(1:height(T))';
T.ContributingRows=num2cell(T.OriginalRow);
if any(~isfinite(T.Value))
 out.warnings{end+1}=sprintf('%d nonfinite response rows omitted; see omittedRows.',sum(~isfinite(T.Value)));T=T(isfinite(T.Value),:);
end
assert(~isempty(T),'GroupAnalysis:StatsValues','No finite responses remain.');
% Normalize identities case-insensitively while retaining the first label.
for name={'Animal','FactorA','FactorB','PairID'}
 key=name{1};s=T.(key);[~,first,index]=unique(lower(s),'stable');T.(key)=s(first(index));
end
a=unique(T.FactorA,'stable');b=unique(T.FactorB,'stable');
if isfield(O,'LevelOrderA')
 order=string(O.LevelOrderA(:));[found,index]=ismember(lower(order),lower(a));
 assert(all(found)&&numel(unique(index))==numel(a),'GroupAnalysis:StatsFactor','A level order must list every selected level exactly once.');a=a(index);
end
keys=T(:,{'Animal','FactorA','FactorB'});
[~,first,index]=unique(keys,'stable');
if numel(first)<height(T)
 assert(logical(opt(O,'Aggregate',false)),'GroupAnalysis:StatsDuplicates', ...
  'Repeated scans/ROIs exist within an animal x cell. Select explicit averaging, or provide one prespecified response per animal/cell.');
 U=T(first,:);for i=1:numel(first),U.Value(i)=mean(T.Value(index==i));U.ContributingRows{i}=T.OriginalRow(index==i)';end
 out.aggregation='Arithmetic mean of finite rows within Animal x A x B; each animal/cell receives equal weight.';
 out.warnings{end+1}=sprintf('%d rows averaged to %d animal/cell means.',height(T),height(U));T=U;
end
% Never discard a second factor merely because a one-factor test was selected.
if strcmp(c.design,'independent')
 assert(numel(unique(lower(T.Animal)))==height(T),'GroupAnalysis:StatsIndependence', ...
  'An Animal ID occurs in several cells. Use a paired/repeated/mixed model for repeated animals.');
end
if strcmp(c.design,'onesample')
 assert(numel(a)==1,'GroupAnalysis:TestGroups','A one-sample test requires exactly one selected A level.');
end
if any(strcmp(id,{'welch','student','paired','ranksum','signedrank'}))
 assert(numel(a)==2,'GroupAnalysis:TestGroups','This test requires exactly two selected A levels.');
elseif ~strcmp(c.design,'onesample')
 assert(numel(a)>=2,'GroupAnalysis:TestGroups','At least two A levels are required.');
end
if c.factors==2,assert(numel(b)>=2,'GroupAnalysis:StatsFactor','At least two B levels are required.');end
out.groupNames=cellstr(a);out.n=arrayfun(@(i)sum(T.FactorA==a(i)),1:numel(a));out.nMissing=zeros(size(out.n));
out.levelsA=a;out.levelsB=b;out.inputTable=T;
if any(strcmp(id,{'welch','student','paired','onesample','anova1'}))
 % Preserve the existing base-MATLAB implementation and exact CI convention.
 subj=cell(height(T),9);subj(:,2)=cellstr(T.Animal);subj(:,3)=cellstr(T.FactorA);subj(:,4)=cellstr(T.FactorB);
 match=T.Animal;if strcmp(opt(O,'MatchBy','Animal'),'PairID'),match=T.PairID;end
 subj(:,5)=cellstr(match);
 settings=struct('testType',c.quickLabel,'testTail',tail,'alpha',alpha, ...
  'colorMode','Manual A/B','manualGroupA',char(a(1)),'manualGroupB',char(a(min(2,numel(a)))));
 priorWarnings=out.warnings;
 stats=GroupAnalysis_Common('computeStats',T.Value,cellstr(T.FactorA),settings,subj);
 fields=fieldnames(stats);for i=1:numel(fields),out.(fields{i})=stats.(fields{i});end
 out.warnings=[priorWarnings(:);stats.warnings(:)]';
 if strcmp(c.design,'paired')
  [W,ids,missing]=pairedMatrix(T,a,b,O);out.pairing=pairInfo(ids,missing);r=W(:,1)-W(:,2);fit=repmat(mean(r),size(r));
 else
  fit=groupMeans(T,a,b);r=T.Value-fit;
 end
 out.diagnostics=struct('fitted',fit,'residuals',r-conditionalMean(id,r),'note','Inspect residual shape; a small sample cannot establish normality.');
 statistic=out.t;if strcmp(id,'anova1'),statistic=out.F;end
 out.terms=table(string(c.label),statistic,out.p,'VariableNames',{'Effect','Statistic','PValue'});
 if ~strcmp(id,'anova1')
  out.terms=table(string(out.effectLabel),out.t,out.df,out.effect,out.ci(1),out.ci(2),out.p, ...
   'VariableNames',{'Effect','t','DF','MeanDifference','CILower','CIUpper','PValue'});
 end
elseif strcmp(id,'welchanova')
 n=zeros(numel(a),1);means=n;v=n;
 for i=1:numel(a),x=T.Value(T.FactorA==a(i));n(i)=numel(x);means(i)=mean(x);v(i)=var(x,0);end
 assert(all(n>=2)&&all(v>0),'GroupAnalysis:StatsVariance','Welch ANOVA needs at least two animals and nonzero variance in each group.');
 w=n./v;u=sum(w);k=numel(a);q=sum((1-w/u).^2./(n-1));
 out.F=(sum(w.*(means-sum(w.*means)/u).^2)/(k-1))/(1+2*(k-2)*q/(k^2-1));
 out.df=[k-1 (k^2-1)/(3*q)];out.p=betainc(out.df(2)/(out.df(2)+out.df(1)*out.F),out.df(2)/2,out.df(1)/2);
 out.terms=table("Factor A",out.F,out.df(1),out.df(2),out.p,'VariableNames',{'Effect','F','DF1','DF2','PValue'});
 fit=groupMeans(T,a,b);out.diagnostics=struct('fitted',fit,'residuals',T.Value-fit,'note','Welch allows unequal group variances. Inspect residuals within each group.');
elseif any(strcmp(id,{'ranksum','signedrank','signedrank1','kruskal'}))
 if strcmp(id,'ranksum')
  need('ranksum');x=T.Value(T.FactorA==a(1));y=T.Value(T.FactorA==a(2));minimum(x,y);
  [out.p,~,detail]=ranksum(x,y,'tail',tail,'alpha',alpha);out.rankStatistic=detail.ranksum;
  out.effect=median(x)-median(y);out.effectLabel='Difference of sample medians (descriptive; rank-sum tests distributions)';
 elseif any(strcmp(id,{'signedrank','signedrank1'}))
  need('signrank');
  if strcmp(id,'signedrank'),[W,ids,missing]=pairedMatrix(T,a,b,O);x=W(:,1)-W(:,2);out.pairing=pairInfo(ids,missing);else,x=T.Value;end
  minimum(x,x);assert(any(x~=0),'GroupAnalysis:StatsVariance','All differences are zero; signed-rank inference is undefined.');
  [out.p,~,detail]=signrank(x,0,'tail',tail,'alpha',alpha);out.rankStatistic=detail.signedrank;
  out.effect=median(x);out.effectLabel='Median difference (descriptive; signed-rank assumes symmetric differences)';
 else
  need('kruskalwallis');[out.p,tab]=kruskalwallis(T.Value,cellstr(T.FactorA),'off');out.rankStatistic=tab{2,5};out.df=tab{2,3};
 end
 if ~strcmp(id,'kruskal')
  out.tail=tail;out.tailLabel=['Rank test, ' tail];out.alternative=direction(a,tail,strcmp(id,'signedrank1'));
 end
 out.terms=table(string(c.label),out.rankStatistic,out.effect,out.p,'VariableNames',{'Effect','RankStatistic','DescriptiveMedianDifference','PValue'});
 out.diagnostics.note='Rank tests do not require normal raw values. Signed-rank assumes symmetric differences; rank-sum/Kruskal-Wallis are not simply median tests unless distribution shapes agree.';
elseif any(strcmp(id,{'rm1','rm2','friedman'}))
 [W,ids,missing,within]=pairedMatrix(T,a,b,O);out.pairing=pairInfo(ids,missing);
 if ~isempty(missing),out.warnings{end+1}=sprintf('%d incomplete animals/pairs omitted: %s',numel(missing),strjoin(cellstr(missing),', '));end
 if strcmp(id,'friedman')
  need('friedman');[out.p,tab]=friedman(W,1,'off');out.rankStatistic=tab{2,5};out.df=tab{2,3};
  out.terms=table("Within-animal A",out.rankStatistic,out.p,'VariableNames',{'Effect','ChiSquare','PValue'});
 else
  need('fitrm');labels=arrayfun(@(i)sprintf('V%03d',i),1:size(W,2),'UniformOutput',false);
  wide=array2table(W,'VariableNames',labels);model=fitrm(wide,[labels{1} '-' labels{end} ' ~ 1'],'WithinDesign',within);
  form='FactorA';if c.factors==2,form='FactorA*FactorB';end
  tab=ranova(model,'WithinModel',form);rows=contains(string(tab.Properties.RowNames),':')&~startsWith(string(tab.Properties.RowNames),'Error');
  effect=erase(string(tab.Properties.RowNames(rows)),"(Intercept):");
  denominator=nan(sum(rows),1);names=string(tab.Properties.RowNames);
  for i=1:numel(effect),err=find(names=="Error("+effect(i)+")",1);if ~isempty(err),denominator(i)=tab.DF(err);end,end
  out.terms=table(effect,tab.F(rows),tab.DF(rows),denominator,tab.pValue(rows),tab.pValueGG(rows),tab.pValueHF(rows), ...
   'VariableNames',{'Effect','F','DF1Uncorrected','DF2Uncorrected','PUncorrected','PValue','PHuynhFeldt'});
  out.correction='Greenhouse-Geisser p-values are primary (PValue); uncorrected and Huynh-Feldt are also reported.';
  if strcmp(id,'rm1'),out.p=out.terms.PValue(1);out.F=out.terms.F(1);out.df=[out.terms.DF1Uncorrected(1) out.terms.DF2Uncorrected(1)];end
  out.modelTable=tab;
 end
 r=W-mean(W,2)-mean(W,1)+mean(W(:));fit=W-r;
 out.diagnostics=struct('fitted',fit(:),'residuals',r(:),'note','Repeated-measures residuals after animal and condition centering. Complete-case analysis; GG correction addresses sphericity, not missingness.');
elseif strcmp(id,'anova2')
 need('anovan');checkCells(T,a,b,2);
 [p,tab,~]=anovan(T.Value,{cellstr(T.FactorA),cellstr(T.FactorB)},'model','interaction','sstype',3,'varnames',{'FactorA','FactorB'},'display','off');
 out.terms=table(["Factor A";"Factor B";"A x B interaction"],cell2mat(tab(2:4,6)),cell2mat(tab(2:4,3)),p(:), ...
  'VariableNames',{'Effect','F','DF','PValue'});out.modelTable=tab;
 out.desc='Two-way factorial ANOVA, full interaction, Type III sums of squares. Report all effects; no single omnibus p-value.';
 fit=groupMeans(T,a,b);out.diagnostics=struct('fitted',fit,'residuals',T.Value-fit,'note','Equal within-cell variances and approximately normal residuals; independent animals in every cell.');
elseif strcmp(id,'mixed')
 need('fitlme');checkCells(T,a,b,2);animals=unique(T.Animal,'stable');
 for i=1:numel(animals)
  ix=T.Animal==animals(i);
  assert(numel(unique(T.FactorA(ix)))==1,'GroupAnalysis:MixedDesign','A must be between animals: each animal belongs to exactly one A level.');
  assert(numel(unique(T.FactorB(ix)))>=2,'GroupAnalysis:MixedDesign','Each animal needs at least two repeated B levels for this mixed model.');
 end
 M=T;M.Animal=categorical(M.Animal);M.FactorA=categorical(M.FactorA);M.FactorB=categorical(M.FactorB);
 model=fitlme(M,'Value ~ FactorA*FactorB + (1|Animal)','FitMethod','REML','DummyVarCoding','effects');
 tab=anova(model,'DFMethod','satterthwaite');rows=~strcmp(string(tab.Term),'(Intercept)');
 out.terms=table(string(tab.Term(rows)),tab.FStat(rows),tab.DF1(rows),tab.DF2(rows),tab.pValue(rows), ...
  'VariableNames',{'Effect','F','DF1','DF2','PValue'});out.modelTable=tab;
 out.diagnostics=struct('fitted',fitted(model),'residuals',residuals(model),'note','Random-intercept model assumes a common residual variance and an animal-level correlation structure. Missing data must be plausibly missing at random; no automatic imputation.');
 out.formula='Value ~ FactorA*FactorB + (1|Animal), REML, effects coding, Satterthwaite tests';
end
if isempty(out.terms),error('GroupAnalysis:StatsModel','The selected model produced no estimable effects.');end
if ~isfinite(out.p)&&height(out.terms)==1&&ismember('PValue',out.terms.Properties.VariableNames),out.p=out.terms.PValue(1);end
if any(~isfinite(out.terms.PValue)),out.warnings{end+1}='One or more effects could not be estimated. Check sample size, residual variance and the factorial cells.';end
out.inputTable=T;
end
function [W,ids,missing,within]=pairedMatrix(T,a,b,O)
match=T.Animal;if strcmp(opt(O,'MatchBy','Animal'),'PairID'),match=T.PairID;end
assert(~any(ismissing(match)|strlength(match)==0),'GroupAnalysis:Pairing','Every matched row needs a nonempty matching ID.');
allIDs=unique(match,'stable');W=nan(numel(allIDs),numel(a)*numel(b));A=strings(size(W,2),1);B=A;column=0;
for j=1:numel(b),for i=1:numel(a)
 column=column+1;A(column)=a(i);B(column)=b(j);
 for s=1:numel(allIDs)
  ix=find(match==allIDs(s)&T.FactorA==a(i)&T.FactorB==b(j));
  assert(numel(ix)<=1,'GroupAnalysis:Pairing','Duplicate matching ID within a factorial cell; resolve repeated observations first.');
  if ~isempty(ix),W(s,column)=T.Value(ix);end
 end
end,end
complete=all(isfinite(W),2);missing=allIDs(~complete);ids=allIDs(complete);W=W(complete,:);
assert(size(W,1)>=2,'GroupAnalysis:Pairing','At least two complete animals/pairs are needed. Matching uses IDs, never row order.');
within=table(categorical(A),'VariableNames',{'FactorA'});
if numel(b)>1,within.FactorB=categorical(B);end
end
function out=pairInfo(ids,missing),out=struct('keys',{cellstr(ids)},'nPairs',numel(ids),'unmatchedKeys',{cellstr(missing)});end
function y=groupMeans(T,a,b)
y=nan(height(T),1);for i=1:numel(a),for j=1:numel(b),ix=T.FactorA==a(i)&T.FactorB==b(j);y(ix)=mean(T.Value(ix));end,end
end
function checkCells(T,a,b,n)
for i=1:numel(a),for j=1:numel(b)
 assert(sum(T.FactorA==a(i)&T.FactorB==b(j))>=n,'GroupAnalysis:StatsCells', ...
  'Each A x B cell needs at least %d animal responses. Missing/underfilled cells are not silently removed.',n);
end,end
end
function minimum(x,y),assert(numel(x)>=2&&numel(y)>=2,'GroupAnalysis:StatsSamples','At least two finite observations per group/pair set are required.');end
function need(name),assert(exist(name,'file')==2,'GroupAnalysis:StatsToolbox','%s requires Statistics and Machine Learning Toolbox. The existing base-MATLAB t-tests/one-way ANOVA remain available.',name);end
function value=opt(S,k,f),value=f;if isfield(S,k)&&~isempty(S.(k)),value=S.(k);end,end
function mu=conditionalMean(id,r),mu=0;if strcmp(id,'paired'),mu=mean(r);end,end
function text=direction(a,tail,one)
x=a(1);y="0";if ~one,y=a(2);end
symbol="~=";if strcmp(tail,'right'),symbol=">";elseif strcmp(tail,'left'),symbol="<";end
text=char(x+" "+symbol+" "+y);
end
