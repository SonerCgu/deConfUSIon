function adjusted=gaStatsAdjustP(raw,method)
% All requested comparisons count, including unavailable p-values (NaN).
assert(all(isnan(raw(:))|(isfinite(raw(:))&raw(:)>=0&raw(:)<=1)), ...
 'GroupAnalysis:StatsPValue','P-values must be in [0,1] or NaN.');
adjusted=nan(size(raw));valid=isfinite(raw);m=numel(raw);
if strcmpi(method,'None'),adjusted(valid)=raw(valid);return;end
if strcmpi(method,'Bonferroni'),adjusted(valid)=min(1,m*raw(valid));return;end
p=raw;p(~valid)=1;[ordered,index]=sort(p(:));
if strcmpi(method,'Holm')
 values=cummax((m-(1:m)'+1).*ordered);
elseif strcmpi(method,'Benjamini-Hochberg FDR')
 values=flipud(cummin(flipud(m./(1:m)'.*ordered)));
else,error('GroupAnalysis:StatsCorrection','Choose None, Holm, Bonferroni or Benjamini-Hochberg FDR.');end
adjusted(index)=min(1,values);adjusted(~valid)=NaN;
end
