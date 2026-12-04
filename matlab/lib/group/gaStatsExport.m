function gaStatsExport(report,folder)
% Export a new statistical report without modifying input analyses.
assert(~isfolder(folder)&&~isfile(folder),'GroupAnalysis:StatsExportExists','Choose a new folder; existing reports are not overwritten.');
[parent,~]=fileparts(folder);assert(isfolder(parent),'GroupAnalysis:StatsExport','Parent folder does not exist.');
stage=tempname(parent);mkdir(stage);guard=onCleanup(@()cleanup(stage,parent)); %#ok<NASGU>
save(fullfile(stage,'statistics.mat'),'report','-v7.3');
writetable(report.model.terms,fullfile(stage,'model_effects.tsv'),'FileType','text','Delimiter','\t');
input=report.model.inputTable;input.ContributingRows=cellfun(@mat2str,input.ContributingRows,'UniformOutput',false);
writetable(input,fullfile(stage,'animal_cell_responses.tsv'),'FileType','text','Delimiter','\t');
if isfield(report.model,'pairAudit')
 audit=report.model.pairAudit;
 for key={'ContributingRows','TargetRows','ControlRows'}
  name=key{1};if ismember(name,audit.Properties.VariableNames),audit.(name)=cellfun(@mat2str,audit.(name),'UniformOutput',false);end
 end
 writetable(audit,fullfile(stage,'injection_pair_audit.tsv'),'FileType','text','Delimiter','\t');
 prefix='mixed_model';if isfield(report.model,'actualStructure')&&strcmp(report.model.actualStructure,'regression'),prefix='regression';end
 writetable(report.model.coefficients,fullfile(stage,[prefix '_coefficients.tsv']),'FileType','text','Delimiter','\t');
 writetable(report.model.modelEffects,fullfile(stage,[prefix '_covariates.tsv']),'FileType','text','Delimiter','\t');
 if isfield(report,'rawRows'),writetable(report.rawRows,fullfile(stage,'source_roi_rows.tsv'),'FileType','text','Delimiter','\t');end
end
if ~isempty(report.contrasts.comparisons)
 contrasts=struct2table(report.contrasts.comparisons);
 fields={'leftLabel','rightLabel','test','tail','alternative','nLeft','nRight','nPairs','effect','ci','pRaw','pAdjusted','significant','status','warning'};
 writetable(contrasts(:,fields),fullfile(stage,'pairwise_comparisons.tsv'),'FileType','text','Delimiter','\t');
end
fid=fopen(fullfile(stage,'statistics.json'),'w');assert(fid>=0);c=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s',jsonencode(jsonValue(report),'PrettyPrint',true));clear c;
fid=fopen(fullfile(stage,'README.txt'),'w');assert(fid>=0);c=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,['Animal-level fUSI statistics\nEndpoint: %s\n\n' ...
 'MAT preserves full numeric precision, input rows, contributing row indices and all settings.\n' ...
 'JSON encodes nonfinite numbers as null; MAT is authoritative for unbounded CIs.\n' ...
 'Factor coding is recorded in options; categorical dose labels do not imply a linear/log-dose trend.\n' ...
 'Simple pairwise tests have their own selected multiplicity family; effects and other endpoints are not automatically corrected.\n' ...
 'Repeated-measures ANOVA uses primary Greenhouse-Geisser p-values.\n' ...
 'No confidence interval is supplied for rank-test median summaries.\n' ...
 'Guide: docs/Group_Statistics.md in the deConfUSIon repository.\n'],report.endpoint);
if isfield(report.model,'selectionNote')
 if isfield(report.model,'actualStructure'),fprintf(fid,'\nFitted structure: %s (%s)\n',report.model.actualStructure,report.model.fitMethod);end
 fprintf(fid,'\nPaired-injection model: %s\nReference contrast: %s\n%s\n',report.model.formula,report.model.effectLabel,report.model.selectionNote);
 fprintf(fid,'Injection/dose predictors follow the saved categorical/linear/log10 settings; see statistics.mat for exact coding.\n');
end
clear c;assert(~isfolder(folder)&&~isfile(folder),'GroupAnalysis:StatsExportExists','The destination appeared during export. Choose a new folder.');
[ok,msg]=movefile(stage,folder);assert(ok,'GroupAnalysis:StatsExport','%s',msg);
end
function v=jsonValue(v)
if istable(v),v=table2struct(v);end
if isstruct(v)
 names=fieldnames(v);for i=1:numel(v),for k=1:numel(names),v(i).(names{k})=jsonValue(v(i).(names{k}));end,end
elseif iscell(v),for i=1:numel(v),v{i}=jsonValue(v{i});end
elseif iscategorical(v),v=string(v);
end
end
function cleanup(stage,parent)
if ~isfolder(stage),return;end
[ok,a]=fileattrib(stage);[yes,b]=fileattrib(parent);
if ok&&yes&&startsWith(a.Name,[b.Name filesep],'IgnoreCase',true),rmdir(stage,'s');end
end
