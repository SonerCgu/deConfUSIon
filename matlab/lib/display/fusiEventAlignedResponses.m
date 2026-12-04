function result = fusiEventAlignedResponses(time, traces, onsets, window, baseline, step)
% Align observations to events on the supplied clock (seconds).
% traces contains one column per region. Baselines use actual observations
% in [start,end); interpolation is only for the displayed event time grid.
time = double(time(:));
traces = double(traces);
onsets = double(onsets(:));
validateattributes(time,{'double'},{'real','finite','vector','increasing','nonempty'});
validateattributes(traces,{'double'},{'real','2d','nrows',numel(time),'nonempty'});
validateattributes(onsets,{'double'},{'finite','real','vector','increasing','nonempty'});
validateattributes(window,{'numeric'},{'finite','real','vector','numel',2,'increasing'});
validateattributes(baseline,{'numeric'},{'finite','real','vector','numel',2,'increasing'});
if numel(time)<2, error('deConfUSIon:EventClock','At least two observations are required.'); end
if nargin<6 || isempty(step), step=median(diff(time)); end
validateattributes(step,{'numeric'},{'finite','real','scalar','positive'});
window=double(window); baseline=double(baseline); step=double(step);
phase=(window(1):step:window(2))';
if phase(end)<window(2)-eps(max(1,abs(window(2))))*8, phase(end+1)=window(2); end
ids=find(onsets+min(window(1),baseline(1))>=time(1) & onsets+max(window(2),baseline(2))<=time(end));
values=nan(numel(phase),numel(ids),size(traces,2)); references=nan(numel(ids),size(traces,2));
for j=1:numel(ids)
    relative=time-onsets(ids(j));
    selected=relative>=baseline(1) & relative<baseline(2);
    if ~any(selected), continue; end
    references(j,:)=mean(traces(selected,:),1,'omitnan');
    % Intentional gaps in ROI traces stay gaps; no extrapolation across endpoints.
    aligned=interp1(relative,traces,phase,'linear')-references(j,:);
    values(:,j,:)=reshape(aligned,numel(phase),1,[]);
end
valid=squeeze(any(any(isfinite(values),1),3)); valid=valid(:);
if ~any(valid),error('deConfUSIon:NoCompleteEvents','No complete event has observations in the baseline and response windows.');end
result=struct('phaseSeconds',phase,'responses',values(:,valid,:), ...
    'meanResponse',reshape(mean(values(:,valid,:),2,'omitnan'),numel(phase),[]), ...
    'baselineMeans',references(valid,:),'eventIndices',ids(valid),'onsetsSeconds',onsets(ids(valid)), ...
    'windowSeconds',window,'baselineSeconds',baseline,'stepSeconds',step);
end
