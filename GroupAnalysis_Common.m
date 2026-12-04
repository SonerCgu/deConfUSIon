function varargout = GroupAnalysis_Common(action, varargin)

deConfUSIon_setup();
if nargin < 1 || isempty(action)
    error('GroupAnalysis_Common requires an action string.');
end

actionIn = strtrim(char(action));
fnLocal = resolveLocalActionName_GA_dispatch(actionIn);

if isempty(fnLocal)
    error('Unknown GroupAnalysis_Common action: %s', actionIn);
end

try
    fh = eval(['@' fnLocal]);
catch
    fh = str2func(fnLocal);
end


try
    if nargout == 0
        fh(varargin{:});
    else
        [varargout{1:nargout}] = fh(varargin{:});
    end
catch ME
    if ~any(strcmp(ME.identifier,{'GroupAnalysis:MetricWindow','GroupAnalysis:MetricCoverage'}))
        try, GA_printErrorLocal(ME,'caught error in GroupAnalysis_Common.m'); catch, end
        ga_print_module_error_local(ME, actionIn, fnLocal, 'GroupAnalysis_Common');
    end
    rethrow(ME);
end
end

function ga_print_module_error_local(ME, actionIn, fnLocal, moduleName)
% Print full module errors in Command Window.
try
    nl = char(10);
    sep = repmat('=', 1, 70);
    fprintf(2, '%s%c', sep, 10);
    fprintf(2, 'ERROR in %s action: %s%c', moduleName, actionIn, 10);
    fprintf(2, 'Local function: %s%c', fnLocal, 10);
    fprintf(2, 'Message: %s%c', ME.message, 10);
    fprintf(2, '%s%c', sep, 10);
    try
        fprintf(2, '%s%c', getReport(ME, 'extended', 'hyperlinks', 'on'), 10);
    catch
        for kk = 1:numel(ME.stack)
            fprintf(2, '  %s | line %d | %s%c', ...
                ME.stack(kk).name, ME.stack(kk).line, ME.stack(kk).file, 10);
        end
    end
    fprintf(2, '%s%c%c', sep, 10, 10);
catch
    try
        fprintf(2, 'GroupAnalysis module error: %s%c', ME.message, 10);
    catch
    end
end
end

function fnLocal = resolveLocalActionName_GA_dispatch(actionIn)
fnLocal = '';

try
    thisFile = [mfilename('fullpath') '.m'];
    txtLocal = fileread(thisFile);
catch
    return;
end

% Collect all function names in this module.
tok = regexp(txtLocal, '(?m)^\s*function\s+(?:\[[^\]]*\]\s*=\s*|[A-Za-z]\w*\s*=\s*)?([A-Za-z]\w*)\s*(?:\(|$)', 'tokens');

if isempty(tok)
    return;
end

names = cell(size(tok));
for ii = 1:numel(tok)
    names{ii} = tok{ii}{1};
end

skip = strcmpi(names, mfilename) | strcmpi(names, 'resolveLocalActionName_GA_dispatch');
names = names(~skip);

% First try exact case-insensitive match.
hit = find(strcmpi(names, actionIn), 1, 'first');
if ~isempty(hit)
    fnLocal = names{hit};
    return;
end

% Then try normalized match: removes underscores, spaces, dashes, punctuation.
normAction = lower(regexprep(actionIn, '[^A-Za-z0-9]', ''));
for ii = 1:numel(names)
    normName = lower(regexprep(names{ii}, '[^A-Za-z0-9]', ''));
    if strcmp(normName, normAction)
        fnLocal = names{ii};
        return;
    end
end
end


% =====================================================================
% COPIED LOCAL FUNCTIONS FROM GroupAnalysis.m
% =====================================================================

function h = mkBtn(parent, txt, pos, bg, cb)
h = uicontrol(parent,'Style','pushbutton','String',txt, ...
    'Units','normalized','Position',pos, ...
    'BackgroundColor',bg,'ForegroundColor','w', ...
    'FontWeight','bold','FontSize',12,'Callback',cb);
end

function h = mkTabBtn(parent, txt, pos, cb)
h = uicontrol(parent,'Style','pushbutton','String',txt, ...
    'Units','normalized','Position',pos, ...
    'BackgroundColor',[0.18 0.18 0.18], ...
    'ForegroundColor','w', ...
    'FontWeight','bold','FontSize',11,'Callback',cb);
end

function d = defaultOutDir(opt)
d = pwd;
if isfield(opt,'studio') && isstruct(opt.studio)
    P = studio_resolve_paths(opt.studio, 'GroupAnalysis', '');
    d = P.groupDir;
end
end

function s = sanitizeFilename(s)
if isstring(s), s = char(s); end
s = strtrim(char(s));
if isempty(s), s = 'export'; end
s = regexprep(s,'[<>:"/\\|?*\x00-\x1F]','_');
s = regexprep(s,'[^A-Za-z0-9_\-]','_');
s = regexprep(s,'_+','_');
s = regexprep(s,'^[\._]+','');
s = regexprep(s,'[\._]+$','');
if isempty(s), s = 'export'; end
maxLen = 60;
if numel(s) > maxLen, s = s(1:maxLen); end
end

function A = flipud_any(A)
if isempty(A), return; end
if ndims(A) == 2
    A = flipud(A);
elseif ndims(A) == 3
    A = A(end:-1:1,:,:);
else
    error('flipud_any supports 2D or 3D arrays only.');
end
end

function s = strtrimSafe(x)
try
    if isempty(x)
        s = '';
    else
        s = strtrim(char(x));
    end
catch
    s = '';
end
end

function v = safeNum(str, fallback)
v = str2double(str);
if isnan(v) || ~isfinite(v)
    v = fallback;
end
end

function v = logicalCellValue(x)
try
    if islogical(x)
        v = x;
    elseif isnumeric(x)
        v = (x ~= 0);
    elseif ischar(x) || isstring(x)
        s = lower(strtrim(char(x)));
        v = any(strcmp(s, {'1','true','yes','y','on'}));
    else
        v = logical(x);
    end
catch
    v = false;
end
end


function sel = clampSelRows(sel, nRows)
if isempty(sel)
    sel = [];
    return;
end
sel = unique(sel(:)');
sel = sel(sel>=1 & sel<=nRows);
end

function tf = logicalCol(tbl, col)
tf = true(size(tbl,1),1);
for i = 1:size(tbl,1)
    try
        tf(i) = logical(tbl{i,col});
    catch
        tf(i) = true;
    end
end
end

function col = colAsStr(C, j)
col = cell(size(C,1),1);
for i = 1:size(C,1)
    col{i} = strtrimSafe(C{i,j});
end
end

function u = uniqueStable(C)
C = C(:);
C = C(~cellfun(@isempty,C));
u = {};
for i = 1:numel(C)
    if ~any(strcmpi(u, C{i}))
        u{end+1,1} = C{i}; %#ok<AGROW>
    end
end
end


function S = sanitizeTableStruct(S)
if isempty(S.subj), return; end
if size(S.subj,2) < 9, S.subj(:,end+1:9) = {''}; end
if size(S.subj,2) > 9, S.subj = S.subj(:,1:9); end

for r = 1:size(S.subj,1)
    if isempty(S.subj{r,1}) || ...
            ~(islogical(S.subj{r,1}) || isnumeric(S.subj{r,1}) || ischar(S.subj{r,1}) || isstring(S.subj{r,1}))
        S.subj{r,1} = true;
    else
        S.subj{r,1} = logicalCellValue(S.subj{r,1});
    end

    meta = extractMetaFromSources(S.subj{r,2}, S.subj{r,6}, S.subj{r,7}, S.subj{r,8});

    if strcmpi(meta.animalID,'N/A') || isempty(meta.animalID)
        if isempty(strtrimSafe(S.subj{r,2}))
            S.subj{r,2} = ['S' num2str(r)];
        else
            S.subj{r,2} = strtrimSafe(S.subj{r,2});
        end
    else
        S.subj{r,2} = meta.animalID;
    end

    if isempty(strtrimSafe(S.subj{r,3})), S.subj{r,3} = S.defaultGroup; end
    if isempty(strtrimSafe(S.subj{r,4})), S.subj{r,4} = S.defaultCond;  end

    if isempty(strtrimSafe(S.subj{r,9})) && ~logicalCellValue(S.subj{r,1})
        S.subj{r,9} = 'Not used';
    end
end
S.subj=gaSyncAnimalPairIDs(S.subj);
end

function out = mergeUniqueStable(a,b)
if isempty(a), a={}; end
if isempty(b), b={}; end
out = a(:).';
for i = 1:numel(b)
    if isempty(b{i}), continue; end
    if ~any(strcmpi(out,b{i}))
        out{end+1} = b{i}; %#ok<AGROW>
    end
end
end

    function V = subjToUITable(subj)
n = size(subj,1);
V = cell(n,9);

for i = 1:n
    meta = extractMetaFromSources(subj{i,2}, subj{i,6}, subj{i,7}, subj{i,8});

    V{i,1} = logicalCellValue(subj{i,1});
    V{i,2} = meta.animalID;
    V{i,3} = meta.session;
    V{i,4} = displayScanID(meta.scanID);
    V{i,5} = strtrimSafe(subj{i,3});
    V{i,6} = strtrimSafe(subj{i,4});
    V{i,7} = simplifyROIFileLabel(strtrimSafe(subj{i,7}));
    V{i,8} = bundlePresenceLabel(strtrimSafe(subj{i,8}));
    V{i,9} = deriveRowStatus(subj(i,:));
end
end

function subj = applyUITableToSubj(subj, V)
n = size(V,1);

if isempty(subj)
    subj = cell(n,9);
end

if size(subj,1) < n
    subj(end+1:n,1:9) = {''};
end
if size(subj,1) > n
    subj = subj(1:n,:);
end

for i = 1:n
    subj{i,1} = logicalCellValue(V{i,1});
    subj{i,2} = strtrimSafe(V{i,2});
    subj{i,3} = strtrimSafe(V{i,5});
    subj{i,4} = strtrimSafe(V{i,6});

    if isempty(subj{i,5}), subj{i,5} = ''; end
    if isempty(subj{i,6}), subj{i,6} = ''; end
    if isempty(subj{i,7}), subj{i,7} = ''; end
    if isempty(subj{i,8}), subj{i,8} = ''; end
    if isempty(subj{i,9}), subj{i,9} = ''; end
end
end

   function s = deriveRowStatus(row)
    roi    = '';
    bundle = '';
    st     = '';
    use    = true;

    try, roi    = strtrimSafe(row{7}); catch, end
    try, bundle = strtrimSafe(row{8}); catch, end
    try, st     = lower(strtrimSafe(row{9})); catch, end
    try, use    = logicalCellValue(row{1}); catch, end

    % IMPORTANT:
    % Do not call exist(...) on every redraw for network paths.
    % Just treat non-empty paths as "set".
    roiSet    = ~isempty(roi);
    bundleSet = ~isempty(bundle);

    if contains(st,'excluded')
        s = 'Excluded';
    elseif ~use
        s = 'Not used';
    elseif roiSet || bundleSet
        s = 'OK';
    elseif isempty(roi) && isempty(bundle)
        s = 'Not set';
    else
        s = 'Missing';
    end
end


function fixAxesInset(ax)
try
    ti = get(ax,'TightInset');
    li = [max(ti(1),0.02) max(ti(2),0.02) max(ti(3),0.02) max(ti(4),0.02)];
    set(ax,'LooseInset',li);
catch
end
end

function [bg,fg] = previewColors(styleName)
if strcmpi(styleName,'Dark')
    bg = [0 0 0];
    fg = [1 1 1];
else
    bg = [1 1 1];
    fg = [0 0 0];
end
end

function styleAxesMode(ax, styleName, showGrid)
[bg,fg] = previewColors(styleName);
set(ax,'Color',bg,'XColor',fg,'YColor',fg);
if strcmpi(styleName,'Dark')
    try, set(ax,'GridColor',[0.7 0.7 0.7]); catch, end
    try, set(ax,'MinorGridColor',[0.8 0.8 0.8]); catch, end
else
    try, set(ax,'GridColor',[0.2 0.2 0.2]); catch, end
    try, set(ax,'MinorGridColor',[0.3 0.3 0.3]); catch, end
end
try, set(ax,'GridAlpha',0.18); catch, end
try, set(ax,'MinorGridAlpha',0.10); catch, end
if showGrid
    grid(ax,'on');
else
    grid(ax,'off');
end
box(ax,'off');
end

function recolorAxesText(ax, styleName)
[~,fg] = previewColors(styleName);
try, set(ax,'XColor',fg,'YColor',fg); catch, end
try, set(get(ax,'Title'),'Color',fg); catch, end
try, set(get(ax,'XLabel'),'Color',fg); catch, end
try, set(get(ax,'YLabel'),'Color',fg); catch, end
end



function moveTitleUp(ax, yPos)
if nargin < 2, yPos = 1.09; end
th = get(ax,'Title');
set(th,'Units','normalized');
pos = get(th,'Position');
pos(2) = yPos;
set(th,'Position',pos);
end

function y = titleYForStyle(styleName)
if strcmpi(styleName,'Light')
    y = 1.01;
else
    y = 1.05;
end
end

function deleteAllColorbars(h)
try
    delete(findall(h,'Type','ColorBar'));
catch
    try, delete(findall(h,'Tag','Colorbar')); catch, end
end
end

function hardClearAx(ax, styleName, showGrid, ttl)
if isempty(ax) || ~ishandle(ax), return; end

try
    lg = legend(ax);
    if ishghandle(lg), delete(lg); end
catch
end

try, set(ax,'NextPlot','replace'); catch, end
try, hold(ax,'off'); catch, end

try
    cla(ax,'reset');
catch
    try, cla(ax); catch, end
    try, delete(allchild(ax)); catch, end
end

styleAxesMode(ax, styleName, showGrid);
recolorAxesText(ax, styleName);
title(ax, ttl, 'FontWeight','bold');
moveTitleUp(ax, titleYForStyle(styleName));
fixAxesInset(ax);
end




function colors = buildTableRowColorsDisplay(subj, minRows)
if nargin < 2, minRows = 0; end

neutral  = [0.12 0.12 0.12];
excluded = [0.30 0.12 0.12];

n = size(subj,1);
nOut = max(max(n,2), minRows);
colors = repmat(neutral, nOut, 1);

for i = 1:n
    use  = logicalCellValue(subj{i,1});
    st   = lower(strtrimSafe(subj{i,9}));
    grp  = strtrimSafe(subj{i,3});
    cond = strtrimSafe(subj{i,4});

    if contains(st,'excluded') || ~use
        colors(i,:) = excluded;
    else
        colors(i,:) = groupRowColorGA(grp, cond);
    end
end
end


%%% =====================================================================
%%% NESTED CALLBACKS CONTINUED
%%% =====================================================================

function s = simplifyROIFileLabel(fp)
s = '';
fp = strtrimSafe(fp);
if isempty(fp)
    return;
end

[~,bn,~] = fileparts(fp);
bnL = lower(bn);

roiTok = regexp(bn, '(?i)(roi\s*[_-]*\d+)', 'tokens', 'once');
roiPart = '';
if ~isempty(roiTok)
    roiPart = regexprep(roiTok{1}, '[_-]+', '');
    roiPart = upper(strrep(roiPart,'roi','ROI'));
end

kind = '';
if contains(bnL,'target')
    kind = 'Target';
elseif contains(bnL,'ctrl') || contains(bnL,'control')
    kind = 'Ctrl';
elseif contains(bnL,'mask')
    kind = 'Mask';
elseif contains(bnL,'ref')
    kind = 'Ref';
else
    kind = 'ROI';
end

if ~isempty(roiPart)
    s = [roiPart ' ' kind];
else
    s = kind;
end
end

function s = bundlePresenceLabel(fp)
fp = strtrimSafe(fp);
if isempty(fp)
    s = '';
elseif exist(fp,'file') == 2
    s = 'Exists';
else
    s = 'Missing';
end
end





function dispNames = resolveDisplayGroupNames(rawNames, S)
n = numel(rawNames);
dispNames = cell(size(rawNames));
isPAC = false(1,n);
isVEH = false(1,n);

for i = 1:n
    u = upper(strtrimSafe(rawNames{i}));
    isPAC(i) = contains(u,'PACAP');
    isVEH(i) = contains(u,'VEH') || contains(u,'VEHICLE') || contains(u,'CONTROL');
end

if any(strcmpi(S.colorScheme,{'PACAP/Vehicle','PACAP/Control'})) && n==2
    if sum(isPAC)==1
        pacIdx = find(isPAC,1,'first');
        otherIdx = setdiff(1:2,pacIdx);
        dispNames{pacIdx} = 'PACAP';
        dispNames{otherIdx} = 'Control';
        return;
    elseif sum(isVEH)==1
        vehIdx = find(isVEH,1,'first');
        otherIdx = setdiff(1:2,vehIdx);
        dispNames{vehIdx} = 'Control';
        dispNames{otherIdx} = 'PACAP';
        return;
    else
        dispNames{1} = 'PACAP';
        dispNames{2} = 'Control';
        return;
    end
end

for i = 1:n
    rawName = strtrimSafe(rawNames{i});
    u = upper(rawName);
    if contains(u,'PACAP')
        dispNames{i} = 'PACAP';
    elseif contains(u,'VEH') || contains(u,'VEHICLE') || contains(u,'CONTROL')
        dispNames{i} = 'Control';
    else
        if strcmpi(S.colorMode,'Manual A/B')
            if i==1 && ~isempty(strtrimSafe(S.manualGroupA))
                dispNames{i} = strtrimSafe(S.manualGroupA);
            elseif i==2 && ~isempty(strtrimSafe(S.manualGroupB))
                dispNames{i} = strtrimSafe(S.manualGroupB);
            else
                dispNames{i} = rawName;
            end
        else
            dispNames{i} = rawName;
        end
    end
    if isempty(dispNames{i})
        dispNames{i} = sprintf('Group%d',i);
    end
end
end

function c = groupRowColorGA(groupName, condName)
g = upper(strtrimSafe(groupName));
cnd = upper(strtrimSafe(condName));

% Group A / PACAP / CondA -> light green
if contains(g,'PACAP') || contains(g,'GROUPA') || strcmp(g,'A') || ...
   contains(cnd,'CONDA')
    c = [0.22 0.42 0.22];

% Group B / Vehicle / Control / CondB -> dark green
elseif contains(g,'VEH') || contains(g,'VEHICLE') || contains(g,'CONTROL') || ...
       contains(g,'GROUPB') || strcmp(g,'B') || contains(cnd,'CONDB')
    c = [0.08 0.22 0.10];

% Fallback used color
else
    c = [0.12 0.30 0.16];
end
end












function y = tern(cond, a, b)
if cond
    y = a;
else
    y = b;
end
end

function keys = makeRowKeys(tbl)
n = size(tbl,1);
keys = cell(n,1);
for i = 1:n
    keys{i} = strjoin(cellfun(@strtrimSafe,tbl(i,2:8),'UniformOutput',false),'|');
end
end

%%% =====================================================================
%%% EXCEL EXPORT / METADATA / STATS / ROI ANALYSIS
%%% =====================================================================

function exportGroupAnalysisExcelWorkbook(outFile, S)
metaSheet = buildMetadataSheetForExcel(S.subj);

condNames = uniqueStable(colAsStr(S.subj,4));
condASheet = {'Info','No condition found'};
condBSheet = {'Info','No second condition found'};

if numel(condNames) >= 1
    condASheet = buildConditionWideSheetForExcel(S.subj, condNames{1});
end
if numel(condNames) >= 2
    condBSheet = buildConditionWideSheetForExcel(S.subj, condNames{2});
end

auditSheet = buildOutlierAuditSheetForExcel(S);

if exist(outFile,'file') == 2
    try
        delete(outFile);
    catch
        error('Could not overwrite existing Excel file: %s', outFile);
    end
end

writeExcelSheetCompat(outFile, 'Metadata', metaSheet);
writeExcelSheetCompat(outFile, 'Condition_A', condASheet);
writeExcelSheetCompat(outFile, 'Condition_B', condBSheet);
writeExcelSheetCompat(outFile, 'Outlier_Audit', auditSheet);
if isfield(S,'lastROI')&&isstruct(S.lastROI)&&isfield(S.lastROI,'stats')
    writeExcelSheetCompat(outFile,'ROI_Statistics',buildROIStatisticsSheetForExcel(S.lastROI));
end
if strcmpi(gaPrevField(S,'previewBottomView','Groups'),'Titration') || ...
        (isfield(S,'titrationAssignments')&&~isempty(S.titrationAssignments))
    rows=find(logicalCol(S.subj,1)&cellfun(@(p)exist(strtrimSafe(p),'file')==2,S.subj(:,7)));
    if ~isempty(rows)
        doseSettings=S;doseSettings.previewBottomView='Titration';
        [doseROI,~]=runROITimecourseAnalysis(doseSettings,S.subj(rows,:),S.cache);
        [doseRows,doseAnimals,doseSummary]=gaTitration('sheets',doseROI,S);
        writeExcelSheetCompat(outFile,'Titration_Rows',doseRows);
        writeExcelSheetCompat(outFile,'Titration_Animals',doseAnimals);
        writeExcelSheetCompat(outFile,'Titration_Summary',doseSummary);
        writeExcelSheetCompat(outFile,'Titration_Comparisons',gaTitration('comparisonsheet',doseROI.titration));
        writeExcelSheetCompat(outFile,'Titration_Definitions', ...
            {'Item','Definition';'aCSF source Group',doseROI.titration.controlGroup; ...
             'aCSF Condition',doseROI.titration.controlCondition; ...
             'Animal aggregation',doseROI.titration.aggregation; ...
             'Control pooling','All selected aCSF source scans per animal, independent of concentration assignments.'; ...
             'Testing','Exact displayed category animal means; no pooled test across doses.'});
    end
end
if isfield(S,'outlierHistory')&&~isempty(S.outlierHistory)
    writeExcelSheetCompat(outFile,'Exclusion_History',buildExclusionHistorySheetForExcel(S.outlierHistory));
end

try
    styleGroupAnalysisWorkbook(outFile);
catch
end
end

function writeExcelSheetCompat(outFile, sheetName, C)
if exist('writecell','file') == 2
    writecell(C, outFile, 'Sheet', sheetName);
else
    [ok,msg] = xlswrite(outFile, C, sheetName);
    if ~ok
        if ischar(msg)
            error('Excel write failed on sheet %s: %s', sheetName, msg);
        else
            error('Excel write failed on sheet %s.', sheetName);
        end
    end
end
end

function C=buildROIStatisticsSheetForExcel(R)
st=R.stats;
% Older saved results have no confidence interval. Export their original
% values without implying that the new reporting fields were recorded.
fallback=struct('effect',NaN,'effectLabel','Not recorded in legacy result', ...
    'confidenceLevel',NaN,'ci',[NaN NaN], ...
    'tail','Not recorded in legacy result','alternative','Not recorded in legacy result', ...
    'multiplicity','Unadjusted p-value; multiplicity not recorded in legacy result', ...
    'warnings',{{}});
fields=fieldnames(fallback);
for k=1:numel(fields)
    if ~isfield(st,fields{k}),st.(fields{k})=fallback.(fields{k});end
end
df=st.df;if ~isscalar(df),df=mat2str(df);end
C={'Item','Value';'Test',st.type;'Endpoint',R.metricName; ...
    'Test tail',st.tail;'Alternative hypothesis',st.alternative; ...
    'P-value (full precision)',st.p;'P-value (display only)',gaFormatPValue(st.p); ...
    'Alpha',st.alpha;'t statistic',st.t;'F statistic',st.F;'Degrees of freedom',df; ...
    'Effect (original signal units)',st.effect;'Effect direction',st.effectLabel; ...
    'Confidence level',st.confidenceLevel;'CI lower',st.ci(1);'CI upper',st.ci(2); ...
    'Multiplicity',st.multiplicity; ...
    'Warnings',strjoin(st.warnings,' ')};
if isfield(st,'groupNames')&&isfield(st,'n')&&isfield(st,'nMissing')
    for k=1:numel(st.groupNames)
        C(end+1,:)={['Finite rows: ' st.groupNames{k}],st.n(k)};
        C(end+1,:)={['Missing metric rows: ' st.groupNames{k}],st.nMissing(k)};
    end
end
if isfield(st,'pairing'),C(end+1,:)={'Complete pairs',st.pairing.nPairs};end
if isfield(st,'roiPreviewSource')
    C(end+1,:)={'Plot p-value source',st.roiPreviewSource};
    if isfield(st,'formula'),C(end+1,:)={'Model formula',st.formula};end
    if isfield(st,'nAnimals'),C(end+1,:)={'Independent animals',st.nAnimals};end
    if isfield(st,'nPairs'),C(end+1,:)={'Included injection pairs',st.nPairs};end
    if isfield(st,'plotDescription'),C(end+1,:)={'Plot interpretation',st.plotDescription};end
end
if isfield(R,'metricSettings')&&isfield(R.metricSettings,'selection')
    C(end+1,:)={'Endpoint selection',R.metricSettings.selection};
end
% Excel converts numeric Inf to 65535. Preserve unbounded one-sided CIs.
for k=2:size(C,1)
    value=C{k,2};
    if isnumeric(value)&&isscalar(value)&&isinf(value),C{k,2}=sprintf('%g',value);end
end
end

function C=buildExclusionHistorySheetForExcel(history)
C={'ExcludedAt','AnimalID','Group','Condition','Method','Threshold','Metric', ...
    'ScreeningScore','LowerFence','UpperFence','NAtScreening','ExclusionReason','PBeforeExclusion','ROIFile'};
for k=1:numel(history)
    event=history{k};T=event.subjTable;
    for i=find(event.flags(:))'
        if ~any(strcmp(event.excludedKeys,event.rowKeys{i})),continue;end
        p=NaN;if isfield(event,'statsBefore'),p=event.statsBefore.p;end
        C(end+1,:)={event.excludedAt,T{i,2},T{i,3},T{i,4},event.method,event.threshold, ...
            event.metricValues(i),event.details.score(i),event.details.lowerFence(i), ...
            event.details.upperFence(i),event.details.stratumN(i),event.exclusionReason,p,T{i,7}}; %#ok<AGROW>
    end
end
end

function C = buildMetadataSheetForExcel(subj)
hdr = { ...
    'Use (TRUE/FALSE)','Animal ID','Session ID','Scan ID','Group','Condition', ...
    'Notes','Excluded','Publication Ready', ...
    'Baseline Window','Signal Window','ROI Index','Slice','x1','x2','y1','y2', ...
    'Animal Status','TR (s)','N Volumes','ROI File'};

rows = cell(size(subj,1), numel(hdr));

for i = 1:size(subj,1)
    info = extractRowMetaForExcel(subj(i,:));
    roiH = readROITxtHeaderMeta(info.roiFile);

    rows{i,1}  = logicalToText(subj{i,1});
    rows{i,2}  = info.animalID;
    rows{i,3}  = info.session;
    rows{i,4}  = info.scanID;
    rows{i,5}  = info.group;
    rows{i,6}  = info.condition;
    rows{i,7}  = info.notes;
    rows{i,8}  = info.exclusion;
    rows{i,9}  = info.useForPublication;

    rows{i,10} = roiH.baselineText;
    rows{i,11} = roiH.signalText;
    rows{i,12} = roiH.roiNo;
    rows{i,13} = roiH.slice;
    rows{i,14} = roiH.x1;
    rows{i,15} = roiH.x2;
    rows{i,16} = roiH.y1;
    rows{i,17} = roiH.y2;

    rows{i,18} = info.animalStatus;
    rows{i,19} = info.TR_sec;
    rows{i,20} = info.NVols;
    rows{i,21} = info.roiFile;
end

rows = sortMetadataRows(rows);

C = hdr;
C = appendGroupedRows(C, rows, 5);
end

function C = buildOutlierAuditSheetForExcel(S)
fullTbl = S.subj;

hdr = { ...
    'Use','AnimalID','Session','ScanID','Group','Condition', ...
    'Analyzed','RowState', ...
    'MetricValue','MetricName','MetricSource', ...
    'MetricRobustZ','OutlierMethod','Threshold','IsOutlierByMethod', ...
    'RawMedianPSC','RawMADPSC','RawQ1PSC','RawQ3PSC','RawIQRPSC', ...
    'ROIFile','Status'};

rows = cell(size(fullTbl,1), numel(hdr));

metricVals = nan(size(fullTbl,1),1);
analyzed   = false(size(fullTbl,1),1);
metricNameNow = '';
metricSourceNow = '';

if isfield(S,'lastROI') && ~isempty(fieldnames(S.lastROI)) && ...
   isfield(S.lastROI,'metricVals') && isfield(S.lastROI,'subjTable')


    anaTbl = S.lastROI.subjTable;
    anaMet = double(S.lastROI.metricVals(:));

    if isfield(S.lastROI,'metricName')
    metricNameNow = strtrimSafe(S.lastROI.metricName);
end
    if isempty(metricNameNow)
        metricNameNow = 'Bottom plot metric';
    end
    metricSourceNow = 'Per-animal value used for the bottom plot / outlier detection';

    anaKeys = cell(size(anaTbl,1),1);
    for i = 1:size(anaTbl,1)
        anaKeys{i} = makeAuditMatchKey(anaTbl(i,:));
    end

    for i = 1:size(fullTbl,1)
        k = makeAuditMatchKey(fullTbl(i,:));
        hit = find(strcmp(anaKeys, k), 1, 'first');
        if ~isempty(hit)
            metricVals(i) = anaMet(hit);
            analyzed(i) = true;
        end
    end
end

threshold=S.outMADthr;
if strcmpi(S.outlierMethod,'IQR rule'), threshold=S.outIQRk; end
if strcmpi(S.outlierMethod,'SD z-score (exploratory)'),threshold=S.outSDthr;end
[auditFlags,rz]=gaOutlierScores(metricVals,fullTbl,S.outlierMethod,threshold);

for i = 1:size(fullTbl,1)
    info = extractRowMetaForExcel(fullTbl(i,:));
    rowState = deriveAuditRowState(fullTbl(i,:));

    rawMed = NaN; rawMad = NaN; rawQ1 = NaN; rawQ3 = NaN; rawIQR = NaN;
    [ok,~,psc] = tryReadSCMroiExportTxt(info.roiFile);
    if ok
        psc = double(psc(:));
        psc = psc(isfinite(psc));
        if ~isempty(psc)
            rawMed = median(psc);
            rawMad = median(abs(psc - rawMed));
            rawQ1  = prctile(psc,25);
            rawQ3  = prctile(psc,75);
            rawIQR = rawQ3 - rawQ1;
        end
    end

    thrTxt = '';
    isOut = false;

    thrTxt=num2str(threshold);
    isOut=auditFlags(i);

    rows{i,1}  = logicalToText(fullTbl{i,1});
    rows{i,2}  = info.animalID;
    rows{i,3}  = info.session;
    rows{i,4}  = info.scanID;
    rows{i,5}  = info.group;
    rows{i,6}  = info.condition;
    rows{i,7}  = yesNoText(analyzed(i));
    rows{i,8}  = rowState;
    rows{i,9}  = metricVals(i);
    rows{i,10} = metricNameNow;
    rows{i,11} = metricSourceNow;
    rows{i,12} = rz(i);
    rows{i,13} = S.outlierMethod;
    rows{i,14} = thrTxt;
    rows{i,15} = yesNoText(isOut);
    rows{i,16} = rawMed;
    rows{i,17} = rawMad;
    rows{i,18} = rawQ1;
    rows{i,19} = rawQ3;
    rows{i,20} = rawIQR;
    rows{i,21} = info.roiFile;
    rows{i,22} = info.status;
end

rows = sortMetadataRows(rows);

C = hdr;
C = appendGroupedRows(C, rows, 5);
end

function info = extractRowMetaForExcel(row)
info = struct();

info.subject    = strtrimSafe(row{2});
info.group      = strtrimSafe(row{3});
info.condition  = strtrimSafe(row{4});
info.pairID     = strtrimSafe(row{5});
info.dataFile   = strtrimSafe(row{6});
info.roiFile    = strtrimSafe(row{7});
info.bundleFile = strtrimSafe(row{8});
info.status     = strtrimSafe(row{9});

meta = extractMetaFromSources(info.subject, info.dataFile, info.roiFile, info.bundleFile);

info.animalID = meta.animalID;
info.session  = meta.session;
info.scanID   = meta.scanID;

info.notes             = '';
info.useForPublication = '';
info.animalStatus      = '';

if logicalCellValue(row{1}) && ~contains(lower(info.status),'excluded')
    info.exclusion = '';
else
    info.exclusion = 'Yes';
end

[info.TR_sec, info.NVols, ~] = extractDataSummaryQuick(info.dataFile);
end


    function info = extractRowMetaLight(row)
info = struct();

info.subject    = strtrimSafe(row{2});
info.group      = strtrimSafe(row{3});
info.condition  = strtrimSafe(row{4});
info.pairID     = strtrimSafe(row{5});
info.dataFile   = strtrimSafe(row{6});
info.roiFile    = strtrimSafe(row{7});
info.bundleFile = strtrimSafe(row{8});
info.status     = strtrimSafe(row{9});

meta = extractMetaFromSources(info.subject, info.dataFile, info.roiFile, info.bundleFile);

info.animalID = meta.animalID;
info.session  = meta.session;
info.scanID   = meta.scanID;

info.notes             = '';
info.useForPublication = '';
info.animalStatus      = '';

if logicalCellValue(row{1}) && ~contains(lower(info.status),'excluded')
    info.exclusion = '';
else
    info.exclusion = 'Yes';
end

% IMPORTANT:
% Keep these lightweight here. Do NOT load large data mats in UI/path code.
info.TR_sec = NaN;
info.NVols  = NaN;
end

function state = deriveAuditRowState(row)
use = logicalCellValue(row{1});
roi = strtrimSafe(row{7});
st  = lower(strtrimSafe(row{9}));

if contains(st,'excluded') || ~use
    state = 'Excluded';
elseif isempty(roi)
    state = 'ROI not set';
elseif exist(roi,'file') == 2
    state = 'OK';
else
    state = 'Missing ROI';
end
end

function C = buildConditionWideSheetForExcel(subj, condFilter)
idxKeep = find(strcmpi(colAsStr(subj,4), condFilter));
idxKeep = sortSubjectIdxForMetadata(subj, idxKeep);

if isempty(idxKeep)
    C = {'Info', ['No rows for condition: ' condFilter]};
    return;
end

nScan = numel(idxKeep);
infos   = cell(nScan,1);
tSecAll = cell(nScan,1);
tMinAll = cell(nScan,1);
pAll    = cell(nScan,1);
maxPts  = 0;

for j = 1:nScan
    row = subj(idxKeep(j),:);
    info = extractRowMetaForExcel(row);
    infos{j} = info;

    [ok, tMin, psc] = tryReadSCMroiExportTxt(info.roiFile);
    if ok
        tMin = double(tMin(:));
        psc  = double(psc(:));

        tSecAll{j} = 60 .* tMin;
        tMinAll{j} = tMin;
        pAll{j}    = psc;

        maxPts = max(maxPts, numel(tMin));
    else
        tSecAll{j} = [];
        tMinAll{j} = [];
        pAll{j}    = [];
    end
end

rowAnimal  = 1;
rowSession = 2;
rowScan    = 3;
rowGroup   = 4;
rowCond    = 5;
rowInfo    = 8;
rowHeader  = 9;
rowData0   = 10;

nRows = max(rowData0 + maxPts - 1, rowHeader);
nCols = 2 + 2*nScan;

C = cell(nRows, nCols);

C{rowAnimal,1}  = 'Animal ID';
C{rowSession,1} = 'Session ID';
C{rowScan,1}    = 'Scan ID';
C{rowGroup,1}   = 'Group';
C{rowCond,1}    = 'Condition';

C{rowInfo,1}    = '% signal change (%SC)';
C{rowInfo,2}    = 'Values come from ROI txt and use the respective baseline window of each ROI export';

C{rowHeader,1}  = 'time_sec';
C{rowHeader,2}  = 'time_min';

refSec = nan(maxPts,1);
refMin = nan(maxPts,1);
for k = 1:maxPts
    for j = 1:nScan
        if numel(tSecAll{j}) >= k
            refSec(k) = tSecAll{j}(k);
            refMin(k) = tMinAll{j}(k);
            break;
        end
    end
end

for k = 1:maxPts
    r = rowData0 + k - 1;
    if isfinite(refSec(k)), C{r,1} = refSec(k); end
    if isfinite(refMin(k)), C{r,2} = refMin(k); end
end

for j = 1:nScan
    dataCol = 3 + 2*(j-1);
    info = infos{j};

    C{rowAnimal,dataCol}  = info.animalID;
    C{rowSession,dataCol} = info.session;
    C{rowScan,dataCol}    = info.scanID;
    C{rowGroup,dataCol}   = info.group;
    C{rowCond,dataCol}    = info.condition;

    C{rowHeader,dataCol}  = sprintf('%s | %s | %s', info.animalID, info.session, info.scanID);

    for k = 1:maxPts
        r = rowData0 + k - 1;
        if numel(pAll{j}) >= k
            C{r,dataCol} = pAll{j}(k);
        end
    end
end
end

function rows = appendGroupedRows(rows0, rows, groupCol)
C = rows0;
nCol = size(rows0,2);

if isempty(rows)
    blank = repmat({''},1,nCol);
    blank{1} = 'No rows found.';
    rows = blank;
    rows = rows(:).';
    rows = reshape(rows,1,[]);
    rows = rows(:,1:nCol);
    C = [C; rows];
    rows = C;
    return;
end

groups = uniqueStable(rows(:,groupCol));

for g = 1:numel(groups)
    titleRow = repmat({''},1,nCol);
    titleRow{1} = ['GROUP: ' groups{g}];
    C(end+1,:) = titleRow;

    idx = strcmpi(rows(:,groupCol), groups{g});
    C = [C; rows(idx,:)]; %#ok<AGROW>

    if g < numel(groups)
        C(end+1,:) = repmat({''},1,nCol);
    end
end

rows = C;
end

function rows = sortMetadataRows(rows)
if isempty(rows), return; end

keys = cell(size(rows,1),1);
for i = 1:size(rows,1)
    condRank = conditionRankForExport(rows{i,6});
    keys{i} = sprintf('%s|%03d|%s|%s', ...
        lower(safeKeyStr(rows{i,5})), ...
        condRank, ...
        lower(safeKeyStr(rows{i,6})), ...
        lower(safeKeyStr(rows{i,2})));
end

[~,ord] = sort(keys);
rows = rows(ord,:);
end

function idxOut = sortSubjectIdxForMetadata(subj, idxIn)
idxOut = idxIn(:)';
if isempty(idxOut), return; end

keys = cell(numel(idxOut),1);
for k = 1:numel(idxOut)
    info = extractRowMetaForExcel(subj(idxOut(k),:));
    condRank = conditionRankForExport(info.condition);
    keys{k} = sprintf('%s|%03d|%s|%s', ...
        lower(safeKeyStr(info.group)), ...
        condRank, ...
        lower(safeKeyStr(info.condition)), ...
        lower(safeKeyStr(info.animalID)));
end

[~,ord] = sort(keys);
idxOut = idxOut(ord);
end

function roiH = readROITxtHeaderMeta(fname)
roiH = struct( ...
    'baselineText','', ...
    'signalText','', ...
    'roiNo','', ...
    'slice','', ...
    'x1',NaN, ...
    'x2',NaN, ...
    'y1',NaN, ...
    'y2',NaN);

if nargin < 1 || isempty(fname) || exist(fname,'file') ~= 2
    return;
end

try
    [~,bn,~] = fileparts(fname);
    tok = regexpi(bn,'roi\s*([0-9]+)','tokens','once');
    if ~isempty(tok)
        roiH.roiNo = tok{1};
    end
catch
end

fid = fopen(fname,'r');
if fid < 0
    return;
end
cleanup = onCleanup(@() fclose(fid)); %#ok<NASGU>

maxLines = 120;
expectXYLine = false;
header=fusiSCMEnsembleHeader(fid,false);
if header.matched,headerLines=regexp(header.prefix,'\r\n|\n|\r','split');end

for k = 1:maxLines
    if header.matched
        if k>numel(headerLines),break;end
        ln=headerLines{k};
    else
        ln = fgetl(fid);
    end
    if ~ischar(ln), break; end

    lnRaw = strtrim(ln);
    if isempty(lnRaw)
        continue;
    end

    if expectXYLine
        vals = sscanf(lnRaw,'%f');
        if numel(vals) >= 4
            roiH.x1 = vals(1);
            roiH.x2 = vals(2);
            roiH.y1 = vals(3);
            roiH.y2 = vals(4);
        end
        expectXYLine = false;
        continue;
    end

    if lnRaw(1) ~= '#' && lnRaw(1) ~= '%' && lnRaw(1) ~= ';'
        break;
    end

    txt = regexprep(lnRaw,'^[#%;\s]+','');
    txtL = lower(txt);

    if isempty(roiH.baselineText) && ~isempty(strfind(txtL,'baselinewindow'))
        parts = regexp(txt,'[:]','split');
        if numel(parts) >= 2
            roiH.baselineText = strtrim(parts{2});
        else
            roiH.baselineText = strtrim(txt);
        end
    end

    if isempty(roiH.signalText) && ~isempty(strfind(txtL,'signalwindow'))
        parts = regexp(txt,'[:]','split');
        if numel(parts) >= 2
            roiH.signalText = strtrim(parts{2});
        else
            roiH.signalText = strtrim(txt);
        end
    end

    if isempty(roiH.roiNo) && ~isempty(strfind(txtL,'roi_index'))
        tok = regexp(txt,'ROI_INDEX\s*:\s*([0-9]+)','tokens','once','ignorecase');
        if ~isempty(tok)
            roiH.roiNo = tok{1};
        end
    end

    if isempty(roiH.slice) && ~isempty(strfind(txtL,'slice'))
        tok = regexp(txt,'SLICE\s*:\s*([0-9]+)','tokens','once','ignorecase');
        if ~isempty(tok)
            roiH.slice = tok{1};
        end
    end

    if ~isempty(regexp(txtL,'^x1\s+x2\s+y1\s+y2$', 'once'))
        expectXYLine = true;
        continue;
    end

    tok = regexp(txt,'x1\s*[:=]\s*([-+]?\d*\.?\d+)\s+.*x2\s*[:=]\s*([-+]?\d*\.?\d+)\s+.*y1\s*[:=]\s*([-+]?\d*\.?\d+)\s+.*y2\s*[:=]\s*([-+]?\d*\.?\d+)','tokens','once','ignorecase');
    if ~isempty(tok)
        roiH.x1 = str2double(tok{1});
        roiH.x2 = str2double(tok{2});
        roiH.y1 = str2double(tok{3});
        roiH.y2 = str2double(tok{4});
    end
end
end


function r = conditionRankForExport(x)
s = lower(strtrimSafe(x));
if contains(s,'conda') || strcmp(s,'a')
    r = 1;
elseif contains(s,'condb') || strcmp(s,'b')
    r = 2;
else
    r = 50;
end
end

function s = safeKeyStr(x)
if isnumeric(x)
    if isempty(x) || ~isfinite(x)
        s = '';
    else
        s = num2str(x);
    end
else
    s = strtrimSafe(x);
end
end

function s = logicalToText(v)
try
    if logical(v)
        s = 'TRUE';
    else
        s = 'FALSE';
    end
catch
    s = 'FALSE';
end
end

function s = yesNoText(v)
if logicalCellValue(v)
    s = 'Yes';
else
    s = 'No';
end
end

function styleGroupAnalysisWorkbook(outFile)
if ~ispc
    return;
end
if exist('actxserver','file') ~= 2
    return;
end

excel = [];
wb = [];

try
    excel = actxserver('Excel.Application');
    excel.Visible = false;
    excel.DisplayAlerts = false;

    wb = excel.Workbooks.Open(outFile, 0, false);
    nSheets = wb.Worksheets.Count;

    for s = 1:nSheets
        ws = wb.Worksheets.Item(s);
        nCols = ws.UsedRange.Columns.Count;
        nRows = ws.UsedRange.Rows.Count;
        lastCol = excelColLetter(nCols);
        sheetName = char(ws.Name);

        hdrRg = ws.Range(sprintf('A1:%s1', lastCol));
        hdrRg.Font.Bold = true;
        hdrRg.Font.Size = 12;
        hdrRg.Interior.Color = excelRGB(31,78,121);
        try, hdrRg.Font.Color = excelRGB(255,255,255); catch, end
        hdrRg.HorizontalAlignment = -4108;
        hdrRg.VerticalAlignment   = -4108;
        hdrRg.WrapText = true;

        if strcmpi(sheetName,'Metadata')
            for r = 2:nRows
                aVal = excelCellChar(ws.Range(sprintf('A%d',r)).Value);
                grp  = excelCellChar(ws.Range(sprintf('E%d',r)).Value);
                excl = excelCellChar(ws.Range(sprintf('H%d',r)).Value);
                usev = excelCellChar(ws.Range(sprintf('A%d',r)).Value);

                rowRg = ws.Range(sprintf('A%d:%s%d', r, lastCol, r));

                if strncmpi(strtrim(aVal), 'GROUP:', 6)
                    grpName = strtrim(strrep(aVal,'GROUP:',''));
                    rowRg.Font.Bold = true;
                    rowRg.Font.Size = 14;
                    try
                        rowRg.Font.Underline = 2;
                    catch
                    end
                    rowRg.HorizontalAlignment = -4108;
                    rowRg.VerticalAlignment   = -4108;

                    if isGroupAName(grpName)
                        rowRg.Interior.Color = excelRGB(221,235,247);
                    elseif isGroupBName(grpName)
                        rowRg.Interior.Color = excelRGB(252,228,214);
                    else
                        rowRg.Interior.Color = excelRGB(230,230,230);
                    end
                    continue;
                end

                if strcmpi(excl,'Yes') || strcmpi(usev,'FALSE')
                    rowRg.Interior.Color = excelRGB(255,210,210);
                elseif isGroupAName(grp)
                    rowRg.Interior.Color = excelRGB(221,235,247);
                elseif isGroupBName(grp)
                    rowRg.Interior.Color = excelRGB(252,228,214);
                end

                try
                    ws.Range(sprintf('E%d',r)).Font.Bold = true;
                    ws.Range(sprintf('E%d',r)).Font.Size = 11;
                catch
                end
            end
        end

        if strncmpi(sheetName,'Condition_',10)
            ws.Range('A1:B5').Font.Bold = true;
            ws.Range('A1:B5').Font.Size = 13;
            ws.Range('A1:B5').Interior.Color = excelRGB(217,217,217);
            ws.Range('A1:B5').HorizontalAlignment = -4108;
            ws.Range('A1:B5').VerticalAlignment   = -4108;
            try
                ws.Range('A1:B5').Font.Underline = 2;
            catch
            end

            if nRows >= 6
                ws.Range(sprintf('A6:%s7', lastCol)).Interior.Color = excelRGB(255,255,255);
            end

            if nRows >= 8
                ws.Range(sprintf('A8:%s8', lastCol)).Font.Bold = true;
                ws.Range(sprintf('A8:%s8', lastCol)).Font.Size = 11;
                ws.Range(sprintf('A8:%s8', lastCol)).Interior.Color = excelRGB(242,242,242);
            end

            if nRows >= 9
                ws.Range(sprintf('A9:%s9', lastCol)).Font.Bold = true;
                ws.Range(sprintf('A9:%s9', lastCol)).Font.Size = 12;
                ws.Range(sprintf('A9:%s9', lastCol)).Interior.Color = excelRGB(217,217,217);
                ws.Range(sprintf('A9:%s9', lastCol)).HorizontalAlignment = -4108;
                ws.Range(sprintf('A9:%s9', lastCol)).VerticalAlignment   = -4108;
            end

            animalIdx = 0;
            c = 3;
            while c <= nCols
                animalIdx = animalIdx + 1;
                dataCol = excelColLetter(c);

                blockRg = ws.Range(sprintf('%s1:%s%d', dataCol, dataCol, nRows));
                                grpValBlock  = excelCellChar(ws.Range(sprintf('%s4', dataCol)).Value);
                condValBlock = excelCellChar(ws.Range(sprintf('%s5', dataCol)).Value);

                blockColor = excelPastelColor(animalIdx);
                headerColor = blockColor;

                if isGroupAName(grpValBlock) || contains(upper(strtrimSafe(condValBlock)),'CONDA') || strcmpi(strtrimSafe(condValBlock),'A')
                    blockColor  = excelRGB(221,235,247);  % soft blue for Group/Condition A
                    headerColor = excelRGB(155,194,230);  % stronger blue header
                elseif isGroupBName(grpValBlock) || contains(upper(strtrimSafe(condValBlock)),'CONDB') || strcmpi(strtrimSafe(condValBlock),'B')
                    blockColor  = excelRGB(252,228,214);  % soft orange for Group/Condition B
                    headerColor = excelRGB(244,176,132);  % stronger orange header
                end

                blockRg.Interior.Color = blockColor;
                blockRg.HorizontalAlignment = -4108;
                blockRg.VerticalAlignment   = -4108;

                topRg = ws.Range(sprintf('%s1:%s5', dataCol, dataCol));
                topRg.Font.Bold = true;
                topRg.Font.Size = 12;
                topRg.WrapText = true;
                try
                    topRg.Interior.Color = headerColor;
                    topRg.Font.Color = excelRGB(0,0,0);
                    topRg.HorizontalAlignment = -4108;
                    topRg.VerticalAlignment   = -4108;
                catch
                end
                try
                    ws.Range(sprintf('%s4:%s5', dataCol, dataCol)).Font.Bold = true;
                    ws.Range(sprintf('%s4:%s5', dataCol, dataCol)).Interior.Color = headerColor;
                catch
                end

                if nRows >= 9
                    hdr2Rg = ws.Range(sprintf('%s9:%s9', dataCol, dataCol));
                    hdr2Rg.Font.Bold = true;
                    hdr2Rg.Font.Size = 12;
                    hdr2Rg.WrapText = true;
                end

                if nRows >= 10
                    dataRg = ws.Range(sprintf('%s10:%s%d', dataCol, dataCol, nRows));
                    dataRg.Font.Size = 10;
                    dataRg.HorizontalAlignment = -4108;
                    dataRg.VerticalAlignment   = -4108;
                end

                applyExcelBoxBorder(blockRg);

                if c+1 <= nCols
                    spCol = excelColLetter(c+1);
                    spRg = ws.Range(sprintf('%s1:%s%d', spCol, spCol, nRows));
                    spRg.Interior.Color = excelRGB(255,255,255);
                end

                c = c + 2;
            end

            if nRows >= 10
                ws.Range(sprintf('A10:B%d', nRows)).Font.Size = 10;
                ws.Range(sprintf('A10:B%d', nRows)).HorizontalAlignment = -4108;
                ws.Range(sprintf('A10:B%d', nRows)).VerticalAlignment   = -4108;
            end
        end

        if strcmpi(sheetName,'Outlier_Audit')
            for r = 2:nRows
                aVal = excelCellChar(ws.Range(sprintf('A%d',r)).Value);
                stateVal = excelCellChar(ws.Range(sprintf('H%d', r)).Value);
                grpVal   = excelCellChar(ws.Range(sprintf('E%d', r)).Value);
                rowRg = ws.Range(sprintf('A%d:%s%d', r, lastCol, r));

                if strncmpi(strtrim(aVal), 'GROUP:', 6)
                    grpName = strtrim(strrep(aVal,'GROUP:',''));
                    rowRg.Font.Bold = true;
                    rowRg.Font.Size = 13;
                    try
                        rowRg.Font.Underline = 2;
                    catch
                    end
                    rowRg.HorizontalAlignment = -4108;
                    rowRg.VerticalAlignment   = -4108;

                    if isGroupAName(grpName)
                        rowRg.Interior.Color = excelRGB(221,235,247);
                    elseif isGroupBName(grpName)
                        rowRg.Interior.Color = excelRGB(252,228,214);
                    else
                        rowRg.Interior.Color = excelRGB(230,230,230);
                    end
                    continue;
                end

                if strcmpi(strtrim(stateVal), 'Excluded')
                    rowRg.Interior.Color = excelRGB(255,210,210);
                elseif strcmpi(strtrim(stateVal), 'OK')
                    rowRg.Interior.Color = excelRGB(210,255,210);
                else
                    if isGroupAName(grpVal)
                        try
                            ws.Range(sprintf('E%d',r)).Interior.Color = excelRGB(221,235,247);
                        catch
                        end
                    elseif isGroupBName(grpVal)
                        try
                            ws.Range(sprintf('E%d',r)).Interior.Color = excelRGB(252,228,214);
                        catch
                        end
                    end
                end
            end
        end

        ws.Columns.AutoFit;
    end

    wb.Save;
    wb.Close(false);
    excel.Quit;

catch ME

    try, GA_printErrorLocal(ME,'caught error in GroupAnalysis_Common.m'); catch, end
    try
        if ~isempty(wb), wb.Close(false); end
    catch
    end
    try
        if ~isempty(excel), excel.Quit; end
    catch
    end
    try
        if ~isempty(excel), delete(excel); end
    catch
    end
    rethrow(ME);
end

try
    if ~isempty(excel), delete(excel); end
catch
end
end

function c = excelRGB(r,g,b)
c = double(r) + 256*double(g) + 65536*double(b);
end

function s = excelColLetter(n)
s = '';
while n > 0
    r = rem(n-1,26);
    s = [char(65+r) s]; %#ok<AGROW>
    n = floor((n-1)/26);
end
end



function p = tcdf_local(x, v)
x = double(x);
v = double(v);
p = nan(size(x));
p(isinf(x) & isfinite(v) & v>0 & x<0)=0;
p(isinf(x) & isfinite(v) & v>0 & x>0)=1;
ok = isfinite(x) & isfinite(v) & (v > 0);
if ~any(ok), return; end
xo = x(ok);
p_ok = zeros(size(xo));
for i = 1:numel(xo)
    xi = xo(i);
    vi = v;
    z = vi / (vi + xi*xi);
    ib = betainc(z, vi/2, 0.5);
    if xi >= 0
        p_ok(i) = 1 - 0.5*ib;
    else
        p_ok(i) = 0.5*ib;
    end
end
p(ok) = p_ok;
end

function p = fcdf_local(x, v1, v2)
x = double(x);
v1 = double(v1);
v2 = double(v2);
p = nan(size(x));
ok = isfinite(x) & (x>=0) & isfinite(v1) & isfinite(v2) & (v1>0) & (v2>0);
if ~any(ok), return; end
xo = x(ok);
z = (v1 .* xo) ./ (v1 .* xo + v2);
p(ok) = betainc(z, v1/2, v2/2);
end

function mu = nanmean_local(X, dim)
try
    mu = mean(X, dim, 'omitnan');
catch
    n = sum(isfinite(X),dim);
    X2 = X;
    X2(~isfinite(X2)) = 0;
    mu = sum(X2,dim) ./ max(1,n);
end
end

function sd = nanstd_local(X, flag, dim)
if nargin < 2, flag = 0; end
try
    sd = std(X, flag, dim, 'omitnan');
catch
    mu = nanmean_local(X,dim);
    muRep = repmat(mu, repSize(size(X),dim));
    D = X - muRep;
    D(~isfinite(D)) = 0;
    n = sum(isfinite(X),dim);
    v = sum(D.^2,dim) ./ max(1, (n - (flag==0)));
    sd = sqrt(max(0,v));
end
end

function rs = repSize(sz, dim)
rs = ones(1,numel(sz));
rs(dim) = sz(dim);
end
function [ok,tMin,psc] = tryReadSCMroiExportTxt(fname)
% Robust SCM ROI TXT time-course reader.
%
% New SCM exports contain:
%   # PSC_REBASED: 1
%
% Old SCM exports do not. For those files the BaselineWindow header is
% read and the trace is baseline-corrected in memory.
%
% Numeric ROI coordinates / RGB metadata before "# columns:" are ignored.

ok = false;
tMin = [];
psc = [];

if nargin < 1 || isempty(fname)
    return;
end

fname = strtrim(char(fname));
if exist(fname,'file') ~= 2
    return;
end

fid = fopen(fname,'r');
if fid < 0, return; end
cleanupObj = onCleanup(@()fclose(fid)); %#ok<NASGU>

header=fusiSCMEnsembleHeader(fid);
inData = header.tableFound;
isThreeColumn = false;
isRebased = header.isRebased;
baselineSec = header.baselineSec;

while true
    ln = fgetl(fid);
    if ~ischar(ln), break; end

    ln = strtrim(ln);
    if isempty(ln), continue; end

    if ln(1)=='#' || ln(1)=='%' || ln(1)==';'
        ll = lower(ln);

        % Read the baseline stored by SCM_gui.
        if ~isempty(strfind(ll,'baselinewindow:'))
            tok = regexp(ln,'(?i)BaselineWindow:\s*([^\r\n]+)','tokens','once');
            if ~isempty(tok)
                rr = strrep(tok{1},'-',' ');
                rr = strrep(rr,',',' ');
                nums = sscanf(rr,'%f');
                if numel(nums) >= 2
                    baselineSec = double(nums(1:2)).';
                end
            end
        end

        % New SCM files explicitly say they are already rebased.
        if ~isempty(strfind(ll,'psc_rebased:'))
            tok = regexp(ll,'psc_rebased:\s*([a-z0-9]+)','tokens','once');
            if ~isempty(tok)
                vv = lower(strtrim(tok{1}));
                isRebased = any(strcmp(vv,{'1','true','yes','y'}));
            end
        end

        % Data starts ONLY here. This avoids reading x/y/RGB metadata.
        if ~isempty(strfind(ll,'columns:')) && ~isempty(strfind(ll,'psc'))
            inData = true;
        end

        continue;
    end

    if ~inData
        continue;
    end

    vals = sscanf(ln,'%f');

    if numel(vals) >= 3
        % SCM format: time_sec, time_min, PSC (seconds retain more precision).
        isThreeColumn = true;
        tMin(end+1,1) = vals(1)/60; %#ok<AGROW>
        psc(end+1,1)  = vals(3); %#ok<AGROW>
    elseif numel(vals) == 2
        % Legacy two-column fallback.
        tMin(end+1,1) = vals(1); %#ok<AGROW>
        psc(end+1,1)  = vals(2); %#ok<AGROW>
    end
end

keep = isfinite(tMin);
tMin = double(tMin(keep));
psc  = double(psc(keep));

if isempty(tMin)
    return;
end

% Two-column files may occasionally store seconds.
if ~isThreeColumn && max(tMin) > 300
    tMin = tMin ./ 60;
end

[tMin,ord] = sort(tMin);
psc = psc(ord);
[tMin,ia] = unique(tMin,'stable');
psc = psc(ia);

% ----------------------------------------------------------
% AUTOMATIC LEGACY FIX
%
% Old SCM ROI TXT values used the original PSC reference even when the
% header contained another BaselineWindow. Correct those old traces here.
% New files have PSC_REBASED:1 and therefore skip this block.
% ----------------------------------------------------------
if ~isRebased && all(isfinite(baselineSec)) && numel(psc) >= 3

    b0 = min(baselineSec);
    b1 = max(baselineSec);
    tSec = 60 .* tMin;

    bi = (tSec >= b0) & (tSec <= b1);

    if any(bi)
        bv = psc(bi);
        bv = bv(isfinite(bv));

        if ~isempty(bv)
            psc = psc - mean(bv);
        end
    end
end

ok = numel(tMin) >= 3 && numel(psc) == numel(tMin);
end

function D = loadPipelineStruct(fp)
L = load(fp);
if isfield(L,'newData') && isstruct(L.newData), D = pullFields(L.newData); return; end
if isfield(L,'data')    && isstruct(L.data),    D = pullFields(L.data);    return; end
fn = fieldnames(L);
for i=1:numel(fn)
    if isstruct(L.(fn{i}))
        D = pullFields(L.(fn{i}));
        if ~isempty(D.I) || ~isempty(D.TR), return; end
    end
end
error('Could not find pipeline struct with I/TR in: %s', fp);
end

function D = pullFields(S)
D = struct();
if isfield(S,'I'),  D.I  = S.I;  else, D.I  = []; end
if isfield(S,'TR'), D.TR = S.TR; else, D.TR = []; end
end

function roi = readROITxt(f)
A = dlmread(f);
A = double(A);
A = A(~any(isnan(A),2),:);
if isempty(A), error('ROI txt empty: %s', f); end
if any(A(:)==0) && all(A(:) >= 0), A = A + 1; end
roi = A;
end

function tc = roiMeanTimecourse(I, roi)
d = ndims(I);
if d~=3 && d~=4, error('I must be [Y X T] or [Y X Z T].'); end
sz = size(I);
Y = sz(1);
X = sz(2);
if d==4
    Z = sz(3);
    T = sz(4);
else
    Z = 1;
    T = sz(3);
end

roi = double(roi);
if size(roi,2)==1
    lin = round(roi(:,1));
    if d==3
        lin = lin(lin>=1 & lin<=Y*X);
    else
        lin = lin(lin>=1 & lin<=Y*X*Z);
    end
elseif size(roi,2)==2
    r = round(roi(:,1));
    c = round(roi(:,2));
    z = ones(size(r));
    keep = (r>=1 & r<=Y & c>=1 & c<=X);
    r = r(keep); c = c(keep); z = z(keep);
    lin = sub2ind([Y X Z], r, c, z);
else
    r = round(roi(:,1));
    c = round(roi(:,2));
    z = round(roi(:,3));
    keep = (r>=1 & r<=Y & c>=1 & c<=X & z>=1 & z<=Z);
    r = r(keep); c = c(keep); z = z(keep);
    lin = sub2ind([Y X Z], r, c, z);
end

lin = unique(lin(:));
if isempty(lin), error('ROI has no valid points after bounds check.'); end

if d==3
    flat = reshape(I, Y*X, T);
else
    flat = reshape(I, Y*X*Z, T);
end

vals = double(flat(lin,:));
tc = mean(vals,1);
tc(~isfinite(tc)) = NaN;
end

function [tcRaw, tMin] = extractROITC_fromDataAndROI(dataFile, roiFile)
D = loadPipelineStruct(dataFile);
if ~isfield(D,'I') || isempty(D.I), error('DATA file missing I: %s', dataFile); end
if ~isfield(D,'TR') || isempty(D.TR), error('DATA file missing TR: %s', dataFile); end
I = D.I;
TR = double(D.TR);
roi = readROITxt(roiFile);
tcRaw = roiMeanTimecourse(I, roi);
T = numel(tcRaw);
tMin = (0:(T-1))*(TR/60);
end
function [tcRaw, tMin] = extractROITC_legacyMat(fp)
% Robust legacy ROI MAT reader.
% MATLAB 2017b-safe and intentionally simple.

L = load(fp);

if isfield(L,'roiTC')
    tc = L.roiTC;
elseif isfield(L,'TC')
    tc = L.TC;
elseif isfield(L,'tc')
    tc = L.tc;
elseif isfield(L,'timecourse')
    tc = L.timecourse;
else
    error('ROI mat must contain roiTC, TC, tc, or timecourse: %s', fp);
end

tc = double(tc);

% Make time dimension horizontal.
if size(tc,1) > size(tc,2)
    tc = tc.';
end

% If multiple ROI traces are present, average manually while ignoring NaNs.
if size(tc,1) > 1
    good = isfinite(tc);
    tc0 = tc;
    tc0(~good) = 0;
    nGood = sum(good,1);
    nGood(nGood <= 0) = NaN;
    tc = sum(tc0,1) ./ nGood;
end

tcRaw = double(tc(:)');

if isfield(L,'tSec') && ~isempty(L.tSec)
    tMin = double(L.tSec(:)') / 60;
elseif isfield(L,'tsec') && ~isempty(L.tsec)
    tMin = double(L.tsec(:)') / 60;
elseif isfield(L,'timeSec') && ~isempty(L.timeSec)
    tMin = double(L.timeSec(:)') / 60;
elseif isfield(L,'tMin') && ~isempty(L.tMin)
    tMin = double(L.tMin(:)');
elseif isfield(L,'TR') && ~isempty(L.TR)
    TR = double(L.TR);
    if numel(TR) > 1
        TR = TR(end);
    end
    if ~isfinite(TR) || TR <= 0
        error('ROI mat has invalid TR: %s', fp);
    end
    tMin = (0:(numel(tcRaw)-1)) * (TR/60);
else
    error('ROI mat must contain tSec, tsec, timeSec, tMin, or TR: %s', fp);
end

% Keep vectors same length.
n = min(numel(tcRaw), numel(tMin));
tcRaw = tcRaw(1:n);
tMin = tMin(1:n);
end

function m = trimmedMean(x, trimPct)
x = x(:);
x = x(isfinite(x));
if isempty(x), m = NaN; return; end
x = sort(x,'ascend');
n = numel(x);
tp = max(0, min(49, round(trimPct)));
k = floor((tp/100)*n/2);
i0 = 1+k;
i1 = n-k;
if i1 < i0
    m = mean(x);
else
    m = mean(x(i0:i1));
end
end

function [pv,coverage] = robustPeak(y, tMin, s0, s1, winMin, trimPct)
y = double(y(:)');
tMin = double(tMin(:)');
pv = NaN; coverage = 0;
if numel(y)~=numel(tMin) || numel(tMin)<2 || any(~isfinite(tMin)) || ...
        any(diff(tMin)<=0) || ~all(isfinite([s0 s1 winMin trimPct])) || ...
        s1<=s0 || winMin<=0, return; end
dt = median(diff(tMin));
tol = max(1e-9,dt*1e-6);
if winMin>s1-s0+tol, return; end
% Include the requested interval edges as candidates. A full-duration window
% need not start exactly on a frame (notably for low-rate motor acquisitions).
lo = max(s0,tMin(1)); hi = min(s1,tMin(end))-winMin;
if hi<lo-tol, return; end
hi = max(lo,hi);
starts = unique([lo tMin(tMin>=lo-tol & tMin<=hi+tol) hi]);
best = -Inf;
i = 1; j = 0;
for startTime=starts
    endTime = startTime+winMin;
    while i<=numel(tMin) && tMin(i)<startTime-tol, i=i+1; end
    j = max(j,i-1);
    while j<numel(tMin) && tMin(j+1)<=endTime+tol, j=j+1; end
    seg = y(i:j); seg = seg(isfinite(seg));
    expected = roiExpectedGridSamples(tMin(1),dt,startTime,endTime,tol);
    if expected>0, coverage=max(coverage,min(1,numel(seg)/expected)); end
    if numel(seg)<max(2,ceil(0.8*expected)), continue; end
    val = trimmedMean(seg, trimPct);
    if val > best, best = val; end
end
if isfinite(best), pv = best; end
end

function [value,coverage] = plateauMean(y,tMin,s0,s1)
% Fixed requested window; count expected samples on the actual grid, including
% positions outside the recording. Missing tails must still fail coverage.
y=double(y(:)'); tMin=double(tMin(:)'); value=NaN; coverage=0;
if numel(y)~=numel(tMin) || numel(tMin)<2 || any(~isfinite(tMin)) || ...
        any(diff(tMin)<=0) || ~all(isfinite([s0 s1])) || s1<=s0, return; end
dt=median(diff(tMin)); tol=max(1e-9,dt*1e-6);
expected=roiExpectedGridSamples(tMin(1),dt,s0,s1,tol);
v=y(tMin>=s0-tol & tMin<=s1+tol); v=v(isfinite(v));
if expected>0, coverage=min(1,numel(v)/expected); end
if numel(v)>=max(2,ceil(0.8*expected)), value=mean(v); end
end

function n = roiExpectedGridSamples(origin,dt,s0,s1,tol)
% floor(duration/dt)+1 overcounts off-grid intervals by one sample.
first = ceil((s0-origin-tol)/dt);
last = floor((s1-origin+tol)/dt);
n = max(0,last-first+1);
end

function h = drawSEM(ax,t,y,e,col,alpha)
% One quadrilateral per valid adjacent sample pair. NaNs cannot invalidate
% the whole band or bridge missing intervals; dense unsmoothed traces do not
% require triangulating a single long, jagged polygon.
t=double(t(:)); y=double(y(:)); e=double(e(:)); h=[];
if numel(t)~=numel(y) || numel(e)~=numel(y) || numel(t)<2, return; end
valid=isfinite(t)&isfinite(y)&isfinite(e)&e>=0;
j=find(valid(1:end-1)&valid(2:end)&diff(t)>0);
if isempty(j), return; end
n=numel(t);
vertices=[t y+e; t y-e];
faces=[j j+1 j+1+n j+n];
h=patch(ax,'Vertices',vertices,'Faces',faces,'FaceColor',col, ...
    'FaceAlpha',alpha,'EdgeColor','none','HandleVisibility','off','Tag','GroupROI_SEM');
end

function clr = excelPastelColor(idx)
pal = [ ...
    221 235 247;
    252 228 214;
    226 239 218;
    242 220 219;
    217 225 242;
    255 242 204;
    234 209 220;
    208 224 227];
i = 1 + mod(idx-1, size(pal,1));
clr = excelRGB(pal(i,1), pal(i,2), pal(i,3));
end

function applyExcelBoxBorder(rg)
try
    rg.Borders.LineStyle = 1;
    rg.Borders.Weight = 2;
catch
end
end

function s = excelCellChar(v)
if ischar(v)
    s = strtrim(v);
elseif isstring(v)
    s = strtrim(char(v));
elseif isnumeric(v)
    if isempty(v) || ~isfinite(v)
        s = '';
    else
        s = strtrim(num2str(v));
    end
else
    s = '';
end
end

function tf = isGroupAName(g)
g = upper(strtrimSafe(g));
tf = contains(g,'PACAP') || contains(g,'GROUPA') || strcmp(g,'A');
end

function tf = isGroupBName(g)
g = upper(strtrimSafe(g));
tf = contains(g,'VEH') || contains(g,'VEHICLE') || contains(g,'CONTROL') || contains(g,'GROUPB') || strcmp(g,'B');
end

function [TR_sec, NVols, durationMin] = extractDataSummaryQuick(dataFile)
TR_sec = NaN;
NVols = NaN;
durationMin = NaN;

if nargin < 1 || isempty(dataFile) || exist(dataFile,'file') ~= 2
    return;
end

try
    D = loadPipelineStruct(dataFile);

    if isfield(D,'TR') && ~isempty(D.TR)
        TR_sec = double(D.TR);
    end

    if isfield(D,'I') && ~isempty(D.I)
        NVols = size(D.I, ndims(D.I));
    end

    if isfinite(TR_sec) && isfinite(NVols)
        durationMin = ((NVols - 1) * TR_sec) / 60;
    end
catch
end
end

function stats = computeStats(metricVals, grpCol, S, subjTable)
stats = struct('type',S.testType,'alpha',S.alpha,'p',NaN,'t',NaN,'F',NaN,'df',NaN,'desc','');
metricVals=double(metricVals(:));grpCol=grpCol(:);
assert(numel(metricVals)==numel(grpCol),'GroupAnalysis:StatsRows','Metric values and group labels must have matching rows.');
assert(isscalar(S.alpha)&&isfinite(S.alpha)&&S.alpha>0&&S.alpha<1, ...
    'GroupAnalysis:Alpha','Alpha must be between 0 and 1.');
stats.effect=NaN;stats.effectLabel='';stats.ci=[NaN NaN];stats.confidenceLevel=1-S.alpha;
stats.warnings={};
stats.tail='none';stats.tailLabel='No test';stats.alternative='';
stats.multiplicity='Unadjusted p-value for this endpoint; no correction across multiple analyses.';
testType = strtrimSafe(S.testType);

if strcmpi(testType,'None')
    stats.desc = 'No test.';
    return;
end

catalog=gaStatsCatalog();extra={'welchanova','ranksum','signedrank','signedrank1','kruskal','rm1','friedman'};
method=find(strcmp({catalog.quickLabel},testType)&ismember({catalog.id},extra),1);
if ~isempty(method)
    assert(nargin>=4&&~isempty(subjTable),'GroupAnalysis:StatsRows','This test requires subject rows with Animal IDs.');
    input=gaStatsInput(metricVals,subjTable);
    % Quick tests compare the displayed Group column. Condition is row
    % metadata here; only the explicit factor-model window assigns factor B.
    input.Condition=input.FactorB;
    input.FactorB(:)="(unused)";
    options=struct('Method',catalog(method).id,'Alpha',S.alpha,'Tail',gaPrevField(S,'testTail','both'));
    ordering=S;if ~isfield(ordering,'colorMode'),ordering.colorMode='Auto';end
    options.LevelOrderA=sortGroupNamesStableGA(uniqueStable(grpCol),ordering);
    if strcmp(catalog(method).design,'paired'),options.MatchBy='PairID';end
    stats=gaStatsEngine(input,options);stats.type=testType;
    stats.factorDefinition='Quick test: Group is the tested factor; Condition is metadata, not adjusted for.';
    conditions=unique(lower(input.Condition(~ismissing(input.Condition)&strlength(input.Condition)>0)));
    if numel(conditions)>1
        stats.warnings{end+1}=['Quick test compares Group only. Multiple Condition labels are present; ' ...
            'use Factor / dose model to test or adjust for condition/dose effects.'];
    end
    return;
end

gNames = uniqueStable(grpCol);
gNames = sortGroupNamesStableGA(gNames, S);
stats.groupNames=gNames;stats.n=zeros(1,numel(gNames));stats.nMissing=stats.n;
for g=1:numel(gNames)
    rows=strcmpi(grpCol,gNames{g});
    stats.n(g)=sum(rows & isfinite(metricVals));stats.nMissing(g)=sum(rows & ~isfinite(metricVals));
end
isPaired=strcmpi(testType,'Paired t-test (matched PairID / animal)');
if (contains(testType,'Two-sample') || isPaired) && numel(gNames)~=2
    error('GroupAnalysis:TestGroups','This t-test requires exactly two groups. Select two groups or use ANOVA.');
end
if strcmpi(testType,'One-sample t-test (vs 0)') && numel(gNames)~=1
    error('GroupAnalysis:TestGroups','A one-sample test needs one group. Select one group instead of pooling different treatments.');
end
if nargin>=4 && ~isempty(subjTable)
    assert(size(subjTable,1)==numel(metricVals),'GroupAnalysis:StatsRows','Subject rows and metric values must match.');
    if ~isPaired
        animal=cell(size(metricVals));for i=1:numel(animal),animal{i}=lower(strtrimSafe(subjTable{i,2}));end
        animal=animal(isfinite(metricVals)&~cellfun(@isempty,animal));
        if numel(unique(animal))<numel(animal)
            stats.warnings{end+1}=['Repeated Animal IDs: this quick test treats rows as independent. ' ...
                'Use Factor / dose model to average within animal/cell or select a paired/repeated design.'];
        end
    end
end
effectSE=NaN;

if strcmpi(testType,'One-sample t-test (vs 0)')
    [t,p,df] = oneSampleT_vec(metricVals);
    stats.t = t;
    stats.p = p;
    stats.df = df;
    stats.desc = 'One-sample vs 0';
    x=metricVals(isfinite(metricVals));stats.effect=mean(x);
    effectSE=std(x,0)/sqrt(numel(x));stats.effectLabel=[gNames{1} ' mean minus 0'];

elseif strcmpi(testType,'Two-sample t-test (Student, equal var)')
    if numel(gNames) ~= 2
        error('GroupAnalysis:TestGroups','This two-sample t-test requires exactly two groups. Select two groups or use ANOVA.');
    end
    a = metricVals(strcmpi(grpCol,gNames{1}));
    b = metricVals(strcmpi(grpCol,gNames{2}));
    [t,p,df] = studentT_equalVar_vec(a,b);
    stats.t = t;
    stats.p = p;
    stats.df = df;
    stats.desc = [gNames{1} ' vs ' gNames{2}];
    a=a(isfinite(a));b=b(isfinite(b));stats.effect=mean(a)-mean(b);
    if numel(a)>=2&&numel(b)>=2
        pooled=((numel(a)-1)*var(a,0)+(numel(b)-1)*var(b,0))/df;
        effectSE=sqrt(pooled*(1/numel(a)+1/numel(b)));
    end
    stats.effectLabel=[gNames{1} ' minus ' gNames{2}];

elseif strcmpi(testType,'Two-sample t-test (Welch)')
    if numel(gNames) ~= 2
        error('GroupAnalysis:TestGroups','This two-sample t-test requires exactly two groups. Select two groups or use ANOVA.');
    end
    a = metricVals(strcmpi(grpCol,gNames{1}));
    b = metricVals(strcmpi(grpCol,gNames{2}));
    [t,p,df] = welchT_vec(a,b);
    stats.t = t;
    stats.p = p;
    stats.df = df;
    stats.desc = [gNames{1} ' vs ' gNames{2}];
    a=a(isfinite(a));b=b(isfinite(b));stats.effect=mean(a)-mean(b);
    if numel(a)>=2&&numel(b)>=2,effectSE=sqrt(var(a,0)/numel(a)+var(b,0)/numel(b));end
    stats.effectLabel=[gNames{1} ' minus ' gNames{2}];

elseif strcmpi(testType,'Paired t-test (matched PairID / animal)')
    if numel(gNames)~=2 || nargin<4
        error('GroupAnalysis:Pairing','A paired t-test needs two groups and matched subject rows.');
    end
    [differences,pairInfo]=pairedMetricDifferences(metricVals,grpCol,subjTable,gNames);
    [stats.t,stats.p,stats.df]=oneSampleT_vec(differences);
    stats.pairing=pairInfo;
    stats.desc=[gNames{1} ' vs ' gNames{2} ' (paired)'];
    stats.effect=mean(differences);effectSE=std(differences,0)/sqrt(numel(differences));
    stats.effectLabel=[gNames{1} ' minus ' gNames{2} ' (within pairs)'];
    if ~isempty(pairInfo.unmatchedKeys)
        stats.warnings{end+1}=['Unmatched/nonfinite pairs omitted: ' strjoin(pairInfo.unmatchedKeys,', ') '.'];
    end
elseif strcmpi(testType,'One-way ANOVA (groups)')
    [F,p,df] = oneWayANOVA_metric(metricVals, grpCol);
    stats.F = F;
    stats.p = p;
    stats.df = df;
    stats.desc = 'ANOVA';
else
    error('GroupAnalysis:TestType','Unknown statistical test: %s',testType);
end
stats.tail='upper (F)';stats.tailLabel='ANOVA';stats.alternative='At least one group mean differs';
if ~contains(testType,'ANOVA')
    tail='both';if isfield(S,'testTail'),tail=lower(strtrimSafe(S.testTail));end
    assert(any(strcmp(tail,{'both','right','left'})),'GroupAnalysis:TestTail','Choose both, right or left for the t-test tail.');
    choices=testTailChoices(gNames,S);index=find(strcmp(tail,{'both','right','left'}));
    stats.tail=tail;if strcmp(tail,'both'),stats.tail='two-sided';end
    stats.tailLabel=choices{index};parts=strsplit(stats.tailLabel,': ');stats.alternative=strjoin(parts(2:end),': ');
    if strcmp(tail,'right'),stats.p=tcdf_local(-stats.t,stats.df);
    elseif strcmp(tail,'left'),stats.p=tcdf_local(stats.t,stats.df);end
    if isscalar(stats.df)&&isfinite(stats.df)&&stats.df>0&&isfinite(effectSE)&&isfinite(stats.p)
        probability=S.alpha/2;if ~strcmp(tail,'both'),probability=S.alpha;end
        beta=betaincinv(2*min(probability,1-probability),stats.df/2,.5);
        critical=sign(.5-probability)*sqrt(stats.df*(1-beta)/beta);
        if strcmp(tail,'right'),stats.ci=[stats.effect-critical*effectSE Inf];
        elseif strcmp(tail,'left'),stats.ci=[-Inf stats.effect+critical*effectSE];
        else,stats.ci=stats.effect+[-1 1]*critical*effectSE;end
    end
    if ~isfinite(stats.p)
        stats.warnings{end+1}='P-value unavailable: at least two finite observations per tested group/pair set and a defined variance are required.';
    elseif effectSE==0
        stats.warnings{end+1}='Zero sample variance: this is a degenerate t-test; review rounded values and measurement precision.';
    end
end
end

function choices=testTailChoices(grpCol,S)
names=sortGroupNamesStableGA(uniqueStable(grpCol(:)),S);
a='first group';b='second group';
if ~isempty(names),a=names{1};end
if numel(names)>=2,b=names{2};end
if strcmpi(S.testType,'One-sample t-test (vs 0)'),a=[a ' mean'];b='0';end
if strcmpi(S.testType,'Wilcoxon signed-rank (vs 0)'),a=[a ' response'];b='0';end
choices={['Two-tailed: ' a ' ~= ' b],['One-tailed: ' a ' > ' b],['One-tailed: ' a ' < ' b]};
end

function [t,p,df] = oneSampleT_vec(x)
x = x(:);
x = x(isfinite(x));
n = numel(x);
if n < 2, t = NaN; p = NaN; df = max(0,n-1); return; end
mu = mean(x);
sd = std(x,0);
se = sd/sqrt(n);
t = mu / se; % Do not impose an arbitrary scale on small-valued data.
df = n-1;
p = 2 * tcdf_local(-abs(t), df);
end

function [t,p,df] = studentT_equalVar_vec(a,b)
a = a(:); b = b(:);
a = a(isfinite(a)); b = b(isfinite(b));
n1 = numel(a); n2 = numel(b);
if n1<2 || n2<2, t = NaN; p = NaN; df = NaN; return; end
m1 = mean(a); m2 = mean(b);
v1 = var(a,0); v2 = var(b,0);
df = n1 + n2 - 2;
sp2 = ((n1-1)*v1 + (n2-1)*v2) / max(1,df);
den = sqrt(sp2 * (1/n1 + 1/n2));
t = (m1 - m2) / den;
p = 2 * tcdf_local(-abs(t), df);
end

function [t,p,df] = welchT_vec(a,b)
a = a(:); b = b(:);
a = a(isfinite(a)); b = b(isfinite(b));
n1 = numel(a); n2 = numel(b);
if n1<2 || n2<2, t = NaN; p = NaN; df = NaN; return; end
m1 = mean(a); m2 = mean(b);
v1 = var(a,0); v2 = var(b,0);
den = sqrt(v1/n1 + v2/n2);
t = (m1-m2) / den;
weights=[v1/n1 v2/n2]/(v1/n1+v2/n2);
df = 1/(weights(1)^2/(n1-1)+weights(2)^2/(n2-1));
p = 2 * tcdf_local(-abs(t), df);
end

function [F,p,df] = oneWayANOVA_metric(x, groupLabels)
x = x(:);
keep = isfinite(x);
x = x(keep);
g = groupLabels(keep);
g = cellfun(@(s) strtrimSafe(s), g, 'UniformOutput',false);
u = uniqueStable(g);
k = numel(u);
n = numel(x);
if k < 2 || n < 3, F = NaN; p = NaN; df = [k-1 n-k]; return; end
grand = mean(x);
SSb = 0;
SSw = 0;
for i=1:k
    xi = x(strcmpi(g,u{i}));
    if isempty(xi), continue; end
    mi = mean(xi);
    SSb = SSb + numel(xi)*(mi-grand)^2;
    SSw = SSw + sum((xi-mi).^2);
end
df1 = k-1;
df2 = n-k;
MSb = SSb / max(1,df1);
if df2<=0,F=NaN;p=NaN;df=[df1 df2];return;end
MSw = SSw / df2;
F = MSb / MSw;
df = [df1 df2];
% Upper-tail beta form avoids losing tiny p-values by subtracting from 1.
if isnan(F),p=NaN;else,p=betainc(df2/(df2+df1*F),df2/2,df1/2);end
end

function [keysOut, info, screen] = detectOutliers(metricVals, subjTable, S)
threshold=S.outMADthr;
if strcmpi(S.outlierMethod,'IQR rule'), threshold=S.outIQRk; end
if strcmpi(S.outlierMethod,'SD z-score (exploratory)'),threshold=S.outSDthr;end
[flag,z,info,details]=gaOutlierScores(metricVals,subjTable,S.outlierMethod,threshold);
keys=makeRowKeys(subjTable); keysOut=keys(flag);
for i=find(flag(:))'
    info{end+1,1}=sprintf('%s | %s | %s | metric=%.4g | potential outlier', ...
        strtrimSafe(subjTable{i,2}),strtrimSafe(subjTable{i,3}),strtrimSafe(subjTable{i,4}),metricVals(i));
end
if ~any(flag), info{end+1,1}='No rows flagged.'; end
screen=struct('createdAt',datestr(now,31),'method',S.outlierMethod,'threshold',threshold, ...
    'subjTable',{subjTable},'rowKeys',{keys},'metricValues',double(metricVals(:)), ...
    'flags',flag,'robustZ',z,'details',details,'notes',{info},'exclusionReason','');
end

function key = makeCacheKey(varargin)
parts = cellfun(@(x) strtrimSafe(x), varargin, 'UniformOutput', false);
key = strjoin(parts,'||');
end
function [entry, cache] = getCachedROIEntry(cache, dataFile, roiFile)
% Robust cached ROI timecourse reader.

entry = [];
dataFile = strtrimSafe(dataFile);
roiFile  = strtrimSafe(roiFile);

key = makeCacheKey('ROI', dataFile, roiFile);

if isstruct(cache) && isfield(cache,'roiTC') && isa(cache.roiTC,'containers.Map')
    if isKey(cache.roiTC, key)
        entry = cache.roiTC(key);
        return;
    end
end

[okTxt, tMin, psc] = tryReadSCMroiExportTxt(roiFile);

if okTxt
    entry.tc = double(psc(:)');
    entry.tMin = double(tMin(:)');
    entry.isPSCInput = true;
else
    if isempty(roiFile) || exist(roiFile,'file') ~= 2
        error('ROI file missing or not found: %s', roiFile);
    end

    [~,~,ext] = fileparts(roiFile);
    ext = lower(ext);

    if strcmp(ext,'.mat')
        [tcRaw, tMin2] = extractROITC_legacyMat(roiFile);
        entry.tc = double(tcRaw(:)');
        entry.tMin = double(tMin2(:)');
        entry.isPSCInput = false;
    else
        if isempty(dataFile) || exist(dataFile,'file') ~= 2
            error('DATA .mat required for raw ROI txt: %s', dataFile);
        end
        [tcRaw, tMin2] = extractROITC_fromDataAndROI(dataFile, roiFile);
        entry.tc = double(tcRaw(:)');
        entry.tMin = double(tMin2(:)');
        entry.isPSCInput = false;
    end
end

% Final sanity.
entry.tc = double(entry.tc(:)');
entry.tMin = double(entry.tMin(:)');
n = min(numel(entry.tc), numel(entry.tMin));
entry.tc = entry.tc(1:n);
entry.tMin = entry.tMin(1:n);

if n < 2
    error('ROI timecourse has fewer than 2 points: %s', roiFile);
end

if isstruct(cache) && isfield(cache,'roiTC') && isa(cache.roiTC,'containers.Map')
    cache.roiTC(key) = entry;
end
end

function validateROIMetricSettings(S)
if any(strcmpi(S.tc_metric,{'Plateau','Maximum plateau'}))
    interval=[S.tc_plateauMin0 S.tc_plateauMin1]; label='Plateau';
else
    interval=[S.tc_peakSearchMin0 S.tc_peakSearchMin1]; label='Peak search';
end
if numel(interval)~=2 || any(~isfinite(interval)) || interval(2)<=interval(1)
    error('GroupAnalysis:MetricWindow','%s interval must have a finite start and a later end, in minutes.',label);
end
if ~strcmpi(S.tc_metric,'Plateau')
    w=S.tc_peakWinMin;
    if strcmpi(S.tc_metric,'Maximum plateau'), w=S.tc_plateauWinMin; end
    if ~isscalar(w) || ~isfinite(w) || w<=0 || w>diff(interval)+1e-9
        error('GroupAnalysis:MetricWindow', ...
            ['Metric window is %g min, but its search is %g-%g min (%g min long). ' ...
             'Set duration to a positive value no longer than %g min, or widen the search. All times are in minutes.'], ...
            w,interval(1),interval(2),diff(interval),diff(interval));
    end
end
end

function reportROIMetricCoverage(S,subjects,times,plateauCoverage,peakCoverage)
if strcmpi(S.tc_metric,'Maximum plateau')
    error('GroupAnalysis:MetricCoverage','Maximum plateau needs a complete finite window of %g min inside %g-%g min for at least one subject.',S.tc_plateauWinMin,S.tc_plateauMin0,S.tc_plateauMin1);
end
if strcmpi(S.tc_metric,'Plateau')
    requested=sprintf('Plateau: %g-%g min.',S.tc_plateauMin0,S.tc_plateauMin1);
    coverage=plateauCoverage;
else
    requested=sprintf('Peak search: %g-%g min; peak window: %g min.', ...
        S.tc_peakSearchMin0,S.tc_peakSearchMin1,S.tc_peakWinMin);
    coverage=peakCoverage;
end
lines={requested; 'Each metric needs at least 2 finite samples and 80% of the expected samples.'; ...
    'Available recordings (peak coverage refers to the best complete candidate window):'};
for i=1:min(8,numel(times))
    t=times{i}; step=median(diff(t));
    lines{end+1}=sprintf('%s: %g-%g min, frame interval %.4g min; coverage %.0f%%.', ...
        strtrimSafe(subjects{i,2}),t(1),t(end),step,100*coverage(i)); %#ok<AGROW>
end
if numel(times)>8, lines{end+1}=sprintf('... and %d more subjects.',numel(times)-8); end
lines{end+1}='Check the selected interval against these recording times. For sparse data, the peak window must span at least two frames. No metric or statistics were calculated.';
error('GroupAnalysis:MetricCoverage','%s',strjoin(lines,sprintf('\n')));
end


function [R, cache] = runROITimecourseAnalysis(S, subjActive, cache)

subjActive=gaSyncAnimalPairIDs(subjActive);
validateROIMetricSettings(S);
grpCol = colAsStr(subjActive,3);
grpCol(cellfun(@isempty,grpCol)) = {'GroupA'};

gNames = uniqueStable(grpCol);
gNames = sortGroupNamesStableGA(gNames, S);

if isempty(gNames)
    error('No groups defined.');
end

N = size(subjActive,1);
tcAll = cell(N,1);
tAll  = cell(N,1);
isPSCInput = false(N,1);

for i = 1:N
    dataFile = strtrimSafe(subjActive{i,6});
    roiFile  = strtrimSafe(subjActive{i,7});
    [entry, cache] = getCachedROIEntry(cache, dataFile, roiFile);
    tcAll{i} = entry.tc;
    tAll{i}  = entry.tMin;
    isPSCInput(i) = entry.isPSCInput;
end
if any(isPSCInput) && any(~isPSCInput) && ~S.tc_computePSC
    error('GroupAnalysis:MixedUnits',['These rows mix raw intensity and exported PSC. Enable Compute PSC and choose a valid baseline for the raw recordings, ' ...
        'or analyse recordings with matching units.']);
end

% Retain early data too; late-starting scans are NaN before their first frame.
t0 = min(cellfun(@(x) x(1), tAll));
% GA_UNEQUAL_SCAN_LENGTH_FIX_20260903
% Use longest scan duration. Shorter scans are NaN after their
% actual endpoint and therefore do not contribute there.
t1 = max(cellfun(@(x) x(end), tAll));
dtAll = nan(N,1);
for i = 1:N
    di = diff(tAll{i});
    di = di(isfinite(di) & di > 0);
    if ~isempty(di)
        dtAll(i) = median(di);
    end
end
dt = median(dtAll(isfinite(dtAll)));
if ~isfinite(dt) || dt <= 0
    dt = 0.1;
end
if t1 <= t0
    error('Time axes do not overlap across subjects.');
end
tCommon = t0:dt:t1;

% Quantify each recording on its acquired grid. Resampling a brief plateau
% onto the group plot grid can change both its mean and its winning window.
nativeX=tcAll;
for i=1:N
    nativeX{i}=double(tcAll{i}(:)');
    if S.tc_computePSC && ~isPSCInput(i)
        baseIdx=tAll{i}>=S.tc_baseMin0 & tAll{i}<=S.tc_baseMin1;
        b=nanmean_local(nativeX{i}(baseIdx),2);
        if isempty(b) || ~isfinite(b) || b==0
            nativeX{i}(:)=NaN;
        else
            nativeX{i}=100*(nativeX{i}-b)/b;
        end
    end
end
% Interpolation is only for group time-course display, never ROI metrics.
X=nan(N,numel(tCommon));
for i=1:N
    X(i,:)=interp1(tAll{i}(:),nativeX{i}(:),tCommon(:),'linear',NaN).';
end

unitsPercent = any(isPSCInput) || S.tc_computePSC;
groupColors = assignGroupColorsWithMode(gNames, S);

groupTC = struct([]);
for g = 1:numel(gNames)
    idx = strcmpi(grpCol, gNames{g});
    mu = nanmean_local(X(idx,:),1);
    sd = nanstd_local(X(idx,:),0,1);
    n  = sum(isfinite(X(idx,:)),1);
    se = sd ./ sqrt(max(1,n));
    se(n<2) = NaN; % Between-subject SEM is undefined with fewer than two observations.

    groupTC(g).name = gNames{g};
    groupTC(g).mean = mu;
    sd(n<2)=NaN;
    groupTC(g).sd   = sd;
    groupTC(g).sem  = se;
    groupTC(g).n    = sum(idx);
    groupTC(g).nPerTime = n;
end

plateau = nan(N,1);
plateauCoverage = zeros(N,1);
for i = 1:N
    [plateau(i),plateauCoverage(i)] = plateauMean(nativeX{i},tAll{i},S.tc_plateauMin0,S.tc_plateauMin1);
end

peakVal = nan(N,1);
peakCoverage = zeros(N,1);
for i = 1:N
    [peakVal(i),peakCoverage(i)] = robustPeak(nativeX{i}, tAll{i}, ...
        S.tc_peakSearchMin0, S.tc_peakSearchMin1, ...
        S.tc_peakWinMin, S.tc_trimPct);
end

selectedWindows=nan(N,2);
if strcmpi(S.tc_metric,'Maximum plateau')
    metricVals=nan(N,1);
    for i=1:N
        [metricVals(i),plateauCoverage(i),selectedWindows(i,:)]=gaMaximumPlateau(nativeX{i},tAll{i},S.tc_plateauMin0,S.tc_plateauMin1,S.tc_plateauWinMin);
    end
    metricName=sprintf('Maximum mean over %g min (%g-%g min; exploratory)',S.tc_plateauWinMin,S.tc_plateauMin0,S.tc_plateauMin1);
elseif strcmpi(S.tc_metric,'Plateau')
    metricVals = plateau;
    metricName = sprintf('Fixed interval mean (%.1f-%.1f min)', S.tc_plateauMin0, S.tc_plateauMin1);
else
    metricVals = peakVal;
    metricName = sprintf('Robust peak (%.1f-%.1f min)', S.tc_peakSearchMin0, S.tc_peakSearchMin1);
end

if ~any(isfinite(metricVals))
    reportROIMetricCoverage(S,subjActive,tAll,plateauCoverage,peakCoverage);
end

statsSettings=S;
if strcmpi(gaPrevField(S,'previewBottomView','Groups'),'Titration') || gaPairedModelPreview('selected',S)
    statsSettings.testType='None';
end
stats = computeStats(metricVals, grpCol, statsSettings, subjActive);
if strcmpi(gaPrevField(S,'previewBottomView','Groups'),'Titration')
    stats.desc='Descriptive titration; no pooled test across concentrations.';
end
stats.pReport = gaFormatPValue(stats.p);

Tcell = cell(N+1,6);
Tcell(1,:) = {'Subject','Group','Condition','PairID','Metric','MetricName'};
for i = 1:N
    Tcell{i+1,1} = strtrimSafe(subjActive{i,2});
    Tcell{i+1,2} = strtrimSafe(subjActive{i,3});
    Tcell{i+1,3} = strtrimSafe(subjActive{i,4});
    Tcell{i+1,4} = strtrimSafe(subjActive{i,5});
    Tcell{i+1,5} = metricVals(i);
    Tcell{i+1,6} = metricName;
end

R = struct();
R.mode = 'ROI Timecourse';
R.tMin = tCommon;
R.group = groupTC;
R.groupNames = gNames;
R.groupDisplayNames = resolveDisplayGroupNames(gNames, S);
R.groupColors = groupColors;
R.unitsPercent = unitsPercent;
R.metricName = metricName;
R.metricVals = metricVals;
R.missingMetricSubjects=subjActive(~isfinite(metricVals),2);
R.selectedPlateauWindowsMin = selectedWindows;
R.plateauCoverage = plateauCoverage;
R.peakCoverage = peakCoverage;
R.metricSettings = struct('version',4,'sampling','original acquired samples; interpolation only for group plots','plateauMin',[S.tc_plateauMin0 S.tc_plateauMin1], ...
    'peakSearchMin',[S.tc_peakSearchMin0 S.tc_peakSearchMin1], ...
    'peakWindowMin',S.tc_peakWinMin,'trimPercentTotal',S.tc_trimPct,'minimumCoverage',0.8);
if strcmpi(S.tc_metric,'Maximum plateau')
    R.metricSettings.plateauWindowMin=S.tc_plateauWinMin;
    R.metricSettings.minimumCoverage=1;
    R.metricSettings.selection='Per-subject maximum arithmetic mean; exploratory';
    R.metricSettings.fullIntervalRule='When duration equals search width, average all acquired samples inside the nominal interval; no boundary interpolation';
end
R.stats = stats;
R.outlierScreen=gaPrevField(S,'outlierScreen',struct());
R.outlierHistory=gaPrevField(S,'outlierHistory',{});
R.metrics = struct('table',{Tcell});
R.subjTable = subjActive;
if strcmpi(gaPrevField(S,'previewBottomView','Groups'),'Titration') || ...
        (isfield(S,'titrationAssignments')&&~isempty(S.titrationAssignments))
    R.titration=gaTitration('summarize',R,S);
    if strcmpi(gaPrevField(S,'previewBottomView','Groups'),'Titration')
        c=find(strcmpi(R.groupNames,R.titration.controlGroup));
        for g=c(:)',R.groupDisplayNames{g}='aCSF';end
    end
end
R.subjectTimeMin=tAll;
R.subjectTimecourses=nativeX;
R.subjectCommonTimecourses=X;
R.displaySettings=struct('errorBand',gaPrevField(S,'tc_errorBand','SEM'), ...
    'view',gaPrevField(S,'tc_timecourseView','Group mean'), ...
    'animalCondition',gaPrevField(S,'tc_animalCondition','Both conditions'), ...
    'selectedAnimalKeys',{gaPrevField(S,'tc_selectedAnimalKeys',{})});
R.plotTop = S.plotTop;
R.plotBot = S.plotBot;
R.showSEM = S.tc_showSEM;
R=gaPairedModelPreview('resolve',R,S);
end







function md = nanmedian_local(X, dim)
try
    md = median(X, dim, 'omitnan');
catch
    sz = size(X);
    nd = numel(sz);
    dim = max(1, min(nd, dim));
    perm = 1:nd;
    perm([dim nd]) = [nd dim];
    Y = permute(X, perm);
    Y = reshape(Y, [], sz(dim));
    Y(~isfinite(Y)) = NaN;
    Y = sort(Y, 2, 'ascend');
    n = sum(isfinite(Y), 2);
    mdFlat = NaN(size(n));
    for i = 1:numel(n)
        ni = n(i);
        if ni<=0, continue; end
        if mod(ni,2)==1
            mdFlat(i) = Y(i,(ni+1)/2);
        else
            mdFlat(i) = 0.5*(Y(i,ni/2)+Y(i,ni/2+1));
        end
    end
    Y2 = reshape(mdFlat, sz(perm(1:end-1)));
    md = ipermute(Y2, perm);
end
end

function meta = extractMetaFromSources(subjectTxt, dataFile, roiFile, bundleFile)
if nargin < 4, bundleFile = ''; end

meta = struct('animalID','N/A','session','N/A','scanID','N/A');
% Preserve an explicit Animal ID over conflicting historical filenames.
explicit=strtrimSafe(subjectTxt);
if ~isempty(regexp(explicit,'^[A-Za-z0-9]+(?:[ -][A-Za-z0-9]+)*$','once')) && ...
        ~any(strcmpi(explicit,{'NA','Unknown','None'}))
    meta.animalID=explicit;
end
cands = {bundleFile, roiFile, dataFile, subjectTxt};

for i = 1:numel(cands)
    txt = strtrimSafe(cands{i});
    if isempty(txt), continue; end

    m = parseMetaSingleText(txt);

    if strcmpi(meta.animalID,'N/A') && ~strcmpi(m.animalID,'N/A')
        meta.animalID = m.animalID;
    end
    if strcmpi(meta.session,'N/A') && ~strcmpi(m.session,'N/A')
        meta.session = m.session;
    end
    if strcmpi(meta.scanID,'N/A') && ~strcmpi(m.scanID,'N/A')
        meta.scanID = m.scanID;
    end

    if ~strcmpi(meta.animalID,'N/A') && ~strcmpi(meta.session,'N/A') && ~strcmpi(meta.scanID,'N/A')
        return;
    end
end
end

    function meta = parseMetaSingleText(txt)
meta = struct('animalID','N/A','session','N/A','scanID','N/A');

if nargin < 1 || isempty(txt)
    return;
end

try
    txt = char(txt);
catch
    return;
end

txt = strrep(txt,'\','/');
txtU = upper(txt);
% Older recordings put reconstruction resolution before the animal number.
tokResolution=regexpi(txtU,'(?:B6J|C57BL6J|C57|BL6J)[_ -]+(?:256|512|1024|2048)[_ -]+(\d{3,6})(?=$|[^A-Z0-9])','tokens','once');
if ~isempty(tokResolution),meta.animalID=tokResolution{1};end

% ---------------------------------------------------------
% OLD STYLE 1: ANIMAL_S1_FUS_2
% ---------------------------------------------------------
tok = regexpi(txtU,'([A-Z]{1,8}\d{6}[A-Z]?)_(S\d+)_(FUS_\d+)','tokens','once');
if ~isempty(tok)
    meta.animalID = strtrim(tok{1});
    meta.session  = strtrim(tok{2});
    meta.scanID   = strtrim(tok{3});
    return;
end

% ---------------------------------------------------------
% OLD STYLE 2: ANIMAL_S1
% ---------------------------------------------------------
tok = regexpi(txtU,'([A-Z]{1,8}\d{6}[A-Z]?)_(S\d+)','tokens','once');
if ~isempty(tok)
    meta.animalID = strtrim(tok{1});
    meta.session  = strtrim(tok{2});
end

% ---------------------------------------------------------
% OLD STYLE 3: FUS_2
% ---------------------------------------------------------
tok = regexpi(txtU,'(FUS_\d+)','tokens','once');
if ~isempty(tok)
    meta.scanID = strtrim(tok{1});
end

if ~strcmpi(meta.animalID,'N/A') || ~strcmpi(meta.session,'N/A') || ~strcmpi(meta.scanID,'N/A')
    return;
end

% ---------------------------------------------------------
% NEW STYLE:
% RGRO_260407_1024_MM_B6J_1059_scan2_SB
% -> animalID = 1059
% -> session  = N/A
% -> scanID   = scan2_SB
%
% Also works for scan3_M, scan4_ES, etc.
% We parse from the FULL PATH so it still works if the ROI filename
% itself is generic but the folder contains the dataset name.
% ---------------------------------------------------------
txtTok = regexprep(txt,'[^A-Za-z0-9/_\-]','_');
parts = regexp(txtTok,'[/_\-]+','split');
parts = parts(~cellfun(@isempty,parts));

scanIdx = [];
for k = 1:numel(parts)
    if ~isempty(regexpi(parts{k},'^scan\d+$','once'))
        scanIdx = k;

        scanID = parts{k};

        % Optional suffix after scan token, e.g. SB / M / ES
        if k < numel(parts)
            nxt = parts{k+1};

            if ~isempty(regexpi(nxt,'^[A-Za-z]{1,6}[A-Za-z0-9]*$','once')) && ...
               isempty(regexpi(nxt,'^S\d+$','once')) && ...
               isempty(regexpi(nxt,'^\d+$','once'))
                scanID = [scanID '_' nxt];
            end
        end

        meta.scanID = scanID;
        break;
    end
end

% Session only if explicit S<number> exists somewhere
for k = 1:numel(parts)
    if ~isempty(regexpi(parts{k},'^S\d+$','once'))
        meta.session = parts{k};
        break;
    end
end

% Animal ID = numeric token immediately before scan token
if ~isempty(scanIdx)
    for k = scanIdx-1:-1:max(1,scanIdx-3)
        if ~isempty(regexpi(parts{k},'^\d{3,6}$','once'))
            meta.animalID = parts{k};
            break;
        end
    end
end

% ---------------------------------------------------------
% Fallbacks
% ---------------------------------------------------------
if strcmpi(meta.scanID,'N/A')
    tok = regexpi(txt,'(scan\d+(?:_[A-Za-z0-9]+)?)','tokens','once');
    if ~isempty(tok)
        meta.scanID = tok{1};
    end
end

if strcmpi(meta.animalID,'N/A')
    tok = regexpi(txtU,'\b([A-Z]{1,8}\d{6}[A-Z]?)\b','tokens','once');
    if ~isempty(tok)
        meta.animalID = strtrim(tok{1});
    end
end
end







%%% =====================================================================
%%% Group Map function %%%%
%%% =====================================================================

function V = makeUITableDisplayData(subj, minRows)
if nargin < 2 || isempty(minRows)
    minRows = 0;
end

V = subjToUITable(subj);
n = size(V,1);

if minRows > 0 && n < minRows
    pad = cell(minRows - n, 9);
    for i = 1:size(pad,1)
        pad{i,1} = false;
        for j = 2:9
            pad{i,j} = '';
        end
    end
    V = [V; pad];
end
end

function V = stripUITablePlaceholders(V)
if isempty(V), return; end

keep = false(size(V,1),1);

for i = 1:size(V,1)
    useVal = false;
    try
        useVal = logicalCellValue(V{i,1});
    catch
    end

    hasContent = false;
    for j = 2:9
        x = V{i,j};
        if ischar(x) || isstring(x)
            if ~isempty(strtrim(char(x)))
                hasContent = true;
                break;
            end
        elseif isnumeric(x)
            if ~isempty(x) && any(isfinite(x(:)))
                hasContent = true;
                break;
            end
        elseif islogical(x)
            if any(x(:))
                hasContent = true;
                break;
            end
        else
            try
                if ~isempty(x)
                    hasContent = true;
                    break;
                end
            catch
            end
        end
    end

    keep(i) = useVal || hasContent;
end

V = V(keep,:);
end

function condName = mapConditionFromGroup(S, groupName)
condName = '';
g = upper(strtrimSafe(groupName));

if isempty(g)
    return;
end

try
    if isa(S.groupToCondMap,'containers.Map') && isKey(S.groupToCondMap, g)
        condName = strtrimSafe(S.groupToCondMap(g));
        return;
    end
catch
end

if contains(g,'PACAP') || contains(g,'CONDA') || strcmp(g,'A') || contains(g,'GROUPA')
    condName = 'CondA';
elseif contains(g,'VEH') || contains(g,'VEHICLE') || contains(g,'CONTROL') || contains(g,'CONDB') || strcmp(g,'B') || contains(g,'GROUPB')
    condName = 'CondB';
end
end




function gNames = sortGroupNamesStableGA(gNames, S)
if isempty(gNames)
    return;
end

n = numel(gNames);
rank = 100 + (1:n);

for i = 1:n
    nm  = strtrimSafe(gNames{i});
    nmU = upper(nm);

    if strcmpi(S.colorMode,'Manual A/B')
        if strcmpi(nm, strtrimSafe(S.manualGroupA))
            rank(i) = min(rank(i), 1);
        elseif strcmpi(nm, strtrimSafe(S.manualGroupB))
            rank(i) = min(rank(i), 2);
        end
    end

    if contains(nmU,'CONDA') || strcmp(nmU,'A') || contains(nmU,'PACAP') || contains(nmU,'GROUPA')
        rank(i) = min(rank(i), 1);
    elseif contains(nmU,'CONDB') || strcmp(nmU,'B') || contains(nmU,'VEH') || contains(nmU,'VEHICLE') || contains(nmU,'CONTROL') || contains(nmU,'GROUPB')
        rank(i) = min(rank(i), 2);
    elseif contains(nmU,'BASELINE')
        rank(i) = min(rank(i), 3);
    elseif contains(nmU,'POST')
        rank(i) = min(rank(i), 4);
    end
end

[~,ord] = sort(rank);
gNames = gNames(ord);
end

    function d = getSmartBrowseDir(S, purpose)
if nargin < 2 || isempty(purpose)
    purpose = 'add';
end

d = '';

sel = clampSelRows(S.selectedRows, size(S.subj,1));
rowOrder = [sel(:).' setdiff(1:size(S.subj,1), sel(:).', 'stable')];

for k = 1:numel(rowOrder)
    r = rowOrder(k);
    info = extractRowMetaLight(S.subj(r,:));

    fpList = {info.bundleFile, info.roiFile, info.dataFile};
    for j = 1:numel(fpList)
        fp = strtrimSafe(fpList{j});
        if ~isempty(fp) && exist(fp,'file') == 2
            d0 = fileparts(fp);
            if exist(d0,'dir') == 7
                d = d0;
                break;
            end
        end
    end

    if ~isempty(d)
        break;
    end
end

if isempty(d)
    if isfield(S,'opt') && isfield(S.opt,'startDir') && ~isempty(S.opt.startDir) && exist(char(S.opt.startDir),'dir') == 7
        d = char(S.opt.startDir);
    else
        d = pwd;
    end
end

if strcmpi(purpose,'save')
    gaDir = fullfile(d, 'GroupAnalysis');
    if exist(gaDir,'dir') ~= 7
        try
            mkdir(gaDir);
        catch
        end
    end
    if exist(gaDir,'dir') == 7
        d = gaDir;
    end
end

if exist(d,'dir') ~= 7
    d = pwd;
end
end








function subj = guessSubjectID(txt)
subj = '';
try
    [animal,identity]=gaAnimalIdentity(txt);
    if ~isempty(animal) && ~identity.conflict,subj=animal;return;end
catch
end

if nargin < 1 || isempty(txt)
    subj = ['S' datestr(now,'HHMMSS')];
    return;
end

txt = strtrimSafe(txt);

try
    m = parseMetaSingleText(txt);
    if isfield(m,'animalID') && ~strcmpi(strtrimSafe(m.animalID),'N/A')
        subj = strtrimSafe(m.animalID);
        return;
    end
catch
end

try
    [~,bn,~] = fileparts(txt);
    bn = strtrimSafe(bn);
    if ~isempty(bn)
        subj = bn;
        return;
    end
catch
end

subj = ['S' datestr(now,'HHMMSS')];
end


function P = studio_resolve_paths(studio, moduleName, datasetLabel)
if nargin < 1 || isempty(studio) || ~isstruct(studio)
    studio = struct();
end
if nargin < 2 || isempty(moduleName)
    moduleName = 'GroupAnalysis';
end
if nargin < 3
    datasetLabel = '';
end

rootBase = '';
try
    if isfield(studio,'exportPath') && ~isempty(studio.exportPath) && exist(char(studio.exportPath),'dir') == 7
        rootBase = char(studio.exportPath);
    elseif isfield(studio,'loadedPath') && ~isempty(studio.loadedPath) && exist(char(studio.loadedPath),'dir') == 7
        rootBase = char(studio.loadedPath);
    elseif isfield(studio,'loadedFile') && ~isempty(studio.loadedFile) && exist(char(studio.loadedFile),'file') == 2
        rootBase = fileparts(char(studio.loadedFile));
    end
catch
    rootBase = '';
end

if isempty(rootBase)
    rootBase = pwd;
end

analysedRoot = guessAnalysedRoot(rootBase);
groupDir = fullfile(analysedRoot, 'GroupAnalysis');
safeMkdirIfNeeded(groupDir);

datasetKey = sanitizeName(datasetLabel);
if isempty(datasetKey)
    datasetKey = 'General';
end

P = struct();
P.rootBase     = rootBase;
P.analysedRoot = analysedRoot;
P.groupDir     = groupDir;
P.moduleDir    = fullfile(groupDir, datasetKey);
P.bundleDir    = fullfile(groupDir, 'Bundles');
end

function root = guessAnalysedRoot(rootBase)
root = rootBase;
if isempty(root) || exist(root,'dir') ~= 7
    root = pwd;
end

cur = root;
prev = '';
while ~isempty(cur) && ~strcmp(cur, prev)
    [parent, leaf] = fileparts(cur);
    if strcmpi(leaf,'AnalysedData')
        root = cur;
        return;
    end
    if isempty(parent) || strcmp(parent, cur)
        break;
    end
    prev = cur;
    cur = parent;
end

root = fullfile(rootBase, 'AnalysedData');
safeMkdirIfNeeded(root);
end





function safeMkdirIfNeeded(d)
if isempty(d), return; end
if exist(d,'dir') ~= 7
    mkdir(d);
end
end

function s = sanitizeName(s)
% Standalone safe filename/folder sanitizer.
% Do not call sanitizeFilename here, because sanitizeFilename may be nested
% inside GroupAnalysis and invisible to file-level helper functions.

if nargin < 1 || isempty(s)
    s = 'export';
    return;
end

try
    if isstring(s)
        s = char(s);
    end
    if ~ischar(s)
        s = char(string(s));
    end
catch
    s = 'export';
    return;
end

s = strtrim(s);

if isempty(s)
    s = 'export';
    return;
end

% Remove Windows/macOS-invalid filename characters
s = regexprep(s,'[<>:"/\\|?*\x00-\x1F]','_');

% Keep ASCII-safe folder/file names
s = regexprep(s,'[^A-Za-z0-9_\-]','_');

% Clean repeated and edge underscores/dots
s = regexprep(s,'_+','_');
s = regexprep(s,'^[\._]+','');
s = regexprep(s,'[\._]+$','');

if isempty(s)
    s = 'export';
end

maxLen = 60;
if numel(s) > maxLen
    s = s(1:maxLen);
end
end






function updatePreviewAxes(varargin)
% Safe fallback for GroupAnalysis ROI preview axes styling.
% This is intentionally simple and GUI-safe.

for ii = 1:nargin
    h = varargin{ii};

    if isstruct(h)
        try
            if isfield(h,'ax1')
                updatePreviewAxes(h.ax1);
            end
            if isfield(h,'ax2')
                updatePreviewAxes(h.ax2);
            end
        catch
        end
        continue;
    end

    try
        if ishghandle(h) && strcmpi(get(h,'Type'),'axes')
            try, set(h,'Box','off'); catch, end
            try, set(h,'Color',[0 0 0]); catch, end
            try, set(h,'XColor',[1 1 1]); catch, end
            try, set(h,'YColor',[1 1 1]); catch, end
            try, set(get(h,'Title'),'Color',[1 1 1]); catch, end
            try, set(get(h,'XLabel'),'Color',[1 1 1]); catch, end
            try, set(get(h,'YLabel'),'Color',[1 1 1]); catch, end
        end
    catch
    end
end
end


% GA_ROI_PREVIEW_STANDALONE_START
function exportOnePreview(ax, which, S, styleName)
% Local ROI preview renderer used by GroupAnalysis.m and GroupAnalysis_Common.m.
if nargin < 4 || isempty(styleName), styleName = 'Dark'; end
if isempty(ax) || ~ishghandle(ax), return; end
if ~isfield(S,'lastROI') || isempty(S.lastROI) || ~isstruct(S.lastROI), return; end
R = S.lastROI;
if ~isfield(R,'mode') || ~strcmpi(R.mode,'ROI Timecourse'), return; end
gaPrevClear(ax,styleName,gaPrevField(S,'previewShowGrid',false));
if which == 1
    gaPrevTop(ax,R,S,styleName);
else
    gaPrevBottom(ax,R,S,styleName);
end
drawnow limitrate;
end

function gaPrevTop(ax,R,S,styleName)
[~,fg] = gaPrevColors(styleName);
hold(ax,'on');
t = double(R.tMin(:)');
[allY,lineHs,leg]=drawROITimecourseCurves(ax,R,S,[],2.4,gaPrevField(S,'displaySemAlpha',0.25));
xlabel(ax,['Time (' gaTimeUnits('label',[],gaPrevField(S,'roiTimeUnit','min')) ')'],'Color',fg,'FontWeight','bold');
if isfield(R,'unitsPercent') && R.unitsPercent, ylabel(ax,'% signal change','Color',fg,'FontWeight','bold'); else, ylabel(ax,'Signal','Color',fg,'FontWeight','bold'); end
title(ax,'','Color',fg,'FontWeight','bold');
px=gaPrevField(S,'plotX',struct('auto',true));
if isfield(px,'auto') && ~px.auto && isfield(px,'xmin') && isfield(px,'xmax') && ...
        isfinite(px.xmin) && isfinite(px.xmax) && px.xmax>px.xmin
    xlim(ax,gaTimeUnits('fromMinutes',[px.xmin px.xmax],gaPrevField(S,'roiTimeUnit','min')));
end
applyTimeTicks(ax,gaTimeUnits('fromMinutes',gaPrevField(px,'step',0),gaPrevField(S,'roiTimeUnit','min')));
gaPrevApplyY(ax,allY,gaPrevField(S,'plotTop',struct('auto',true,'forceZero',false,'ymin',0,'ymax',1,'step',0)));
if gaPrevField(S,'tc_showInjectionBox',true)
    yl = ylim(ax);
    x0 = gaPrevField(S,'tc_injMin0',NaN); x1 = gaPrevField(S,'tc_injMin1',NaN);
    x0=gaTimeUnits('fromMinutes',x0,gaPrevField(S,'roiTimeUnit','min'));x1=gaTimeUnits('fromMinutes',x1,gaPrevField(S,'roiTimeUnit','min'));
    if isfinite(x0) && isfinite(x1) && x1 > x0
        hp = patch(ax,[x0 x1 x1 x0],[yl(1) yl(1) yl(2) yl(2)],[1 1 0],'FaceAlpha',0.10,'EdgeColor','none','HandleVisibility','off');
        try, uistack(hp,'bottom'); catch, end
    end
end
try, if ~isempty(lineHs), legend(ax,lineHs,leg,'Location','best','TextColor',fg,'Color','none','Box','off','Interpreter','none'); end; catch, end
hold(ax,'off');
end

function gaPrevBottom(ax,R,S,styleName)
[~,fg] = gaPrevColors(styleName);
if strcmpi(gaPrevField(S,'previewBottomView','Groups'),'Titration')
    gaTitration('plot',ax,R,S,fg,[.15 .55 .9],[.6 .6 .6],false);return;
end
hold(ax,'on');
vals = double(R.metricVals(:));
grp = R.subjTable(:,3);
gNames = R.groupNames;
allY = vals(:)';
pointX=nan(size(vals)); pointArea=zeros(1,numel(gNames));
for g=1:numel(gNames)
    ii=find(strcmpi(grp,gNames{g}) & isfinite(vals));
    [offset,pointArea(g)]=gaSpreadGroupPoints(ax,vals(ii),numel(gNames),55);
    pointX(ii)=g+offset;
end
for g = 1:numel(gNames)
    idx = strcmpi(grp,gNames{g});
    v = vals(idx); v = v(isfinite(v));
    if isempty(v), continue; end
    mu = mean(v);
    se = std(v,0)./sqrt(max(1,numel(v)));
    col = gaPrevGroupColor(R,gNames{g},g);
    bar(ax,g,mu,0.55,'FaceColor',col,'EdgeColor','none');
    errorbar(ax,g,mu,se,'Color',fg,'LineWidth',1.5,'CapSize',12);
    xj=pointX(idx & isfinite(vals));
    scatter(ax,xj,v,pointArea(g),'MarkerFaceColor',col,'MarkerEdgeColor',fg, ...
        'LineWidth',min(.8,.12*sqrt(pointArea(g))),'Tag','GA_ROI_Animals');
end
if gaPrevField(S,'previewConnectAnimals',false)
    pairStyle=struct('lineWidth',gaPrevField(S,'previewPairLineWidth',1.2),'opacity',gaPrevField(S,'previewPairOpacity',1));
    connectAnimalPoints(ax,R.subjTable,vals,pointX,gNames,fg,gaPrevField(S,'previewPairColor',[]),pairStyle);
end

xlim(ax,[.4 numel(gNames)+.6]);
set(ax,'XTick',1:numel(gNames),'XTickLabel',gaPrevDisplayNames(R));
try, xtickangle(ax,20); catch, end
ylabel(ax,gaPrevField(R,'metricName','Metric'),'Color',fg,'FontWeight','bold','Interpreter','none');
title(ax,'','Color',fg,'FontWeight','bold');
gaPrevApplyY(ax,allY,gaPrevField(S,'plotBot',struct('auto',true,'forceZero',false,'ymin',0,'ymax',1,'step',0)));
gaPrevStatsText(ax,R,S,styleName);
hold(ax,'off');
end

function [names,colors] = pairLinePalette
names={'Auto contrast','Gray','White','Black','Blue','Teal','Green','Orange','Red','Purple','Yellow','Custom...'};
colors=[NaN NaN NaN;.55 .55 .55;1 1 1;0 0 0;.20 .65 .90;0 .70 .65; ...
    .25 .75 .35;1 .55 .15;.90 .25 .25;.65 .45 .90;.95 .85 .20;NaN NaN NaN];
end

function [handles,pairedIDs,report] = connectAnimalPoints(ax,T,values,x,gNames,fg,lineColor,style)
% Connect unique observations with verified animal provenance. Ambiguous
% identities and duplicate sessions/ROIs are never merged or averaged here.
handles=gobjects(0); pairedIDs={};
report=struct('pairedIDs',{{}},'duplicateIDs',{{}},'unmatchedIDs',{{}}, ...
    'missingRows',[],'conflictingRows',[],'sourceMismatchRows',[],'rowAnimalIDs',{{}}, ...
    'identitySources',{{}},'identityNotes',{{}},'pairedRecordingKeys',{{}});
setappdata(ax,'GA_ROI_PairingReport',report);
values=double(values(:)); x=double(x(:));
if ~iscell(T)||size(T,2)<3||size(T,1)~=numel(values), return; end
ids=cell(size(values)); groups=zeros(size(values));
recordings=cell(size(values));
report.rowAnimalIDs=cell(size(values));report.identitySources=cell(size(values));report.identityNotes=cell(size(values));
for i=1:numel(values)
    [animal,identity]=gaAnimalIdentity(T(i,:));
    report.rowAnimalIDs{i}=animal;report.identitySources{i}=identity.source;report.identityNotes{i}=identity.reason;
    ids{i}=identity.key;
    recordings{i}=identity.recording;
    if identity.sourceMismatch,report.sourceMismatchRows(end+1)=i;end %#ok<AGROW>
    if identity.conflict
        report.conflictingRows(end+1)=i;ids{i}=''; %#ok<AGROW>
    elseif isempty(ids{i})
        report.missingRows(end+1)=i; %#ok<AGROW>
    end
    for g=1:numel(gNames)
        if strcmpi(strtrim(char(string(T{i,3}))),strtrim(gNames{g})), groups(i)=g; break; end
    end
end
background=get(ax,'Color');
if ~isnumeric(background),background=get(ancestor(ax,'figure'),'Color');end
names=unique(ids,'stable'); color=.55*fg+.45*background;
if nargin>=7 && isnumeric(lineColor) && numel(lineColor)==3 && ...
        all(isfinite(lineColor(:))) && all(lineColor(:)>=0 & lineColor(:)<=1)
    color=reshape(double(lineColor),1,3);
end
if nargin<8 || ~isstruct(style),style=struct();end
width=gaPrevField(style,'lineWidth',1.2);opacity=gaPrevField(style,'opacity',1);
if ~isnumeric(width) || ~isscalar(width) || ~isfinite(width),width=1.2;end
if ~isnumeric(opacity) || ~isscalar(opacity) || ~isfinite(opacity),opacity=1;end
width=max(.25,min(8,width));opacity=max(0,min(1,opacity));
% Background blending reproduces the chosen opacity consistently in MATLAB
% graphics and PNG export, including versions without RGBA line support.
baseColor=color;color=opacity*color+(1-opacity)*background;
for k=1:numel(names)
    if isempty(names{k}), continue; end
    rows=find(strcmp(ids,names{k}) & groups>0);
    gg=groups(rows);
    partitions={rows};
    if numel(unique(gg))~=numel(gg)
        recordingKeys=cellfun(@(r)r.key,recordings(rows),'UniformOutput',false);
        uniqueKeys=unique(recordingKeys,'stable');partitions={};
        if any(cellfun(@isempty,recordingKeys)),report.duplicateIDs{end+1}=names{k};end %#ok<AGROW>
        for j=1:numel(uniqueKeys)
            if isempty(uniqueKeys{j}),continue;end
            partitions{end+1}=rows(strcmp(recordingKeys,uniqueKeys{j})); %#ok<AGROW>
        end
        if isempty(partitions),report.duplicateIDs{end+1}=names{k};end %#ok<AGROW>
    end
    for j=1:numel(partitions)
        pairedRows=partitions{j};gg=groups(pairedRows);
        if numel(unique(gg))~=numel(gg)
            report.duplicateIDs{end+1}=names{k};continue; %#ok<AGROW>
        end
        pairedRows=pairedRows(isfinite(values(pairedRows)) & isfinite(x(pairedRows)));
        if numel(pairedRows)<2
            report.unmatchedIDs{end+1}=names{k};continue; %#ok<AGROW>
        end
        [~,order]=sort(groups(pairedRows));pairedRows=pairedRows(order);
        recording=recordings{pairedRows(1)};
        h=line(ax,x(pairedRows),values(pairedRows),'Color',color,'LineWidth',width, ...
            'HandleVisibility','off','HitTest','off','Tag','GA_ROI_ANIMAL_PAIR', ...
            'UserData',struct('animalID',names{k},'rows',pairedRows, ...
                'recordingKey',recording.key,'scanID',recording.scanID, ...
                'lineColor',baseColor,'lineOpacity',opacity,'lineWidth',width));
        handles(end+1)=h;pairedIDs{end+1}=names{k}; %#ok<AGROW>
        report.pairedRecordingKeys{end+1}=recording.key;
    end
end
if ~isempty(handles)
    uistack(handles,'top');
    points=findall(ax,'Type','scatter');if ~isempty(points),uistack(points,'top');end
end
report.pairedIDs=pairedIDs;
report.duplicateIDs=unique(report.duplicateIDs,'stable');report.unmatchedIDs=unique(report.unmatchedIDs,'stable');
setappdata(ax,'GA_ROI_PairingReport',report);
end

function applyTimeTicks(ax,step)
if isempty(step)||~isfinite(step)||step<=0, set(ax,'XTickMode','auto'); return; end
limits=xlim(ax); first=ceil(limits(1)/step); last=floor(limits(2)/step);
if last-first>1000, set(ax,'XTickMode','auto'); return; end
set(ax,'XTick',(first:last)*step);
end
function gaPrevStatsText(ax,R,S,styleName)
[~,fg] = gaPrevColors(styleName);
gaDrawROISignificance(ax,R,S,fg);
end

function gaPrevClear(ax,styleName,showGrid)
try, cla(ax,'reset'); catch, cla(ax); end
[bg,fg] = gaPrevColors(styleName);
set(ax,'Color',bg,'XColor',fg,'YColor',fg,'FontName','Arial','FontSize',12,'Box','off');
if showGrid, grid(ax,'on'); else, grid(ax,'off'); end
end

function [bg,fg] = gaPrevColors(styleName)
if strcmpi(styleName,'Light'), bg=[1 1 1]; fg=[0 0 0]; else, bg=[0 0 0]; fg=[1 1 1]; end
end

function val = gaPrevField(S,name,fb)
val = fb;
try, if isstruct(S) && isfield(S,name) && ~isempty(S.(name)), val = S.(name); end; catch, end
end

function y2 = gaPrevSmooth(y,dtSec,winSec)
y = double(y(:)'); y2 = y; missing = ~isfinite(y);
if ~isfinite(dtSec) || dtSec<=0 || ~isfinite(winSec) || winSec<=0, return; end
w = max(1,round(winSec/dtSec));
if w <= 1, return; end
if any(~isfinite(y))
    ii = find(isfinite(y));
    if numel(ii) >= 2, y = interp1(ii,y(ii),1:numel(y),'linear','extrap'); end
end
k = ones(1,w)./w;
padL = repmat(y(1),1,floor(w/2));
padR = repmat(y(end),1,w-1-floor(w/2));
y2 = conv([padL y padR],k,'valid');
y2(missing) = NaN; % Display smoothing must not manufacture support across missing data.
end

function col = gaPrevGroupColor(R,name,idx)
col = lines(max(2,idx)); col = col(idx,:);
try
    f = gaPrevMakeField(name);
    if isfield(R,'groupColors') && isfield(R.groupColors,f), col = R.groupColors.(f); end
catch
end
end

function f = gaPrevMakeField(s)
try, f = matlab.lang.makeValidName(char(s)); catch, f = regexprep(char(s),'[^A-Za-z0-9_]','_'); end
if isempty(f), f = 'Group'; end
end

function names = gaPrevDisplayNames(R)
if isfield(R,'groupDisplayNames') && numel(R.groupDisplayNames)==numel(R.groupNames)
    names = R.groupDisplayNames;
else
    names = R.groupNames;
end
end

function s = gaPrevDisplayName(R,g)
names = gaPrevDisplayNames(R);
try, s = names{g}; catch, s = R.group(g).name; end
end

function gaPrevApplyY(ax,dataVec,cfg)
dataVec = dataVec(isfinite(dataVec));
if isempty(dataVec), return; end
auto = gaPrevField(cfg,'auto',true);
forceZero = gaPrevField(cfg,'forceZero',false);
if auto
    lo = min(dataVec); hi = max(dataVec);
    if lo == hi, lo = lo-1; hi = hi+1; end
    pad = 0.08*(hi-lo); lo = lo-pad; hi = hi+pad;
    if forceZero, lo = 0; end
else
    lo = gaPrevField(cfg,'ymin',min(dataVec)); hi = gaPrevField(cfg,'ymax',max(dataVec));
    if forceZero, lo = 0; end
end
if isfinite(lo) && isfinite(hi) && hi > lo, ylim(ax,[lo hi]); end
step = gaPrevField(cfg,'step',0);
if isfinite(step) && step > 0
    yl = ylim(ax); ticks = ceil(yl(1)/step)*step:step:floor(yl(2)/step)*step;
    if numel(ticks) >= 2 && numel(ticks) < 60, set(ax,'YTick',ticks); end
end
end

function s = gaPrevStars(p)
s=gaSignificanceStars(p);
end
% GA_ROI_PREVIEW_STANDALONE_END


function groupColors = assignGroupColorsWithMode(gNames, varargin)
% Robust group color assignment for ROI preview and exports.
% Accepts old and new call styles.

if nargin < 1 || isempty(gNames)
    groupColors = zeros(0,3);
    return;
end

if ischar(gNames)
    gNames = cellstr(gNames);
end

nG = numel(gNames);
palette = [ ...
    0.20 0.63 0.86; ... % blue / PACAP
    0.25 0.75 0.45; ... % green / Vehicle
    0.90 0.35 0.25; ... % red
    0.70 0.45 0.90; ... % purple
    0.95 0.70 0.25; ... % yellow
    0.20 0.75 0.75];    % cyan

groupColors = zeros(nG,3);
for i = 1:nG
    groupColors(i,:) = palette(1+mod(i-1,size(palette,1)),:);
end

S = struct();
for q = 1:numel(varargin)
    if isstruct(varargin{q})
        S = varargin{q};
    end
end

aGroup = gaText_cleanfix(gaFieldAny_cleanfix(S,{'tc_groupA','groupA','groupAName','plotGroupA','roiGroupA','selectedGroupA','selectedA','previewGroupA','statGroupA','metricGroupA','group1'}));
bGroup = gaText_cleanfix(gaFieldAny_cleanfix(S,{'tc_groupB','groupB','groupBName','plotGroupB','roiGroupB','selectedGroupB','selectedB','previewGroupB','statGroupB','metricGroupB','group2'}));
aColTxt = gaFieldAny_cleanfix(S,{'tc_colorA','tcColorA','colorA','groupColorA','plotColorA','lineColorA','roiColorA','groupAColor','colorNameA','lineColorAName'});
bColTxt = gaFieldAny_cleanfix(S,{'tc_colorB','tcColorB','colorB','groupColorB','plotColorB','lineColorB','roiColorB','groupBColor','colorNameB','lineColorBName'});

% Also support direct call style: assignGroupColorsWithMode(gNames,A,B,colorA,colorB)
colorCandidates = {};
for q = 1:numel(varargin)
    v = varargin{q};
    if isstruct(v)
        continue;
    end
    s = gaText_cleanfix(v);
    if isempty(s)
        if isnumeric(v) && numel(v)==3
            colorCandidates{end+1} = v;
        end
        continue;
    end

    isGroupName = false;
    for gg = 1:nG
        if strcmpi(s,gaText_cleanfix(gNames{gg}))
            isGroupName = true;
            break;
        end
    end

    if isGroupName && isempty(aGroup)
        aGroup = s;
    elseif isGroupName && isempty(bGroup) && ~strcmpi(s,aGroup)
        bGroup = s;
    else
        cTry = gaColor_cleanfix(v);
        if ~any(isnan(cTry))
            colorCandidates{end+1} = v;
        end
    end
end

if isempty(aGroup) && nG >= 1, aGroup = gaText_cleanfix(gNames{1}); end
if isempty(bGroup) && nG >= 2, bGroup = gaText_cleanfix(gNames{2}); end

aRGB = gaColor_cleanfix(aColTxt);
bRGB = gaColor_cleanfix(bColTxt);

if any(isnan(aRGB)) && numel(colorCandidates) >= 1
    aRGB = gaColor_cleanfix(colorCandidates{1});
end
if any(isnan(bRGB)) && numel(colorCandidates) >= 2
    bRGB = gaColor_cleanfix(colorCandidates{2});
end

if any(isnan(aRGB)), aRGB = gaColor_cleanfix(aGroup); end
if any(isnan(bRGB)), bRGB = gaColor_cleanfix(bGroup); end

if any(isnan(aRGB)), aRGB = palette(1,:); end
if any(isnan(bRGB)), bRGB = palette(2,:); end

for i = 1:nG
    gi = gaText_cleanfix(gNames{i});
    if ~isempty(aGroup) && strcmpi(gi,aGroup)
        groupColors(i,:) = aRGB;
    elseif ~isempty(bGroup) && strcmpi(gi,bGroup)
        groupColors(i,:) = bRGB;
    else
        guess = gaColor_cleanfix(gi);
        if ~any(isnan(guess))
            groupColors(i,:) = guess;
        end
    end
end

groupColors = max(0,min(1,groupColors));
end

function v = gaFieldAny_cleanfix(S, fields)
v = [];
if ~isstruct(S), return; end
for k = 1:numel(fields)
    f = fields{k};
    if isfield(S,f) && ~isempty(S.(f))
        v = S.(f);
        if iscell(v) && ~isempty(v)
            v = v{1};
        end
        return;
    end
end
end

function s = gaText_cleanfix(v)
s = '';
if isempty(v), return; end
if iscell(v) && ~isempty(v), v = v{1}; end
if isnumeric(v), return; end
try
    s = strtrim(char(v));
catch
    s = '';
end
end

function rgb = gaColor_cleanfix(v)
rgb = [NaN NaN NaN];
if isempty(v), return; end

if isnumeric(v) && numel(v) == 3
    rgb = double(v(:)');
    if max(rgb) > 1, rgb = rgb ./ 255; end
    return;
end

s = lower(gaText_cleanfix(v));
if isempty(s), return; end
s = strrep(s,'_',' ');
s = strrep(s,'-',' ');
s = strtrim(s);

if ~isempty(strfind(s,'pacap')) || ~isempty(strfind(s,'blue')) || strcmp(s,'conda') || strcmp(s,'condition a') || strcmp(s,'a')
    rgb = [0.20 0.63 0.86]; return;
end
if ~isempty(strfind(s,'vehicle')) || ~isempty(strfind(s,'green')) || strcmp(s,'condb') || strcmp(s,'condition b') || strcmp(s,'b')
    rgb = [0.25 0.75 0.45]; return;
end
if ~isempty(strfind(s,'red')) || ~isempty(strfind(s,'orange')) || ~isempty(strfind(s,'salmon'))
    rgb = [0.90 0.35 0.25]; return;
end
if ~isempty(strfind(s,'purple')) || ~isempty(strfind(s,'violet'))
    rgb = [0.70 0.45 0.90]; return;
end
if ~isempty(strfind(s,'yellow')) || ~isempty(strfind(s,'gold'))
    rgb = [0.95 0.70 0.25]; return;
end
if ~isempty(strfind(s,'cyan')) || ~isempty(strfind(s,'turquoise'))
    rgb = [0.20 0.75 0.75]; return;
end
if ~isempty(strfind(s,'black'))
    rgb = [0 0 0]; return;
end
if ~isempty(strfind(s,'white'))
    rgb = [1 1 1]; return;
end
if ~isempty(strfind(s,'gray')) || ~isempty(strfind(s,'grey'))
    rgb = [0.5 0.5 0.5]; return;
end
end


function key = makeAuditMatchKey(row)
% GA_EXCEL_AUDIT_MATCHKEY_FIX_20260504
% Robust row key used by Excel export / outlier audit matching.
key = '';
try
    sid = localAuditCellToStr(row,2);
    grp = localAuditCellToStr(row,3);
    cnd = localAuditCellToStr(row,4);
    pid = localAuditCellToStr(row,5);
    files=cellfun(@(j)localAuditCellToStr(row,j),num2cell(6:8),'UniformOutput',false);
    key = lower(strtrim(strjoin([{sid,grp,cnd,pid},files],'|')));
catch
    key = '';
end

    function s = localAuditCellToStr(C,j)
        s = '';
        try
            if iscell(C)
                v = C{1,j};
            else
                v = C(1,j);
            end
            if isstring(v)
                s = strtrim(char(v));
            elseif ischar(v)
                s = strtrim(v);
            elseif isnumeric(v)
                if isempty(v) || ~isfinite(v(1))
                    s = '';
                else
                    s = strtrim(num2str(v(1)));
                end
            elseif islogical(v)
                s = char(string(logical(v(1))));
            else
                try
                    s = strtrim(char(v));
                catch
                    s = '';
                end
            end
        catch
            s = '';
        end
    end
end


function [d,info] = pairedMetricDifferences(values,groups,T,names)
% Repair legacy automatic IDs before matching; custom PairIDs take priority.
[T,updatedRows]=gaSyncAnimalPairIDs(T);
keys=cell(size(values));
for i=1:numel(values)
    keys{i}=lower(strtrimSafe(T{i,5}));
    if isempty(keys{i}), keys{i}=lower(strtrimSafe(T{i,2})); end
end
ids=unique(keys,'stable'); d=[];
info=struct('keys',{{}},'rows',zeros(0,2),'unmatchedKeys',{{}},'nPairs',0, ...
    'updatedPairIDRows',updatedRows);
for k=1:numel(ids)
    if isempty(ids{k}), continue; end
    a=find(strcmp(keys,ids{k}) & strcmpi(groups,names{1}));
    b=find(strcmp(keys,ids{k}) & strcmpi(groups,names{2}));
    if numel(a)>1 || numel(b)>1
        error('GroupAnalysis:Pairing','Multiple rows for pair "%s" in one group. Use one independent value per animal or assign explicit unique PairIDs.',ids{k});
    end
    if isempty(a)||isempty(b)||~isfinite(values(a))||~isfinite(values(b))
        info.unmatchedKeys{end+1}=ids{k}; continue;
    end
    d(end+1,1)=values(a)-values(b); %#ok<AGROW>
    info.keys{end+1}=ids{k}; info.rows(end+1,:)=[a b];
end
info.nPairs=numel(d);
if numel(d)<2
    error('GroupAnalysis:Pairing','At least two complete matched pairs are needed. Set matching PairIDs (or Animal IDs) in the two groups.');
end
end

function catalog = roiAnimalCatalog(T)
catalog=struct('keys',{{}},'labels',{{}},'rowKeys',{{}});
if isempty(T), return; end
for i=1:size(T,1)
    label=strtrimSafe(T{i,2}); key=lower(label);
    if isempty(key)
        % Unnamed recordings must not all be treated as the same animal.
        key=['recording|' strtrimSafe(T{i,6}) '|' strtrimSafe(T{i,7})];
        if strcmp(key,'recording||'), key=sprintf('unnamed row %d',i); end
        label=sprintf('Unnamed recording %d',i);
    end
    catalog.rowKeys{i,1}=key;
    if ~any(strcmp(catalog.keys,key))
        catalog.keys{end+1}=key; catalog.labels{end+1}=label;
    end
end
end

function [allY,handles,labels] = drawROITimecourseCurves(ax,R,S,colors,lineWidth,shadeAlpha)
% Display choices never alter the group mean, plateau values or statistics.
allY=[]; handles=gobjects(0); labels={};
view=gaPrevField(S,'tc_timecourseView','Group mean');
band=gaPrevField(S,'tc_errorBand','SEM');
if ~gaPrevField(S,'tc_showSEM',true), band='None'; end
showGroups=~strcmpi(view,'Animals only');
showAnimals=~strcmpi(view,'Group mean');
t=double(R.tMin(:)');
unit=gaPrevField(S,'roiTimeUnit','min');displayT=gaTimeUnits('fromMinutes',t,unit);
if isempty(colors)
    colors=zeros(numel(R.group),3);
    for g=1:numel(R.group), colors(g,:)=gaPrevGroupColor(R,R.group(g).name,g); end
end
if showGroups
    for g=1:numel(R.group)
        y=double(R.group(g).mean(:)'); e=double(R.group(g).sem(:)');
        if strcmpi(band,'SD')
            if isfield(R.group,'sd')
                e=double(R.group(g).sd(:)');
            elseif isfield(R.group,'nPerTime')
                e=e.*sqrt(R.group(g).nPerTime);
            else
                e=e*sqrt(R.group(g).n);
            end
        end
        if gaPrevField(S,'tc_previewSmooth',false)
            dt=median(diff(t))*60; win=gaPrevField(S,'tc_previewSmoothWinSec',60);
            y=gaPrevSmooth(y,dt,win); e=gaPrevSmooth(e,dt,win);
        end
        if ~strcmpi(band,'None') && numel(e)==numel(y)
            hp=drawSEM(ax,displayT,y,e,colors(g,:),shadeAlpha);
            if ~isempty(hp)&&isgraphics(hp), set(hp,'Tag',['GroupROI_' upper(band)]); end
            allY=[allY y+e y-e]; %#ok<AGROW>
        end
        label=sprintf('%s (n=%d)',gaPrevDisplayName(R,g),R.group(g).n);
        handles(end+1)=plot(ax,displayT,y,'Color',colors(g,:),'LineWidth',lineWidth, ...
            'DisplayName',label,'Tag','GroupROI_GroupMean');
        labels{end+1}=label; allY=[allY y]; %#ok<AGROW>
    end
end
if showAnimals && isfield(R,'subjectTimecourses') && isfield(R,'subjectTimeMin')
    cat=roiAnimalCatalog(R.subjTable);
    selected=gaPrevField(S,'tc_selectedAnimalKeys',{});
    condition=gaPrevField(S,'tc_animalCondition','Both conditions');
    palette=lines(max(1,numel(cat.keys)));
    styles={'-','--',':','-.'};
    for i=1:numel(R.subjectTimecourses)
        key=cat.rowKeys{i};
        if ~isempty(selected)&&~any(strcmp(selected,key)), continue; end
        rowCondition=strtrimSafe(R.subjTable{i,4});
        if isempty(rowCondition),rowCondition=mapConditionFromGroup(S,R.subjTable{i,3});end
        if ~roiAnimalConditionMatches(rowCondition,condition),continue;end
        animal=find(strcmp(cat.keys,key),1);
        g=find(strcmpi(R.groupNames,strtrimSafe(R.subjTable{i,3})),1);
        if isempty(g), g=1; end
        ti=double(R.subjectTimeMin{i}(:)'); yi=double(R.subjectTimecourses{i}(:)');
        if gaPrevField(S,'tc_previewSmooth',false)
            yi=gaPrevSmooth(yi,median(diff(ti))*60,gaPrevField(S,'tc_previewSmoothWinSec',60));
        end
        label=sprintf('%s | %s',cat.labels{animal},gaPrevDisplayName(R,g));
        duplicates=strcmp(cat.rowKeys,key)&strcmpi(R.subjTable(:,3),R.subjTable{i,3});
        if sum(duplicates)>1
            [~,base,ext]=fileparts(strtrimSafe(R.subjTable{i,7}));
            label=sprintf('%s | %s%s [row %d]',label,base,ext,i);
        end
        col=palette(animal,:);
        if showGroups, col=.6*col+.4*get(ax,'Color'); end
        info=struct('row',i,'animalKey',key,'roiFile',R.subjTable{i,7}, ...
            'condition',rowCondition, ...
            'metric',R.metricVals(i),'selectedWindowMin',R.selectedPlateauWindowsMin(i,:));
        handles(end+1)=plot(ax,gaTimeUnits('fromMinutes',ti,unit),yi,'Color',col,'LineWidth',max(1,.55*lineWidth), ...
            'LineStyle',styles{1+mod(g-1,numel(styles))},'DisplayName',label, ...
            'Tag','GroupROI_AnimalTrace','UserData',info);
        labels{end+1}=label; allY=[allY yi]; %#ok<AGROW>
    end
end
setappdata(ax,'GroupROI_ErrorBand',band);
setappdata(ax,'GroupROI_AnimalCondition',gaPrevField(S,'tc_animalCondition','Both conditions'));
end

function matches=roiAnimalConditionMatches(rowCondition,selection)
% Explicit row conditions take precedence over the fallback group mapping.
normalize=@(value)lower(regexprep(strtrimSafe(value),'[^a-zA-Z0-9]',''));
selected=normalize(selection);actual=normalize(rowCondition);
if isempty(selected)||any(strcmp(selected,{'bothconditions','allconditions','all','both'}))
    matches=true;return;
end
a={'a','conda','conditiona','conditionaonly'};
b={'b','condb','conditionb','conditionbonly'};
if any(strcmp(selected,a)),matches=any(strcmp(actual,a));
elseif any(strcmp(selected,b)),matches=any(strcmp(actual,b));
else,matches=strcmp(actual,selected);end
end
