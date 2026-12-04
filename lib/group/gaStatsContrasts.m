function result=gaStatsContrasts(T,O)
% Explicit simple comparisons on the same animal/cell means as the model.
scope=read(O,'ContrastScope','None');method=read(O,'ContrastTest','Welch t-test');
a=unique(T.FactorA,'stable');b=unique(T.FactorB,'stable');
D.categories=struct('key',{},'label',{},'doseM',{});D.categoryPoints=struct('animalID',{},'animalKey',{},'categoryKey',{},'value',{});
for j=1:numel(b),for i=1:numel(a)
 key=sprintf('A%dB%d',i,j);D.categories(end+1)=struct('key',key,'label',char(a(i)+" | "+b(j)),'doseM',NaN); %#ok<AGROW>
 rows=find(T.FactorA==a(i)&T.FactorB==b(j));
 for r=rows(:)'
  D.categoryPoints(end+1)=struct('animalID',char(T.Animal(r)),'animalKey',char(lower(T.Animal(r))),'categoryKey',key,'value',T.Value(r)); %#ok<AGROW>
 end
end,end
spec=struct('left',{},'right',{},'test',{},'tail',{},'show',{});
for left=1:numel(D.categories),for right=left+1:numel(D.categories)
 [i,j]=ind2sub([numel(a),numel(b)],left);[u,v]=ind2sub([numel(a),numel(b)],right);
 choose=strcmp(scope,'All cells')||(strcmp(scope,'A within each B')&&j==v)||(strcmp(scope,'B within each A')&&i==u);
 if choose,spec(end+1)=struct('left',D.categories(left).key,'right',D.categories(right).key,'test',method,'tail',read(O,'ContrastTail',read(O,'Tail','both')),'show',true);end %#ok<AGROW>
end,end
S=struct('alpha',read(O,'Alpha',.05),'titrationCorrection',read(O,'Correction','Holm'),'titrationComparisons',spec);
result=gaTitrationComparisons(D,S);
% A separate independent contrast must not override a repeated design.
for i=1:numel(result.comparisons)
 r=result.comparisons(i);
 if ~any(strcmp(r.test,{'Paired t-test','Wilcoxon signed-rank'}))&&~isempty(r.overlappingIDs)
  result.comparisons(i).pRaw=NaN;result.comparisons(i).pAdjusted=NaN;result.comparisons(i).significant=false;
  result.comparisons(i).status='repeated animals: choose paired test';
  result.comparisons(i).warning='Independent-sample contrast rejected because Animal IDs overlap. Choose Paired t-test or Wilcoxon signed-rank.';
 end
end
p=gaStatsAdjustP([result.comparisons.pRaw],S.titrationCorrection);
for i=1:numel(p),result.comparisons(i).pAdjusted=p(i);result.comparisons(i).significant=isfinite(p(i))&&p(i)<S.alpha;end
result.nComputed=sum(isfinite([result.comparisons.pRaw]));
result.note='Separate simple pairwise tests on the animal/cell means, not Tukey/Dunnett or fitted-model marginal means. Family does not cover other endpoints/ROIs.';
end
function v=read(O,k,d),v=d;if isfield(O,k),v=O.(k);end,end
