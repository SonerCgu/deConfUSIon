function T=gaStatsInput(values,subjects)
% Do not infer animals from file paths or pair by row order.
assert(size(subjects,1)==numel(values)&&size(subjects,2)>=5,'GroupAnalysis:StatsRows','Metric and subject rows must match.');
subjects=gaSyncAnimalPairIDs(subjects);
T=table(textColumn(subjects(:,2)),textColumn(subjects(:,3)), ...
 textColumn(subjects(:,4)),double(values(:)),textColumn(subjects(:,5)), ...
 'VariableNames',{'Animal','FactorA','FactorB','Value','PairID'});
T.SourceRow=(1:height(T))';
if size(subjects,2)>=7,T.SourceFile=textColumn(subjects(:,7));end
end
function s=textColumn(c)
s=strings(numel(c),1);
for i=1:numel(c)
 if isempty(c{i}),continue;end
 value=string(c{i});assert(isscalar(value),'GroupAnalysis:StatsRows','Subject labels must be scalar text.');s(i)=strtrim(value);
end
end
