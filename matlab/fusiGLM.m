function [corrected,stats]=fusiGLM(I,timeSeconds,options,exportPath)
% FUSIGLM Joint OLS task and nuisance fit with baseline-preserving removal.
% I is voxel-by-time or [Y X (Z) T]. A scalar clock is TR in seconds; a
% vector gives actual timestamps. Only drift/custom nuisance is subtracted.
% Task coefficients use input units. No p-values or standard-score maps are
% produced by default. Optional explicit contrasts require iid OLS errors;
% this function does not fit autocorrelated/prewhitened inference models.
deConfUSIon_setup();
if nargin<3,options=struct();end
if nargin<4,exportPath='';end
validateattributes(I,{'numeric'},{'nonempty','real'});sz=size(I);T=sz(end);spatial=sz(1:end-1);
if isscalar(timeSeconds)
 validateattributes(timeSeconds,{'numeric'},{'finite','positive'});timeSeconds=(0:T-1)'*double(timeSeconds);clock='scalar TR';
else,clock='explicit timestamps';end
assert(numel(timeSeconds)==T,'deConfUSIon:GLMTime','Timestamp count must match the last image dimension.');
[X,design]=fusiGLMDesign(timeSeconds,options);t=design.timeSeconds;keep=design.keepSamples;
baseline=[t(1) min(t(end),t(1)+(t(end)-t(1))/4)];
if isfield(options,'baselineSec'),baseline=double(options.baselineSec(:)');end
assert(numel(baseline)==2&&all(isfinite(baseline))&&baseline(2)>baseline(1), ...
 'deConfUSIon:GLMBaseline','baselineSec must be a finite increasing [start,end) interval.');
base=t>=baseline(1)&t<baseline(2)&keep;
assert(nnz(base)>=2,'deConfUSIon:GLMBaseline','Baseline needs at least two retained observations.');
Y=reshape(I,[],T);V=size(Y,1);mask=true(V,1);
if isfield(options,'mask')&&~isempty(options.mask)
 assert(numel(options.mask)==V,'deConfUSIon:GLMMask','Mask must match the spatial image grid.');
 mask=isfinite(options.mask(:))&options.mask(:)~=0;
elseif isfield(options,'brainMask')&&~isempty(options.brainMask)
 assert(numel(options.brainMask)==V,'deConfUSIon:GLMMask','Brain mask must match the spatial image grid.');
 mask=isfinite(options.brainMask(:))&options.brainMask(:)~=0;
end
eligible=mask&all(isfinite(Y(:,keep)),2);assert(any(eligible),'deConfUSIon:GLMData','No eligible finite voxel traces.');
contrast=[];
if isfield(options,'contrasts')&&~isempty(options.contrasts)
 contrast=double(options.contrasts);
 if size(contrast,2)==numel(design.taskColumns)
  expanded=zeros(size(contrast,1),size(X,2));expanded(:,design.taskColumns)=contrast;contrast=expanded;
 end
 assert(isreal(contrast)&&size(contrast,2)==size(X,2)&&all(isfinite(contrast(:)))&&all(any(contrast~=0,2)), ...
  'deConfUSIon:GLMContrast','Each nonzero contrast must name task columns or all design columns.');
end
corrected=I;Yout=reshape(corrected,[],T);beta=nan(V,size(X,2));r2=nan(V,1);
effect=nan(V,size(contrast,1));tstat=effect;pvalue=effect;
Xfit=X(keep,:);inverse=pinv(Xfit);covariance=inverse*inverse';
ids=find(eligible);globalBefore=zeros(T,1);globalAfter=globalBefore;globalRemoved=globalBefore;
for start=1:10000:numel(ids)
 ix=ids(start:min(start+9999,numel(ids)));y=double(Y(ix,:)');b=inverse*y(keep,:);beta(ix,:)=b';
 drift=X(:,design.removedColumns)*b(design.removedColumns,:);
 drift=drift-mean(drift(base,:),1);clean=y-drift;Yout(ix,:)=cast(clean',class(I));
 residual=y(keep,:)-Xfit*b;sse=sum(residual.^2,1);total=sum((y(keep,:)-mean(y(keep,:),1)).^2,1);
 r2(ix)=1-sse./max(eps,total);
 if ~isempty(contrast)
  e=contrast*b;se=sqrt(max(0,diag(contrast*covariance*contrast')).*(sse/design.residualDOF));
  tt=e./se;pp=2*tcdf(-abs(tt),design.residualDOF);
  effect(ix,:)=e';tstat(ix,:)=tt';pvalue(ix,:)=pp';
 end
 globalBefore=globalBefore+sum(y,2);globalAfter=globalAfter+sum(clean,2);globalRemoved=globalRemoved+sum(drift,2);
end
corrected=reshape(Yout,sz);globalBefore=globalBefore/numel(ids);globalAfter=globalAfter/numel(ids);globalRemoved=globalRemoved/numel(ids);
stats=design;stats.method='taskglm';stats.baselineSec=baseline;stats.clockSource=clock;
stats.options=options;stats.inputSize=sz;stats.coefficients=beta;stats.rSquared=r2;
stats.eligibleMask=reshape(eligible,[spatial 1]);stats.taskCoefficients=beta(:,design.taskColumns);
stats.contrasts=struct('weights',contrast,'effect',effect,'t',tstat,'p',pvalue, ...
 'assumption','Uncorrected iid homoscedastic OLS; no serial-noise model or multiplicity correction.');
stats.driftRangeBefore=range(globalBefore);stats.driftRangeAfter=range(globalAfter);
stats.driftReductionPercent=100*(1-stats.driftRangeAfter/max(eps,stats.driftRangeBefore));
stats.globalBefore=globalBefore;stats.globalAfter=globalAfter;stats.globalRemoved=globalRemoved;
stats.qcFile='';stats.provenanceFile='';stats.originalSamplesRetained=true;
if any(design.taskNuisanceCorrelation(:)>.8)
 warning('deConfUSIon:GLMCollinearity','Task and nuisance columns correlate above 0.8. Inspect the design; timing alone does not separate physiology from nuisance.');
end
if ~isempty(exportPath)
 folder=fullfile(exportPath,'Preprocessing','Task_GLM');if ~exist(folder,'dir'),mkdir(folder);end
 tag=datestr(now,'yyyymmdd_HHMMSS_FFF');
 f=figure('Visible','off','Color','white','Position',[80 80 1250 750]);guard=onCleanup(@()close(f)); %#ok<NASGU>
 subplot(2,2,1);imagesc(t,1:size(X,2),X');xlabel('Time (s)');ylabel('Design column');title('Task and nuisance design');colorbar;
 subplot(2,2,2);plot(t,globalBefore,'Color',[.65 .65 .65]);hold on;plot(t,globalAfter,'Color',[.05 .5 .6]);xlabel('Time (s)');ylabel('Input units');legend('Original','Nuisance adjusted');title('Mean over fitted voxels');
 subplot(2,2,3);plot(t,globalRemoved);xlabel('Time (s)');ylabel('Input units');title('Removed nuisance contribution');
 subplot(2,2,4);axis off;text(0,1,{sprintf('OLS rank %d | residual df %d',design.rank,design.residualDOF),sprintf('Condition number %.3g',design.conditionNumber),sprintf('Retained %d / %d samples',nnz(keep),T),'Task coefficients remain in input units.','Review your data, task basis and nuisance choices.','No automatic biological interpretation or noise prewhitening.'},'VerticalAlignment','top','FontSize',12);
 try
  stats.qcFile=fusiSaveQCPlot(f,fusiQCFolder(exportPath,'TaskGLM',tag),'Task_GLM_QC.png');
 catch ME
  warning('deConfUSIon:QCExport','Task GLM QC export failed: %s',ME.message);
 end
 stats.provenanceFile=fullfile(folder,['Task_GLM_' tag '.mat']);save(stats.provenanceFile,'stats','-v7.3');
 tab=array2table([t double(keep) X],'VariableNames',[{'time_seconds','retained'} matlab.lang.makeValidName(design.columnNames)]);
 writetable(tab,fullfile(folder,['Task_GLM_design_' tag '.csv']));
end
end
