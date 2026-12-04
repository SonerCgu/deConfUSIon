function [X,info]=fusiGLMDesign(t,options)
% Explicit task/nuisance design evaluated at acquired sample times in seconds.
% Task basis: boxcar or FIR. No canonical fUS haemodynamic response is assumed.
if nargin<2,options=struct();end
validateattributes(t,{'numeric'},{'vector','finite','real','nonempty'});t=double(t(:));T=numel(t);
assert(T>=4&&all(diff(t)>0),'deConfUSIon:GLMTime','Need at least four strictly increasing sample times in seconds.');
drift=opt('drift','polynomial');order=opt('polyOrder',1);D=zeros(T,0);dnames={};
u=2*(t-t(1))/(t(end)-t(1))-1;
switch lower(char(drift))
 case 'polynomial'
  validateattributes(order,{'numeric'},{'scalar','integer','>=',0,'<=',3});
  for j=1:order,D(:,j)=u.^j;dnames{j}=sprintf('polynomial_%d',j);end
 case 'dct'
  period=opt('cutoffSec',180);validateattributes(period,{'numeric'},{'scalar','finite','positive'});
  K=floor(2*(t(end)-t(1))/period);
  assert(K<T-2,'deConfUSIon:GLMDrift','DCT period creates too many drift terms for this recording.');
  for j=1:K,D(:,j)=cos(pi*j*(t-t(1))/(t(end)-t(1)));dnames{j}=sprintf('cosine_%d',j);end
 case 'none'
 otherwise,error('deConfUSIon:GLMDrift','Drift must be polynomial, dct or none.');
end
F=opt('taskDesign',[]);taskNames=opt('taskNames',{});basis=lower(char(opt('taskBasis','boxcar')));
if isempty(F)
 onsets=opt('onsetsSec',[]);duration=opt('durationsSec',40);
 validateattributes(onsets,{'numeric'},{'vector','nonempty','finite','real'});onsets=double(onsets(:));
 if isscalar(duration),duration=repmat(duration,size(onsets));end
 validateattributes(duration,{'numeric'},{'vector','finite','positive','numel',numel(onsets)});
 duration=double(duration(:));F=zeros(T,0);taskNames={};
 switch basis
  case 'boxcar'
   F=zeros(T,1);
   for j=1:numel(onsets),F=F+double(t>=onsets(j)&t<onsets(j)+duration(j));end
   taskNames={'task_boxcar'};
  case 'fir'
   edges=opt('firEdgesSec',0:5:60);validateattributes(edges,{'numeric'},{'vector','finite','real'});
   assert(numel(edges)>=2&&all(diff(edges)>0),'deConfUSIon:GLMFIR','FIR edges must increase strictly.');
   F=zeros(T,numel(edges)-1);
   for b=1:numel(edges)-1
    for j=1:numel(onsets),F(:,b)=F(:,b)+double(t>=onsets(j)+edges(b)&t<onsets(j)+edges(b+1));end
    taskNames{b}=sprintf('FIR_%g_%gs',edges(b),edges(b+1));
   end
  otherwise,error('deConfUSIon:GLMTask','Task basis must be boxcar or fir.');
 end
end
validateattributes(F,{'numeric'},{'2d','nrows',T,'finite','real','nonempty'});
if isempty(taskNames),taskNames=arrayfun(@(j)sprintf('task_%d',j),1:size(F,2),'UniformOutput',false);end
assert(iscellstr(taskNames)&&numel(taskNames)==size(F,2),'deConfUSIon:GLMNames','taskNames must name every task column.'); %#ok<ISCLSTR>
N=opt('nuisance',zeros(T,0));
assert(isnumeric(N)&&isreal(N)&&size(N,1)==T&&all(isfinite(N(:))), ...
 'deConfUSIon:GLMNuisance','Nuisance regressors must be a finite T-by-Q numeric matrix.');
nnames=arrayfun(@(j)sprintf('custom_nuisance_%d',j),1:size(N,2),'UniformOutput',false);
X=[ones(T,1) D double(F) double(N)];
task=2+size(D,2)+(0:size(F,2)-1);remove=[2:1+size(D,2),1+size(D,2)+size(F,2)+(1:size(N,2))];
keep=opt('keepSamples',true(T,1));
assert(islogical(keep)&&numel(keep)==T,'deConfUSIon:GLMCensor','keepSamples must be an explicit T-element logical vector.');keep=keep(:);
sing=svd(X(keep,:),0);tol=max(size(X(keep,:)))*eps(max(sing));r=sum(sing>tol);
assert(nnz(keep)>size(X,2)&&r==size(X,2),'deConfUSIon:GLMRank', ...
 'Design is rank deficient or has no residual degrees of freedom. Review empty task bins, duplicated nuisance columns and censoring.');
condition=sing(1)/sing(end);
assert(condition<1e10,'deConfUSIon:GLMCondition','Design is numerically ill-conditioned. Rescale or revise correlated columns.');
cross=zeros(size(F,2),numel(remove));
if ~isempty(remove)
 a=X(keep,task);a=a-mean(a,1);b=X(keep,remove);b=b-mean(b,1);
 denom=sqrt(sum(a.^2,1)'*sum(b.^2,1));cross=abs(a'*b)./max(eps,denom);
end
info=struct('columnNames',{{'intercept',dnames{:},taskNames{:},nnames{:}}}, ...
 'taskColumns',task,'removedColumns',remove,'keepSamples',keep,'rank',r, ...
 'residualDOF',nnz(keep)-r,'conditionNumber',condition,'taskNuisanceCorrelation',cross, ...
 'timeSeconds',t,'drift',char(drift),'taskBasis',basis, ...
 'fit','ordinary least squares at supplied times','canonicalHRFAssumed',false);
 function value=opt(name,default)
  value=default;if isfield(options,name)&&~isempty(options.(name)),value=options.(name);end
 end
end
