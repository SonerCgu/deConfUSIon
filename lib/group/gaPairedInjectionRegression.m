function [model,beta,names,coefficients,effects]=gaPairedInjectionRegression(M,X,terms,blocks,interaction,alpha)
% Explicit full-rank coding shared with the paired mixed-model design check.
% X already contains the intercept; suppress fitlm's second intercept.
model=fitlm(X,M.Difference,'Intercept',false);
labels="(Intercept)";groups=cell(1,numel(terms));last=1;
for i=1:numel(terms)
 n=size(blocks{i},2);groups{i}=last+(1:n);last=last+n;
 if iscategorical(M.(terms{i})),levels=string(categories(M.(terms{i})));labels=[labels;string(terms{i})+"_"+levels(2:end)];
 else,labels=[labels;string(terms{i})];end %#ok<AGROW>
end
if interaction
 a=labels(groups{1});b=labels(groups{2});
 for i=1:numel(a),for j=1:numel(b),labels(end+1,1)=a(i)+":"+b(j);end,end %#ok<AGROW>
 groups{end+1}=last+1:size(X,2);terms{end+1}=[terms{1} ':' terms{2}];
end
beta=model.Coefficients.Estimate;names=table(labels,'VariableNames',{'Name'});bounds=coefCI(model,alpha);
coefficients=table(labels,beta,model.Coefficients.SE,model.Coefficients.tStat,repmat(model.DFE,size(beta)), ...
 model.Coefficients.pValue,bounds(:,1),bounds(:,2),'VariableNames',{'Name','Estimate','SE','tStat','DF','pValue','Lower','Upper'});
groups=[{1} groups];terms=[{'(Intercept)'} terms];n=numel(groups);F=zeros(n,1);p=F;df1=F;
for i=1:n
 H=zeros(numel(groups{i}),size(X,2));for j=1:numel(groups{i}),H(j,groups{i}(j))=1;end
 [p(i),F(i),df1(i)]=coefTest(model,H);
end
effects=table(string(terms(:)),F,df1,repmat(model.DFE,n,1),p,'VariableNames',{'Term','FStat','DF1','DF2','pValue'});
end
