function events=fusiBidsEvents(events)
% Events are relative to the first stored data point. Unknown values stay NaN.
assert(istable(events)&&all(ismember({'onset','duration'},events.Properties.VariableNames)), ...
 'deConfUSIon:BidsEvents','events.tsv requires onset and duration columns.');
for name={'onset','duration'}
 v=events.(name{1});
 if ~isnumeric(v)
  text=string(v);v=str2double(text);
  assert(all(isfinite(v)|ismissing(text)|strcmpi(text,'n/a')),'deConfUSIon:BidsEvents','Invalid event %s.',name{1});
 end
 assert(all(isfinite(v)|isnan(v)),'deConfUSIon:BidsEvents','Infinite event times are invalid.');
 if strcmp(name{1},'duration'),assert(all(v>=0|isnan(v)),'deConfUSIon:BidsEvents','Event durations must be nonnegative.');end
 events.(name{1})=double(v);
end
end
