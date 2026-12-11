function fig = play_fusi_video_final( ...
    I, I_interp, PSC, bg, par, fps, maxFPS, TR, Tmax, baseline, ...
    loadedMask, loadedMaskIsInclude, nVols, applyRejection, QC, fileLabel, sliceIdx)

% =========================================================
% fUSI Video GUI (MATLAB 2023b)
% GUI-cleaned version
% ASCII only
% =========================================================

deConfUSIon_setup();
disp('fps ='); disp(fps);
disp('maxFPS ='); disp(maxFPS);

% ---- defaults ----
if ~isfield(par,'interpol') || isempty(par.interpol) || ~isfinite(par.interpol) || par.interpol < 1
    par.interpol = 1;
end

if isempty(I_interp)
    I_interp = I;
end

% Set the requested initial display range directly. The former fallback
% sorted the entire 3D time series twice for percentiles that were then
% immediately overwritten by this range (several GB for a matrix scan).
if isfield(par,'standardCaxis') && numel(par.standardCaxis) == 2
    par.previewCaxis = double(par.standardCaxis(:)).';
else
    par.previewCaxis = [0 100];
end

% ---------------- DIMENSIONS (PSC) ----------------
bgDefaultFull = bg;
ndPSC = ndims(PSC);

switch ndPSC
    case 4
        [ny, nx, nZ, nFrames] = size(PSC);
    case 3
        [ny, nx, nFrames] = size(PSC);
        nZ = 1;
    case 2
        [ny, nx] = size(PSC);
        nZ = 1;
        nFrames = 1;
    otherwise
        error('PSC must be 2D, 3D or 4D.');
end

if nargin < 17 || isempty(sliceIdx) || ~isfinite(sliceIdx)
    if nZ > 1
        sliceIdx = round(nZ/2);
    else
        sliceIdx = 1;
    end
end
sliceIdx = max(1, min(nZ, round(sliceIdx)));

% =========================================================
% UNDERLAY STATE
% =========================================================
underSrc = 1;
underSrcLabel = 'Default(bg)';
bgMeanFull   = [];
bgMedianFull = [];
bgMaxFull    = [];
bgP90Full    = [];
bgFirstFull  = [];
bgFirstNFull = [];
underlayFirstN = 10;   % <- Mean first N volume count
bgFileFull   = [];

% native/original snapshots (used by atlas warp + reset)
origI             = I;
origI_interp      = I_interp;
origPSC           = PSC;
localBaselineReset=baseline;
if isfield(baseline,'localBaseline'),localBaselineReset=baseline.localBaseline;end
origBgDefaultFull = bgDefaultFull;

% atlas state (SCM-style)
state = struct();
state.scanSequence=[];
videoSequencePlan=[];sequenceStarted=false;videoExporting=false;
state.videoUnderlayKey='';
state.currentROIMapping=[];state.retainedUnderlay=[];state.originalScanKey='';
if isfield(par,'scanSequence')||~(isfield(par,'videoInputIsPSC')&&par.videoInputIsPSC)
    state.scanSequence=fusiScanSequence('init',par,origI,TR,fileLabel);
    state.originalScanKey=state.scanSequence.originalKey;
end
state.physicalScale=true;state.sharpPixels=true;
playbackUnderlayCache=[];
playbackUnderlaySlice=0;
displayGeometryKey=[];
state.isAtlasWarped      = false;
state.atlasTransformFile = '';
state.lastAtlasTransformFile = '';

% Step-motor atlas warp metadata
state.isStepMotorAtlasWarped = false;
state.stepMotorAtlasFolder = '';
state.stepMotorAtlasTransformFiles = {};
state.stepMotorAtlasSourceIdx = [];
state.stepMotorAtlasAtlasIdx = [];

% 2D affine direction setting
state.atlas2DWarpDirection = 'ask';
state.isColorUnderlay = false;
state.defaultUnderlayProcessed = false;
if (nZ == 1) && ndims(bgDefaultFull) == 3 && size(bgDefaultFull,3) == 3
    state.isColorUnderlay = true;   % true RGB image for single-slice data
elseif ndims(bgDefaultFull) == 4 && size(bgDefaultFull,3) == 3
    state.isColorUnderlay = true;   % RGB stack [Y X 3 Z]
end
state.regionLabelUnderlay = [];
state.regionColorLUT      = [];
state.regionInfo          = struct();
state.atlasDisplay3D=[];

uState.mode       = 3;
uState.brightness = -0.04;
uState.contrast   = 1.10;
uState.gamma      = 0.95;

MAX_CONSIZE = 300;
MAX_CONLEV  = 500;
uState.conectSize = 18;
uState.conectLev  = 35;

% =========================================================
% OVERLAY STATE
% =========================================================
Nc = 256;
cmapNames = { ...
    'blackbdy_iso', ...
    'winter_brain_fsl', ...
    'signed_blackbdy_winter', ...
    'hot','parula','turbo','jet','gray','bone','copper','pink', ...
    'viridis','plasma','magma','inferno'};

overlayCmapName = 'blackbdy_iso';
overlaySignMode = 1;      % 1=positive only, 2=negative only, 3=positive+negative
overlayPrevSignMode = 1;  % for SCM-like auto colormap switching
mapA = getCmap(overlayCmapName, Nc);

% The controls use this fixed initial range; do not sort the full movie for
% suggested thresholds that would immediately be overwritten.
tmpThrMin = 0;
tmpThrMax = 100;

alphaModEnable = true;
alphaPct  = 100;
modMinAbs = -20;
modMaxAbs = 20;      % <- change from 100 to 30

% DECONF_STD_VIDEO_ALPHA_SIGN_V71
try
    if isfield(par,'standardSignMode') && ~isempty(par.standardSignMode)
        overlaySignMode = max(1,min(3,round(double(par.standardSignMode))));
        overlayPrevSignMode = overlaySignMode;
        if overlaySignMode == 3, overlayCmapName = 'signed_blackbdy_winter'; mapA = getCmap(overlayCmapName, Nc); end
    end
    if isfield(par,'standardAlphaModEnable') && ~isempty(par.standardAlphaModEnable), alphaModEnable = logical(par.standardAlphaModEnable); end
    if isfield(par,'standardAlphaPct') && ~isempty(par.standardAlphaPct), alphaPct = double(par.standardAlphaPct); end
    if isfield(par,'standardModMinAbs') && ~isempty(par.standardModMinAbs), modMinAbs = double(par.standardModMinAbs); end
    if isfield(par,'standardModMaxAbs') && ~isempty(par.standardModMaxAbs), modMaxAbs = double(par.standardModMaxAbs); end
catch
end

% DECONF_STD_VIDEO_ALPHA_SIGN_V61
try
    if isfield(par,'standardSignMode') && ~isempty(par.standardSignMode)
        overlaySignMode = max(1,min(3,round(double(par.standardSignMode))));
        overlayPrevSignMode = overlaySignMode;
        if overlaySignMode == 3
            overlayCmapName = 'signed_blackbdy_winter';
            mapA = getCmap(overlayCmapName, Nc);
        end
    end
    if isfield(par,'standardAlphaModEnable') && ~isempty(par.standardAlphaModEnable), alphaModEnable = logical(par.standardAlphaModEnable); end
    if isfield(par,'standardAlphaPct') && ~isempty(par.standardAlphaPct), alphaPct = double(par.standardAlphaPct); end
    if isfield(par,'standardModMinAbs') && ~isempty(par.standardModMinAbs), modMinAbs = double(par.standardModMinAbs); end
    if isfield(par,'standardModMaxAbs') && ~isempty(par.standardModMaxAbs), modMaxAbs = double(par.standardModMaxAbs); end
catch
end

maskThreshold = 0;

overlaySmoothSigma = 1.0;   % <- change from 0 to 1.0
overlaySmoothMax   = 5;

% =========================================================
% MASK STATE
% =========================================================
mask = false(ny, nx, nZ, nVols);
maskIsInclude = true;
statusLine = '';

if exist('loadedMask','var') && ~isempty(loadedMask)
    try
        [mask, maskIsInclude, bgDefaultFull, statusLine, state.defaultUnderlayProcessed] = normalizeMaskInputForVideo( ...
            loadedMask, loadedMaskIsInclude, bgDefaultFull, ...
            ny, nx, nZ, nVols, sliceIdx);
    catch ME
        mask = false(ny, nx, nZ, nVols);
        maskIsInclude = true;
        statusLine = ['Initial mask load failed: ' ME.message];
    end
end
origMask = mask;
origMaskIsInclude = maskIsInclude;
origBgDefaultFull = bgDefaultFull;
origUnderlayProcessed = state.defaultUnderlayProcessed;

if ndims(bgDefaultFull) == 3 && size(bgDefaultFull,3) == 3
    state.isColorUnderlay = true;
end
volume  = 1;
frame   = 1;
playing = false;

applyToAllFrames = true;
editorMode = false;
viewMaskedOnly = false;

brushRadius = 12;
maskAlpha   = 0.35;
maskColor   = [1 1 1];

fillWindowR     = 18;
fillSigmaFactor = 1.8;
fillMaxPixels   = 300000;

mouseIsDown = false;
paintMode   = '';
lastMouseXY = [NaN NaN];

% =========================================================
% FIGURE
% =========================================================
scr = get(0,'ScreenSize');
figW = min(max(1720, round(scr(3)*0.93)), scr(3)-40);
figH = min(max(980,  round(scr(4)*0.90)), scr(4)-80);
x0 = max(20, round((scr(3)-figW)/2));
y0 = max(40, round((scr(4)-figH)/2));

fig = figure('Color','k', ...
    'Position',[x0 y0 figW figH], ...
    'Name','fUSI Video Analysis', ...
    'NumberTitle','off', ...
    'MenuBar','none', ...
    'ToolBar','none');
% HUMoR_FORCE_FULLSCREEN_PATCH32
try, deConfUSIon_utils('deConfUSIon_force_fullscreen_fig',fig); catch, end


set(fig,'DefaultUicontrolFontName','Arial');
set(fig,'DefaultUicontrolFontSize',13);
set(fig,'CloseRequestFcn',@onCloseVideo,'DeleteFcn',@disposeVideoTimer);

try
    delete(findall(fig,'Type','ColorBar'));
catch
end

% =========================================================
% MAIN AXES + COLORBAR
% =========================================================
ax = axes('Parent',fig,'Units','pixels');
axis(ax,'off','image');
img = image(ax, zeros(ny, nx, 3, 'single'));
set(ax,'HitTest','on');
set(img,'HitTest','off');

txtSliceAx = text(ax, 0.99, 0.02, '', ...
    'Units','normalized', ...
    'Color',[0.80 0.90 1.00], ...
    'FontSize',13, ...
    'FontWeight','bold', ...
    'HorizontalAlignment','right', ...
    'VerticalAlignment','bottom', ...
    'Interpreter','none');

txtSliceTop = uicontrol(fig,'Style','text','Units','pixels', ...
    'String', sliceString(sliceIdx,nZ), ...
    'ForegroundColor',[0.85 0.90 1.00], ...
    'BackgroundColor','k', ...
    'FontSize',13,'FontWeight','bold', ...
    'HorizontalAlignment','left');

txtTitle = uicontrol(fig,'Style','text','Units','pixels', ...
    'String', safeStr(fileLabel), ...
    'ForegroundColor',[0.95 0.95 0.95], ...
    'BackgroundColor','k', ...
    'FontSize',15,'FontWeight','bold', ...
    'HorizontalAlignment','center');

hVideoInfo = uicontrol(fig,'Style','text','Units','pixels', ...
    'Tag','VideoSequenceInfo', ...
    'ForegroundColor','w', ...
    'BackgroundColor','k', ...
    'FontName','Arial', ...
    'FontSize',13, ...
    'HorizontalAlignment','left');

try
    colormap(ax, mapA);
catch
end
caxis(ax, par.previewCaxis);
cbar = colorbar(ax);
set(cbar,'Color','w','FontSize',12);
cbar.Label.String = '';   % remove vertical label
set(cbar,'Limits',par.previewCaxis);

title(cbar,'Change (%)', ...
    'Color','w', ...
    'FontSize',11, ...
    'FontWeight','bold');

btnColorbarRange = uicontrol(fig,'Style','pushbutton','Units','pixels', ...
    'String','Color Bar Range', ...
    'FontWeight','bold', ...
    'FontSize',12, ...
    'Callback',@setColorbarRange);

footer = uicontrol(fig,'Style','text','Units','pixels', ...
    'String','fUSI Video Analysis - deConfUSIon - MPI Biological Cybernetics', ...
    'ForegroundColor',[0.7 0.7 0.7], ...
    'BackgroundColor','k', ...
    'HorizontalAlignment','left', ...
    'FontName','Arial','FontSize',11);

% =========================================================
% RIGHT PANEL WITH TABS
% =========================================================
uiFontName = 'Arial';
uiFontSize = 13;

rightM = 28;
panelW = 570;

btnW  = 150;
btnH  = 48;
gapX  = 14;
gapY  = 14;

row1Y = 20;
row2Y = row1Y + btnH + gapY;

topM = 20;

controlsPanel = uipanel('Parent',fig,'Title','Controls', ...
    'Units','pixels', ...
    'BackgroundColor',[0.10 0.10 0.10], ...
    'ForegroundColor','w', ...
    'FontSize',15,'FontWeight','bold', ...
    'BorderType','line', ...
    'HighlightColor',[0.65 0.65 0.65], ...
    'ShadowColor',[0.65 0.65 0.65]);

tabBarH = 34;

tabBar = uipanel('Parent',controlsPanel,'Units','pixels', ...
    'BackgroundColor',[0.10 0.10 0.10], ...
    'BorderType','none');

contentFrame = uipanel('Parent',controlsPanel,'Units','pixels', ...
    'BackgroundColor',[0.08 0.08 0.08], ...
    'BorderType','line', ...
    'HighlightColor',[0.70 0.70 0.70], ...
    'ShadowColor',[0.70 0.70 0.70]);

btnTabVideo = uicontrol(tabBar,'Style','togglebutton','String','Video / Mask', ...
    'Units','pixels', ...
    'Callback',@(~,~)switchTab('video'), ...
    'BackgroundColor',[0.18 0.18 0.18], ...
    'ForegroundColor','w', ...
    'FontSize',13,'FontWeight','bold', ...
    'Value',1);

btnTabUnder = uicontrol(tabBar,'Style','togglebutton','String','Underlay', ...
    'Units','pixels', ...
    'Callback',@(~,~)switchTab('underlay'), ...
    'BackgroundColor',[0.10 0.10 0.10], ...
    'ForegroundColor','w', ...
    'FontSize',13,'FontWeight','bold', ...
    'Value',0);

btnTabOverlay = uicontrol(tabBar,'Style','togglebutton','String','Overlay', ...
    'Units','pixels', ...
    'Callback',@(~,~)switchTab('overlay'), ...
    'BackgroundColor',[0.10 0.10 0.10], ...
    'ForegroundColor','w', ...
    'FontSize',13,'FontWeight','bold', ...
    'Value',0);

pVideo = uipanel('Parent',contentFrame,'Units','pixels','BorderType','none', ...
    'BackgroundColor',[0.08 0.08 0.08], 'Visible','on');
pUnder = uipanel('Parent',contentFrame,'Units','pixels','BorderType','none', ...
    'BackgroundColor',[0.08 0.08 0.08], 'Visible','off');
pOverlay = uipanel('Parent',contentFrame,'Units','pixels','BorderType','none', ...
    'BackgroundColor',[0.08 0.08 0.08], 'Visible','off');

pad = 16;
rowHc = 38;
sliderH = 22;

mkLbl = @(pp,s) uicontrol(pp,'Style','text','String',s,'Units','pixels', ...
    'ForegroundColor','w','BackgroundColor',[0.08 0.08 0.08], ...
    'HorizontalAlignment','left', ...
    'FontName',uiFontName,'FontSize',uiFontSize,'FontWeight','bold');

mkLblImp = @(pp,s) uicontrol(pp,'Style','text','String',s,'Units','pixels', ...
    'ForegroundColor',[1.00 0.60 0.60],'BackgroundColor',[0.08 0.08 0.08], ...
    'HorizontalAlignment','left', ...
    'FontName',uiFontName,'FontSize',uiFontSize,'FontWeight','bold');

mkValBox = @(pp,s) uicontrol(pp,'Style','edit','String',s,'Units','pixels', ...
    'BackgroundColor',[0.18 0.18 0.18],'ForegroundColor','w', ...
    'HorizontalAlignment','center', ...
    'FontName',uiFontName,'FontSize',uiFontSize,'FontWeight','bold', ...
    'Enable','inactive');

mkEdit = @(pp,s,cbk) uicontrol(pp,'Style','edit','String',s,'Units','pixels', ...
    'BackgroundColor',[0.20 0.20 0.20],'ForegroundColor','w', ...
    'HorizontalAlignment','center', ...
    'FontName',uiFontName,'FontSize',uiFontSize, ...
    'Callback',cbk);

mkSlider = @(pp,minv,maxv,val,cbk) uicontrol(pp,'Style','slider','Units','pixels', ...
    'Min',minv,'Max',maxv,'Value',val,'Callback',cbk);

mkPopup = @(pp,choices,val,cbk) uicontrol(pp,'Style','popupmenu','String',choices,'Value',val, ...
    'Units','pixels','Callback',cbk, ...
    'BackgroundColor',[0.20 0.20 0.20],'ForegroundColor','w', ...
    'FontName',uiFontName,'FontSize',uiFontSize);

mkChk = @(pp,s,val,cbk) uicontrol(pp,'Style','checkbox','String',s,'Value',val, ...
    'Units','pixels','Callback',cbk, ...
    'BackgroundColor',[0.08 0.08 0.08],'ForegroundColor','w', ...
    'FontName',uiFontName,'FontSize',uiFontSize,'FontWeight','bold');

mkBtn = @(pp,lbl,cbk,bgcol,fs) uicontrol(pp,'Style','pushbutton','String',lbl, ...
    'Units','pixels','Callback',cbk, ...
    'BackgroundColor',bgcol,'ForegroundColor','w', ...
    'FontName',uiFontName,'FontSize',fs,'FontWeight','bold');

% -----------------------------
% VIDEO / MASK TAB
% -----------------------------
lblFPS   = mkLbl(pVideo,'FPS');
slFPS    = mkSlider(pVideo,1,maxFPS,fps,@fpsSliderChanged);
set(slFPS,'Tag','VideoFPS');
txtFPS   = mkValBox(pVideo,sprintf('%d',fps));

lblVol   = mkLbl(pVideo,'Volume');
slVol    = mkSlider(pVideo,1,nVols,1,@volSliderChanged);set(slVol,'Tag','FUSIVideoVolume');
txtVol   = mkValBox(pVideo,sprintf('%d / %d',1,nVols));

lblEditor = mkLbl(pVideo,'Editor');
tglEditor = uicontrol(pVideo,'Style','togglebutton','String','Editor OFF', ...
    'Units','pixels','Callback',@toggleEditor, ...
    'BackgroundColor',[0.20 0.20 0.20],'ForegroundColor','w', ...
    'FontName',uiFontName,'FontSize',uiFontSize,'FontWeight','bold','Value',0);

lblView = mkLbl(pVideo,'View');
tglView = uicontrol(pVideo,'Style','togglebutton','String','VIEW: FULL', ...
    'Units','pixels','Callback',@toggleViewMasked, ...
    'BackgroundColor',[0.20 0.20 0.20],'ForegroundColor','w', ...
    'FontName',uiFontName,'FontSize',uiFontSize,'FontWeight','bold','Value',0);

popIncExc = mkPopup(pVideo,{'Include','Exclude'},1,@setIncludeExclude);

lblAuto = mkLbl(pVideo,'Frames');
tglApplyAll = uicontrol(pVideo,'Style','togglebutton','String','ALL FRAMES', ...
    'Units','pixels','Callback',@toggleApplyAll, ...
    'BackgroundColor',[0.20 0.20 0.20],'ForegroundColor','w', ...
    'FontName',uiFontName,'FontSize',uiFontSize,'FontWeight','bold','Value',1);

lblBrush = mkLbl(pVideo,'Brush radius (px)');
slBrush  = mkSlider(pVideo,1,60,brushRadius,@brushSliderChanged);
txtBrush = mkValBox(pVideo,sprintf('%d',brushRadius));

lblMaskA = mkLbl(pVideo,'Mask overlay alpha');
slMaskA  = mkSlider(pVideo,0,1,maskAlpha,@maskAlphaSliderChanged);
txtMaskA = mkValBox(pVideo,sprintf('%.2f',maskAlpha));

btnColor = mkBtn(pVideo,'Color...',@pickColor,[0.20 0.20 0.20],13);
btnFill  = mkBtn(pVideo,'Fill (F)',@fillRegion,[0.20 0.20 0.20],13);
btnClear = mkBtn(pVideo,'Clear mask',@clearMaskAll,[0.35 0.20 0.20],13);

btnApplyAllMask = mkBtn(pVideo,'Copy mask: all frames',@applyMaskToAllFrames,[0.20 0.45 0.25],13);
set(btnApplyAllMask,'Tag','VideoMaskAllFrames');
btnApplyAllSlices = mkBtn(pVideo,'Copy mask: all slices + frames',@applyMaskToAllSlices,[0.20 0.45 0.25],13);
set(btnApplyAllSlices,'Tag','VideoMaskAllSlices');
btnLoadMask = mkBtn(pVideo,'Load mask / bundle',@loadMaskBundleCB,[0.45 0.28 0.70],13);
btnSaveMask = mkBtn(pVideo,'Save mask (.mat)',@saveMaskMat,[0.10 0.35 0.95],13);
btnSaveInterp = mkBtn(pVideo,'Save interpolated data (.mat)',@saveInterpolatedMat,[0.15 0.65 0.55],13);

% -----------------------------
% UNDERLAY TAB
% -----------------------------
lblUSrc = mkLbl(pUnder,'Underlay source');
popUSrc = mkPopup(pUnder,{'1) Default(bg)','2) Mean(I)','3) Median(I) robust','4) Max(I) sharp','5) P90(I) sharp','6) First vol','7) Mean first N'},underSrc,@underSrcChanged);

lblUMode = mkLbl(pUnder,'Underlay mode');
popUMode = mkPopup(pUnder,{'1) Legacy(mat2gray)','2) Robust(1-99%)','3) Video robust(0.5-99.5%)','4) Vessel enhance'},uState.mode,@underModeChanged);
lblAtlasChoice=mkLbl(pUnder,'Atlas underlay');
popAtlasChoice=mkPopup(pUnder,{'Load a saved atlas underlay first'},1,@atlasUnderlayChoiceCB);
set(popAtlasChoice,'Tag','AtlasUnderlayChoice','Enable','off');
cbRegionLabels=uicontrol(pUnder,'Style','checkbox','String','Region abbreviations','Value',0, ...
    'ForegroundColor','w','BackgroundColor',[.08 .08 .08],'FontSize',12, ...
    'Tag','AtlasRegionLabelsToggle','Callback',@updateRegionLabels);
btnRegionList=mkBtn(pUnder,'Region list',@showRegionList,[.20 .38 .62],12);
set(btnRegionList,'Tag','AtlasRegionListButton');
lblRegionScheme=mkLbl(pUnder,'Region colors');
popRegionScheme=mkPopup(pUnder,{'Atlas','Distinct','Pastel','Grayscale'},1,@regionAppearanceChanged);
set(popRegionScheme,'Tag','AtlasRegionColorScheme');
cbAtlasLines=uicontrol(pUnder,'Style','checkbox','String','Atlas region boundaries','Value',0, ...
    'ForegroundColor','w','BackgroundColor',[.08 .08 .08],'FontSize',12, ...
    'Tag','AtlasRegionLinesToggle','Callback',@updateRegionLabels);
state.regionScheme='Atlas';state.regionContext3D=[];
state.underlayRevision=0;state.renderedAtlasCache={};


lblBri = mkLbl(pUnder,'Brightness');
cbPhysicalScale=mkChk(pUnder,'Physical X/Y scale',1,@imageAppearanceChanged);set(cbPhysicalScale,'Tag','Video_PhysicalScale');
cbSharpPixels=mkChk(pUnder,'Sharp pixels',1,@imageAppearanceChanged);set(cbSharpPixels,'Tag','Video_SharpPixels');
slBri  = mkSlider(pUnder,-0.80,0.80,uState.brightness,@underSliderChanged);
txtBri = mkValBox(pUnder,sprintf('%.2f',uState.brightness));

lblCon = mkLbl(pUnder,'Contrast');
slCon  = mkSlider(pUnder,0.10,5.00,uState.contrast,@underSliderChanged);
txtCon = mkValBox(pUnder,sprintf('%.2f',uState.contrast));

lblGam = mkLbl(pUnder,'Gamma');
slGam  = mkSlider(pUnder,0.20,4.00,uState.gamma,@underSliderChanged);
txtGam = mkValBox(pUnder,sprintf('%.2f',uState.gamma));

lblVsz = mkLbl(pUnder,sprintf('Vessel conectSize (0-%d)',MAX_CONSIZE));
slVsz  = mkSlider(pUnder,0,MAX_CONSIZE,uState.conectSize,@underSliderChanged);
set(slVsz,'SliderStep',[1/max(1,MAX_CONSIZE) 10/max(1,MAX_CONSIZE)]);
txtVsz = mkValBox(pUnder,sprintf('%d',uState.conectSize));

lblVlv = mkLbl(pUnder,sprintf('Vessel conectLev (0-%d)',MAX_CONLEV));
slVlv  = mkSlider(pUnder,0,MAX_CONLEV,uState.conectLev,@underSliderChanged);
set(slVlv,'SliderStep',[1/max(1,MAX_CONLEV) 10/max(1,MAX_CONLEV)]);
txtVlv = mkValBox(pUnder,sprintf('%d',uState.conectLev));

btnLoadUnder   = mkBtn(pUnder,'LOAD NEW UNDERLAY',@loadNewUnderlayCB,[0.20 0.38 0.62],12);
btnLoadAtlas = mkBtn(pUnder,'LOAD ATLAS',@loadAtlasUnderlayFolderCB,[0.20 0.38 0.62],12);
setappdata(fig,'FUSILoadAtlas',@(path)loadAtlasUnderlayFolderCB([],[],path));
setappdata(fig,'FUSILoadUnderlay',@(file)loadNewUnderlayCB([],[],file));
setappdata(fig,'FUSIUnderlayData',@underlayData);
setappdata(fig,'FUSIWarpFunctionalToAtlas',@(varargin)warpFunctionalToAtlasCB([],[],varargin{:}));
setappdata(fig,'FUSISetSlice',@browseSlice);
btnLoadGAVideo = mkBtn(pUnder,'LOAD GA VIDEO BUNDLE',@loadGroupVideoBundleCB,[0.55 0.33 0.15],12);
btnWarpAtlas   = mkBtn(pUnder,'WARP FUNCTIONAL TO ATLAS',@warpFunctionalToAtlasCB,[0.20 0.38 0.62],12);
btnResetWarp   = mkBtn(pUnder,'RESET TO NATIVE',@resetWarpToNativeCB,[0.28 0.28 0.30],12);

% -----------------------------
% OVERLAY TAB
% -----------------------------
lblMap = mkLbl(pOverlay,'Colormap');
btnBaselineSource=mkBtn(pOverlay,'Baseline source...',@baselineSourceChanged,[0.25 0.40 0.65],13);
btnResetBaseline=mkBtn(pOverlay,'Reset local baseline',@resetLocalBaseline,[0.25 0.45 0.35],13);
set(btnResetBaseline,'Tag','VideoResetLocalBaseline','TooltipString','Restore this scan/animal''s previous local baseline window.');
set(btnBaselineSource,'Tag','VideoBaselineSource','TooltipString',fusiBaselineReference('label',baseline));
setappdata(fig,'FUSIGetBaselineState',@getBaselineState);
btnScans=mkBtn(pOverlay,'Scans / order...',@manageScanSequence,[.20 .38 .62],12);
set(btnScans,'Tag','VideoScanSequence','TooltipString','Add up to ten scans, choose saved preprocessing and set the sequence order.');
popOverlayScan=mkPopup(pOverlay,{'Overlay: current scan'},1,@overlayScanChanged);
set(popOverlayScan,'Tag','VideoOverlayScan','TooltipString','Select which scan supplies the video signal overlay; no time-course plot is shown here.');
cbSequenceMovie=mkChk(pOverlay,'Play included scans in order',false,@sequenceMovieChanged);
set(cbSequenceMovie,'Tag','VideoSequenceMovie','TooltipString','Play every included scan in Scans / order with fixed anatomy and scan labels. Save MP4 has its own scan and slice selector.');
lblSequenceUnderlay=mkLbl(pOverlay,'Fixed underlay scan');
popSequenceUnderlay=mkPopup(pOverlay,{'Keep current underlay'},1,@sequenceUnderlayChanged);
set(popSequenceUnderlay,'Tag','VideoSequenceUnderlay','TooltipString','Choose one scan''s Doppler anatomy for the whole sequence. A loaded atlas underlay and alignment remain fixed.');
setappdata(fig,'FUSIGetScanSequence',@getScanSequence);
setappdata(fig,'FUSIVideoPlayback',struct('get',@videoPlaybackInfo,'setFrame',@setVideoPlaybackFrame,'stop',@stopVideoPlayback,'isPlaying',@videoPlaybackActive));
idxMap = find(strcmp(cmapNames,overlayCmapName),1,'first');
if isempty(idxMap), idxMap = 1; end
popMap = mkPopup(pOverlay,cmapNames,idxMap,@overlayMapChanged);

lblRange = mkLblImp(pOverlay,'Display range (min max)');
edRange  = mkEdit(pOverlay,sprintf('%.6g %.6g',par.previewCaxis(1),par.previewCaxis(2)),@overlayRangeApply);
btnRange = mkBtn(pOverlay,'Apply range',@overlayRangeApply,[0.25 0.40 0.65],13);

lblSignMode = mkLblImp(pOverlay,'Signal sign display');
popSignMode = mkPopup(pOverlay, ...
    {'Positive only','Negative only','Positive + Negative'}, ...
    overlaySignMode, @overlaySignModeChanged);

lblThr = mkLblImp(pOverlay,'Threshold abs (%)');
slThr  = mkSlider(pOverlay,0,100,maskThreshold,@overlayThrSliderChanged);
edThr  = mkEdit(pOverlay,sprintf('%.3g',maskThreshold),@overlayThrEditChanged);

lblAlpha = mkLbl(pOverlay,'Overlay alpha (%)');
slAlpha  = mkSlider(pOverlay,0,100,alphaPct,@overlayAlphaSliderChanged);
txtAlpha = mkValBox(pOverlay,sprintf('%.0f',alphaPct));

lblSmooth = mkLblImp(pOverlay,'Spatial smoothing sigma');
slSmooth  = mkSlider(pOverlay,0,overlaySmoothMax,overlaySmoothSigma,@overlaySmoothSliderChanged);
edSmooth  = mkEdit(pOverlay,sprintf('%.2f',overlaySmoothSigma),@overlaySmoothEditChanged);

lblAlphaMod = mkLblImp(pOverlay,'Alpha modulation');
chkAlphaMod = mkChk(pOverlay,'Alpha modulate by abs(PSC)',double(alphaModEnable),@overlayAlphaModToggle);

lblModMin = mkLblImp(pOverlay,'Mod Min (abs %)');
edModMin  = mkEdit(pOverlay,sprintf('%.3g',modMinAbs),@overlayModMinEdit);

lblModMax = mkLblImp(pOverlay,'Mod Max (abs %)');
edModMax  = mkEdit(pOverlay,sprintf('%.3g',modMaxAbs),@overlayModMaxEdit);

updateOverlayEnable();
updateUnderlayEnable();

if maskIsInclude
    set(popIncExc,'Value',1);
else
    set(popIncExc,'Value',2);
end

% ---------------------------------------------------------
% Bottom buttons
% ---------------------------------------------------------
helpBtn = uicontrol(fig,'Style','pushbutton','String','HELP', ...
    'Units','pixels', ...
    'BackgroundColor',[0.25 0.40 0.65],'ForegroundColor','w', ...
    'FontName',uiFontName,'FontSize',13,'FontWeight','bold', ...
    'Callback',@showHelpDialog);

closeBtn = uicontrol(fig,'Style','pushbutton','String','CLOSE', ...
    'Units','pixels', ...
    'BackgroundColor',[0.65 0.25 0.25],'ForegroundColor','w', ...
    'FontName',uiFontName,'FontSize',13,'FontWeight','bold', ...
    'Callback',@(s,e) close(fig));

scmBtn = uicontrol(fig,'Style','pushbutton','String','Open SCM', ...
    'Units','pixels', ...
    'BackgroundColor',[0.25 0.55 0.35],'ForegroundColor','w', ...
    'FontName',uiFontName,'FontSize',13,'FontWeight','bold', ...
    'Callback',@openSCM);

playBtn = uicontrol(fig,'Style','togglebutton','String','Play', ...
    'Units','pixels', ...
    'BackgroundColor',[0.20 0.45 0.20],'ForegroundColor','w', ...
    'FontName',uiFontName,'FontSize',13,'FontWeight','bold', ...
    'Callback',@playPause);

replayBtn = uicontrol(fig,'Style','pushbutton','String','Replay', ...
    'Units','pixels', ...
    'BackgroundColor',[0.35 0.35 0.35],'ForegroundColor','w', ...
    'FontName',uiFontName,'FontSize',13,'FontWeight','bold', ...
    'Callback',@replayVid);

saveMP4Btn = uicontrol(fig,'Style','pushbutton','String','Save MP4', ...
    'Units','pixels', ...
    'BackgroundColor',[0.25 0.40 0.65],'ForegroundColor','w', ...
    'FontName',uiFontName,'FontSize',13,'FontWeight','bold', ...
    'Callback',@saveVideo);
if ~ispc&&~ismac
    set(saveMP4Btn,'String','Save AVI');
    set(cbSequenceMovie,'TooltipString','Play included scans in order. Save AVI has its own scan and slice selector.');
end

volume3DBtn = uicontrol(fig,'Style','pushbutton','String','3D brain / volume', ...
    'Units','pixels','Tag','Video3DVolume', ...
    'BackgroundColor',[0.20 0.40 0.58],'ForegroundColor','w', ...
    'FontName',uiFontName,'FontSize',13,'FontWeight','bold', ...
    'TooltipString','Render the acquired multi-slice volume; atlas registration is optional.', ...
    'Callback',@openVolume3D);
if nZ < 2, set(volume3DBtn,'Enable','off'); end
atlas3DBtn=uicontrol(fig,'Style','pushbutton','String','Allen brain atlas', ...
    'Units','pixels','Tag','VideoAllenAtlas','BackgroundColor',[.12 .45 .23], ...
    'ForegroundColor','w','FontName',uiFontName,'FontSize',13,'FontWeight','bold', ...
    'TooltipString','Open the complete reference brain without a scan or registration.', ...
    'Callback',@(~,~)fusiAtlasVolumeGUI());

set(fig,'WindowButtonDownFcn',@mouseDown);
set(fig,'WindowButtonUpFcn',@mouseUp);
set(fig,'WindowButtonMotionFcn',@mouseMoveVideo);
set(fig,'KeyPressFcn',@keyPressHandler);
set(fig,'WindowScrollWheelFcn',@mouseScrollSlice);
set(fig,'ResizeFcn',@(~,~)layoutUI());

refreshScanSequenceControls();layoutUI();
restoreAtlasDisplayContext();
render();

% =========================================================
% TIMER
% =========================================================
playTimer = timer('ExecutionMode','fixedSpacing', ...
    'Period',max(.001,round(1000/max(fps,0.1))/1000), 'BusyMode','drop','TimerFcn',@timerTick);

    function timerTick(~,~)
        if ~ishandle(fig) || ~playing
            return;
        end

        if get(cbSequenceMovie,'Value')
            try
                p=videoPlaybackInfo();
                if p.frame>=numel(p.frames),stopVideoPlayback();sequenceStarted=false;return;end
                setVideoPlaybackFrame(p.frame+1);return;
            catch ME
                stopVideoPlayback();statusLine=['Sequence playback stopped: ' ME.message];render();return;
            end
        end

        volume = volume + 1;
        if volume > nVols
            volume = nVols;
            playing = false;
            if ishandle(playBtn)
                set(playBtn,'Value',0,'String','Play');
            end
            stop(playTimer);
            render();
            return;
        end

        set(slVol,'Value',volume);
        frame = (volume - 1) * par.interpol + 1;
        frame = max(1, min(nFrames, round(frame)));
        render(true);
    end

% =========================================================
% TAB SWITCH
% =========================================================
    function switchTab(which)
        which = lower(char(which));

        if strcmp(which,'video')
            set(pVideo,'Visible','on');
            set(pUnder,'Visible','off');
            set(pOverlay,'Visible','off');

            set(btnTabVideo,'Value',1,'BackgroundColor',[0.18 0.18 0.18]);
            set(btnTabUnder,'Value',0,'BackgroundColor',[0.10 0.10 0.10]);
            set(btnTabOverlay,'Value',0,'BackgroundColor',[0.10 0.10 0.10]);

        elseif strcmp(which,'underlay')
            set(pVideo,'Visible','off');
            set(pUnder,'Visible','on');
            set(pOverlay,'Visible','off');

            set(btnTabVideo,'Value',0,'BackgroundColor',[0.10 0.10 0.10]);
            set(btnTabUnder,'Value',1,'BackgroundColor',[0.18 0.18 0.18]);
            set(btnTabOverlay,'Value',0,'BackgroundColor',[0.10 0.10 0.10]);

        else
            set(pVideo,'Visible','off');
            set(pUnder,'Visible','off');
            set(pOverlay,'Visible','on');

            set(btnTabVideo,'Value',0,'BackgroundColor',[0.10 0.10 0.10]);
            set(btnTabUnder,'Value',0,'BackgroundColor',[0.10 0.10 0.10]);
            set(btnTabOverlay,'Value',1,'BackgroundColor',[0.18 0.18 0.18]);
        end

        layoutUI();
    end

% =========================================================
% LAYOUT
% =========================================================
    function layoutUI()
        pos = get(fig,'Position');
        W = pos(3);
        H = pos(4);

        panelX = W - rightM - panelW;

        buttonsBlockH = 2*btnH + gapY;
        panelY = buttonsBlockH + 26;
        panelH = max(430, H - panelY - topM);

        set(controlsPanel,'Position',[panelX panelY panelW panelH]);

        totalBtnW = 3*btnW + 2*gapX;
        btnX0 = panelX + round((panelW - totalBtnW)/2);

        set(helpBtn,  'Position',[btnX0 row2Y btnW btnH]);
        set(closeBtn, 'Position',[btnX0 + (btnW+gapX) row2Y btnW btnH]);
        set(scmBtn,   'Position',[btnX0 + 2*(btnW+gapX) row2Y btnW btnH]);

        set(playBtn,   'Position',[btnX0 row1Y btnW btnH]);
        set(replayBtn, 'Position',[btnX0 + (btnW+gapX) row1Y btnW btnH]);
        set(saveMP4Btn,'Position',[btnX0 + 2*(btnW+gapX) row1Y btnW btnH]);

       set(tabBar,'Position',[12 panelH-tabBarH-26 panelW-24 tabBarH+8]);

contentFrameY = 10;
contentFrameH = panelH - tabBarH - 32;
set(contentFrame,'Position',[10 contentFrameY panelW-20 contentFrameH]);

        btnWTab = floor((panelW-24-16)/3);
        set(btnTabVideo,  'Position',[2 6 btnWTab-2 tabBarH]);
        set(btnTabUnder,  'Position',[2+btnWTab+8 6 btnWTab-2 tabBarH]);
        set(btnTabOverlay,'Position',[2+2*(btnWTab+8) 6 btnWTab-2 tabBarH]);

        contentW = panelW - 36;
        contentH = contentFrameH - 16;

        set(pVideo,  'Position',[8 8 contentW contentH]);
        set(pUnder,  'Position',[8 8 contentW contentH]);
        set(pOverlay,'Position',[8 8 contentW contentH]);

        layoutVideoTab(contentW, contentH);
        layoutUnderTab(contentW, contentH);
        layoutOverlayTab(contentW, contentH);

        leftM = 120;
        gapToPanel = 42;
        axW = max(540, panelX - gapToPanel - leftM);
        axH = max(450, H - 230);
        axY = 92;
        axX = leftM;

        set(ax,'Position',[axX axY axW axH]);
        set(txtTitle,'Position',[axX axY+axH+10 axW 28]);

        set(hVideoInfo,'Position',[20 H-92 panelX-40 70]);
        set(txtSliceTop,'Position',[20 H-120 320 24]);

        cbarW = 18;
       cbarX = max(36, axX-58);
        cbarY = axY + 40;
        cbarH = max(240, axH - 80);
        set(cbar,'Units','pixels','Position',[cbarX cbarY cbarW cbarH]);

        set(btnColorbarRange,'Position',[cbarX-14 axY-44 146 34]);
        set(volume3DBtn,'Position',[axX+110 axY-44 210 34]);
        set(atlas3DBtn,'Position',[axX+328 axY-44 185 34]);
        set(footer,'Position',[10 8 min(1200,W-20) 22]);
    end

    function gap = adaptiveGap(h, fixedHeights, nGaps, baseGap, maxAdd)
        extra = h - (fixedHeights + nGaps*baseGap);
        if extra <= 0
            gap = baseGap;
            return;
        end
        add = floor(extra / max(1,nGaps));
        add = min(maxAdd, add);
        gap = baseGap + add;
    end

    function layoutVideoTab(w, h)
        xLabel = pad;
        wLabel = 210;
        xCtrl  = xLabel + wLabel + 14;
        xVal   = w - pad - 116;
        wVal   = 116;
        wCtrl  = max(140, xVal - xCtrl - 12);

        fixed = 0;
        fixed = fixed + 2*rowHc;
        fixed = fixed + 3*rowHc;
        fixed = fixed + 2*rowHc;
        fixed = fixed + rowHc;
        fixed = fixed + 36;
        fixed = fixed + 3*36;

        nGaps = 10;
        gapc = adaptiveGap(h, fixed, nGaps, 10, 14);
        gapBig = gapc + 8;

        y0 = h - 52;

        set(lblFPS,'Position',[xLabel y0 wLabel rowHc]);
        set(slFPS,'Position',[xCtrl y0+round((rowHc-sliderH)/2) wCtrl sliderH]);
        set(txtFPS,'Position',[xVal y0 wVal rowHc]);
        y0 = y0 - (rowHc + gapc);

        set(lblVol,'Position',[xLabel y0 wLabel rowHc]);
        set(slVol,'Position',[xCtrl y0+round((rowHc-sliderH)/2) wCtrl sliderH]);
        set(txtVol,'Position',[xVal y0 wVal rowHc]);
        y0 = y0 - (rowHc + gapBig);

        set(lblEditor,'Position',[xLabel y0 wLabel rowHc]);
        set(tglEditor,'Position',[xCtrl y0 wCtrl+wVal+12 rowHc]);
        y0 = y0 - (rowHc + gapc);

        set(lblView,'Position',[xLabel y0 wLabel rowHc]);
        halfW = floor((wCtrl+wVal+12)/2)-6;
        set(tglView,'Position',[xCtrl y0 halfW rowHc]);
        set(popIncExc,'Position',[xCtrl+halfW+12 y0 halfW rowHc]);
        y0 = y0 - (rowHc + gapc);

        set(lblAuto,'Position',[xLabel y0 wLabel rowHc]);
        set(tglApplyAll,'Position',[xCtrl y0 wCtrl+wVal+12 rowHc]);
        y0 = y0 - (rowHc + gapBig);

        set(lblBrush,'Position',[xLabel y0 wLabel rowHc]);
        set(slBrush,'Position',[xCtrl y0+round((rowHc-sliderH)/2) wCtrl sliderH]);
        set(txtBrush,'Position',[xVal y0 wVal rowHc]);
        y0 = y0 - (rowHc + gapc);

        set(lblMaskA,'Position',[xLabel y0 wLabel rowHc]);
        set(slMaskA,'Position',[xCtrl y0+round((rowHc-sliderH)/2) wCtrl sliderH]);
        set(txtMaskA,'Position',[xVal y0 wVal rowHc]);
        y0 = y0 - (rowHc + gapBig);

        bw = floor((w-2*pad-20)/3);
        set(btnColor,'Position',[xLabel y0 bw 36]);
        set(btnFill,'Position',[xLabel+bw+10 y0 bw 36]);
        set(btnClear,'Position',[xLabel+2*(bw+10) y0 bw 36]);
        y0 = y0 - (36 + gapc);

        copyW=(w-2*pad-10)/2;
        set(btnApplyAllMask,'Position',[xLabel y0 copyW 36]);
        set(btnApplyAllSlices,'Position',[xLabel+copyW+10 y0 copyW 36]);
        y0 = y0 - (36 + gapc);

        set(btnLoadMask,'Position',[xLabel y0 (w-2*pad) 36]);
        y0 = y0 - (36 + gapc);

        set(btnSaveMask,'Position',[xLabel y0 (w-2*pad) 36]);
        y0 = y0 - (36 + gapc);

        set(btnSaveInterp,'Position',[xLabel y0 (w-2*pad) 36]);
    end

   function layoutUnderTab(w, h)
    xLabel = pad;
    wLabel = 230;
    xCtrl  = xLabel + wLabel + 14;
    xVal   = w - pad - 116;
    wVal   = 116;
    wCtrl  = max(140, xVal - xCtrl - 12);

    rowHUnder=min(rowHc,max(24,floor((h-76-5*36-17*3)/12)));
    gapc=max(3,min(12,floor((h-76-12*rowHUnder-5*36)/17)));
    gapBig=gapc+4;

    y0 = h - 52;

    set(lblUSrc,'Position',[xLabel y0 wLabel rowHUnder]);
    set(popUSrc,'Position',[xCtrl y0 (wCtrl+wVal+12) rowHUnder]);
    y0 = y0 - (rowHUnder + gapc);

    set(lblUMode,'Position',[xLabel y0 wLabel rowHUnder]);
    set(popUMode,'Position',[xCtrl y0 (wCtrl+wVal+12) rowHUnder]);
    y0=y0-(rowHUnder+gapc);
    set(lblAtlasChoice,'Position',[xLabel y0 wLabel rowHUnder]);
    set(popAtlasChoice,'Position',[xCtrl y0 (wCtrl+wVal+12) rowHUnder]);
    y0=y0-(rowHUnder+gapc);
    set(cbRegionLabels,'Position',[xLabel y0 max(160,round(w*.52)) rowHUnder]);
    set(btnRegionList,'Position',[xVal y0 wVal rowHUnder]);
    y0=y0-(rowHUnder+gapc);
    set(lblRegionScheme,'Position',[xLabel y0 wLabel rowHUnder]);
    set(popRegionScheme,'Position',[xCtrl y0 (wCtrl+wVal+12) rowHUnder]);
    y0=y0-(rowHUnder+gapc);
    set(cbAtlasLines,'Position',[xLabel y0 w-2*pad rowHUnder]);
    y0=y0-(rowHUnder+gapc);
    set(cbPhysicalScale,'Position',[xLabel y0 round(w*.55) rowHUnder]);set(cbSharpPixels,'Position',[round(w*.58) y0 round(w*.38) rowHUnder]);
    y0 = y0 - (rowHUnder + gapBig);

    set(lblBri,'Position',[xLabel y0 wLabel rowHUnder]);
    set(slBri,'Position',[xCtrl y0+round((rowHUnder-sliderH)/2) wCtrl sliderH]);
    set(txtBri,'Position',[xVal y0 wVal rowHUnder]);
    y0 = y0 - (rowHUnder + gapc);

    set(lblCon,'Position',[xLabel y0 wLabel rowHUnder]);
    set(slCon,'Position',[xCtrl y0+round((rowHUnder-sliderH)/2) wCtrl sliderH]);
    set(txtCon,'Position',[xVal y0 wVal rowHUnder]);
    y0 = y0 - (rowHUnder + gapc);

    set(lblGam,'Position',[xLabel y0 wLabel rowHUnder]);
    set(slGam,'Position',[xCtrl y0+round((rowHUnder-sliderH)/2) wCtrl sliderH]);
    set(txtGam,'Position',[xVal y0 wVal rowHUnder]);
    y0 = y0 - (rowHUnder + gapBig);

    set(lblVsz,'Position',[xLabel y0 wLabel rowHUnder]);
    set(slVsz,'Position',[xCtrl y0+round((rowHUnder-sliderH)/2) wCtrl sliderH]);
    set(txtVsz,'Position',[xVal y0 wVal rowHUnder]);
    y0 = y0 - (rowHUnder + gapc);

    set(lblVlv,'Position',[xLabel y0 wLabel rowHUnder]);
    set(slVlv,'Position',[xCtrl y0+round((rowHUnder-sliderH)/2) wCtrl sliderH]);
    set(txtVlv,'Position',[xVal y0 wVal rowHUnder]);
    y0 = y0 - (rowHUnder + gapBig);

    set(btnLoadUnder,'Position',[xLabel y0 (w-2*pad) 36]);
    y0 = y0 - (36 + gapc);

    set(btnLoadAtlas,'Position',[xLabel y0 (w-2*pad) 36]);
    y0 = y0 - (36 + gapc);

    set(btnLoadGAVideo,'Position',[xLabel y0 (w-2*pad) 36]);
    y0 = y0 - (36 + gapc);

    set(btnWarpAtlas,'Position',[xLabel y0 (w-2*pad) 36]);
    y0 = y0 - (36 + gapc);

    set(btnResetWarp,'Position',[xLabel y0 (w-2*pad) 36]);

    updateUnderlayEnable();
   end

   function layoutOverlayTab(w, h)
    rowHOverlay=min(rowHc,max(24,floor((h-110)/13)));
    xLabel = pad;
    wLabel = 230;
    xCtrl  = xLabel + wLabel + 14;
    xVal   = w - pad - 116;
    wVal   = 116;
    wCtrl  = max(140, xVal - xCtrl - 12);

    fixed = 0;
    fixed = fixed + rowHOverlay;   % baseline source
    fixed = fixed + rowHOverlay;   % scan sequence and selected overlay
    fixed = fixed + 2*rowHOverlay; % sequence playback and retained underlay
    fixed = fixed + rowHOverlay;   % cmap
    fixed = fixed + rowHOverlay;   % range
    fixed = fixed + rowHOverlay;   % sign mode
    fixed = fixed + rowHOverlay;   % threshold
    fixed = fixed + rowHOverlay;   % alpha
    fixed = fixed + rowHOverlay;   % smooth
    fixed = fixed + rowHOverlay;   % alpha mod
    fixed = fixed + rowHOverlay;   % mod min
    fixed = fixed + rowHOverlay;   % mod max

    nGaps = 13;
    gapc=max(3,min(12,floor((h-68-fixed)/nGaps)));
    gapBig = gapc + 4;

    y0 = h - 52;

    baselineWidth=(w-2*pad-10)/2;
    set(btnBaselineSource,'Position',[xLabel y0 baselineWidth rowHOverlay]);
    set(btnResetBaseline,'Position',[xLabel+baselineWidth+10 y0 baselineWidth rowHOverlay]);
    y0 = y0 - (rowHOverlay + gapc);
    set(btnScans,'Position',[xLabel y0 baselineWidth rowHOverlay]);
    set(popOverlayScan,'Position',[xLabel+baselineWidth+10 y0 baselineWidth rowHOverlay]);
    y0 = y0 - (rowHOverlay + gapc);
    set(cbSequenceMovie,'Position',[xLabel y0 w-2*pad rowHOverlay]);
    y0 = y0 - (rowHOverlay + gapc);
    set(lblSequenceUnderlay,'Position',[xLabel y0 wLabel rowHOverlay]);
    set(popSequenceUnderlay,'Position',[xCtrl y0 wCtrl+wVal+12 rowHOverlay]);
    y0 = y0 - (rowHOverlay + gapc);
    set(lblMap,'Position',[xLabel y0 wLabel rowHOverlay]);
    set(popMap,'Position',[xCtrl y0 (wCtrl+wVal+12) rowHOverlay]);
    y0 = y0 - (rowHOverlay + gapc);

    set(lblRange,'Position',[xLabel y0 wLabel rowHOverlay]);
    set(edRange,'Position',[xCtrl y0 floor((wCtrl+wVal+12)*0.62) rowHOverlay]);
    set(btnRange,'Position',[xCtrl+floor((wCtrl+wVal+12)*0.62)+10 y0 floor((wCtrl+wVal+12)*0.38)-10 rowHOverlay]);
    y0 = y0 - (rowHOverlay + gapc);

    set(lblSignMode,'Position',[xLabel y0 wLabel rowHOverlay]);
    set(popSignMode,'Position',[xCtrl y0 (wCtrl+wVal+12) rowHOverlay]);
    y0 = y0 - (rowHOverlay + gapBig);

    set(lblThr,'Position',[xLabel y0 wLabel rowHOverlay]);
    set(slThr,'Position',[xCtrl y0+round((rowHOverlay-sliderH)/2) wCtrl sliderH]);
    set(edThr,'Position',[xVal y0 wVal rowHOverlay]);
    y0 = y0 - (rowHOverlay + gapc);

    set(lblAlpha,'Position',[xLabel y0 wLabel rowHOverlay]);
    set(slAlpha,'Position',[xCtrl y0+round((rowHOverlay-sliderH)/2) wCtrl sliderH]);
    set(txtAlpha,'Position',[xVal y0 wVal rowHOverlay]);
    y0 = y0 - (rowHOverlay + gapc);

    set(lblSmooth,'Position',[xLabel y0 wLabel rowHOverlay]);
    set(slSmooth,'Position',[xCtrl y0+round((rowHOverlay-sliderH)/2) wCtrl sliderH]);
    set(edSmooth,'Position',[xVal y0 wVal rowHOverlay]);
    y0 = y0 - (rowHOverlay + gapBig);

    set(lblAlphaMod,'Position',[xLabel y0 wLabel rowHOverlay]);
    set(chkAlphaMod,'Position',[xCtrl y0 (wCtrl+wVal+12) rowHOverlay]);
    y0 = y0 - (rowHOverlay + gapc);

    set(lblModMin,'Position',[xLabel y0 wLabel rowHOverlay]);
    set(edModMin,'Position',[xVal y0 wVal rowHOverlay]);
    y0 = y0 - (rowHOverlay + gapc);

    set(lblModMax,'Position',[xLabel y0 wLabel rowHOverlay]);
    set(edModMax,'Position',[xVal y0 wVal rowHOverlay]);

    updateOverlayEnable();
end

% =========================================================
% RENDER
% =========================================================
   function [dispMap, alphaMap] = buildDisplayedOverlay(rawMap, baseMaskOverlay)
    thr = maskThreshold;
    a   = max(0, min(100, alphaPct));

    mMin = modMinAbs;
    mMax = modMaxAbs;
    if mMax < mMin
        tmp = mMin;
        mMin = mMax;
        mMax = tmp;
    end

    if isscalar(baseMaskOverlay)
        baseMask = double(baseMaskOverlay) * ones(size(rawMap));
    else
        baseMask = double(baseMaskOverlay);
    end

    switch overlaySignMode
        case 1   % Positive only
            showMask = (rawMap > 0);
            dispMap  = rawMap;

        case 2   % Negative only -> display magnitude of negatives
            showMask = (rawMap < 0);
            dispMap  = abs(min(rawMap, 0));

        otherwise   % Positive + Negative
            showMask = isfinite(rawMap) & (rawMap ~= 0);
            dispMap  = rawMap;
    end

    thrMask = double((abs(rawMap) >= thr) & showMask) .* baseMask;

    if ~alphaModEnable
        alphaMap = (a/100) .* thrMask;
        alphaMap(~isfinite(alphaMap)) = 0;
        alphaMap = min(max(alphaMap,0),1);
        return;
    end

    effLo = max(mMin, thr);
    effHi = mMax;

    mag = abs(rawMap);
    mag(~showMask) = NaN;

    if ~isfinite(effHi) || effHi <= effLo
        tmp = mag(isfinite(mag));
        if isempty(tmp)
            effHi = effLo + eps;
        else
            effHi = max(tmp);
        end
    end

    if ~isfinite(effHi) || effHi <= effLo
        effHi = effLo + eps;
    end

    modv = (abs(rawMap) - effLo) ./ max(eps, (effHi - effLo));
    modv(~isfinite(modv)) = 0;
    modv = min(max(modv,0),1);
    modv(~showMask) = 0;

    % EXACTLY like SCM_gui:
    if overlaySignMode == 1
        alphaMap = (a/100) .* modv .* thrMask;
    else
        modSoft = 0.20 + 0.80 .* modv;
        alphaMap = (a/100) .* modSoft .* thrMask;
    end

    alphaMap(~isfinite(alphaMap)) = 0;
    alphaMap = min(max(alphaMap,0),1);
end
    
    function render(fastPlayback)
        if nargin<1, fastPlayback=false; end
        setappdata(fig,'deConfUSIonInteractionUntil',now+0.75/86400);
        sliceIdx = max(1, min(nZ, sliceIdx));
        set(txtSliceTop,'String',sliceString(sliceIdx,nZ));
        atlasHighQuality=hasAtlasDisplay();

        % Manual controls always rebuild this cache, including a changed
        % source, display settings, mask, atlas transform or slice.
        atlasKey=struct('slice',sliceIdx,'revision',state.underlayRevision,'appearance',uState,'source',underSrc,'scheme',state.regionScheme);
        atlasHit=false;
        if atlasHighQuality
            for k=1:numel(state.renderedAtlasCache)
                entry=state.renderedAtlasCache{k};if isequal(entry.key,atlasKey),playbackUnderlayCache=entry.rgb;playbackUnderlaySlice=sliceIdx;atlasHit=true;break;end
            end
        end
        if ~atlasHit && (~fastPlayback || isempty(playbackUnderlayCache) || playbackUnderlaySlice~=sliceIdx)
            bgFullActive = getUnderlayFull();
            bg2 = getBg2DForSlice(bgFullActive, sliceIdx);
            if atlasHighQuality,bg2=state.atlasDisplay3D.getSlice(sliceIdx);end
            bg2=regionColorForDisplay(bg2,sliceIdx,atlasHighQuality);
            playbackUnderlayCache = renderUnderlayRGB(bg2);
            if atlasHighQuality,playbackUnderlayCache=single(playbackUnderlayCache);end
            playbackUnderlaySlice=sliceIdx;
            if atlasHighQuality
                if numel(state.renderedAtlasCache)>=12,state.renderedAtlasCache(1)=[];end
                state.renderedAtlasCache{end+1}=struct('key',atlasKey,'rgb',playbackUnderlayCache);
            end
        end
        bgRGB=playbackUnderlayCache;

        if frame < 1 || frame > nFrames
    if atlasHighQuality,syncImageAxesToCurrentFrame(bgRGB,fastPlayback,[ny nx]);
    else,syncImageAxesToCurrentFrame(bgRGB,fastPlayback);end
    return;
end

        if ndPSC == 4
            A = squeeze(PSC(:,:,sliceIdx, frame));
        elseif ndPSC == 3
            A = PSC(:,:,frame);
        else
            A = PSC;
        end
        A = double(A);
        A(~isfinite(A)) = 0;
        if ~atlasHighQuality && (size(bgRGB,1) ~= size(A,1) || size(bgRGB,2) ~= size(A,2))
    bgRGB = forceRgbToSize(bgRGB, size(A,1), size(A,2));
end

        if overlaySmoothSigma > 0
            filtSize = max(3, 2*ceil(2*overlaySmoothSigma)+1);
            try
                if exist('imgaussfilt','file')
                    A = imgaussfilt(A, overlaySmoothSigma, ...
                        'FilterSize', filtSize, ...
                        'Padding', 'replicate');
                else
                    h = fspecial('gaussian', [filtSize filtSize], overlaySmoothSigma);
                    A = imfilter(A, h, 'replicate');
                end
            catch
            end
        end

        cax = par.previewCaxis;
        if numel(cax) ~= 2 || ~isfinite(cax(1)) || ~isfinite(cax(2)) || diff(cax) <= 0
            cax = [0 100];
            par.previewCaxis = cax;
        end
        try
            set(cbar,'Limits',cax);
        catch
        end

  M = squeeze(mask(:,:,sliceIdx, volume));
M = logical(M);

if size(M,1) ~= size(A,1) || size(M,2) ~= size(A,2)
    M = resizeLogical2D(M, size(A,1), size(A,2));
end

if any(M(:))
    if maskIsInclude
        showMaskLocal = M;
    else
        showMaskLocal = ~M;
    end
    baseMaskOverlay = double(showMaskLocal);
else
    showMaskLocal = true(size(M));
    baseMaskOverlay = 1;
end

if viewMaskedOnly && any(M(:))
    dimFactor = 0.12;
    displayMask=resizeVideoDisplayLayer(showMaskLocal,size(bgRGB,[1 2]),'nearest');
    show3 = repmat(displayMask,[1 1 3]);
    bgRGB = bgRGB .* (show3 + dimFactor*(~show3));
end

[dispMap, alphaMap] = buildDisplayedOverlay(A, baseMaskOverlay);

A_scaled = (dispMap - cax(1)) ./ (cax(2) - cax(1) + eps);
A_scaled = max(0, min(1, A_scaled));
pscRGB = ind2rgb(uint8(A_scaled * (Nc-1)), mapA);
if atlasHighQuality
    pscRGB=resizeVideoDisplayLayer(pscRGB,size(bgRGB,[1 2]));
    alphaMap=resizeVideoDisplayLayer(alphaMap,size(bgRGB,[1 2]));
end

a3 = repmat(alphaMap,[1 1 3]);
baseRGB = (1-a3).*bgRGB + a3.*pscRGB;

        outRGB = baseRGB;

        if ~viewMaskedOnly && any(M(:))
            displayMask=resizeVideoDisplayLayer(M,size(bgRGB,[1 2]),'nearest');
            maskRGB = cat(3, ...
    ones(size(bgRGB,1), size(bgRGB,2)) * maskColor(1), ...
    ones(size(bgRGB,1), size(bgRGB,2)) * maskColor(2), ...
    ones(size(bgRGB,1), size(bgRGB,2)) * maskColor(3));
            M3 = repmat(displayMask,[1 1 3]);
            alphaUse = maskAlpha;
            if editorMode
                alphaUse = max(0.6, maskAlpha);
            end
            outRGB = outRGB .* (1 - alphaUse .* M3) + maskRGB .* (alphaUse .* M3);
        end

   if atlasHighQuality,syncImageAxesToCurrentFrame(outRGB,fastPlayback,[ny nx]);
   else,syncImageAxesToCurrentFrame(outRGB,fastPlayback);end

        updateRegionLabels();
        t = (volume - 1) * TR;

        em = tern(editorMode,'ON','OFF');
        vm = tern(viewMaskedOnly,'MASKED','FULL');
        ms = tern(maskIsInclude,'Include','Exclude');
        alphaState = tern(alphaModEnable,'ON','OFF');

        modeStr = 'sec';
        if isstruct(baseline) && isfield(baseline,'mode') && ~isempty(baseline.mode)
            modeStr = char(baseline.mode);
        end

        extra = '';
        if state.isAtlasWarped && ~isempty(state.atlasTransformFile)
            [folder,name,ext]=fileparts(state.atlasTransformFile);[~,version]=fileparts(folder);
            extra = sprintf('\nTransform: %s/%s%s',version,name,ext);
            set(hVideoInfo,'TooltipString',state.atlasTransformFile);
        elseif ~isempty(statusLine)
            extra = [' | ' statusLine];
            set(hVideoInfo,'TooltipString',statusLine);
        else
            set(hVideoInfo,'TooltipString','');
        end

        baselineCaption=sprintf('%g-%g %s',baseline.start,baseline.end,modeStr);
        if fusiBaselineReference('isExternal',baseline),baselineCaption=fusiBaselineReference('label',baseline);end
        scanCaption='';
        if get(cbSequenceMovie,'Value')&&~isempty(state.scanSequence)
            p=videoPlaybackInfo();scanCaption=sprintf('%s | Sequence %d / %d | ',videoScanName(),p.frame,numel(p.frames));
        end
        set(hVideoInfo,'String',sprintf([ ...
            '%st = %.1f / %.1f s | Vol %d / %d | View: %s (%s)\n' ...
            'Baseline: %s | Editor: %s | Underlay: %s | Smooth=%.2f | AlphaMod: %s | alpha=%g%% min=%g max=%g thr=%g%s'], ...
            scanCaption,t, Tmax, volume, nVols, vm, ms, ...
            baselineCaption, ...
            em, underSrcLabel, overlaySmoothSigma, alphaState, alphaPct, modMinAbs, modMaxAbs, maskThreshold, extra));

        set(txtFPS,'String',sprintf('%d',fps));
        set(txtVol,'String',sprintf('%d / %d',volume,nVols));
        set(txtBrush,'String',sprintf('%d',brushRadius));
        set(txtMaskA,'String',sprintf('%.2f',maskAlpha));
        set(txtAlpha,'String',sprintf('%.0f',alphaPct));
        set(edThr,'String',sprintf('%.3g',maskThreshold));

        txtSliceAx.String = sliceString(sliceIdx, nZ);
        % Follow manual display changes without slowing time-series playback.
        if ~fastPlayback && isappdata(fig,'Volume3DFigure')
            vf=getappdata(fig,'Volume3DFigure');
            if isgraphics(vf) && isappdata(vf,'FUSIVolumeSync')
                try,sync=getappdata(vf,'FUSIVolumeSync');sync(volumeDisplaySettings());catch,end
            end
        end
    end

% =========================================================
% VIDEO TAB CALLBACKS
% =========================================================
   function loadGroupVideoBundleCB(~,~)
    startPath = getStartPath();

    [f,p] = uigetfile({'*.mat','GA group video bundle (*.mat)'}, ...
        'Select Group Analysis video export', startPath);

    if isequal(f,0)
        return;
    end

    fullf = fullfile(p,f);

    try
        S = load(fullf);
        E = extractGroupVideoBundleStruct(S);

        if ~isfield(E,'psc4D') || isempty(E.psc4D) || ...
                ~(isnumeric(E.psc4D) || islogical(E.psc4D))
            error('GA bundle has no usable psc4D field.');
        end

        if ~isfield(E,'functional4D') || isempty(E.functional4D) || ...
                ~(isnumeric(E.functional4D) || islogical(E.functional4D))
            error('GA bundle has no usable functional4D field.');
        end

        if isfield(E,'underlay2D') && ~isempty(E.underlay2D) && ...
                (isnumeric(E.underlay2D) || islogical(E.underlay2D))
            bgNew = double(E.underlay2D);
        elseif isfield(E,'groupMap2D') && ~isempty(E.groupMap2D) && ...
                (isnumeric(E.groupMap2D) || islogical(E.groupMap2D))
            bgNew = double(E.groupMap2D);
        else
            error('GA bundle has no usable underlay2D or groupMap2D field.');
        end

        % Stop playback first
        playing = false;
        if ishandle(playBtn)
            set(playBtn,'Value',0,'String','Play');
        end
        try
            if exist('playTimer','var') && isa(playTimer,'timer') && isvalid(playTimer)
                stop(playTimer);
            end
        catch
        end

        % Replace actual video data
        I        = double(E.functional4D);
        I_interp = double(E.functional4D);
        PSC      = double(E.psc4D);
        if isfield(E,'baseline'),baseline=E.baseline;
        elseif isfield(baseline,'reference'),baseline=rmfield(baseline,'reference');end
        par.videoInputIsPSC=true;
        set(btnBaselineSource,'TooltipString',fusiBaselineReference('label',baseline));
        bgDefaultFull = double(bgNew);

        % Metadata
        if isfield(E,'TR') && ~isempty(E.TR) && isfinite(E.TR)
            TR = double(E.TR);
        end

        if ~isstruct(baseline) || isempty(baseline)
            baseline = struct();
        end
        if ~isfield(baseline,'start') || isempty(baseline.start), baseline.start = 0; end
        if ~isfield(baseline,'end')   || isempty(baseline.end),   baseline.end   = 0; end
        if ~isfield(baseline,'mode')  || isempty(baseline.mode),  baseline.mode  = 'sec'; end

        if isfield(E,'baseWindowSec') && numel(E.baseWindowSec) >= 2
            baseline.start = double(E.baseWindowSec(1));
            baseline.end   = double(E.baseWindowSec(2));
            baseline.mode  = 'sec';
        end

        if isfield(E,'mapCaxis') && numel(E.mapCaxis) == 2 && all(isfinite(E.mapCaxis))
            par.previewCaxis = double(E.mapCaxis(:)).';
        else
            par.previewCaxis = [0 50];
        end

        par.interpol = 1;

        if isfield(E,'mapSigma') && ~isempty(E.mapSigma) && isfinite(E.mapSigma)
            overlaySmoothSigma = max(0, min(overlaySmoothMax, double(E.mapSigma)));
        end

        if isfield(E,'mapModMin') && ~isempty(E.mapModMin) && isfinite(E.mapModMin)
            modMinAbs = double(E.mapModMin);
        end

        if isfield(E,'mapModMax') && ~isempty(E.mapModMax) && isfinite(E.mapModMax)
            modMaxAbs = double(E.mapModMax);
        end

        if isfield(E,'render') && isstruct(E.render)
            if isfield(E.render,'alphaModEnable') && ~isempty(E.render.alphaModEnable)
                alphaModEnable = logical(E.render.alphaModEnable);
            end
            if isfield(E.render,'alphaPct') && ~isempty(E.render.alphaPct) && isfinite(E.render.alphaPct)
                alphaPct = max(0, min(100, double(E.render.alphaPct)));
            end
            if isfield(E.render,'overlayCmapName') && ~isempty(E.render.overlayCmapName)
                overlayCmapName = safeStr(E.render.overlayCmapName);
                idxMap = find(strcmp(cmapNames, overlayCmapName), 1, 'first');
                if isempty(idxMap)
                    overlayCmapName = 'blackbdy_iso';
                    idxMap = find(strcmp(cmapNames, overlayCmapName), 1, 'first');
                end
                if ~isempty(idxMap) && ishandle(popMap)
                    set(popMap,'Value',idxMap);
                end
                mapA = getCmap(overlayCmapName, Nc);
                try
                    colormap(ax, mapA);
                catch
                end
            end
        end

        % IMPORTANT: derive nVols from PSC BEFORE resetting masks/geometry
        switch ndims(PSC)
            case 4
                nVols = size(PSC,4);
            case 3
                nVols = size(PSC,3);
            otherwise
                nVols = 1;
        end

        Tmax = max(0, (nVols - 1) * TR);

        % Reset atlas state
        state.isAtlasWarped = false;
        state.lastUnderlayFile = '';
        state.pendingAtlasUnderlay3D = [];
        state.atlasTransformFile = '';
        state.lastAtlasTransformFile = '';

        % New "native/original" state becomes this GA bundle
        origI             = I;
        origI_interp      = I_interp;
        origPSC           = PSC;
        origBgDefaultFull = bgDefaultFull;
        origUnderlayProcessed = false;

        % Reset underlay source
        underSrc = 1;
        underSrcLabel = 'Default(bg)';
        if ishandle(popUSrc)
            set(popUSrc,'Value',1);
        end

        % Clear masks for GA view
        mask = [];
        maskIsInclude = true;
        origMask = [];
        origMaskIsInclude = true;

        if ishandle(popIncExc)
            set(popIncExc,'Value',1);
        end

        % Reset dimensions / frame / volume
        volume = 1;
        frame  = 1;
        sliceIdx = 1;

        applyUnderlayMeta(defaultUnderlayMeta(), bgDefaultFull);

        resetAfterDataSpaceChange(true);

        % UI sync
        if ishandle(slVol)
            set(slVol,'Min',1,'Max',max(1,nVols),'Value',1);
        end
        if ishandle(txtVol)
            set(txtVol,'String',sprintf('%d / %d',1,nVols));
        end
        if ishandle(edRange)
            set(edRange,'String',sprintf('%.6g %.6g', ...
                par.previewCaxis(1), par.previewCaxis(2)));
        end
        if ishandle(slSmooth)
            set(slSmooth,'Value',overlaySmoothSigma);
        end
        if ishandle(edSmooth)
            set(edSmooth,'String',sprintf('%.2f',overlaySmoothSigma));
        end
        if ishandle(chkAlphaMod)
            set(chkAlphaMod,'Value',double(alphaModEnable));
        end
        if ishandle(slAlpha)
            set(slAlpha,'Value',alphaPct);
        end
        if ishandle(txtAlpha)
            set(txtAlpha,'String',sprintf('%.0f',alphaPct));
        end
        if ishandle(edModMin)
            set(edModMin,'String',sprintf('%.3g',modMinAbs));
        end
        if ishandle(edModMax)
            set(edModMax,'String',sprintf('%.3g',modMaxAbs));
        end

        updateOverlayEnable();

        try
            caxis(ax, par.previewCaxis);
            set(cbar,'Limits',par.previewCaxis);
        catch
        end

        fileLabel = ['GA Group Video: ' f];
        if ishandle(txtTitle)
            set(txtTitle,'String',fileLabel);
        end

        statusLine = ['Loaded GA group video bundle: ' fullf];
        render();

    catch ME
        errordlg(ME.message,'Load GA group video bundle failed');
    end
end
    
    function fpsSliderChanged(src,~)
        setFPS(get(src,'Value'));
    end

    function volSliderChanged(src,~)
        scrubVol(round(get(src,'Value')));
    end

    function brushSliderChanged(src,~)
        setBrush(round(get(src,'Value')));
    end

    function maskAlphaSliderChanged(src,~)
        setOverlayAlpha(get(src,'Value'));
    end

    function setFPS(v)
        fps = max(1, min(maxFPS, round(v)));
        set(slFPS,'Value',fps);

        if exist('playTimer','var') && isa(playTimer,'timer') && isvalid(playTimer)
            stop(playTimer);
            set(playTimer,'Period',1/max(fps,0.1));
            if playing
                start(playTimer);
            end
        end
        render();
    end

    function scrubVol(v)
        playing = false;
        set(playBtn,'Value',0,'String','Play');

        volume = min(max(1, v), nVols);
        set(slVol,'Value',volume);

        frame = (volume - 1) * par.interpol + 1;
        frame = max(1, min(nFrames, round(frame)));
        render();
    end

    function toggleEditor(src,~)
        editorMode = logical(get(src,'Value'));
        set(src,'String',tern(editorMode,'Editor ON','Editor OFF'));
        statusLine = '';
        render();
    end

    function toggleViewMasked(src,~)
        viewMaskedOnly = logical(get(src,'Value'));
        set(src,'String',tern(viewMaskedOnly,'VIEW: MASKED','VIEW: FULL'));
        statusLine = '';
        render();
    end

    function setIncludeExclude(src,~)
        maskIsInclude = (get(src,'Value') == 1);
        statusLine = '';
        render();
    end

    function toggleApplyAll(src,~)
        applyToAllFrames = logical(get(src,'Value'));
        set(src,'String',tern(applyToAllFrames,'ALL FRAMES','CURRENT FRAME'));
        statusLine = '';
        render();
    end

    function setBrush(v)
        brushRadius = max(1, min(60, round(v)));
        set(slBrush,'Value',brushRadius);
        statusLine = '';
        render();
    end

    function pickColor(~,~)
        c = uisetcolor(maskColor, 'Pick mask overlay color');
        if numel(c) == 3
            maskColor = c;
        end
        render();
    end

    function clearMaskAll(~,~)
        mask(:) = false;
        statusLine = 'Mask cleared.';
        render();
    end

    function setOverlayAlpha(v)
        maskAlpha = max(0, min(1, v));
        set(slMaskA,'Value',maskAlpha);
        statusLine = '';
        render();
    end

    function applyMaskToAllFrames(~,~)
        refMask = mask(:,:,sliceIdx,volume);
        if ~any(refMask(:))
            statusLine = 'Mask empty - nothing applied.';
            render();
            return;
        end
        mask=fusiCopyVideoMask(mask,sliceIdx,volume,false);
        statusLine = sprintf('Mask applied to all volumes (slice %d).', sliceIdx);
        render();
    end

    function applyMaskToAllSlices(~,~)
        if ~any(mask(:,:,sliceIdx,volume),'all')
            statusLine='Current mask is empty - nothing copied.';render();return;
        end
        mask=fusiCopyVideoMask(mask,sliceIdx,volume,true);
        statusLine=sprintf('Current mask copied to all %d slices and %d frames.',nZ,nVols);
        render();
    end

% =========================================================
% UNDERLAY TAB CALLBACKS
% =========================================================
  function underSrcChanged(src,~)
    underSrc = get(src,'Value');
    if underSrc == 1, underSrcLabel = 'Default(bg)'; end
    if underSrc == 2, underSrcLabel = 'Mean(I)'; end
    if underSrc == 3, underSrcLabel = 'Median(I)'; end
    if underSrc == 4, underSrcLabel = 'Max(I)'; end
    if underSrc == 5, underSrcLabel = 'P90(I)'; end
    if underSrc == 6, underSrcLabel = 'FirstVol'; end
    if underSrc == 7, underSrcLabel = 'MeanFirstN'; end
    statusLine = '';
    render();
end

    function underModeChanged(src,~)
        uState.mode = get(src,'Value');
        updateUnderlayEnable();
        statusLine = '';
        render();
    end

    function underSliderChanged(~,~)
        uState.brightness = get(slBri,'Value');
        uState.contrast   = get(slCon,'Value');
        uState.gamma      = get(slGam,'Value');

        uState.conectSize = round(get(slVsz,'Value'));
        uState.conectLev  = round(get(slVlv,'Value'));

        uState.conectSize = max(0, min(MAX_CONSIZE, uState.conectSize));
        uState.conectLev  = max(0, min(MAX_CONLEV,  uState.conectLev));

        set(txtBri,'String',sprintf('%.2f',uState.brightness));
        set(txtCon,'String',sprintf('%.2f',uState.contrast));
        set(txtGam,'String',sprintf('%.2f',uState.gamma));
        set(txtVsz,'String',sprintf('%d',uState.conectSize));
        set(txtVlv,'String',sprintf('%d',uState.conectLev));

        statusLine = '';
        render();
    end

    function updateUnderlayEnable()
        isVessel = (uState.mode==4);
        set(slVsz,'Enable',onoff(isVessel)); set(txtVsz,'Enable',onoff(isVessel));
        set(slVlv,'Enable',onoff(isVessel)); set(txtVlv,'Enable',onoff(isVessel));
    end

% =========================================================
% OVERLAY TAB CALLBACKS
% =========================================================
   function overlaySignModeChanged(src,~)
    newSignMode = get(src,'Value');
    overlaySignMode = newSignMode;

    % SCM-like automatic colormap switching when sign mode changes
    if newSignMode ~= overlayPrevSignMode
        if newSignMode == 3
            setPopupByName(popMap, 'signed_blackbdy_winter');
        elseif newSignMode == 2
            setPopupByName(popMap, 'winter_brain_fsl');
        else
            setPopupByName(popMap, 'blackbdy_iso');
        end
        overlayPrevSignMode = newSignMode;

        % refresh actual colormap + redraw
        overlayMapChanged(popMap, []);
        return;
    end

    render();
end
    
    function overlayMapChanged(src,~)
        s = get(src,'String');
        idx = get(src,'Value');
        if iscell(s)
            overlayCmapName = s{idx};
        else
            overlayCmapName = strtrim(s(idx,:));
        end
        mapA = getCmap(overlayCmapName, Nc);
        try
            colormap(ax, mapA);
        catch
        end
        render();
    end

    function overlayRangeApply(~,~)
        v = sscanf(get(edRange,'String'),'%f');
        if numel(v) < 2 || any(~isfinite(v(1:2))) || v(2) == v(1)
            errordlg('Invalid range. Use: "min max"');
            return;
        end

        lo = v(1);
        hi = v(2);
        if hi < lo
            tmp = lo;
            lo = hi;
            hi = tmp;
        end

        par.previewCaxis = [lo hi];
        caxis(ax, par.previewCaxis);
        try
            set(cbar,'Limits',par.previewCaxis);
        catch
        end

        absMax = max(abs([lo hi]));
        if ~isfinite(absMax) || absMax <= 0
            absMax = 1;
        end

        set(slThr,'Min',0,'Max',absMax);
        maskThreshold = min(max(maskThreshold, 0), absMax);
        set(slThr,'Value',maskThreshold);
        set(edThr,'String',sprintf('%.3g',maskThreshold));

        render();
    end

    function overlayThrSliderChanged(src,~)
        maskThreshold = get(src,'Value');
        set(edThr,'String',sprintf('%.3g',maskThreshold));
        render();
    end

    function overlayThrEditChanged(src,~)
        v = str2double(get(src,'String'));
        if ~isfinite(v)
            v = maskThreshold;
        end
        lo = get(slThr,'Min');
        hi = get(slThr,'Max');
        v = min(max(v,lo),hi);
        maskThreshold = v;
        set(slThr,'Value',maskThreshold);
        set(src,'String',sprintf('%.3g',maskThreshold));
        render();
    end

    function overlayAlphaSliderChanged(src,~)
        alphaPct = get(src,'Value');
        alphaPct = max(0, min(100, alphaPct));
        set(slAlpha,'Value',alphaPct);
        set(txtAlpha,'String',sprintf('%.0f',alphaPct));
        render();
    end

    function overlayAlphaModToggle(src,~)
        alphaModEnable = logical(get(src,'Value'));
        updateOverlayEnable();
        render();
    end

    function overlaySmoothSliderChanged(src,~)
        overlaySmoothSigma = get(src,'Value');
        overlaySmoothSigma = max(0, min(overlaySmoothMax, overlaySmoothSigma));
        set(slSmooth,'Value',overlaySmoothSigma);
        set(edSmooth,'String',sprintf('%.2f',overlaySmoothSigma));
        render();
    end

    function overlaySmoothEditChanged(src,~)
        v = str2double(get(src,'String'));
        if ~isfinite(v)
            v = overlaySmoothSigma;
        end

        v = max(0, min(overlaySmoothMax, v));
        overlaySmoothSigma = v;

        set(slSmooth,'Value',overlaySmoothSigma);
        set(src,'String',sprintf('%.2f',overlaySmoothSigma));
        render();
    end

    function overlayModMinEdit(src,~)
        v = str2double(get(src,'String'));
        if ~isfinite(v)
            v = modMinAbs;
        end
        modMinAbs = v;
        if modMaxAbs < modMinAbs
            modMaxAbs = modMinAbs;
            set(edModMax,'String',sprintf('%.3g',modMaxAbs));
        end
        set(src,'String',sprintf('%.3g',modMinAbs));
        render();
    end

    function overlayModMaxEdit(src,~)
        v = str2double(get(src,'String'));
        if ~isfinite(v)
            v = modMaxAbs;
        end
        modMaxAbs = v;
        if modMaxAbs < modMinAbs
            modMinAbs = modMaxAbs;
            set(edModMin,'String',sprintf('%.3g',modMinAbs));
        end
        set(src,'String',sprintf('%.3g',modMaxAbs));
        render();
    end

    function updateOverlayEnable()
        if alphaModEnable
            set(edModMin,'Enable','on','ForegroundColor','w','BackgroundColor',[0.20 0.20 0.20]);
            set(edModMax,'Enable','on','ForegroundColor','w','BackgroundColor',[0.20 0.20 0.20]);
        else
            set(edModMin,'Enable','off','ForegroundColor',[0.55 0.55 0.55],'BackgroundColor',[0.16 0.16 0.16]);
            set(edModMax,'Enable','off','ForegroundColor',[0.55 0.55 0.55],'BackgroundColor',[0.16 0.16 0.16]);
        end
    end

% =========================================================
% PLAY/REPLAY
% =========================================================
    function playPause(src,~)
        if videoExporting,set(src,'Value',0);return;end
        playing = logical(get(src,'Value'));
        if playing
            if get(cbSequenceMovie,'Value')&&~sequenceStarted
                try,setVideoPlaybackFrame(1);sequenceStarted=true;
                catch ME,stopVideoPlayback();statusLine=ME.message;render();return;end
            end
            playing=true;set(src,'Value',1);
            set(src,'String','Pause');
            if strcmp(playTimer.Running,'off')
                set(playTimer,'Period',max(.001,round(1000/max(fps,.1))/1000));
                start(playTimer);
            end
        else
            set(src,'String','Play');
            if strcmp(playTimer.Running,'on')
                stop(playTimer);
            end
            render();
        end
    end

    function replayVid(~,~)
        if videoExporting,return;end
        if get(cbSequenceMovie,'Value')
            stopVideoPlayback();setVideoPlaybackFrame(1);sequenceStarted=true;
        end
        volume = 1;
        set(slVol,'Value',1);
        frame = 1;

        playing = true;
        set(playBtn,'Value',1,'String','Pause');

        stop(playTimer);
        set(playTimer,'Period',1/max(fps,0.1));
        start(playTimer);

        render();
    end

% =========================================================
% SCROLL SLICE
% =========================================================
   function mouseScrollSlice(~,evt)
    if nZ <= 1 || playing
        return;
    end

    if ~isPointerOverImageAxis()
        return;
    end

    % same direction logic as SCM_gui
    dz = sign(evt.VerticalScrollCount);
    if dz == 0
        return;
    end

    newZ = max(1, min(nZ, sliceIdx + dz));
    if newZ == sliceIdx
        return;
    end

    browseSlice(newZ);
end

function browseSlice(z)
    validateattributes(z,{'numeric'},{'scalar','finite'});
    sliceIdx=max(1,min(nZ,round(z)));
    render();
end

function tf = isPointerOverImageAxis()
    tf = false;

    try
        cpFig = get(fig, 'CurrentPoint');          % figure coordinates
        axPos = getpixelposition(ax, true);        % [x y w h] in figure coordinates

        x = cpFig(1);
        y = cpFig(2);

        tf = x >= axPos(1) && x <= (axPos(1) + axPos(3)) && ...
             y >= axPos(2) && y <= (axPos(2) + axPos(4));
    catch
        tf = false;
    end
end
% =========================================================
% OPEN SCM
% =========================================================
    function openVolume3D(~,~)
        if nZ<2,return;end
        playing=false;set(playBtn,'Value',0,'String','Play');
        if exist('playTimer','var') && isvalid(playTimer),stop(playTimer);end
        try
            processedUnderlay=state.defaultUnderlayProcessed;
            if underSrc==1 && isequal(bgDefaultFull,bg) && isfield(par,'scmInitialUnderlayInfo') && ...
                    isfield(par.scmInitialUnderlayInfo,'isDisplayReady')
                processedUnderlay=processedUnderlay || isequal(par.scmInitialUnderlayInfo.isDisplayReady,true);
            end
            data=struct('I',I,'PSC',PSC,'underlay',getUnderlayFull(), ...
                'mask',mask,'maskIsInclude',maskIsInclude,'applyMask',viewMaskedOnly, ...
                'TR',TR,'interpol',par.interpol,'frame',volume,'par',par, ...
                'label',safeStr(fileLabel),'caxis',par.previewCaxis,'baseline',baseline, ...
                'underlayLabel',underSrcLabel,'inputIsPSC',isfield(par,'videoInputIsPSC') && par.videoInputIsPSC, ...
                'transformed',state.isAtlasWarped || state.isStepMotorAtlasWarped, ...
                'underlayProcessed',processedUnderlay && underSrc==1,'fps',fps);
            data.display=volumeDisplaySettings();
            data.par.scanSequence=state.scanSequence;
            data.nativePower=origI;data.scanMapping=state.currentROIMapping;
            if state.isAtlasWarped && isfield(state,'atlasUnderlayKey') && ~isempty(state.atlasUnderlayKey)
                data.atlasOutputArrayOrder='DV-LR-AP';
                data.atlasOutputGeometry=state.atlasUnderlayKey.scanGeometry;
            end
            data.processUnderlay=@renderUnderlayRGB;
            data.processBaseline=@(u)toRGB(processUnderlay(u));
            volumeFig=fusiVolumeGUI(data);
            setappdata(fig,'Volume3DFigure',volumeFig);
        catch ME
            errordlg(ME.message,'3D volume view');
        end
    end

    function d=volumeDisplaySettings()
        d=struct('caxis',par.previewCaxis,'colormap',mapA,'colorScheme',overlayCmapName, ...
            'signMode',overlaySignMode,'alphaModEnable',alphaModEnable,'alphaPct',alphaPct, ...
            'modMinAbs',modMinAbs,'modMaxAbs',modMaxAbs,'maskThreshold',maskThreshold, ...
            'overlaySmoothSigma',overlaySmoothSigma,'underlay',uState);
    end

    function s=getBaselineState()
        s=struct('baseline',baseline,'PSC',PSC);
    end

    function q=getScanSequence()
        q=state.scanSequence;
    end

    function refreshScanSequenceControls()
        sequenceView=state.scanSequence;set(btnScans,'Enable','on');set(popOverlayScan,'Enable','off');
        if isempty(sequenceView)
            set(btnScans,'Enable','off');set(cbSequenceMovie,'Enable','off','Value',0);set(popSequenceUnderlay,'Enable','off');return;
        end
        labels=fusiScanSequence('labels',sequenceView);
        pin=find(cellfun(@(d)strcmp(d.key,state.videoUnderlayKey),sequenceView.scans),1);
        if isempty(pin),pin=0;end
        set(popSequenceUnderlay,'String',[{'Keep current underlay'} labels],'Value',pin+1);
        set(cbSequenceMovie,'Enable',tern(numel(labels)>1,'on','off'));set(popSequenceUnderlay,'Enable',tern(numel(labels)>1,'on','off'));
        for si=1:numel(labels),labels{si}=sprintf('Overlay %d: %s',si,labels{si});end
        set(popOverlayScan,'String',labels,'Value',sequenceView.active,'TooltipString',labels{sequenceView.active});
        if numel(labels)>1,set(popOverlayScan,'Enable','on');end
        if videoExporting,set(findall(fig,'-property','Enable'),'Enable','off');end
    end

    function manageScanSequence(~,~)
        try
            if isappdata(fig,'FUSIScanSequenceError'),rmappdata(fig,'FUSIScanSequenceError');end
            playing=false;set(playBtn,'Value',0,'String','Play');if isvalid(playTimer),stop(playTimer);end
            assert(~(isfield(par,'videoInputIsPSC')&&par.videoInputIsPSC),'deConfUSIon:ScanSequencePower','Open an absolute power dataset from Studio to compare scans.');
            if isempty(state.scanSequence),state.scanSequence=fusiScanSequence('init',par,origI,TR,fileLabel);end
            q=state.scanSequence;
            q.atlasRegistered=state.isAtlasWarped;
            if isappdata(fig,'FUSIScanSequenceRequest'),q=getappdata(fig,'FUSIScanSequenceRequest');rmappdata(fig,'FUSIScanSequenceRequest');
            else,q=fusiScanSequenceDialog(q,baseline,fusiBaselineRawStart(par,getDatasetRootForVideoSelectors()));end
            if isempty(q),return;end
            q.originalKey=state.originalScanKey;
            assert(any(cellfun(@(d)strcmp(d.key,q.originalKey),q.scans)),'deConfUSIon:OriginalScan','Keep the originally loaded dataset in the list; untick it to hide its curve.');
            assert(numel(q.scans)<=fusiScanSequence('maxScans')&&q.active>=1&&q.active<=numel(q.scans),'deConfUSIon:ScanSequenceCount','Choose one to ten scans.');
            progress=fusiBaselineProgress('open','Preparing scan normalization');
            pg=onCleanup(@()fusiBaselineProgress('close',progress)); %#ok<NASGU>
            [q,b]=fusiScanSequence('prepare',q,baseline,origI,TR,par,@(fraction,message)fusiBaselineProgress('update',progress,fraction,message));
            setappdata(fig,'FUSIScanSequenceApplying',true);syncGuard=onCleanup(@()removeSequenceApplyingFlag()); %#ok<NASGU>
            setappdata(fig,'FUSIBaselineRequest',b);baselineSourceChanged();
            if isappdata(fig,'FUSIBaselineError'),error('deConfUSIon:ScanSequenceBaseline','%s',getappdata(fig,'FUSIBaselineError'));end
            state.scanSequence=q;par.scanSequence=q;videoSequencePlan=[];sequenceStarted=false;refreshScanSequenceControls();
            statusLine='Scans ready. Tick Play included scans in order to preview; Save MP4 lets you choose the export scans and slices.';render();
        catch ME
            if isappdata(fig,'FUSIScanSequenceRequest'),rmappdata(fig,'FUSIScanSequenceRequest');end
            setappdata(fig,'FUSIScanSequenceError',ME.message);statusLine=['Scan sequence: ' ME.message];render();
        end
    end

    function removeSequenceApplyingFlag()
        if isgraphics(fig)&&isappdata(fig,'FUSIScanSequenceApplying'),rmappdata(fig,'FUSIScanSequenceApplying');end
    end

    function overlayScanChanged(~,~,automatic)
        if nargin<3,automatic=false;end
        q=state.scanSequence;index=get(popOverlayScan,'Value');if isempty(q)||index==q.active,return;end
        if ~automatic,stopVideoPlayback();sequenceStarted=false;end
        progress=fusiBaselineProgress('open','Loading selected overlay scan');
        guard=onCleanup(@()fusiBaselineProgress('close',progress)); %#ok<NASGU>
        try
            if isappdata(fig,'FUSIScanSequenceError'),rmappdata(fig,'FUSIScanSequenceError');end
            source=q.scans{q.active};target=q.scans{index};
            mode='keep';if isfield(q,'underlayMode'),mode=q.underlayMode;end
            if automatic||get(cbSequenceMovie,'Value'),mode='keep';end
            if state.isAtlasWarped&&fusiScanSequence('shareAtlas',q),mode='keep';end
            maskFile='';
            if strcmp(mode,'mask')
                if isappdata(fig,'FUSIOverlayUnderlayRequest'),maskFile=getappdata(fig,'FUSIOverlayUnderlayRequest');rmappdata(fig,'FUSIOverlayUnderlayRequest');
                else
                    paths=fusiResolveAnalysisFolder(target.rawFile);[name,folder]=uigetfile('*.mat','Choose this scan''s Mask Editor underlay',paths.datasetFolder);
                    if isequal(name,0),refreshScanSequenceControls();return;end;maskFile=fullfile(folder,name);
                end
            end
            retain=strcmp(mode,'keep');registered=retain&&state.isAtlasWarped&&~isempty(state.currentROIMapping);
            appearance=uState;anchor=state.retainedUnderlay;retainedLabel=underSrcLabel;
            if retain&&(isempty(anchor)||anchor.revision~=state.underlayRevision)
                anchor=struct('source',source,'nativeBG',origBgDefaultFull,'revision',state.underlayRevision);
            end
            nativeBG=[];
            if retain
                offset=fusiScanSequence('offset',anchor.source,target);
                if all(offset==0)&&isequal(anchor.source.spatialSize,target.spatialSize),nativeBG=anchor.nativeBG;
                else,nativeBG=fusiScanSequence('mapVolume',anchor.nativeBG,anchor.source,target);end
            end
            oldDisplayMask=any(mask,4);newMapping=[];
            if registered,newMapping=scmRebaseROIMapping(state.currentROIMapping,source,target);end
            [q,b]=fusiScanSequence('prepare',q,baseline,origI,TR,par,@(fraction,message)fusiBaselineProgress('update',progress,fraction,message));
            [proc,b,newPar,power]=fusiScanSequence('load',q,index,b,par, ...
                @(fraction,message)fusiBaselineProgress('update',progress,fraction,message));
            if registered
                fusiBaselineProgress('update',progress,.9,'Placing the selected scan on the retained atlas grid...');
                displayPSC=scmWarpMappedSeries(proc.PSC,newMapping,[ny nx nZ]);
                displayI=scmWarpMappedSeries(power,newMapping,[ny nx nZ]);
            end
            oldMask=any(origMask,4);oldMask=reshape(oldMask,source.spatialSize);
            newMask=fusiScanSequence('mapVolume',oldMask,source,target);
            par=newPar;state.scanSequence=par.scanSequence;baseline=b;
            if isfield(b,'localBaseline'),localBaselineReset=b.localBaseline;end
            TR=target.TR;nVols=target.nFrames;nFrames=nVols;Tmax=(nVols-1)*TR;volume=1;frame=1;
            I=power;origI=power;I_interp=proc.I1;origI_interp=I_interp;PSC=proc.PSC;origPSC=PSC;
            if registered
                PSC=displayPSC;I=displayI;I_interp=displayI;origBgDefaultFull=nativeBG;state.currentROIMapping=newMapping;
            else
                bgDefaultFull=proc.bg;if retain&&~isempty(nativeBG),bgDefaultFull=nativeBG;end
                origBgDefaultFull=bgDefaultFull;bg=bgDefaultFull;
                state.isAtlasWarped=false;state.isStepMotorAtlasWarped=false;state.atlasDisplay3D=[];state.currentROIMapping=[];
                state.regionLabelUnderlay=[];state.regionInfo=struct();state.regionColorLUT=[];state.isColorUnderlay=false;
                state.pendingAtlasUnderlay3D=[];
            end
            displayGeometryKey=[];playbackUnderlayCache=[];
            if retain,uState=appearance;anchor.revision=state.underlayRevision;state.retainedUnderlay=anchor;else,state.retainedUnderlay=[];end
            fileLabel=target.label;set(txtTitle,'String',fileLabel);underSrc=1;
            if retain,underSrcLabel=retainedLabel;else,underSrcLabel='Default(bg)';end
            set(popUSrc,'Value',1);
            resetAfterDataSpaceChange(true);
            if ~isempty(newMask)
                spatialShape=[target.spatialSize ones(1,3-numel(target.spatialSize))];
                nativeMask=repmat(reshape(logical(newMask),spatialShape),[1 1 1 nVols]);mask=nativeMask;
                if registered,mask=repmat(reshape(oldDisplayMask,[ny nx nZ]),[1 1 1 nVols]);end
                maskIsInclude=origMaskIsInclude;set(popIncExc,'Value',tern(maskIsInclude,1,2));
                origMask=nativeMask;
            else,origMask=false([target.spatialSize ones(1,3-numel(target.spatialSize)) nVols]);end
            origMaskIsInclude=maskIsInclude;
            if ~isempty(maskFile),loadMaskBundleCB([],[],maskFile);end
            set(btnBaselineSource,'TooltipString',fusiBaselineReference('label',baseline));
            refreshScanSequenceControls();statusLine=['Signal overlay: ' fileLabel];render(automatic);
        catch ME
            setappdata(fig,'FUSIScanSequenceError',ME.message);setappdata(fig,'FUSIScanSequenceErrorReport',getReport(ME,'extended','hyperlinks','off'));
            statusLine=['Scan switch failed: ' ME.message];refreshScanSequenceControls();render();
        end
    end

    function stopVideoPlayback(varargin)
        playing=false;
        if isgraphics(playBtn),set(playBtn,'Value',0,'String','Play');end
        if exist('playTimer','var')&&isvalid(playTimer),stop(playTimer);end
    end
    function value=videoPlaybackActive()
        value=playing;
    end
    function sequenceMovieChanged(~,~)
        stopVideoPlayback();videoSequencePlan=[];sequenceStarted=false;
        try
            if get(cbSequenceMovie,'Value')
                videoPlaybackInfo();
                if isempty(state.retainedUnderlay)&&~state.isAtlasWarped&&~state.isStepMotorAtlasWarped
                    current=state.scanSequence.scans{state.scanSequence.active};U=getUnderlayFull();
                    bgDefaultFull=U;origBgDefaultFull=U;underSrc=1;set(popUSrc,'Value',1);
                    state.retainedUnderlay=struct('source',current,'nativeBG',U,'revision',state.underlayRevision);
                end
                statusLine='Sequence mode: included scans play in order with fixed anatomy.';
            else,statusLine='Single scan playback.';end
            render();
        catch ME,set(cbSequenceMovie,'Value',0);statusLine=ME.message;render();end
    end
    function p=videoPlaybackInfo()
        if get(cbSequenceMovie,'Value')&&~isempty(state.scanSequence)
            if isempty(videoSequencePlan),videoSequencePlan=fusiVolumeSequencePlan(state.scanSequence);end
            p=videoSequencePlan;p.sequence=true;
            p.frame=find(p.scanIndices==state.scanSequence.active&p.localFrames==volume,1);
            if isempty(p.frame),p.frame=1;end
        else
            p=struct('sequence',false,'frames',1:nVols,'frame',volume,'timeSec',(0:nVols-1)*TR);
        end
        p.FPS=fps;
    end
    function setVideoPlaybackFrame(index,showFrame,exportPlan)
        if nargin<2,showFrame=true;end
        if nargin<3,p=videoPlaybackInfo();else,p=exportPlan;end
        validateattributes(index,{'numeric'},{'scalar','integer','>=',1,'<=',numel(p.frames)});
        if p.sequence
            target=p.scanIndices(index);
            if target~=state.scanSequence.active
                set(popOverlayScan,'Value',target);overlayScanChanged([],[],true);
                if isappdata(fig,'FUSIScanSequenceError'),error('deConfUSIon:VideoSequence','%s',getappdata(fig,'FUSIScanSequenceError'));end
            end
            volume=p.localFrames(index);
        else,volume=index;end
        frame=max(1,min(nFrames,round((volume-1)*par.interpol+1)));set(slVol,'Value',volume);if showFrame,render(true);end
    end
    function name=videoScanName()
        name=regexp(fileLabel,'scan\d+[^ |]*','match','once','ignorecase');
        if isempty(name),name=fileLabel;if numel(name)>45,name=name(1:45);end,end
    end
    function sequenceUnderlayChanged(~,~)
        stopVideoPlayback();sequenceStarted=false;q=state.scanSequence;index=get(popSequenceUnderlay,'Value')-1;
        if isempty(q),return;end
        if index==0
            state.videoUnderlayKey='';state.retainedUnderlay=[];statusLine='The current underlay will stay fixed during sequence playback.';render();return;
        end
        progress=fusiBaselineProgress('open','Loading fixed sequence underlay');guard=onCleanup(@()fusiBaselineProgress('close',progress)); %#ok<NASGU>
        try
            d=q.scans{index};current=q.scans{q.active};
            if index==q.active,nativeBG=origBgDefaultFull;
            else
                [q,readyBaseline]=fusiScanSequence('prepare',q,baseline,origI,TR,par);
                [proc,~,~,~]=fusiScanSequence('load',q,index,readyBaseline,par,@(fraction,message)fusiBaselineProgress('update',progress,fraction,message));nativeBG=proc.bg;
                state.scanSequence=q;par.scanSequence=q;
            end
            if ~state.isAtlasWarped&&~state.isStepMotorAtlasWarped
                bgDefaultFull=fusiScanSequence('mapVolume',nativeBG,d,current);origBgDefaultFull=bgDefaultFull;bg=bgDefaultFull;
                underSrc=1;set(popUSrc,'Value',1);underSrcLabel=['Doppler: ' d.label];
            end
            state.videoUnderlayKey=d.key;state.retainedUnderlay=struct('source',d,'nativeBG',nativeBG,'revision',state.underlayRevision);
            playbackUnderlayCache=[];statusLine=['Fixed underlay: ' d.label];refreshScanSequenceControls();render();
        catch ME,statusLine=['Underlay selection failed: ' ME.message];refreshScanSequenceControls();render();end
    end

    function baselineSourceChanged(~,~)
        try
            playing=false;set(playBtn,'Value',0,'String','Play');
            if isa(playTimer,'timer')&&isvalid(playTimer),stop(playTimer);end
            if isappdata(fig,'FUSIBaselineError'),rmappdata(fig,'FUSIBaselineError');end
            assert(~(isfield(par,'videoInputIsPSC')&&par.videoInputIsPSC),'deConfUSIon:BaselineRaw','This viewer contains PSC only. Open the raw/preprocessed scan from Studio to change its absolute baseline.');
            if isappdata(fig,'FUSIBaselineRequest')
                b=getappdata(fig,'FUSIBaselineRequest');rmappdata(fig,'FUSIBaselineRequest');
            else
                b=fusiBaselineSourceDialog(baseline,TR,size(origI,1:ndims(origI)-1),getDatasetRootForVideoSelectors(),par);
            end
            if isempty(b),return;end
            if ~fusiBaselineReference('isExternal',baseline)&&fusiBaselineReference('isExternal',b),localBaselineReset=baseline;end
            if fusiBaselineReference('isExternal',b),b.localBaseline=localBaselineReset;end
            sequenceBaseline=[];
            if ~isempty(state.scanSequence)&&numel(state.scanSequence.scans)>1&&~isappdata(fig,'FUSIScanSequenceApplying')
                sequenceBaseline=state.scanSequence;
                if fusiBaselineReference('isExternal',b)
                    sequenceBaseline.normMode='shared';
                elseif strcmp(sequenceBaseline.normMode,'local')
                    sequenceBaseline.localWindowSec=[b.start b.end];
                else
                    sequenceBaseline.sharedReference=[];
                end
                [sequenceBaseline,b]=fusiScanSequence('prepare',sequenceBaseline,b,origI,TR,par);
            end
            if fusiBaselineNeedsRecalculation(baseline,b)
                proc=fusiApplyBaseline(origI,TR,par,b,nFrames);
                updatedPSC=proc.PSC;updatedI=proc.I1;
                if state.isAtlasWarped
                    updatedPSC=scmWarpMappedSeries(updatedPSC,state.currentROIMapping,[ny nx nZ]);
                    updatedI=scmWarpMappedSeries(updatedI,state.currentROIMapping,[ny nx nZ]);
                end
                PSC=updatedPSC;origPSC=proc.PSC;I_interp=updatedI;origI_interp=proc.I1;
                count=getappdata(fig,'FUSIBaselineRecomputations');if isempty(count),count=0;end
                setappdata(fig,'FUSIBaselineRecomputations',count+1);
            end
            baseline=b;
            if ~isempty(sequenceBaseline),state.scanSequence=sequenceBaseline;par.scanSequence=sequenceBaseline;refreshScanSequenceControls();end
            set(btnBaselineSource,'TooltipString',fusiBaselineReference('label',baseline));
            statusLine=['Baseline: ' fusiBaselineReference('label',baseline)];render();
        catch ME
            setappdata(fig,'FUSIBaselineError',ME.message);
            statusLine=['Baseline failed: ' ME.message];render();
        end
    end

    function resetLocalBaseline(~,~)
        if ~fusiBaselineReference('isExternal',baseline),statusLine='This scan already uses its local baseline.';render();return;end
        setappdata(fig,'FUSIBaselineRequest',localBaselineReset);baselineSourceChanged();
    end

    function openSCM(~,~)
        try
            PSC_fast = PSC;
            bg_fast  = getUnderlayFull();

            if nZ == 1
                mask_fast = any(mask(:,:,1,:), 4);
            else
                mask_fast = false(ny, nx, nZ);
                for zz = 1:nZ
                    mask_fast(:,:,zz) = any(mask(:,:,zz,:), 4);
                end
            end

            % An empty editor mask means full view, as in Video rendering.
            if ~any(mask_fast(:)),mask_fast=[];end
            parSCM=par;parSCM.fusiOriginalScanKey=state.originalScanKey;parSCM.scanSequence=state.scanSequence;
            parSCM.baselineRawIsPSC=isfield(par,'videoInputIsPSC')&&par.videoInputIsPSC;
            if state.isAtlasWarped&&isfield(state,'atlasUnderlayKey')&&~isempty(state.atlasUnderlayKey)
                parSCM.fusiAtlasDisplayContext=struct('bundle',state.pendingAtlasUnderlay3D, ...
                    'nativePSC',origPSC,'nativeBG',origBgDefaultFull,'nativeMask',origMask, ...
                    'nativeMaskIsInclude',origMaskIsInclude,'slice',sliceIdx, ...
                    'regionScheme',state.regionScheme,'appearance',uState,'mapping',state.currentROIMapping);
                if ~parSCM.baselineRawIsPSC,parSCM.fusiAtlasDisplayContext.nativePower=origI;end
            elseif isfield(parSCM,'fusiAtlasDisplayContext'),parSCM=rmfield(parSCM,'fusiAtlasDisplayContext');end
            child=SCM_gui( ...
                PSC_fast, bg_fast, TR, parSCM, baseline, ...
                nVols, ...
                I, I_interp, fps, maxFPS, ...
                mask_fast, maskIsInclude, ...
                applyRejection, QC, fileLabel, sliceIdx);
            setappdata(fig,'FUSILastOpenedSCM',child);

            statusLine = 'SCM opened (mask transferred).';
            render();
        catch ME
            statusLine = ['SCM failed: ' ME.message];
            render();
        end
    end

% =========================================================
% SAVE MP4
% =========================================================
function saveVideo(~,~)
    if videoExporting,return;end
    videoExporting=true;
    exportControls=findall(fig,'-property','Enable');exportEnabled=get(exportControls,'Enable');
    if ischar(exportEnabled),exportEnabled={exportEnabled};end
    set(exportControls,'Enable','off');
    exportGuard=onCleanup(@()finishVideoExport(exportControls,exportEnabled)); %#ok<NASGU>
    vid = [];
    paperVid = [];
    savedFiles = {};
    exportStarted = tic;
    exportFig = [];
    exportAx = [];
    infoAx = [];
    exportImg = [];
    infoText = [];

    oldVolume   = volume;
    oldPlaying  = playing;
    oldSliceIdx = sliceIdx;
    oldScanIndex=0;if ~isempty(state.scanSequence),oldScanIndex=state.scanSequence.active;end
    oldTR=TR;exportPlan=[];exportCount=0;
    exportUnderlay=underSrcLabel;exportUnderlayKey=state.videoUnderlayKey;

    try
        stopVideoPlayback();
        if isappdata(fig,'FUSIVideoExportRequest')
            selection=getappdata(fig,'FUSIVideoExportRequest');rmappdata(fig,'FUSIVideoExportRequest');
        elseif ~isempty(state.scanSequence)&&numel(state.scanSequence.scans)>1
            selection=fusiVideoExportDialog(state.scanSequence,nZ,sliceIdx,fileLabel);
        else
            selection=struct('scope','current','slices',1);
            if nZ>1
                answer=inputdlg({sprintf('Slices to export (1-%d). Examples: 1 2 10 or 7:9',nZ)}, ...
                    'Export slices',1,{num2str(sliceIdx)});
                if isempty(answer),selection=[];
                elseif numel(answer)==2,selection.slices=[answer{1} ':' answer{2}];
                else,selection.slices=answer{1};end
            end
        end
        if isempty(selection),statusLine='Export cancelled.';render();return;end
        selectedSlices=fusiMovieExportSlices(selection.slices,nZ);
        assert(any(strcmp(selection.scope,{'sequence','current'})), ...
            'deConfUSIon:VideoExportScope','Choose all included scans or the selected signal overlay.');
        exportPar=par;exportPar.scanSequence=state.scanSequence;
        if strcmp(selection.scope,'sequence')
            exportPlan=fusiVolumeSequencePlan(state.scanSequence);exportPlan.sequence=true;
            if isempty(state.retainedUnderlay)&&~state.isAtlasWarped&&~state.isStepMotorAtlasWarped
                current=state.scanSequence.scans{state.scanSequence.active};U=getUnderlayFull();
                bgDefaultFull=U;origBgDefaultFull=U;underSrc=1;set(popUSrc,'Value',1);
                state.retainedUnderlay=struct('source',current,'nativeBG',U,'revision',state.underlayRevision);
            end
        else
            exportPlan=struct('sequence',false,'frames',1:nVols);
        end
        exportCount=numel(exportPlan.frames);
        % ---------------------------------------------------------
        % EXPORT SETTINGS
        % ---------------------------------------------------------
        % Use the selected playback speed, with every acquired volume.
        exportFPS = max(1, fps);

        % Faster than exportgraphics+PNG, but still decent quality
        exportQuality = 75;

        % Keep 1 written frame per volume
        repeatEachFrame = 1;
        % ---------------------------------------------------------

        % baseline text
        baseStart = NaN;
        baseEnd   = NaN;
        baseMode  = 'sec';
        try
            if isstruct(baseline)
                if isfield(baseline,'start') && ~isempty(baseline.start) && isfinite(baseline.start)
                    baseStart = double(baseline.start);
                end
                if isfield(baseline,'end') && ~isempty(baseline.end) && isfinite(baseline.end)
                    baseEnd = double(baseline.end);
                end
                if isfield(baseline,'mode') && ~isempty(baseline.mode)
                    baseMode = char(baseline.mode);
                end
            end
        catch
        end

        if fusiBaselineReference('isExternal',baseline)
            baselineStr=['Baseline: ' fusiBaselineReference('label',baseline)];
        elseif isfinite(baseStart) && isfinite(baseEnd)
            baselineStr = sprintf('Baseline %.0f-%.0f %s', baseStart, baseEnd, baseMode);
        else
            baselineStr = 'Baseline n/a';
        end

        % stop playback during export
        playing = false;
        if ishandle(playBtn)
            set(playBtn,'Value',0,'String','Play');
        end
        try
            if exist('playTimer','var') && isa(playTimer,'timer') && isvalid(playTimer)
                stop(playTimer);
            end
        catch
        end

        % use current data size to define export window
        bgFullActive0 = getUnderlayFull();
        bg20 = getBg2DForSlice(bgFullActive0, max(1,min(nZ,sliceIdx)));
        if hasAtlasDisplay(),bg20=state.atlasDisplay3D.getSlice(max(1,min(nZ,sliceIdx)));end
        bg20=regionColorForDisplay(bg20,sliceIdx,hasAtlasDisplay());
        bgRGB0 = renderUnderlayRGB(bg20);

        if ndPSC == 4
            A0 = squeeze(PSC(:,:,max(1,min(nZ,sliceIdx)), max(1,min(nFrames,frame))));
        elseif ndPSC == 3
            A0 = PSC(:,:,max(1,min(nFrames,frame)));
        else
            A0 = PSC;
        end

        if ~hasAtlasDisplay() && (size(bgRGB0,1) ~= size(A0,1) || size(bgRGB0,2) ~= size(A0,2))
            bgRGB0 = forceRgbToSize(bgRGB0, size(A0,1), size(A0,2));
        end

        imgH = size(bgRGB0,1);
        imgW = size(bgRGB0,2);

        scr = get(0,'ScreenSize');
        % Freeze the displayed coordinate system, physical aspect and image
        % rectangle for the whole export. The paper companion crops the
        % information bar; it never enlarges/reflows this same image axes.
        exportX=[1 imgW];exportY=[1 imgH];
        if hasAtlasDisplay()
            exportX=state.atlasDisplay3D.xData;exportY=state.atlasDisplay3D.yData;
        end
        exportAspect=double(get(ax,'DataAspectRatio'));
        infoBarPx = 56;if exportPlan.sequence,infoBarPx=76;end
        exportImgH = min([900 max(520,imgH*3) max(2,scr(4)-180-infoBarPx)]);
        physicalRatio=(diff(exportX)+1)/exportAspect(1)/((diff(exportY)+1)/exportAspect(2));
        exportW = min([1700 max(1000,round(exportImgH*physicalRatio)) max(2,scr(3)-80)]);
        % H.264 needs even dimensions; avoid encoder padding/cropping.
        exportW=2*floor(exportW/2);exportImgH=2*floor(exportImgH/2);
        exportH = exportImgH + infoBarPx;
        posX = max(30, round((scr(3)-exportW)/2));
        posY = max(60, round((scr(4)-exportH)/2));

        % clean export figure with separate top information bar
        exportFig = figure( ...
            'Color','k', ...
            'MenuBar','none', ...
            'ToolBar','none', ...
            'NumberTitle','off', ...
            'Name','Exporting fUSI video...', ...
            'Tag','FUSIVideoMovieCanvas','Resize','off','DockControls','off', ...
            'Units','pixels', ...
            'Position',[posX posY exportW exportH], ...
            'Renderer','opengl', ...
            'Visible','on');
        exportCleanup=onCleanup(@()deleteExportFigure(exportFig)); %#ok<NASGU>

        infoAx = axes('Parent',exportFig, ...
            'Units','pixels', ...
            'Position',[1 exportImgH+1 exportW infoBarPx], ...
            'Color','k', ...
            'XColor','k', ...
            'YColor','k', ...
            'XTick',[], ...
            'YTick',[], ...
            'Box','off');
        xlim(infoAx,[0 1]);
        ylim(infoAx,[0 1]);
        axis(infoAx,'off');

        infoText = text(infoAx, 0.01, 0.50, '', ...
            'Units','normalized', ...
            'Color','w', ...
            'FontName','Arial', ...
            'FontSize',12, ...
            'FontWeight','bold', ...
            'HorizontalAlignment','left', ...
            'VerticalAlignment','middle', ...
            'Interpreter','none');

        exportAx = axes('Parent',exportFig, ...
            'Units','pixels', ...
            'Position',[1 1 exportW exportImgH], ...
            'Color','k');
        exportImg = image(exportAx, zeros(imgH, imgW, 3, 'single'));
        set(exportImg,'XData',exportX,'YData',exportY);
        interpolation='bilinear';if state.sharpPixels,interpolation='nearest';end
        if isprop(exportImg,'Interpolation'),set(exportImg,'Interpolation',interpolation);end
        set(exportAx,'Visible','off','YDir','reverse','Color','k', ...
            'XLim',exportX+[-.5 .5],'YLim',exportY+[-.5 .5], ...
            'XLimMode','manual','YLimMode','manual','DataAspectRatio',exportAspect, ...
            'PlotBoxAspectRatioMode','auto','PositionConstraint','innerposition');
        paperTime=text(exportAx,.985,.985,'','Units','normalized','Color','w', ...
            'FontName','Arial','FontSize',16,'FontWeight','bold','HorizontalAlignment','right', ...
            'VerticalAlignment','top','Interpreter','none','Visible','off');
        annotatedFrameSize=[];paperFrameSize=[];

        [videosDir,exportIdentity]=fusiMovieExportFolder(exportPar,fileLabel,'Videos',48,exportPlan.sequence);

        for zz = selectedSlices
            sliceIdx = zz;
            volume   = 1;
            frame    = 1;

            outFile = fullfile(videosDir, ...
                sprintf('video_z%02d.mp4',zz));
            movieProfile='MPEG-4';
            if ~ispc&&~ismac,[outFile,movieProfile]=fusiMovieOutput(outFile);end

            disp('--- SAVE VIDEO DEBUG ---');
            disp(['slice         = ' num2str(zz)]);
            disp(['videosDir     = ' videosDir]);
            disp(['outFile       = ' outFile]);
            disp(['exportFPS     = ' num2str(exportFPS)]);
            disp(['exportQuality = ' num2str(exportQuality)]);

            paperFile=fusiPaperMoviePath(outFile);
            movieStage=fusiMovieStage({outFile,paperFile});discardStage=onCleanup(movieStage.cleanup);
            vid = VideoWriter(movieStage.files{1}, movieProfile);
            vid.FrameRate = exportFPS;
            vid.Quality   = exportQuality;
            open(vid);
            paperVid=VideoWriter(movieStage.files{2},movieProfile);paperVid.FrameRate=exportFPS;paperVid.Quality=exportQuality;
            open(paperVid);

            for v = 1:exportCount
                setVideoPlaybackFrame(v,false,exportPlan);
                sliceIdx=zz;

                % -------------------------------------------------
                % Build export RGB directly (full frame, no colorbar)
                % -------------------------------------------------
                bgFullActive = getUnderlayFull();
                bg2 = getBg2DForSlice(bgFullActive, sliceIdx);
                atlasHighQuality=hasAtlasDisplay();
                if atlasHighQuality,bg2=state.atlasDisplay3D.getSlice(sliceIdx);end
                bg2=regionColorForDisplay(bg2,sliceIdx,atlasHighQuality);
                bgRGB = renderUnderlayRGB(bg2);

                if ndPSC == 4
                    A = squeeze(PSC(:,:,sliceIdx, frame));
                elseif ndPSC == 3
                    A = PSC(:,:,frame);
                else
                    A = PSC;
                end

                A = double(A);
                A(~isfinite(A)) = 0;

                if ~atlasHighQuality && (size(bgRGB,1) ~= size(A,1) || size(bgRGB,2) ~= size(A,2))
                    bgRGB = forceRgbToSize(bgRGB, size(A,1), size(A,2));
                end

                if overlaySmoothSigma > 0
                    filtSize = max(3, 2*ceil(2*overlaySmoothSigma)+1);
                    try
                        if exist('imgaussfilt','file')
                            A = imgaussfilt(A, overlaySmoothSigma, ...
                                'FilterSize', filtSize, ...
                                'Padding', 'replicate');
                        else
                            h = fspecial('gaussian', [filtSize filtSize], overlaySmoothSigma);
                            A = imfilter(A, h, 'replicate');
                        end
                    catch
                    end
                end

                cax = par.previewCaxis;
                if numel(cax) ~= 2 || ~isfinite(cax(1)) || ~isfinite(cax(2)) || diff(cax) <= 0
                    cax = [0 100];
                end

               M = squeeze(mask(:,:,sliceIdx, volume));
M = logical(M);

if size(M,1) ~= size(A,1) || size(M,2) ~= size(A,2)
    M = resizeLogical2D(M, size(A,1), size(A,2));
end

if any(M(:))
    if maskIsInclude
        showMask0 = M;
    else
        showMask0 = ~M;
    end
    baseMaskOverlay = double(showMask0);
else
    showMask0 = true(size(M));
    baseMaskOverlay = 1;
end

if viewMaskedOnly && any(M(:))
    dimFactor = 0.12;
    displayMask=resizeVideoDisplayLayer(showMask0,size(bgRGB,[1 2]),'nearest');
    show3 = repmat(displayMask,[1 1 3]);
    bgRGB = bgRGB .* (show3 + dimFactor*(~show3));
end

[dispMap, alphaMap] = buildDisplayedOverlay(A, baseMaskOverlay);

A_scaled = (dispMap - cax(1)) ./ (cax(2) - cax(1) + eps);
A_scaled = max(0, min(1, A_scaled));
pscRGB = ind2rgb(uint8(A_scaled * (Nc-1)), mapA);
if atlasHighQuality
    pscRGB=resizeVideoDisplayLayer(pscRGB,size(bgRGB,[1 2]));
    alphaMap=resizeVideoDisplayLayer(alphaMap,size(bgRGB,[1 2]));
end

a3 = repmat(alphaMap,[1 1 3]);
baseRGB = (1-a3).*bgRGB + a3.*pscRGB;
outRGB = baseRGB;

                if ~viewMaskedOnly && any(M(:))
                    displayMask=resizeVideoDisplayLayer(M,size(bgRGB,[1 2]),'nearest');
                    maskRGB = cat(3, ...
                        ones(size(bgRGB,1), size(bgRGB,2)) * maskColor(1), ...
                        ones(size(bgRGB,1), size(bgRGB,2)) * maskColor(2), ...
                        ones(size(bgRGB,1), size(bgRGB,2)) * maskColor(3));
                    M3 = repmat(displayMask,[1 1 3]);
                    alphaUse = maskAlpha;
                    if editorMode
                        alphaUse = max(0.6, maskAlpha);
                    end
                    outRGB = outRGB .* (1 - alphaUse .* M3) + maskRGB .* (alphaUse .* M3);
                end
                % -------------------------------------------------

                hNow = size(outRGB,1);
                wNow = size(outRGB,2);
                if hNow~=imgH || wNow~=imgW
                    error('deConfUSIon:VideoExportGeometry', ...
                        'The image dimensions changed during export. Reopen Video GUI and retry.');
                end
                set(exportImg,'CData',outRGB);

                t = (volume - 1) * TR;
                scanCaption='';
                if exportPlan.sequence,scanCaption=sprintf('%s | Sequence %d/%d | ',videoScanName(),v,exportCount);end

              header=sprintf([ ...
    '%sSlice %d/%d | Vol %d/%d | t = %.1f / %.1f s | ' ...
    'Sigma %.2f | Alpha [%.0f %.0f] | Range %.1f-%.1f%% | %s'], ...
    scanCaption,zz, max(1,nZ), volume, nVols, t, Tmax, ...
    overlaySmoothSigma, modMinAbs, modMaxAbs, ...
    cax(1), cax(2), baselineStr);
                if exportPlan.sequence
                    header=sprintf('%s | local t = %.1f / %.1f s | slice %d/%d\nRange %.1f-%.1f%% | %s | %s', ...
                        scanCaption,t,Tmax,zz,max(1,nZ),cax(1),cax(2),baselineStr,exportUnderlay);
                end
                set(infoText,'String',header);
                set(exportFig,'Name',sprintf('Exporting slice %d | frame %d/%d | %s',zz,v,exportCount,videoScanName()));

                % Every acquired volume must be rendered synchronously.
                % limitrate can capture stale pixels/layout from its previous
                % paper-ready frame, producing apparent zooms or static frames.
                drawnow nocallbacks;
                fr = getframe(exportFig);
                if isempty(annotatedFrameSize),annotatedFrameSize=size(fr.cdata);end
                if ~isequal(size(fr.cdata),annotatedFrameSize)
                    error('deConfUSIon:VideoExportGeometry','The movie canvas changed size during export.');
                end

                for rr = 1:repeatEachFrame
                    writeVideo(vid, fr);
                end
                % Capture this fixed image rectangle without the information
                % bar. Only the timestamp changes; geometry stays untouched.
                stamp=sprintf('t = %.1f s',t);
                if exportPlan.sequence,stamp=sprintf('%s | t = %.1f s',videoScanName(),t);end
                set(paperTime,'String',stamp,'Visible','on');
                drawnow nocallbacks;paperFrame=getframe(exportFig,[0 0 exportW exportImgH]);
                if isempty(paperFrameSize),paperFrameSize=size(paperFrame.cdata);end
                if ~isequal(size(paperFrame.cdata),paperFrameSize)
                    error('deConfUSIon:VideoExportGeometry','The paper-ready movie canvas changed size during export.');
                end
                for rr=1:repeatEachFrame,writeVideo(paperVid,paperFrame);end
                set(paperTime,'Visible','off');
            end

            close(vid);
            vid = [];
            close(paperVid);paperVid=[];
            movieStage.commit();clear discardStage;
            savedFiles=[savedFiles {outFile paperFile}]; %#ok<AGROW>
            if ispc||ismac,fprintf('Video saved: %s\nPaper-ready MP4 saved: %s\n',outFile,paperFile);
            else,fprintf('Video saved: %s\nPaper-ready AVI saved: %s\n',outFile,paperFile);end
        end

        try
            if ~isempty(exportFig) && ishandle(exportFig)
                delete(exportFig);
            end
        catch
        end

        restoreVideoScan(oldScanIndex);
        volume   = oldVolume;
        playing  = oldPlaying;
        sliceIdx = oldSliceIdx;

        if ishandle(slVol)
            set(slVol,'Value',volume);
        end

        frame = (volume - 1) * par.interpol + 1;
        frame = max(1, min(nFrames, round(frame)));
        render();

        if oldPlaying
            try
                playing = true;
                if ishandle(playBtn)
                    set(playBtn,'Value',1,'String','Pause');
                end
                if exist('playTimer','var') && isa(playTimer,'timer') && isvalid(playTimer)
                    set(playTimer,'Period',1/max(fps,0.1));
                    start(playTimer);
                end
            catch
            end
        else
            playing = false;
            if ishandle(playBtn)
                set(playBtn,'Value',0,'String','Play');
            end
        end

        statusLine = sprintf('Annotated and paper-ready videos saved (slices %s, %d frames each) in: %s',num2str(selectedSlices),exportCount,videosDir);
        render();
        manifest=struct('export',exportIdentity,'files',{savedFiles},'slices',[min(selectedSlices) max(selectedSlices)], ...
            'selectedSlices',selectedSlices,'exportScope',selection.scope, ...
            'frameCount',exportCount,'TRSeconds',oldTR,'FPS',exportFPS,'baseline',baselineStr, ...
            'underlay',exportUnderlay,'underlayScanKey',exportUnderlayKey,'overlaySmoothSigma',overlaySmoothSigma,'caxis',cax);
        if exportPlan.sequence
            manifest.sequence=exportPlan;
            manifest.sequence.normalization=state.scanSequence.normMode;
            manifest.sequence.baselineWindowSec=state.scanSequence.localWindowSec;
            manifest.sequence.timeConvention='Local time restarts at each scan; sequence timeline follows selected order. Acquisition gaps are not inferred.';
        end
        settingsFile=fullfile(videosDir,'export_settings.json');
        fid=fopen(settingsFile,'w');
        if fid<0,error('deConfUSIon:VideoExportSettings','Cannot save export settings: %s',settingsFile);end
        settingsGuard=onCleanup(@()fclose(fid));fprintf(fid,'%s',jsonencode(manifest,'PrettyPrint',true));clear settingsGuard;
        savedFiles{end+1}=settingsFile;
        setappdata(fig,'FUSIVideoLastExport',manifest);
        fusiExportSavedDialog(savedFiles,toc(exportStarted));

    catch ME
        try,if ~isempty(paperVid),close(paperVid);end,catch,end
        try
            if ~isempty(vid)
                close(vid);
            end
        catch
        end

        try
            if ~isempty(exportFig) && ishandle(exportFig)
                delete(exportFig);
            end
        catch
        end

        try,restoreVideoScan(oldScanIndex);catch,end
        volume   = oldVolume;
        playing  = false;
        sliceIdx = oldSliceIdx;

        try
            if ishandle(playBtn)
                set(playBtn,'Value',0,'String','Play');
            end
            if ishandle(slVol)
                set(slVol,'Value',volume);
            end
            frame = (volume - 1) * par.interpol + 1;
            frame = max(1, min(nFrames, round(frame)));
            render();
        catch
        end

        statusLine = ['Video save failed: ' ME.message];
        render();
        if ispc||ismac,errordlg(sprintf('MP4 export failed:\n\n%s', ME.message), 'Save MP4 failed');
        else,errordlg(sprintf('AVI export failed:\n\n%s',ME.message),'Save AVI failed');end
    end
end

function finishVideoExport(controls,enabled)
    videoExporting=false;
    for k=1:numel(controls),if isgraphics(controls(k)),set(controls(k),'Enable',enabled{k});end,end
end
function restoreVideoScan(index)
    if index>0&&~isempty(state.scanSequence)&&index~=state.scanSequence.active
        set(popOverlayScan,'Value',index);overlayScanChanged([],[],true);
        if isappdata(fig,'FUSIScanSequenceError'),error('deConfUSIon:VideoSequence','%s',getappdata(fig,'FUSIScanSequenceError'));end
    end
end

function deleteExportFigure(h)
    if ~isempty(h) && isgraphics(h),delete(h);end
end
% =========================================================
% SAVE MASK
% =========================================================
    function saveMaskMat(~,~)
        [f,p] = uiputfile('*.mat','Save mask / bundle');
        if isequal(f,0)
            return;
        end

        out = struct();

        out.loadedMask = mask;
        out.loadedMaskIsInclude = maskIsInclude;

        out.overlayMask = mask;
        out.overlayMaskIsInclude = maskIsInclude;

        out.mask = mask;
        out.maskIsInclude = maskIsInclude;

        out.brainImage = bgDefaultFull;

        out.brainMask = deriveBrainMaskFromUnderlayVideo(bgDefaultFull, ny, nx, nZ);
        out.brainMaskIsInclude = true;

        out.metadata = struct();
        out.metadata.TR = TR;
        out.metadata.nVols = nVols;
        out.metadata.nZ = nZ;
        out.metadata.created = datestr(now);
        out.metadata.script = mfilename;
        out.metadata.baseline = baseline;
        out.metadata.note = 'Mask bundle saved from fUSI Video GUI';

        maskBundle = struct();
        maskBundle.loadedMask = out.loadedMask;
        maskBundle.loadedMaskIsInclude = out.loadedMaskIsInclude;
        maskBundle.overlayMask = out.overlayMask;
        maskBundle.overlayMaskIsInclude = out.overlayMaskIsInclude;
        maskBundle.mask = out.mask;
        maskBundle.maskIsInclude = out.maskIsInclude;
        maskBundle.brainImage = out.brainImage;
        maskBundle.brainMask = out.brainMask;
        maskBundle.brainMaskIsInclude = out.brainMaskIsInclude;
        maskBundle.metadata = out.metadata;

        out.maskBundle = maskBundle;

        destination=fusiAnalysisOutputPath(fullfile(p,f));
        if ~isfolder(fileparts(destination)),mkdir(fileparts(destination));end
        save(destination,'-struct','out','-v7.3');
        statusLine = ['Mask bundle saved: ' destination];
        render();
    end

% =========================================================
% SAVE INTERPOLATED DATA
% =========================================================
    function saveInterpolatedMat(~,~)
        [f,p] = uiputfile('*.mat','Save interpolated fUSI data');
        if isequal(f,0)
            return;
        end

        out = struct();
        out.I = I_interp;

        metadata = struct();
        metadata.TR = TR;
        metadata.baseline = baseline;
        metadata.date = datestr(now);
        metadata.script = mfilename;
        out.metadata = metadata;

        destination=fusiAnalysisOutputPath(fullfile(p,f));
        if ~isfolder(fileparts(destination)),mkdir(fileparts(destination));end
        save(destination,'-struct','out','-v7.3');
        statusLine = ['Interpolated data saved: ' destination];
        render();
    end

% =========================================================
% HELP
% =========================================================
    function showHelpDialog(~,~)
        deConfUSIon_ui('help','Video'); return;
        hf = figure('Name','Help - fUSI Video GUI', ...
            'Color',[0.06 0.06 0.06], ...
            'MenuBar','none','ToolBar','none', ...
            'NumberTitle','off', ...
            'Position',[250 120 920 740], ...
            'Resize','on', ...
            'WindowStyle','modal');

        msg = [ ...
            'TABS:\n' ...
            '  Video/Mask: playback + masking tools\n' ...
            '  Underlay: source + processing (robust, vessel, B/C/G)\n' ...
            '  Overlay: colormap + display range + threshold + alpha modulation\n\n' ...
            'MASK BEHAVIOR (SCM-LIKE):\n' ...
            '  If a mask exists for this slice/volume, overlay is restricted by Include/Exclude.\n' ...
            '  VIEW: MASKED dims outside region for clearer visualization.\n\n' ...
            'ALPHA MODULATION (SCM IDENTICAL):\n' ...
            'SIGN DISPLAY (SCM IDENTICAL):\n' ...
'  Positive only      = blackbdy_iso\n' ...
'  Negative only      = winter_brain_fsl\n' ...
'  Positive + Negative = signed_blackbdy_winter\n\n' ...
            '  OFF: alpha=(a/100)*thrMask*mask\n' ...
            '  ON : alpha=(a/100)*mod*thrMask*mask\n\n' ...
            'SHORTCUTS:\n' ...
            '  M: Auto mask\n' ...
            '  F: Fill region at cursor\n' ...
            '  Mouse wheel: change slice\n' ...
            ];

        uicontrol('Style','edit','Parent',hf, ...
            'Units','normalized','Position',[0.03 0.03 0.94 0.94], ...
            'String',sprintf(msg), ...
            'ForegroundColor',[0.90 0.90 0.90], ...
            'BackgroundColor',[0.12 0.12 0.12], ...
            'FontName','Arial', ...
            'FontSize',14, ...
            'HorizontalAlignment','left', ...
            'Max',2,'Min',0, ...
            'Enable','inactive');
    end

% =========================================================
% MOUSE PAINTING
% =========================================================
    function mouseDown(~,~)
        if playing || ~editorMode
            return;
        end
        mouseIsDown = true;

        sel = get(fig,'SelectionType');
        if strcmp(sel,'normal')
            paintMode = 'add';
        elseif strcmp(sel,'alt')
            paintMode = 'remove';
        else
            mouseIsDown = false;
            return;
        end

        applyPaintAtCursor();
    end

    function mouseUp(~,~)
        mouseIsDown = false;
        paintMode = '';
    end

    function mouseMoveVideo(~,~)
        if ~ishandle(ax)
            return;
        end

        cp = get(ax,'CurrentPoint');
        x = cp(1,1);
        yv = cp(1,2);
        if x>=1 && x<=nx && yv>=1 && yv<=ny
            lastMouseXY = [x yv];
        end

        if ~mouseIsDown || ~editorMode || playing
            return;
        end
        applyPaintAtCursor();
    end

    function applyPaintAtCursor()
        cp = get(ax,'CurrentPoint');
        x = round(cp(1,1));
        yv = round(cp(1,2));
        if x<1 || x>nx || yv<1 || yv>ny
            return;
        end

        brush = makeBrushMask(x, yv, brushRadius, ny, nx);

        if strcmp(paintMode,'add')
            if applyToAllFrames
                mask(:,:,sliceIdx,:) = mask(:,:,sliceIdx,:) | repmat(brush,[1 1 1 nVols]);
            else
                mask(:,:,sliceIdx,volume) = mask(:,:,sliceIdx,volume) | brush;
            end
        else
            if applyToAllFrames
                mask(:,:,sliceIdx,:) = mask(:,:,sliceIdx,:) & ~repmat(brush,[1 1 1 nVols]);
            else
                mask(:,:,sliceIdx,volume) = mask(:,:,sliceIdx,volume) & ~brush;
            end
        end

        statusLine = '';
        render();
    end

% =========================================================
% KEYBOARD SHORTCUTS
% =========================================================
    function keyPressHandler(~,evt)
        if ~isfield(evt,'Key')
            return;
        end
        switch lower(evt.Key)
            case 'f'
                if any(isnan(lastMouseXY))
                    statusLine = 'Move mouse over image, then press F.';
                    render();
                    return;
                end
                fillAtXY(lastMouseXY(1), lastMouseXY(2));
            case 'm'
                autoMask();
        end
    end

    function fillRegion(~,~)
        if any(isnan(lastMouseXY))
            statusLine = 'Move mouse over image, then press F.';
            render();
            return;
        end
        fillAtXY(lastMouseXY(1), lastMouseXY(2));
    end

    function fillAtXY(xf,yf)
        x0 = round(xf);
        y0 = round(yf);
        if x0<1 || x0>nx || y0<1 || y0>ny
            statusLine = 'Fill aborted: outside image.';
            render();
            return;
        end
        fillRegionAtSeed(x0,y0);
    end

% =========================================================
% AUTO MASK + FILL LOGIC
% =========================================================
    function autoMask()
        if ndPSC == 4
            P = squeeze(max(abs(PSC(:,:,sliceIdx,:)),[],4));
        elseif ndPSC == 3
            P = max(abs(PSC),[],3);
        else
            P = abs(PSC);
        end
        P(~isfinite(P)) = 0;

        vec = P(:);
        medv = median(vec);
        madv = median(abs(vec - medv)) + eps;
        thr = medv + 1.2*madv;

        autoM = P >= thr;

        try
            se = strel('disk', max(1,round(fillWindowR/3)));
            autoM = imopen(autoM,se);
            autoM = imclose(autoM,se);
            autoM = imfill(autoM,'holes');
            autoM = bwareaopen(autoM, 20);
        catch
        end

        if nnz(autoM) > fillMaxPixels
            try
                autoM = bwareafilt(autoM,1);
            catch
            end
        end

        if applyToAllFrames
            mask(:,:,sliceIdx,:) = repmat(autoM,[1 1 1 nVols]);
            statusLine = sprintf('AUTO MASK applied to ALL volumes (slice %d).', sliceIdx);
        else
            mask(:,:,sliceIdx,volume) = autoM;
            statusLine = sprintf('AUTO MASK applied to volume %d (slice %d).', volume, sliceIdx);
        end
        render();
    end

    function fillRegionAtSeed(x0,y0)
        if ndPSC == 4
            P = squeeze(max(abs(PSC(:,:,sliceIdx,:)),[],4));
        elseif ndPSC == 3
            P = max(abs(PSC),[],3);
        else
            P = abs(PSC);
        end
        P(~isfinite(P)) = 0;
        P = mat2gray_safe(P);

        centerVal = P(y0,x0);
        if ~isfinite(centerVal)
            statusLine = 'Fill aborted: invalid seed.';
            render();
            return;
        end

        Ww = max(1, round(fillWindowR));
        y1 = max(1, y0-Ww);
        y2 = min(ny, y0+Ww);
        x1 = max(1, x0-Ww);
        x2 = min(nx, x0+Ww);

        block = P(y1:y2, x1:x2);
        sigmaLocal = std(block(:));
        if ~isfinite(sigmaLocal) || sigmaLocal == 0
            sigmaLocal = 0.05;
        end

        thrDiff = fillSigmaFactor * sigmaLocal;
        region = abs(P - centerVal) <= thrDiff;

        try
            region = bwareaopen(region, 5);
            region = imfill(region,'holes');
        catch
        end

        if applyToAllFrames
            mask(:,:,sliceIdx,:) = mask(:,:,sliceIdx,:) | repmat(region,[1 1 1 nVols]);
        else
            mask(:,:,sliceIdx,volume) = mask(:,:,sliceIdx,volume) | region;
        end

        statusLine = sprintf('Fill grown at (%d,%d).', x0, y0);
        render();
    end

% =========================================================
% COLORBAR RANGE
% =========================================================
    function setColorbarRange(~,~)
    answer = darkInputDialog( ...
    'Set Signal Change Range', ...
    {'Lower limit (%):','Upper limit (%):'}, ...
    {num2str(par.previewCaxis(1)), num2str(par.previewCaxis(2))});
        if isempty(answer)
            return;
        end

        low = str2double(answer{1});
        high = str2double(answer{2});
        if isnan(low) || isnan(high) || high <= low
            errordlg('Invalid colorbar limits.');
            return;
        end

        par.previewCaxis = [low high];
        caxis(ax, par.previewCaxis);
        try
            set(cbar,'Limits',par.previewCaxis);
        catch
        end

        set(edRange,'String',sprintf('%.6g %.6g',low,high));

        absMax = max(abs([low high]));
        if ~isfinite(absMax) || absMax <= 0
            absMax = 1;
        end

        set(slThr,'Min',0,'Max',absMax);

        maskThreshold = min(max(maskThreshold, 0), absMax);
        set(slThr,'Value',maskThreshold);
        set(edThr,'String',sprintf('%.3g',maskThreshold));

        render();
    end

% =========================================================
% CLOSE HANDLER
% =========================================================
    function onCloseVideo(~,~)
        disposeVideoTimer();
        try
            setappdata(fig,'updatedMask',mask);
            setappdata(fig,'updatedMaskIsInclude',maskIsInclude);
        catch
        end
        delete(fig);
    end

    function disposeVideoTimer(~,~)
        if exist('playTimer','var')&&isa(playTimer,'timer')&&isvalid(playTimer)
            stop(playTimer);delete(playTimer);
        end
    end

% =========================================================
% UNDERLAY CORE
% =========================================================
  function bgFull = getUnderlayFull()
    switch underSrc
        case 1
            bgFull = bgDefaultFull;
        case 2
            if isempty(bgMeanFull), bgMeanFull = computeUnderlayFromI('mean'); end
            bgFull = bgMeanFull;
        case 3
            if isempty(bgMedianFull), bgMedianFull = computeUnderlayFromI('median'); end
            bgFull = bgMedianFull;
        case 4
            if isempty(bgMaxFull), bgMaxFull = computeUnderlayFromI('max'); end
            bgFull = bgMaxFull;
        case 5
            if isempty(bgP90Full), bgP90Full = computeUnderlayFromI('p90'); end
            bgFull = bgP90Full;
        case 6
            if isempty(bgFirstFull), bgFirstFull = computeUnderlayFromI('first'); end
            bgFull = bgFirstFull;
        case 7
            if isempty(bgFirstNFull), bgFirstNFull = computeUnderlayFromI('meanfirst'); end
            bgFull = bgFirstNFull;
        otherwise
            bgFull = bgDefaultFull;
    end
end

    function bgFull = computeUnderlayFromI(method)
        dimT = ndims(I);
        if strcmpi(method,'mean')
            bgFull = mean(double(I), dimT);
            return;
        end
        if strcmpi(method,'first')
            subs1 = repmat({':'},1,dimT); subs1{dimT} = 1;
            bgFull = double(I(subs1{:}));
            return;
        end
        if strcmpi(method,'meanfirst')
            szf = size(I); Tf = szf(dimT);
            nf = max(1, min(Tf, round(underlayFirstN)));
            subsN = repmat({':'},1,dimT); subsN{dimT} = 1:nf;
            bgFull = mean(double(I(subsN{:})), dimT);
            return;
        end
        sz = size(I);
        T0 = sz(dimT);
        maxFrames = 600;
        if T0 <= maxFrames
            idx = 1:T0;
        else
            step = ceil(T0 / maxFrames);
            idx  = 1:step:T0;
        end
        subs = repmat({':'},1,dimT);
        subs{dimT} = idx;
        Isub = double(I(subs{:}));
        switch lower(method)
            case 'max'
                bgFull = max(Isub, [], dimT);
            case 'p90'
                Is = sort(Isub, dimT);
                nq = size(Is, dimT);
                kq = max(1, min(nq, round(0.90*nq)));
                subsK = repmat({':'},1,dimT); subsK{dimT} = kq;
                bgFull = Is(subsK{:});
            otherwise
                bgFull = median(Isub, dimT);
        end
    end

    function bg2 = getBg2DForSlice(bgIn, z)
    if ndims(bgIn) == 2
        bg2 = bgIn;
        return;
    end

    if ndims(bgIn) == 3
        % IMPORTANT:
        % Treat [Y X 3] as RGB ONLY for single-slice datasets.
        if (nZ == 1) && (size(bgIn,3) == 3)
            bg2 = bgIn;
            return;
        end

        z = max(1, min(size(bgIn,3), z));
        bg2 = bgIn(:,:,z);
        return;
    end

    if ndims(bgIn) == 4
        % RGB stack: [Y X 3 Z]
        if size(bgIn,3) == 3
            z = max(1, min(size(bgIn,4), z));
            bg2 = squeeze(bgIn(:,:,:,z));
            return;
        end

        % grayscale 4D -> mean over 4th dim, then slice
        tmp = mean(bgIn, 4);
        z = max(1, min(size(tmp,3), z));
        bg2 = tmp(:,:,z);
        return;
    end

    bg2 = squeeze(bgIn(:,:,1));
end

    function U01 = processUnderlay(Uin)
        U = double(Uin);
        U(~isfinite(U)) = 0;

        switch uState.mode
            case 1
                U = mat2gray_safe(U);
            case 2
                U = clip01_percentile(U,1,99);
            case 3
                U = clip01_percentile(U,0.5,99.5);
            case 4
                U = clip01_percentile(U,0.5,99.5);
                U = vesselEnhanceStrong(U,uState.conectSize,uState.conectLev);
                U = clip01_percentile(U,0.5,99.5);
            otherwise
                U = mat2gray_safe(U);
        end

        U = U*uState.contrast + uState.brightness;
        U = min(max(U,0),1);

        g = uState.gamma;
        if ~isfinite(g) || g<=0
            g = 1;
        end
        U01 = min(max(U.^g,0),1);
    end

    function U = vesselEnhanceStrong(U01, conectSizePx, conectLev_0_MAX)
        if conectSizePx <= 0
            U = U01;
            return;
        end

        lev01 = (conectLev_0_MAX / max(1,MAX_CONLEV));
        lev01 = lev01^0.75;
        lev01 = min(max(lev01,0),1);

        thrMask = (U01 > lev01);

        r = max(1, round(conectSizePx));
        r = min(r, MAX_CONSIZE);
        h = diskKernel(r);

        try
            D = filter2(h, double(thrMask), 'same');
        catch
            D = conv2(double(thrMask), h, 'same');
        end
        D = min(max(D,0),1);

        strength = 0.8 + 1.6 * min(1, r/120);
        D2 = D.^2;

        U = U01 .* (1 + strength*D2) + 0.15*D2;
        U = min(max(U,0),1);
    end

    function h = diskKernel(r)
        r = max(1,round(r));
        [x,y] = meshgrid(-r:r,-r:r);
        m = (x.^2 + y.^2) <= r^2;
        h = double(m);
        s = sum(h(:));
        if s>0
            h = h/s;
        end
    end

    function rgb = toRGB(im01)
        im = double(im01);
        im(~isfinite(im)) = 0;
        im = min(max(im,0),1);
        idx = uint8(round(im*255));
        rgb = ind2rgb(idx, gray(256));
    end


    function U = loadUnderlayFile(f)
        U = [];
        if ~exist(f,'file')
            errordlg(sprintf('Underlay file not found:\n%s', f),'Underlay');
            return;
        end

        isNiiGz = numel(f) >= 7 && strcmpi(f(end-6:end), '.nii.gz');

        try
            if isNiiGz
                tmpDir = tempname;
                mkdir(tmpDir);
                gunzip(f, tmpDir);
                d = dir(fullfile(tmpDir,'*.nii'));
                if isempty(d)
                    error('gunzip failed.');
                end
                niiFile = fullfile(tmpDir, d(1).name);
                V = niftiread(niiFile);
                try, rmdir(tmpDir,'s'); catch, end
                U = squeezeTo2Dor3D(double(V));
                return;
            end

            [~,~,ext] = fileparts(f);

            if strcmpi(ext,'.nii')
                V = niftiread(f);
                U = squeezeTo2Dor3D(double(V));
                return;
            end

            if strcmpi(ext,'.mat')
                S = load(f);
                U = pickNumericFromMat(S);
                U = squeezeTo2Dor3D(double(U));
                return;
            end

            A = imread(f);
            U = toGray(double(A));
        catch ME
            errordlg(ME.message,'Underlay load failed');
            U = [];
        end
    end

  function U = pickNumericFromMat(Sx)

    pref = { ...
        'anatomical_reference', ...
        'anatomical_reference_raw', ...
        'brainImage', ...
        'underlay2D', ...
        'underlay', ...
        'bg', ...
        'img', ...
        'I', ...
        'Data'};

    for kk = 1:numel(pref)
        fn = pref{kk};
        if isfield(Sx,fn)
            v = Sx.(fn);

            if isstruct(v) && isfield(v,'I') && isnumeric(v.I) && ~isempty(v.I)
                U = v.I;
                return;
            end

            if isnumeric(v) && ~isempty(v)
                U = v;
                return;
            end
        end
    end

    fn = fieldnames(Sx);
    for kk = 1:numel(fn)
        nameLow = lower(fn{kk});
        if ~isempty(strfind(nameLow,'mask'))
            continue;
        end

        v = Sx.(fn{kk});

        if isstruct(v) && isfield(v,'I') && isnumeric(v.I) && ~isempty(v.I)
            U = v.I;
            return;
        end

        if isnumeric(v) && ~isempty(v)
            U = v;
            return;
        end
    end

    error('No usable underlay variable found in MAT.');
end

    function X = squeezeTo2Dor3D(X)
        while ndims(X) > 3
            X = mean(X, ndims(X));
        end
    end

    function G = toGray(X)
        if ndims(X) == 3 && size(X,3) == 3
            R = X(:,:,1);
            Gc = X(:,:,2);
            B = X(:,:,3);
            G = 0.2989*R + 0.5870*Gc + 0.1140*B;
        else
            G = X;
        end
    end

% =========================================================
% COLORMAP HELPERS
% =========================================================
    function cm = getCmap(name, n)
    name = lower(strtrim(char(name)));

    if strcmp(name,'blackbdy_iso')
        if exist('blackbdy_iso','file')
            cm = blackbdy_iso(n);
        else
            cm = hot(n);
        end
        cm(1,:) = 0;
        return;
    end

    if strcmp(name,'winter_brain_fsl')
        if exist('winter_brain_fsl','file')
            cm = winter_brain_fsl(n);
        else
            cm = winter(n);
        end
        return;
    end

    if strcmp(name,'signed_blackbdy_winter')
        nNeg = floor(n/2);
        nPos = n - nNeg;

        if exist('winter_brain_fsl','file')
            neg = winter_brain_fsl(max(nNeg,2));
        else
            neg = winter(max(nNeg,2));
        end
        neg = neg(1:nNeg,:);

        % make near-zero dark on negative side
        neg = neg .* repmat(linspace(1,0,nNeg)',1,3);
        if ~isempty(neg)
            neg(end,:) = [0 0 0];
        end

        if exist('blackbdy_iso','file')
            pos = blackbdy_iso(max(nPos,2));
            pos = pos(1:nPos,:);
        else
            pos = hot(max(nPos,2));
            pos = pos(1:nPos,:);
        end
        if ~isempty(pos)
            pos(1,:) = [0 0 0];
        end

        cm = [neg; pos];
        cm = min(max(cm,0),1);
        return;
    end

    switch name
        case 'hot'
            cm = hot(n);
        case 'parula'
            cm = parula(n);
        case 'jet'
            cm = jet(n);
        case 'gray'
            cm = gray(n);
        case 'bone'
            cm = bone(n);
        case 'copper'
            cm = copper(n);
        case 'pink'
            cm = pink(n);
        otherwise
            if strcmp(name,'turbo')
                if exist('turbo','file')
                    cm = turbo(n);
                else
                    cm = jet(n);
                end
            elseif strcmp(name,'viridis')
                anchors = [0.267 0.005 0.329; 0.283 0.141 0.458; 0.254 0.265 0.530; ...
                           0.207 0.372 0.553; 0.164 0.471 0.558; 0.128 0.567 0.551; ...
                           0.135 0.659 0.518; 0.267 0.749 0.441; 0.478 0.821 0.318; ...
                           0.741 0.873 0.150];
                cm = interpAnchors(anchors,n);
            elseif strcmp(name,'plasma')
                anchors = [0.050 0.030 0.528; 0.280 0.040 0.650; 0.500 0.060 0.650; ...
                           0.700 0.170 0.550; 0.850 0.350 0.420; 0.940 0.550 0.260; ...
                           0.990 0.750 0.140];
                cm = interpAnchors(anchors,n);
            elseif strcmp(name,'magma')
                anchors = [0.001 0.000 0.015; 0.100 0.060 0.230; 0.250 0.080 0.430; ...
                           0.450 0.120 0.500; 0.650 0.210 0.420; 0.820 0.370 0.280; ...
                           0.930 0.610 0.210; 0.990 0.870 0.400];
                cm = interpAnchors(anchors,n);
            elseif strcmp(name,'inferno')
                anchors = [0.002 0.002 0.014; 0.120 0.030 0.220; 0.280 0.050 0.400; ...
                           0.480 0.090 0.430; 0.680 0.180 0.330; 0.820 0.350 0.210; ...
                           0.930 0.590 0.110; 0.990 0.860 0.240];
                cm = interpAnchors(anchors,n);
            else
                cm = hot(n);
            end
        end

    cm(1,:) = 0;
end

% =========================================================
% SMALL HELPERS
% =========================================================
    function E = extractGroupVideoBundleStruct(S)

    try
        if exist('GA_video_bundle_fix_v5','file') == 2
            E = GA_video_bundle_fix_v5('extract',S);
            return;
        end
    catch ME_v5_extract
        try, fprintf('GA_video_bundle_fix_v5 extract fallback: %s\n',ME_v5_extract.message); catch, end
    end

    if isfield(S,'E') && isstruct(S.E) && isfield(S.E,'kind') && ...
            strcmpi(safeStr(S.E.kind),'GA_GROUP_VIDEO_EXPORT')
        E = S.E;
        return;
    end

    if isfield(S,'GA') && isstruct(S.GA) && isfield(S.GA,'kind') && ...
            strcmpi(safeStr(S.GA.kind),'GA_GROUP_VIDEO_EXPORT')
        E = S.GA;
        return;
    end

    if isstruct(S) && isfield(S,'kind') && ...
            strcmpi(safeStr(S.kind),'GA_GROUP_VIDEO_EXPORT')
        E = S;
        return;
    end

    error('Selected MAT file is not a GA_GROUP_VIDEO_EXPORT bundle.');
end
    
    function s = onoff(tf)
        if tf
            s = 'on';
        else
            s = 'off';
        end
    end

    function out = tern(cond, a, b)
        if cond
            out = a;
        else
            out = b;
        end
    end

    function s = sliceString(k, nZ0)
        if nZ0 > 1
            s = sprintf('Slice: %d / %d', k, nZ0);
        else
            s = '';
        end
    end

function imageAppearanceChanged(~,~)
    state.physicalScale=logical(get(cbPhysicalScale,'Value'));state.sharpPixels=logical(get(cbSharpPixels,'Value'));
    displayGeometryKey=[];render();
end
function syncImageAxesToCurrentFrame(C,fastPlayback,gridSize)
    if nargin<2, fastPlayback=false; end
    if isempty(C)
        return;
    end

    h = size(C,1);
    w = size(C,2);
    highQuality=nargin>=3 && ~isempty(gridSize);
    if highQuality,h=gridSize(1);w=gridSize(2);end
    xData=[1 w];yData=[1 h];
    if highQuality,xData=state.atlasDisplay3D.xData;yData=state.atlasDisplay3D.yData;end
    % ===== 3D PROBE SMOOTH DISPLAY (nZ>1 only; coordinates unchanged) =====
    if ~highQuality && exist('nZ','var') && nZ > 1 && ~fastPlayback && ~state.sharpPixels
        kUp = max(1, round(480 / max(1, min(h,w))));
        if kUp > 1
            C = imresize(C, kUp, 'bicubic');
        end
        usSig = 1.0; usAmt = 0.6;   % unsharp: raise usAmt (0-1.5) = sharper; usSig = detail scale
        usR = max(1, ceil(3*usSig)); usX = -usR:usR;
        usG = exp(-(usX.^2)/(2*usSig^2)); usG = usG/sum(usG);
        for usC = 1:size(C,3)
            usB = conv2(usG, usG, double(C(:,:,usC)), 'same');
            C(:,:,usC) = C(:,:,usC) + usAmt*(C(:,:,usC) - usB);
        end
        C = min(max(C,0),1);
    end

    set(img,'CData',C);
    interpolation='bilinear';if state.sharpPixels,interpolation='nearest';end
    if isprop(img,'Interpolation'), set(img,'Interpolation',interpolation); end
    if fastPlayback && isequal(displayGeometryKey,[h w xData yData]), return; end
    displayGeometryKey=[h w xData yData];
    set(img, ...
        'XData', xData, ...
        'YData', yData);

    set(ax, ...
        'XLim', [0.5 w+0.5], ...
        'YLim', [0.5 h+0.5], ...
        'YDir', 'reverse', ...
        'Color', 'k');

    axis(ax,'image');
    axis(ax,'off');
    % ===== 3D PROBE ASPECT FIX (nZ>1 only; 2D / 2D+motor untouched) =====
    if exist('nZ','var') && nZ > 1
        probeViewAspect = 1.0;   % DECONF_ASPECT_V1
        try
            if exist('par','var'), probeViewAspect = deConfUSIon_utils('deConfUSIon_view_aspect',par);
            else,                  probeViewAspect = deConfUSIon_utils('deConfUSIon_view_aspect'); end
        catch, probeViewAspect = 1.0; end
        if exist('par','var') && isstruct(par) && isfield(par,'probeViewAspect') ...
                && isscalar(par.probeViewAspect) && isfinite(par.probeViewAspect) && par.probeViewAspect > 0
            probeViewAspect = double(par.probeViewAspect);
        end
        set(ax,'DataAspectRatio',[1 probeViewAspect 1]);
    end
    if state.isAtlasWarped && isfield(state,'atlasUnderlayKey') && ~isempty(state.atlasUnderlayKey)
        spacing=par.atlasVoxelSizeYXZUm;
        set(ax,'DataAspectRatio',[1 spacing(2)/spacing(1) 1],'PlotBoxAspectRatioMode','auto');
    end
    if highQuality
        spacing=state.atlasDisplay3D.spacingUm;
        set(ax,'DataAspectRatio',[1 spacing(2)/spacing(1) 1],'PlotBoxAspectRatioMode','auto');
    end
    if ~state.physicalScale,set(ax,'DataAspectRatio',[1 1 1]);end
    % axis image recalculates limits from the upsampled display texture.
    % Restore the complete original pixel bounds after setting the aspect.
    set(ax,'XLim',xData+[-.5 .5],'YLim',yData+[-.5 .5],'XLimMode','manual','YLimMode','manual');
end

    function B = makeBrushMask(x0, y0, r, ny0, nx0)
        [X,Y] = meshgrid(1:nx0, 1:ny0);
        B = (X-x0).^2 + (Y-y0).^2 <= r^2;
    end

    function U = mat2gray_safe(U)
        mn = min(U(:));
        mx = max(U(:));
        if ~isfinite(mn) || ~isfinite(mx) || mx<=mn
            U(:)=0;
            return;
        end
        U = (U - mn) ./ (mx - mn);
        U = min(max(U,0),1);
    end

    function U = clip01_percentile(A,pLow,pHigh)
        v = A(:);
        v = v(isfinite(v));
        if isempty(v)
            U = zeros(size(A));
            return;
        end
        lo = prctile_fallback(v,pLow);
        hi = prctile_fallback(v,pHigh);
        if ~isfinite(lo) || ~isfinite(hi) || hi<=lo
            U = mat2gray_safe(A);
            return;
        end
        U = A;
        U(U<lo)=lo;
        U(U>hi)=hi;
        U=(U-lo)/max(eps,(hi-lo));
        U=min(max(U,0),1);
    end

    function q = prctile_fallback(v,p)
        try
            q = prctile(v,p);
            return;
        catch
        end
        v = sort(v(:));
        n = numel(v);
        if n==0
            q=0;
            return;
        end
        k = 1 + (n-1)*(p/100);
        k1 = floor(k);
        k2 = ceil(k);
        k1 = max(1,min(n,k1));
        k2 = max(1,min(n,k2));
        if k1==k2
            q = v(k1);
        else
            q = v(k1) + (k-k1)*(v(k2)-v(k1));
        end
    end

    function loadMaskBundleCB(~,~,selectedFile)
        if nargin>=3&&~isempty(selectedFile),fullf=selectedFile;
        else
        startPath = getStartPath();

        [f,p] = uigetfile( ...
            {'*.mat;*.nii;*.nii.gz', 'Mask / bundle files (*.mat,*.nii,*.nii.gz)'}, ...
            'Select mask / bundle', startPath);

        if isequal(f,0)
            return;
        end

        fullf = fullfile(p,f);
        end

        try
            [~,~,ext] = fileparts(fullf);
            ext = lower(ext);

            if strcmp(ext,'.mat')
                S = load(fullf);
                [maskNew, includeNew, bgNew, note, processedNew] = normalizeMaskInputForVideo( ...
                    S, true, bgDefaultFull, ny, nx, nZ, nVols, sliceIdx);
            else
                M = readMaskFileForVideo(fullf);
                [maskNew, includeNew, bgNew, note, processedNew] = normalizeMaskInputForVideo( ...
                    M, true, bgDefaultFull, ny, nx, nZ, nVols, sliceIdx);
            end

            mask = maskNew;
            maskIsInclude = includeNew;
            bgDefaultFull = bgNew;
state.defaultUnderlayProcessed = processedNew;
applyUnderlayMeta(defaultUnderlayMeta(), bgDefaultFull, processedNew);

if ~state.isAtlasWarped
    origMask = mask;
    origMaskIsInclude = maskIsInclude;
    origBgDefaultFull = bgDefaultFull;
    origUnderlayProcessed = state.defaultUnderlayProcessed;
end
            underSrc = 1;
            underSrcLabel = 'Default(bg)';
            if ishandle(popUSrc)
                set(popUSrc,'Value',1);
            end

            if ishandle(popIncExc)
                if maskIsInclude
                    set(popIncExc,'Value',1);
                else
                    set(popIncExc,'Value',2);
                end
            end

            statusLine = note;
            render();

        catch ME
            errordlg(ME.message,'Load mask / bundle failed');
        end
    end

    function [maskOut, maskIsIncludeOut, bgOut, note, processed] = normalizeMaskInputForVideo( ...
        maskIn, maskInInclude, bgIn, ny0, nx0, nZ0, nVols0, slice0)

        maskOut = false(ny0, nx0, nZ0, nVols0);
        maskIsIncludeOut = true;
        bgOut = bgIn;
        note = '';processed=false;

        if nargin >= 2 && ~isempty(maskInInclude)
            try
                maskIsIncludeOut = logical(maskInInclude);
            catch
                maskIsIncludeOut = true;
            end
        end

        if isempty(maskIn)
            return;
        end

        if isstruct(maskIn)
            B=scmReadMaskEditorBundle(maskIn);
            if ~isempty(B)
                selected=B.includeMask;
                if isempty(selected),selected=true(size(B.image));end
                maskOut=expandMaskToVideoSize(selected,ny0,nx0,nZ0,nVols0,slice0);
                image=B.image;
                if ~isempty(B.brainMask),image(~B.brainMask)=0;end
                bgOut=fitBundleUnderlayToVideo(image,bgIn,ny0,nx0,nZ0);
                processed=B.isProcessed;maskIsIncludeOut=true;
                note='Loaded Mask Editor appearance and spatial masks.';return;
            end
            S=maskIn;
            try
                if exist('GA_video_bundle_fix_v5','file') == 2
                    [maskOut, maskIsIncludeOut, bgOut, note, handled_v5] = GA_video_bundle_fix_v5('mask',S,bgIn,ny0,nx0,nZ0,nVols0,slice0);
                    if handled_v5, return; end
                end
            catch ME_v5_mask
                try, fprintf('GA_video_bundle_fix_v5 mask fallback: %s\n',ME_v5_mask.message); catch, end
            end

            S = maskIn;
            if isfield(S,'maskBundle') && isstruct(S.maskBundle) && ~isempty(S.maskBundle)
                S = S.maskBundle;
            end

            pickedField = '';
            M = [];

            overlayFields = {'loadedMask','overlayMask','signalMask','mask','activeMask'};
            for k = 1:numel(overlayFields)
                fn = overlayFields{k};
                if isfield(S,fn) && ~isempty(S.(fn)) && (isnumeric(S.(fn)) || islogical(S.(fn)))
                    M = S.(fn);
                    pickedField = fn;
                    break;
                end
            end

            if isempty(M)
                brainFields = {'brainMask','underlayMask'};
                for k = 1:numel(brainFields)
                    fn = brainFields{k};
                    if isfield(S,fn) && ~isempty(S.(fn)) && (isnumeric(S.(fn)) || islogical(S.(fn)))
                        M = S.(fn);
                        pickedField = fn;
                        break;
                    end
                end
            end

            if isempty(M)
                error('No usable overlay / brain mask field found in bundle.');
            end

            if any(strcmpi(pickedField, {'loadedMask','overlayMask','signalMask'}))
                if isfield(S,'overlayMaskIsInclude') && ~isempty(S.overlayMaskIsInclude)
                    maskIsIncludeOut = logical(S.overlayMaskIsInclude);
                elseif isfield(S,'loadedMaskIsInclude') && ~isempty(S.loadedMaskIsInclude)
                    maskIsIncludeOut = logical(S.loadedMaskIsInclude);
                elseif isfield(S,'maskIsInclude') && ~isempty(S.maskIsInclude)
                    maskIsIncludeOut = logical(S.maskIsInclude);
                else
                    maskIsIncludeOut = true;
                end
            else
                if isfield(S,'brainMaskIsInclude') && ~isempty(S.brainMaskIsInclude)
                    maskIsIncludeOut = logical(S.brainMaskIsInclude);
                elseif isfield(S,'maskIsInclude') && ~isempty(S.maskIsInclude)
                    maskIsIncludeOut = logical(S.maskIsInclude);
                else
                    maskIsIncludeOut = true;
                end
            end

            maskOut = expandMaskToVideoSize(M, ny0, nx0, nZ0, nVols0, slice0);

        bgOut = bgIn;

if isfield(S,'anatomical_reference') && ~isempty(S.anatomical_reference) && isnumeric(S.anatomical_reference)
    bgOut = fitBundleUnderlayToVideo(double(S.anatomical_reference), bgIn, ny0, nx0, nZ0);
elseif isfield(S,'brainImage') && ~isempty(S.brainImage) && isnumeric(S.brainImage)
    bgOut = fitBundleUnderlayToVideo(double(S.brainImage), bgIn, ny0, nx0, nZ0);
elseif isfield(S,'anatomical_reference_raw') && ~isempty(S.anatomical_reference_raw) && isnumeric(S.anatomical_reference_raw)
    bgOut = fitBundleUnderlayToVideo(double(S.anatomical_reference_raw), bgIn, ny0, nx0, nZ0);
end

            note = ['Loaded bundle mask: ' pickedField];
            return;
        end

        if ~(isnumeric(maskIn) || islogical(maskIn))
            error('Mask input must be numeric, logical, or a bundle struct.');
        end

        maskOut = expandMaskToVideoSize(maskIn, ny0, nx0, nZ0, nVols0, slice0);

        if ndims(maskIn) == 2
            note = '2D mask expanded to all volumes (current slice).';
        elseif ndims(maskIn) == 3
            note = '3D mask expanded for video display.';
        elseif ndims(maskIn) == 4
            note = '4D mask restored.';
        else
            note = 'Mask restored.';
        end
    end

    function M4 = expandMaskToVideoSize(Min, ny0, nx0, nZ0, nVols0, slice0)
        Min = logical(Min);

        if ndims(Min) == 2
            M2 = resizeLogical2D(Min, ny0, nx0);
            M4 = false(ny0, nx0, nZ0, nVols0);
            M4(:,:,slice0,:) = repmat(M2, [1 1 1 nVols0]);
            return;
        end

        if ndims(Min) == 3
            n3 = size(Min,3);

            if size(Min,1) ~= ny0 || size(Min,2) ~= nx0
                tmp = false(ny0, nx0, n3);
                for kk = 1:n3
                    tmp(:,:,kk) = resizeLogical2D(Min(:,:,kk), ny0, nx0);
                end
                Min = tmp;
            end

            if n3 == nZ0
                M4 = false(ny0, nx0, nZ0, nVols0);
                for zz = 1:nZ0
                    M4(:,:,zz,:) = repmat(Min(:,:,zz), [1 1 1 nVols0]);
                end
                return;
            end

            if nZ0 == 1 && n3 == nVols0
                M4 = false(ny0, nx0, 1, nVols0);
                M4(:,:,1,:) = reshape(Min, [ny0 nx0 1 nVols0]);
                return;
            end

            M2 = any(Min, 3);
            M4 = false(ny0, nx0, nZ0, nVols0);
            M4(:,:,slice0,:) = repmat(M2, [1 1 1 nVols0]);
            return;
        end

        while ndims(Min) > 4
            Min = any(Min, ndims(Min));
        end

        if ndims(Min) == 4
            if isequal(size(Min), [ny0 nx0 nZ0 nVols0])
                M4 = logical(Min);
                return;
            end

            if size(Min,3) == nZ0 && size(Min,4) == nVols0
                M4 = false(ny0, nx0, nZ0, nVols0);
                for zz = 1:nZ0
                    for tt = 1:nVols0
                        M4(:,:,zz,tt) = resizeLogical2D(Min(:,:,zz,tt), ny0, nx0);
                    end
                end
                return;
            end

            tmp = any(Min, 4);
            M4 = expandMaskToVideoSize(tmp, ny0, nx0, nZ0, nVols0, slice0);
            return;
        end

        error('Unsupported mask dimensionality.');
    end

    function M2 = resizeLogical2D(M0, ny0, nx0)
        if size(M0,1) == ny0 && size(M0,2) == nx0
            M2 = logical(M0);
            return;
        end

        try
            M2 = imresize(double(M0), [ny0 nx0], 'nearest') > 0.5;
        catch
            M2 = false(ny0, nx0);
            yUse = min(ny0, size(M0,1));
            xUse = min(nx0, size(M0,2));
            M2(1:yUse,1:xUse) = logical(M0(1:yUse,1:xUse));
        end
    end

 function bgOut = fitBundleUnderlayToVideo(Uin, bgFallback, ny0, nx0, nZ0)
    bgOut = bgFallback;

    if isempty(Uin) || ~isnumeric(Uin)
        return;
    end

    U = double(Uin);

    % ---------------- 2D ----------------
    if ndims(U) == 2
        if size(U,1) == ny0 && size(U,2) == nx0
            bgOut = U;
        else
            try
                bgOut = imresize(U, [ny0 nx0], 'bilinear');
            catch
                bgOut = bgFallback;
            end
        end
        return;
    end

    % ---------------- 3D ----------------
    if ndims(U) == 3
        % single-slice RGB ONLY if nZ0 == 1
        if nZ0 == 1 && size(U,3) == 3
            if size(U,1) == ny0 && size(U,2) == nx0
                bgOut = U;
            else
                try
                    tmp = zeros(ny0, nx0, 3);
                    for cc = 1:3
                        tmp(:,:,cc) = imresize(U(:,:,cc), [ny0 nx0], 'bilinear');
                    end
                    bgOut = tmp;
                catch
                    bgOut = bgFallback;
                end
            end
            return;
        end

        % grayscale stack [Y X Z]
        n3 = size(U,3);
        tmp = zeros(ny0, nx0, n3);
        for kk = 1:n3
            if size(U,1) == ny0 && size(U,2) == nx0
                tmp(:,:,kk) = U(:,:,kk);
            else
                try
                    tmp(:,:,kk) = imresize(U(:,:,kk), [ny0 nx0], 'bilinear');
                catch
                    tmp(:,:,kk) = 0;
                end
            end
        end

        if nZ0 > 1 && n3 == nZ0
            bgOut = tmp;
        elseif nZ0 == 1
            bgOut = tmp(:,:,1);
        else
            idx = round(linspace(1, n3, nZ0));
            idx = max(1, min(n3, idx));
            bgOut = tmp(:,:,idx);
        end
        return;
    end

    % ---------------- 4D RGB stack [Y X 3 Z] ----------------
    if ndims(U) == 4 && size(U,3) == 3
        n4 = size(U,4);
        tmp = zeros(ny0, nx0, 3, n4);
        for zz = 1:n4
            for cc = 1:3
                if size(U,1) == ny0 && size(U,2) == nx0
                    tmp(:,:,cc,zz) = U(:,:,cc,zz);
                else
                    try
                        tmp(:,:,cc,zz) = imresize(U(:,:,cc,zz), [ny0 nx0], 'bilinear');
                    catch
                        tmp(:,:,cc,zz) = 0;
                    end
                end
            end
        end

        if nZ0 == 1
            bgOut = squeeze(tmp(:,:,:,1));
        else
            if n4 == nZ0
                bgOut = tmp;
            elseif n4 == 1
                bgOut = repmat(tmp, [1 1 1 nZ0]);
            else
                idx = round(linspace(1, n4, nZ0));
                idx = max(1, min(n4, idx));
                bgOut = tmp(:,:,:,idx);
            end
        end
        return;
    end
 end

    function M = readMaskFileForVideo(f)
        if ~exist(f,'file')
            error('Mask file not found: %s', f);
        end

        isNiiGz = numel(f) >= 7 && strcmpi(f(end-6:end), '.nii.gz');

        if isNiiGz
            tmpDir = tempname;
            mkdir(tmpDir);
            gunzip(f, tmpDir);
            d = dir(fullfile(tmpDir, '*.nii'));
            if isempty(d)
                error('gunzip failed for: %s', f);
            end
            niiFile = fullfile(tmpDir, d(1).name);
            M = logical(niftiread(niiFile));
            try, rmdir(tmpDir,'s'); catch, end
            return;
        end

        [~,~,ext] = fileparts(f);
        ext = lower(ext);

        if strcmp(ext,'.nii')
            M = logical(niftiread(f));
            return;
        end

        if strcmp(ext,'.mat')
            S = load(f); %#ok<NASGU>
            error('Internal MAT load path should not call readMaskFileForVideo directly.');
        end

        error('Unsupported mask file type: %s', ext);
    end

    function BM = deriveBrainMaskFromUnderlayVideo(bgIn, ny0, nx0, nZ0)
        BM = [];

        if isempty(bgIn) || ~(isnumeric(bgIn) || islogical(bgIn))
            return;
        end

        U = double(bgIn);

        if ndims(U) == 3 && size(U,3) == 3
            U = toGray(U);
        end

        if ndims(U) == 2
            BM = U ~= 0;
            if size(BM,1) ~= ny0 || size(BM,2) ~= nx0
                BM = resizeLogical2D(BM, ny0, nx0);
            end
            if nZ0 > 1
                BM = repmat(BM, [1 1 nZ0]);
            end
            return;
        end

        if ndims(U) == 3
            n3 = size(U,3);
            tmp = false(ny0, nx0, n3);
            for kk = 1:n3
                tmp(:,:,kk) = resizeLogical2D(U(:,:,kk) ~= 0, ny0, nx0);
            end

            if nZ0 > 1 && n3 == nZ0
                BM = tmp;
            else
                BM = any(tmp, 3);
                if nZ0 > 1
                    BM = repmat(BM, [1 1 nZ0]);
                end
            end
            return;
        end

        while ndims(U) > 3
            U = mean(U, ndims(U));
        end

        if ndims(U) == 3
            BM = deriveBrainMaskFromUnderlayVideo(U, ny0, nx0, nZ0);
        else
            BM = [];
        end
    end

    function startPath = getStartPath()
        startPath = '';

        candDirs = {};

        try
            if isstruct(par)
                if isfield(par,'exportPath') && ~isempty(par.exportPath) && exist(par.exportPath,'dir') == 7
                    candDirs{end+1} = char(par.exportPath);
                end
                if isfield(par,'loadedPath') && ~isempty(par.loadedPath) && exist(par.loadedPath,'dir') == 7
                    candDirs{end+1} = char(par.loadedPath);
                end
                if isfield(par,'rawPath') && ~isempty(par.rawPath) && exist(par.rawPath,'dir') == 7
                    candDirs{end+1} = char(par.rawPath);
                end
                if isfield(par,'loadedFile') && ~isempty(par.loadedFile)
                    lf = char(par.loadedFile);
                    if exist(lf,'file') == 2
                        candDirs{end+1} = fileparts(lf);
                    end
                end
            end
        catch
        end

        candDirs{end+1} = pwd;

        for ii = 1:numel(candDirs)
            d = candDirs{ii};
            try
                if ~isempty(d) && exist(d,'dir') == 7
                    startPath = d;
                    return;
                end
            catch
            end
        end

        startPath = pwd;
    end

   function warpFunctionalToAtlasCB(source,~,selectedFile)
    try
        if nargin<3,selectedFile='';end
        bundle=[];
        picker=[];
        if nargin>=3&&isa(selectedFile,'function_handle'),picker=selectedFile;selectedFile='';end
        hasPaired3D=isfield(state,'pendingAtlasUnderlay3D')&&~isempty(state.pendingAtlasUnderlay3D);
        if ~isempty(picker)||(nargin<3&&isgraphics(source)&&hasPaired3D)
            lastFile='';if isfield(state,'lastUnderlayFile'),lastFile=state.lastUnderlayFile;end
            [selectedFile,options]=fusiChooseAtlasTransformFile(par,getDatasetRootForVideoSelectors(), ...
                state.atlasTransformFile,lastFile,picker);
            setappdata(fig,'FUSIAtlasTransformPickerOptions',options);
            if isempty(selectedFile),return;end
        end
        if ~isempty(selectedFile)
            if isfolder(selectedFile),warpFunctionalToAtlasStepMotorFolder(char(selectedFile));return;end
            selectedPayload=load(selectedFile);selectedTransform=extractAtlasWarpStruct(selectedPayload);
            if isfield(selectedTransform,'type')&&strcmpi(selectedTransform.type,'simple_coronal_2d')
                selectedTransform=askAndApply2DWarpDirection(selectedTransform,'Saved coronal registration');
                I=warpDataSeriesToAtlas(origI,selectedTransform,sliceIdx);
                I_interp=warpDataSeriesToAtlas(origI_interp,selectedTransform,sliceIdx);
                PSC=warpDataSeriesToAtlas(origPSC,selectedTransform,sliceIdx);
                state.isAtlasWarped=true;state.isStepMotorAtlasWarped=false;state.atlasUnderlayKey=[];
                state.atlasTransformFile=char(selectedFile);state.lastAtlasTransformFile=char(selectedFile);
                resetAfterDataSpaceChange(true);
                entries=getappdata(popAtlasChoice,'AtlasUnderlayEntries2D');
                if ~isempty(entries),atlasUnderlayChoiceCB([],[]);else,render();end
                return;
            end
            bundle=fusiFindAtlasUnderlay3D(par,getDatasetRootForVideoSelectors(),selectedFile,'',size(origPSC,[1 2 3]));
            assert(~isempty(bundle),'deConfUSIon:AtlasGeometryMismatch','No matching saved 3D alignment was found in this file.');
        elseif isfield(state,'pendingAtlasUnderlay3D') && ~isempty(state.pendingAtlasUnderlay3D),bundle=state.pendingAtlasUnderlay3D;
        elseif size(origPSC,3)>1
            lastFile='';if isfield(state,'lastUnderlayFile'),lastFile=state.lastUnderlayFile;end
            bundle=fusiFindAtlasUnderlay3D(par,getDatasetRootForVideoSelectors(),state.atlasTransformFile,lastFile,size(origPSC,[1 2 3]));
        end
        if ~isempty(bundle)
            if nargin<3&&isgraphics(source)&&~hasPaired3D
                [file,options]=fusiChooseAtlasTransformFile(par,getDatasetRootForVideoSelectors(), ...
                    fusiAtlasPairedTransformFile(bundle.meta,bundle.file),bundle.file);
                setappdata(fig,'FUSIAtlasTransformPickerOptions',options);if isempty(file),return;end
                bundle=fusiFindAtlasUnderlay3D(par,getDatasetRootForVideoSelectors(),file,bundle.file,size(origPSC,[1 2 3]));
                assert(~isempty(bundle),'deConfUSIon:AtlasGeometryMismatch','The selected transform does not match this native recording grid.');
            end
            apply3DAtlasWarp(bundle);return;
        end
    catch ME
        setappdata(fig,'FUSIAtlasWarpLastError',ME);if nargin>=3,rethrow(ME);end
        errordlg(ME.message,'3D atlas warp failed');return;
    end
    state.atlasUnderlayKey=[];

    if state.isAtlasWarped
        choice0 = questdlg(['Functional data is already in atlas space.' char(10) char(10) ...
            'Reapply atlas warp from original native data?'], ...
            'Already atlas-warped', ...
            'Reapply from native', 'Cancel', 'Cancel');

        if isempty(choice0) || strcmpi(choice0,'Cancel')
            return;
        end
    end

    if nZ > 1
        defaultMode = 'Step Motor folder';
    else
        defaultMode = 'Single transform';
    end

    modeChoice = questdlg([ ...
        'Choose atlas warp mode:' char(10) char(10) ...
        'Single transform:' char(10) ...
        '  Uses one CoronalRegistration2D / Transformation MAT file.' char(10) ...
        '  For 4D data with a 2D transform, this warps one source slice.' char(10) char(10) ...
        'Step Motor folder:' char(10) ...
        '  Select the Registration2D folder.' char(10) ...
        '  Video GUI searches all CoronalRegistration2D_sourceXXX files.' char(10) ...
        '  Each source slice is warped with its own transform.'], ...
        'Warp functional to atlas', ...
        'Single transform', 'Step Motor folder', 'Cancel', defaultMode);

    if isempty(modeChoice) || strcmpi(modeChoice,'Cancel')
        return;
    end

    if strcmpi(modeChoice,'Step Motor folder')
        warpFunctionalToAtlasStepMotorFolder();
    else
        warpFunctionalToAtlasSingleFile();
    end
end


function warpFunctionalToAtlasSingleFile()

    startDir = getTransformStartPathVideo();

    [f,p] = uigetfile({'*.mat','Transform files (*.mat)'}, ...
        'Select atlas Transformation / CoronalRegistration2D', startDir);

    if isequal(f,0)
        return;
    end

    try
        tfFile = fullfile(p,f);

        S = load(tfFile);
        T = extractAtlasWarpStruct(S);
        if isfield(T,'scanGeometry') && strcmp(T.scanGeometry.convention,'coronal_stack_v2')
            bundle=fusiFindAtlasUnderlay3D(par,getDatasetRootForVideoSelectors(),tfFile,'',size(origPSC,[1 2 3]));
            assert(~isempty(bundle),'deConfUSIon:AtlasGeometryMismatch','The 3D transform does not match this recording.');
            apply3DAtlasWarp(bundle);return;
        end
        T = askAndApply2DWarpDirection(T, 'Video single atlas warp');

        % HUMOR_VIDEO_3D_GUARD_PATCH_20260518B
        % Video/SCM coronal display should usually use Reg2D, not old 3D Transformation.mat.
        try
            if isfield(T,'warpA') && isequal(size(double(T.warpA)),[4 4])
                ch3d = questdlg([ ...
                    'You selected a 3D atlas Transformation.mat.' char(10) char(10) ...
                    'For Video GUI coronal display, use a Registration2D / CoronalRegistration2D file when possible.' char(10) ...
                    'Using a 3D transform directly can make the displayed brain look stretched or zoomed.' char(10) char(10) ...
                    'Continue anyway?'], ...
                    '3D transform selected', ...
                    'Cancel and choose Reg2D', 'Continue 3D anyway', 'Cancel and choose Reg2D');
                if isempty(ch3d) || strcmpi(ch3d,'Cancel and choose Reg2D')
                    return;
                end
            end
        catch
        end

        try
            if isfield(T,'warpA') && isequal(size(double(T.warpA)),[4 4])
                ch3d = questdlg([ ...
                    'You selected a 3D atlas Transformation.mat.' char(10) char(10) ...
                    'For Video/SCM-style coronal display, the safer choice is usually:' char(10) ...
                    '  - Single slice: CoronalRegistration2D_*.mat' char(10) ...
                    '  - Motor slices: Registration2D folder with source001/source002 files' char(10) char(10) ...
                    'A 3D Transformation.mat can change apparent brain proportions if it is applied directly to the video array.' char(10) char(10) ...
                    'Continue with this 3D transform anyway?'], ...
                    '3D Transformation selected', ...
                    'Cancel and choose Reg2D', 'Continue 3D anyway', 'Cancel and choose Reg2D');
                if isempty(ch3d) || strcmpi(ch3d,'Cancel and choose Reg2D')
                    return;
                end
            end
        catch ME3Dguard
            warning('HUMoR:VideoAtlasWarp3DGuard', '3D transform guard failed: %s', ME3Dguard.message);
        end

        Inew       = warpDataSeriesToAtlas(origI,        T, sliceIdx);
        IinterpNew = warpDataSeriesToAtlas(origI_interp, T, sliceIdx);
        PSCnew     = warpDataSeriesToAtlas(origPSC,      T, sliceIdx);

        % HUMOR_VIDEO_SINGLE_ATLAS_UNDERLAY_PATCH_20260518B
        % After functional data are warped to atlas space, do NOT keep a native-space underlay.
        % Use the fixed atlas/histology/vascular underlay saved in the same Reg2D MAT file.
        statusUnderlayMsg = '';
        try
            [bgAtlasSingle, bgMsgSingle] = buildSingleFixedAtlasUnderlayVideo(tfFile, T, PSCnew, bgDefaultFull);
            if ~isempty(bgAtlasSingle)
                bgDefaultFull = bgAtlasSingle;
                applyUnderlayMeta(defaultUnderlayMeta(), bgDefaultFull);
                forceStepMotorAtlasGrayUnderlayVideo();
                statusUnderlayMsg = [' Underlay: ' bgMsgSingle '.'];
            end
        catch ME_bg_single
            warning('HUMoR:VideoSingleAtlasUnderlay', 'Could not set fixed atlas underlay: %s', ME_bg_single.message);
        end

        I        = Inew;
        I_interp = IinterpNew;
        PSC      = PSCnew;

        state.isAtlasWarped = true;
        state.isStepMotorAtlasWarped = false;

        state.atlasTransformFile = tfFile;
        state.lastAtlasTransformFile = tfFile;

        state.stepMotorAtlasFolder = '';
        state.stepMotorAtlasTransformFiles = {};
        state.stepMotorAtlasSourceIdx = [];
        state.stepMotorAtlasAtlasIdx = [];

        resetAfterDataSpaceChange(true);

        underSrc = 1;
        underSrcLabel = 'Default(bg)';
        if ishandle(popUSrc)
            set(popUSrc,'Value',1);
        end

        try
            if isfield(T,'type') && strcmpi(char(T.type),'simple_coronal_2d') && ...
                    isfield(T,'atlasSliceIndex') && isfinite(T.atlasSliceIndex)
                set(txtTitle,'String',sprintf('%s | warped to atlas coronal slice %d', ...
                    safeStr(fileLabel), round(T.atlasSliceIndex)));
            else
                set(txtTitle,'String',sprintf('%s | warped to atlas', safeStr(fileLabel)));
            end
        catch
            set(txtTitle,'String',sprintf('%s | warped to atlas', safeStr(fileLabel)));
        end

        statusLine = ['Functional data warped to atlas.' statusUnderlayMsg];
        render();

    catch ME
        errordlg(ME.message,'Single atlas warp failed');
    end
end


function warpFunctionalToAtlasStepMotorFolder(folderPath)

    startDir = getTransformStartPathVideo();

    if nargin<1
    folderPath = uigetdir(startDir, ...
        'Select Step Motor Registration2D folder containing source001/source002 transforms');
    end

    if isequal(folderPath,0)
        return;
    end

    try
        regList = collectStepMotorRegistration2DTransformsVideo(folderPath);

        if isempty(regList)
            error(['No valid Step Motor Registration2D transforms found in:' char(10) ...
                   folderPath char(10) char(10) ...
                   'Expected files like:' char(10) ...
                   '  CoronalRegistration2D_source001_atlas112_histology.mat' char(10) ...
                   '  CoronalRegistration2D_source002_atlas115_histology.mat']);
        end

        regList = askAndApply2DWarpDirectionToRegListVideo(regList, 'Video Step Motor atlas warp');

        if ndims(origPSC) == 4
            nSourceSlices = size(origPSC,3);
        else
            nSourceSlices = 1;
        end

        foundIdx = [regList.sourceIdx];
        foundIdx = foundIdx(isfinite(foundIdx));
        foundIdx = unique(foundIdx(:).');

        missingIdx = setdiff(1:nSourceSlices, foundIdx);

        if nSourceSlices > 1 && ~isempty(missingIdx)
            msg = sprintf([ ...
                'Found transforms for %d/%d source slices.\n\n' ...
                'Found source slices:\n%s\n\n' ...
                'Missing source slices:\n%s\n\n' ...
                'Continue using only the found slices?'], ...
                numel(foundIdx), nSourceSlices, ...
                compactIndexListVideo(foundIdx), ...
                compactIndexListVideo(missingIdx));

            ch = questdlg(msg, ...
                'Missing Step Motor transforms', ...
                'Continue', 'Cancel', 'Cancel');

            if isempty(ch) || strcmpi(ch,'Cancel')
                return;
            end
        end

        [Inew, report]        = warpDataSeriesToAtlasStepMotorVideo(origI,        regList);
        [IinterpNew, ~]       = warpDataSeriesToAtlasStepMotorVideo(origI_interp, regList);
        [PSCnew, reportPSC]   = warpDataSeriesToAtlasStepMotorVideo(origPSC,      regList);

        if isempty(PSCnew) || reportPSC.nUsed < 1
            error('No slices were warped. Check source001/source002 numbering and transform files.');
        end

        I        = Inew;
        I_interp = IinterpNew;
        PSC      = PSCnew;

        state.isAtlasWarped = true;
        state.isStepMotorAtlasWarped = true;

        state.atlasTransformFile = folderPath;
        state.lastAtlasTransformFile = reportPSC.files{1};

        state.stepMotorAtlasFolder = folderPath;
        state.stepMotorAtlasTransformFiles = reportPSC.files;
        state.stepMotorAtlasSourceIdx = reportPSC.sourceIdx;
        state.stepMotorAtlasAtlasIdx = reportPSC.atlasIdx;

        [bgNew, bgMsg] = buildStepMotorFixedAtlasUnderlayOnlyVideo( ...
            reportPSC.usedRegList, reportPSC.outSize, bgDefaultFull);

        if isempty(bgNew)
            bgNew = makeFunctionalContrastFallbackUnderlayVideo(PSCnew);
            bgMsg = 'functional contrast fallback; fixed histology was not found inside Reg2D files';
        end

        bgDefaultFull = bgNew;
        applyUnderlayMeta(defaultUnderlayMeta(), bgDefaultFull);
        forceStepMotorAtlasGrayUnderlayVideo();

        underSrc = 1;
        underSrcLabel = 'Default(bg)';
        if ishandle(popUSrc)
            set(popUSrc,'Value',1);
        end

        resetAfterDataSpaceChange(true);

        try
            srcTxt = compactIndexListVideo(reportPSC.sourceIdx);
            a = reportPSC.atlasIdx;
            a = a(isfinite(a));
            if ~isempty(a)
                atlasTxt = [' | atlas slices ' compactIndexListVideo(a)];
            else
                atlasTxt = '';
            end

            set(txtTitle,'String',sprintf('%s | Step Motor atlas warp | source %s%s', ...
                safeStr(fileLabel), srcTxt, atlasTxt));
        catch
            set(txtTitle,'String',sprintf('%s | Step Motor atlas warp', safeStr(fileLabel)));
        end

        statusLine = sprintf('Step Motor atlas warp complete: %d slices warped. Underlay: %s', ...
            reportPSC.nUsed, bgMsg);

        render();

    catch ME
        errordlg(ME.message,'Step Motor atlas warp failed');
    end
end
function resetWarpToNativeCB(~,~)
    try
        I            = origI;
        I_interp     = origI_interp;
        PSC          = origPSC;
        bgDefaultFull = origBgDefaultFull;
        state.defaultUnderlayProcessed = origUnderlayProcessed;

        state.isAtlasWarped = false;
        state.atlasTransformFile = '';

        state.lastAtlasTransformFile = '';
        state.atlasUnderlayKey=[];state.atlasSliceSampling=[];

state.isStepMotorAtlasWarped = false;
state.stepMotorAtlasFolder = '';
state.stepMotorAtlasTransformFiles = {};
state.stepMotorAtlasSourceIdx = [];
state.stepMotorAtlasAtlasIdx = [];
state.atlas2DWarpDirection = 'ask';

        applyUnderlayMeta(defaultUnderlayMeta(), bgDefaultFull, origUnderlayProcessed);
        lightSuiteOriginal=getappdata(popAtlasChoice,'LightSuiteOriginal');
        if ~isempty(lightSuiteOriginal)
            rmappdata(popAtlasChoice,'LightSuiteOriginal');
            restoreVideoUnderlayAppearance(lightSuiteOriginal.appearance);
        end

        mask = origMask;
        maskIsInclude = origMaskIsInclude;

        underSrc = 1;
        underSrcLabel = 'Default(bg)';
        if ishandle(popUSrc)
            set(popUSrc,'Value',1);
        end
        if ishandle(popIncExc)
            set(popIncExc,'Value', tern(maskIsInclude,1,2));
        end

        set(txtTitle,'String',safeStr(fileLabel));

        resetAfterDataSpaceChange(false);

        statusLine = 'Returned to native functional space.';
        render();

    catch ME
        errordlg(ME.message,'Reset to native failed');
    end
end

    function resetAfterDataSpaceChange(clearMaskNow)
    if nargin < 1
        clearMaskNow = false;
    end

    bgMeanFull = [];
    bgMedianFull = [];
    bgMaxFull = [];
    bgP90Full = [];
    bgFirstFull = [];
    bgFirstNFull = [];
    bgFileFull = [];

    ndPSC = ndims(PSC);
    switch ndPSC
        case 4
            [ny, nx, nZ, nFrames] = size(PSC);
            nVols = size(PSC,4);
        case 3
            [ny, nx, nFrames] = size(PSC);
            nZ = 1;
            nVols = size(PSC,3);
        case 2
            [ny, nx] = size(PSC);
            nZ = 1;
            nFrames = 1;
            nVols = 1;
        otherwise
            error('PSC must be 2D, 3D or 4D after space change.');
    end

    refreshRegistered2DUnderlays();
    sliceIdx = max(1, min(nZ, round(sliceIdx)));
    volume   = max(1, min(nVols, volume));
    if nZ>1,set(volume3DBtn,'Enable','on');else,set(volume3DBtn,'Enable','off');end
    frame    = (volume - 1) * par.interpol + 1;
    frame    = max(1, min(nFrames, round(frame)));

    if clearMaskNow || isempty(mask) || ~isequal(size(mask), [ny nx nZ nVols])
        mask = false(ny, nx, nZ, nVols);
        maskIsInclude = true;
        if ishandle(popIncExc)
            set(popIncExc,'Value',1);
        end
    end

    try
        set(slVol,'Min',1,'Max',max(1,nVols),'Value',volume);
        set(txtVol,'String',sprintf('%d / %d',volume,nVols));
    catch
    end

    try
        txtSliceAx.String = sliceString(sliceIdx,nZ);
        set(txtSliceTop,'String',sliceString(sliceIdx,nZ));
    catch
    end
end

    function T = extractAtlasWarpStruct(S)

    if isfield(S,'Transf') && isstruct(S.Transf)
        T = S.Transf;
    elseif isfield(S,'Reg2D') && isstruct(S.Reg2D)
        T = S.Reg2D;
    elseif isfield(S,'RegOut') && isstruct(S.RegOut)
        T = S.RegOut;
    elseif isfield(S,'Registration2D') && isstruct(S.Registration2D)
        T = S.Registration2D;
    else
        T = S;
    end

    if isfield(T,'A') && ~isempty(T.A)
        T.warpA = T.A;
    elseif isfield(T,'M') && ~isempty(T.M)
        T.warpA = T.M;
    elseif isfield(T,'T') && ~isempty(T.T)
        T.warpA = T.T;
    elseif isfield(T,'tform') && ~isempty(T.tform)
        try
            T.warpA = T.tform.T;
        catch
            error('Found tform field, but could not extract numeric matrix.');
        end
    else
        error('Transform file has no usable matrix field. Expected A, M, T, or tform.T.');
    end

    if isfield(T,'outputSize') && ~isempty(T.outputSize)
        T.outSize = double(T.outputSize);
    elseif isfield(T,'size') && ~isempty(T.size)
        T.outSize = double(T.size);
    elseif isfield(T,'atlasSize') && ~isempty(T.atlasSize)
        T.outSize = double(T.atlasSize);
    elseif isfield(T,'outSize') && ~isempty(T.outSize)
        T.outSize = double(T.outSize);
    else
        T.outSize = [];
    end

    if ~isfield(T,'type') || isempty(T.type)
        T.type = 'unknown';
    end

    if ~isfield(T,'atlasSliceIndex') || isempty(T.atlasSliceIndex)
        T.atlasSliceIndex = NaN;
    end

    if ~isfield(T,'atlasMode') || isempty(T.atlasMode)
        T.atlasMode = '';
    end

    % New registration_coronal_2d.m saves Reg2D.A directly in MATLAB affine2d row-vector format.
    if isfield(T,'type') && strcmpi(char(T.type), 'simple_coronal_2d')
        if isfield(T,'A') && ~isempty(T.A)
            T.warpA = double(T.A);
        end

        if isfield(T,'outputSize') && ~isempty(T.outputSize)
            T.outSize = double(T.outputSize);
        end

        T.scmAffineChoice = 'row_saved';
        T.scmWarpDirection = 'as_saved';
    end
end

    function Y = warpDataSeriesToAtlas(X, T, zSel)

    A = double(T.warpA);

    if isequal(size(A), [4 4])
        if isempty(T.outSize) || numel(T.outSize) < 3
            error('3D atlas warp requires output size.');
        end

        outSize3 = round(T.outSize(1:3));
        tform3 = affine3d(A);
        Rout3  = imref3d(outSize3);

        if ndims(X) == 4
            Y=fusiWarpAtlasForDisplay(X,T);
            state.currentROIMapping=struct('kind','3DDirect','transform',T);
            return;
        end

        error('3D warp currently expects [Y X Z T].');
    end

    if isequal(size(A), [3 3])

        if isempty(T.outSize) || numel(T.outSize) < 2
            error('2D atlas warp requires output size.');
        end

        outSize2 = round(double(T.outSize(1:2)));

        if any(outSize2 < 1)
            error('Invalid 2D output size.');
        end

        Ause = apply2DWarpDirectionToMatrixVideo(A, T);
        tform2 = affine2d(Ause);
        Rout2  = imref2d(outSize2);

        if ndims(X) == 3
            X2 = X;
            zUse = 1;

            X2 = prepareFunctionalSliceForReg2DVideo(X2, T, zUse);
            state.currentROIMapping=videoSliceMapping(X,T,Ause,zUse);

            nTT = size(X2,3);
            Y = zeros([outSize2 nTT], 'single');

            for tt = 1:nTT
                Y(:,:,tt) = imwarp(single(X2(:,:,tt)), ...
                    tform2, 'linear', 'OutputView', Rout2);
            end
            return;

        elseif ndims(X) == 4

            if isfield(T,'sourceSliceIndex') && ~isempty(T.sourceSliceIndex) && isfinite(T.sourceSliceIndex)
                zUse = round(T.sourceSliceIndex);
            elseif isfield(T,'sourceSlice') && ~isempty(T.sourceSlice) && isfinite(T.sourceSlice)
                zUse = round(T.sourceSlice);
            else
                zUse = zSel;
            end

            zUse = max(1, min(size(X,3), zUse));

            X2 = squeeze(X(:,:,zUse,:));
            X2 = prepareFunctionalSliceForReg2DVideo(X2, T, zUse);
            state.currentROIMapping=videoSliceMapping(X,T,Ause,zUse);

            nTT = size(X2,3);
            Y = zeros([outSize2 nTT], 'single');

            for tt = 1:nTT
                Y(:,:,tt) = imwarp(single(X2(:,:,tt)), ...
                    tform2, 'linear', 'OutputView', Rout2);
            end
            return;

        elseif ndims(X) == 2
            Y = imwarp(single(X), tform2, 'linear', 'OutputView', Rout2);
            return;
        end
    end

    error('Unsupported transform matrix size.');
    end

function mapping=videoSliceMapping(X,T,A,sourceSlice)
    nativeShape=size(X,[1 2]);transposed=false;
    if isfield(T,'sourceSize')&&numel(T.sourceSize)>=2
        transposed=isequal(nativeShape,fliplr(double(T.sourceSize(1:2))))&&~isequal(nativeShape,double(T.sourceSize(1:2)));
    end
    mapping=struct('kind','2D','matrices',{{A}},'sourceSlices',sourceSlice,'transpose',transposed);
end


function [Y, report] = warpDataSeriesToAtlasStepMotorVideo(X, regList)

    Y = [];

    report = struct();
    report.nUsed = 0;
    report.sourceIdx = [];
    report.atlasIdx = [];
    report.files = {};
    report.outSize = [];
    report.usedRegList = [];

    if isempty(regList)
        return;
    end

    if ndims(X) == 3
        nSrc = 1;
        nTT = size(X,3);
    elseif ndims(X) == 4
        nSrc = size(X,3);
        nTT = size(X,4);
    else
        error('Step Motor atlas warp requires [Y X T] or [Y X Z T].');
    end

    srcIdxAll = [regList.sourceIdx];
    valid = find(isfinite(srcIdxAll) & srcIdxAll >= 1 & srcIdxAll <= nSrc);

    if isempty(valid)
        error('No transform source index matches available functional slices.');
    end

    regList = regList(valid);
    srcIdxAll = [regList.sourceIdx];

    [~,ord] = sort(srcIdxAll);
    regList = regList(ord);

    srcSorted = [regList.sourceIdx];
    [~,ia] = unique(srcSorted, 'stable');
    regList = regList(ia);

    T0 = regList(1).T;

    if ~isfield(T0,'outSize') || isempty(T0.outSize) || numel(T0.outSize) < 2
        error('First Step Motor transform has no valid outputSize/outSize.');
    end

    outSize2 = round(double(T0.outSize(1:2)));

    if any(outSize2 < 1)
        error('Invalid atlas output size in first Step Motor transform.');
    end

    nUse = numel(regList);
    Y = zeros([outSize2 nUse nTT], 'single');

    for rr = 1:nUse

        T = regList(rr).T;
        A = double(T.warpA);

        if ~isequal(size(A), [3 3])
            error('Transform for source %d is not a 2D 3x3 transform.', regList(rr).sourceIdx);
        end

        if ~isfield(T,'outSize') || isempty(T.outSize) || numel(T.outSize) < 2
            error('Transform for source %d has no valid output size.', regList(rr).sourceIdx);
        end

        thisOut = round(double(T.outSize(1:2)));

        if any(thisOut ~= outSize2)
            error(['All Step Motor transforms must have the same atlas output size.' char(10) ...
                   'First output size: [%d %d]' char(10) ...
                   'Source %d output size: [%d %d]'], ...
                   outSize2(1), outSize2(2), regList(rr).sourceIdx, thisOut(1), thisOut(2));
        end

        zSrc = regList(rr).sourceIdx;

        if ndims(X) == 3
            X2 = X;
        else
            X2 = squeeze(X(:,:,zSrc,:));
        end

        X2 = prepareFunctionalSliceForReg2DVideo(X2, T, zSrc);

        Ause = apply2DWarpDirectionToMatrixVideo(A, T);
        tform2 = affine2d(Ause);
        Rout2 = imref2d(outSize2);

        for tt = 1:nTT
            Y(:,:,rr,tt) = imwarp(single(X2(:,:,tt)), ...
                tform2, 'linear', 'OutputView', Rout2);
        end
    end

    report.nUsed = nUse;
    report.outSize = outSize2;
    report.sourceIdx = [regList.sourceIdx];
    report.atlasIdx = nan(1,nUse);
    report.files = cell(1,nUse);

    for rr = 1:nUse
        report.files{rr} = regList(rr).file;

        try
            if isfield(regList(rr).T,'atlasSliceIndex') && ...
                    ~isempty(regList(rr).T.atlasSliceIndex) && ...
                    isfinite(regList(rr).T.atlasSliceIndex)
                report.atlasIdx(rr) = round(regList(rr).T.atlasSliceIndex);
            end
        catch
        end
    end

    report.usedRegList = regList;
    matrices=cell(1,nUse);transposed=false(1,nUse);
    for k=1:nUse
        T=regList(k).T;matrices{k}=apply2DWarpDirectionToMatrixVideo(double(T.warpA),T);
        part=videoSliceMapping(X,T,matrices{k},regList(k).sourceIdx);transposed(k)=part.transpose;
    end
    state.currentROIMapping=struct('kind','2D','matrices',{matrices},'sourceSlices',report.sourceIdx,'transpose',transposed);
end


function regList = collectStepMotorRegistration2DTransformsVideo(folderPath)

    regList = struct('sourceIdx',{},'file',{},'T',{},'score',{});

    if isempty(folderPath) || exist(folderPath,'dir') ~= 7
        return;
    end

    files = listMatFilesRecursiveVideo(folderPath, 4);

    if isempty(files)
        return;
    end

    cand = struct('sourceIdx',{},'file',{},'T',{},'score',{});

    for ii = 1:numel(files)

        f = files{ii};
        [~,nameOnly,extOnly] = fileparts(f);
        nameL = lower(nameOnly);

        if ~strcmpi(extOnly,'.mat')
            continue;
        end

        % The StepMotor session file is only an index, not the transform used for warping.
        if ~isempty(strfind(nameL,'stepmotor_reg2d_session'))
            continue;
        end

        % Use only per-source-slice Reg2D transform files.
        if isempty(strfind(nameL,'coronalregistration2d_source'))
            continue;
        end

        try
            S = load(f);
            T = extractAtlasWarpStruct(S);
        catch
            continue;
        end

        if ~isfield(T,'warpA') || isempty(T.warpA)
            continue;
        end

        A = double(T.warpA);

        if ~isequal(size(A), [3 3])
            continue;
        end

        if ~isfield(T,'outSize') || isempty(T.outSize) || numel(T.outSize) < 2
            continue;
        end

        srcIdx = parseStepMotorSourceIndexVideo(f, T);

        if ~isfinite(srcIdx) || srcIdx < 1
            continue;
        end

        c = struct();
        c.sourceIdx = round(srcIdx);
        c.file = f;
        c.T = T;
        c.score = scoreStepMotorTransformFileVideo(f, T);

        cand(end+1) = c; %#ok<AGROW>
    end

    if isempty(cand)
        return;
    end

    srcAll = [cand.sourceIdx];
    srcUni = unique(srcAll);

    for ss = 1:numel(srcUni)
        idx = find(srcAll == srcUni(ss));
        scores = [cand(idx).score];
        [~,bestLocal] = max(scores);
        regList(end+1) = cand(idx(bestLocal)); %#ok<AGROW>
    end

    [~,ord] = sort([regList.sourceIdx]);
    regList = regList(ord);
end


function files = listMatFilesRecursiveVideo(rootDir, maxDepth)

    files = {};

    if nargin < 2 || isempty(maxDepth)
        maxDepth = 4;
    end

    walkDir(rootDir, 0);

    function walkDir(d, depth)

        if depth > maxDepth || exist(d,'dir') ~= 7
            return;
        end

        dd = dir(fullfile(d,'*.mat'));

        for kk = 1:numel(dd)
            if ~dd(kk).isdir
                files{end+1} = fullfile(dd(kk).folder, dd(kk).name); %#ok<AGROW>
            end
        end

        sub = dir(d);

        for kk = 1:numel(sub)

            if ~sub(kk).isdir
                continue;
            end

            nm = sub(kk).name;

            if strcmp(nm,'.') || strcmp(nm,'..')
                continue;
            end

            walkDir(fullfile(d,nm), depth + 1);
        end
    end
end


function idx = parseStepMotorSourceIndexVideo(f, T)

    idx = NaN;

    try
        [~,nameOnly,~] = fileparts(f);
        s = lower(nameOnly);

        patterns = { ...
            'source[_\- ]*0*(\d+)', ...
            'src[_\- ]*0*(\d+)', ...
            'slice[_\- ]*0*(\d+)', ...
            'sl[_\- ]*0*(\d+)', ...
            'z[_\- ]*0*(\d+)'};

        for pp = 1:numel(patterns)
            tok = regexp(s, patterns{pp}, 'tokens', 'once');

            if ~isempty(tok)
                idx = str2double(tok{1});

                if isfinite(idx)
                    return;
                end
            end
        end
    catch
    end

    try
        if isfield(T,'sourceSliceIndex') && ~isempty(T.sourceSliceIndex) && isfinite(T.sourceSliceIndex)
            idx = double(T.sourceSliceIndex);
            return;
        end
    catch
    end

    try
        if isfield(T,'sourceSlice') && ~isempty(T.sourceSlice) && isfinite(T.sourceSlice)
            idx = double(T.sourceSlice);
            return;
        end
    catch
    end

    try
        if isfield(T,'sourceIndex') && ~isempty(T.sourceIndex) && isfinite(T.sourceIndex)
            idx = double(T.sourceIndex);
            return;
        end
    catch
    end
end


function score = scoreStepMotorTransformFileVideo(f, T)

    score = 0;

    try
        [folder0,name0,~] = fileparts(f);
        s = lower([folder0 filesep name0]);

        if ~isempty(strfind(s,'coronalregistration2d')), score = score + 120; end
        if ~isempty(strfind(s,'registration2d')),        score = score + 100; end
        if ~isempty(strfind(s,'source')),                score = score + 50;  end
        if ~isempty(strfind(s,'atlas')),                 score = score + 20;  end
        if ~isempty(strfind(s,'histology')),             score = score + 15;  end
        if ~isempty(strfind(s,'vascular')),              score = score + 15;  end
        if ~isempty(strfind(s,'regions')),               score = score + 15;  end
    catch
    end

    try
        if isfield(T,'atlasSliceIndex') && ~isempty(T.atlasSliceIndex) && isfinite(T.atlasSliceIndex)
            score = score + 20;
        end
    catch
    end
end

function showRegionList(~,~)
    labels=state.regionLabelUnderlay;regionInfoForList=state.regionInfo;
    if isempty(labels)
        ctx=getappdata(popAtlasChoice,'AtlasRegionContext2D');
        if ~isempty(ctx),labels=ctx.labels;regionInfoForList=ctx.info;end
    end
    if isempty(labels)&&~isempty(state.pendingAtlasUnderlay3D)
        space='native';if state.isAtlasWarped,space='atlas';end
        ctx=fusiAtlasSearchContext(state.pendingAtlasUnderlay3D,space,[]);
        if ~isempty(ctx),labels=ctx.labels;regionInfoForList=ctx.info;end
    end
    fusiRegionListDialog(labels,regionInfoForList);
end
function updateRegionLabels(varargin)
    labels=[];xData=[];yData=[];
    z=sliceIdx;
    namesShown=logical(get(cbRegionLabels,'Value'));linesShown=logical(get(cbAtlasLines,'Value'));
    regionInfoForDisplay=state.regionInfo;
    if (namesShown||linesShown)&&state.isColorUnderlay&&~isempty(state.regionLabelUnderlay)
        if ~isempty(state.atlasDisplay3D)&&isfield(state.atlasDisplay3D,'getLabels')
            labels=state.atlasDisplay3D.getLabels(z);xData=state.atlasDisplay3D.xData;yData=state.atlasDisplay3D.yData;
        else,labels=state.regionLabelUnderlay(:,:,min(z,size(state.regionLabelUnderlay,3)));end
    elseif namesShown||linesShown
        ctx=state.regionContext3D;if isempty(ctx),ctx=getappdata(popAtlasChoice,'AtlasRegionContext2D');end
        if ~isempty(ctx)
            regionInfoForDisplay=ctx.info;
            if isfield(ctx,'displayProvider')
                labels=ctx.displayProvider.getLabels(z);xData=ctx.displayProvider.xData;yData=ctx.displayProvider.yData;
            else,labels=ctx.labels(:,:,min(z,size(ctx.labels,3)));end
        end
    end
    if isempty(xData),xData=[1 size(labels,2)];yData=[1 size(labels,1)];end
    fusiRegionAnnotations(ax,labels,regionInfoForDisplay,namesShown, ...
        [state.underlayRevision z],xData,yData);
    fusiRegionBoundaryOverlay(ax,labels,linesShown,[state.underlayRevision z],xData,yData);
end
function regionAppearanceChanged(src,~)
    choices=get(src,'String');state.regionScheme=choices{get(src,'Value')};
    state.renderedAtlasCache={};playbackUnderlayCache=[];render();
end
function refreshRegistered2DUnderlays()
    if ~state.isAtlasWarped || (isfield(state,'atlasUnderlayKey')&&~isempty(state.atlasUnderlayKey)),return;end
    files={state.atlasTransformFile};
    if state.isStepMotorAtlasWarped,files=state.stepMotorAtlasTransformFiles;end
    [entries,names,ctx]=fusiAtlasUnderlayLibrary2D(files,[ny nx nZ]);
    if isempty(entries),return;end
    selected=1;
    for k=1:numel(entries)
        if (state.isColorUnderlay&&entries{k}.meta.isColor&&strcmp(entries{k}.grouping,'Detailed'))||(~state.isColorUnderlay&&strcmp(entries{k}.meta.atlasMode,'histology')),selected=k;end
    end
    setappdata(popAtlasChoice,'AtlasUnderlayEntries2D',entries);setappdata(popAtlasChoice,'AtlasRegionContext2D',ctx);
    setappdata(popAtlasChoice,'AtlasUnderlayFiles',{});
    set(popAtlasChoice,'String',names,'Value',selected,'Enable','on');
    if state.isColorUnderlay&&~isempty(ctx)
        state.regionLabelUnderlay=entries{selected}.meta.regionLabels;state.regionInfo=entries{selected}.meta.regionInfo;
    end
end
function result=underlayData()
    result=struct('PSC',PSC,'underlay',bgDefaultFull,'isAtlasWarped',state.isAtlasWarped,'regionLabels',state.regionLabelUnderlay, ...
        'atlasRegionSearch',state.regionContext3D, ...
        'regionInfo',state.regionInfo,'transformFile',state.atlasTransformFile,'mapping',state.currentROIMapping, ...
        'imageGeometry',struct('xlim',ax.XLim,'ylim',ax.YLim,'aspect',ax.DataAspectRatio, ...
        'underlayX',img.XData,'underlayY',img.YData,'underlayTextureSize',size(img.CData,[1 2])));
end
function atlasUnderlayChoiceCB(~,~)
    entries=getappdata(popAtlasChoice,'AtlasUnderlayEntries2D');
    if ~isempty(entries)
        entry=entries{get(popAtlasChoice,'Value')};
        if isfield(entry.meta,'useViewerAnatomy')
            original=getappdata(popAtlasChoice,'LightSuiteOriginal');
            bgDefaultFull=original.image;
            applyUnderlayMeta(defaultUnderlayMeta(),bgDefaultFull,original.processed);
            restoreVideoUnderlayAppearance(original.appearance);
        else
            bgDefaultFull=entry.data;
            % Use the registered native array for exact overlay-grid alignment.
            meta=entry.meta;
            if isfield(meta,'lightSuiteNativeGrid')&&meta.lightSuiteNativeGrid&&isfield(meta,'displayProvider')
                meta=rmfield(meta,'displayProvider');
            end
            applyUnderlayMeta(meta,bgDefaultFull);
        end
        if isfield(entry.meta,'lightSuiteNativeGrid')&&entry.meta.lightSuiteNativeGrid
            state.regionContext3D=getappdata(popAtlasChoice,'AtlasRegionContext2D');
        end
        underSrc=1;underSrcLabel='Default(bg)';set(popUSrc,'Value',1);
        setappdata(popAtlasChoice,'AtlasUnderlayEntries2D',entries);set(popAtlasChoice,'Enable','on');render();return;
    end
    files=getappdata(popAtlasChoice,'AtlasUnderlayFiles');if isempty(files),return;end
    groups=getappdata(popAtlasChoice,'AtlasUnderlayGroupings');k=get(popAtlasChoice,'Value');
    loadNewUnderlayCB([],[],struct('file',files{k},'grouping',groups{k}));
end
function restoreVideoUnderlayAppearance(appearance)
    uState=appearance;
    set(popUMode,'Value',uState.mode);
    set(slBri,'Value',uState.brightness);set(slCon,'Value',uState.contrast);
    set(slGam,'Value',uState.gamma);set(slVsz,'Value',uState.conectSize);set(slVlv,'Value',uState.conectLev);
    underSliderChanged([],[]);
    updateUnderlayEnable();
end
function refreshAtlasUnderlayChoices()
    setappdata(popAtlasChoice,'AtlasUnderlayEntries2D',{});
    bundle=state.pendingAtlasUnderlay3D;
    space='native';if state.isAtlasWarped,space='atlas';end
    state.regionContext3D=fusiAtlasSearchContext(bundle,space,state.regionContext3D);
    [names,files,selected,groups]=fusiAtlasUnderlayChoices(bundle.file);
    if isempty(names),set(popAtlasChoice,'Enable','off');return;end
    set(popAtlasChoice,'String',names,'Value',selected,'Enable','on');
    setappdata(popAtlasChoice,'AtlasUnderlayFiles',files);
    setappdata(popAtlasChoice,'AtlasUnderlayGroupings',groups);
    if bundle.meta.isColor&&isfield(bundle.meta,'regionGrouping')
        selected=find(strcmp(files,bundle.file)&strcmp(groups,bundle.meta.regionGrouping),1);
        if ~isempty(selected),set(popAtlasChoice,'Value',selected);end
    end
end

function apply3DAtlasWarp(bundle)
    playing=false;set(playBtn,'Value',0,'String','Play');stop(playTimer);
    meta=bundle.meta;[newBG,viewMeta,Tgrid,gridInfo]=fusiCachedAtlasUnderlayView3D(bundle.underlay,meta,'atlas');
    reuse=state.isAtlasWarped && isfield(state,'atlasUnderlayKey') && isequal(state.atlasUnderlayKey,meta.registrationKey);
    if ~reuse
        Inew=fusiWarpAtlasForDisplay(origI,Tgrid);
        if isequaln(origI,origI_interp),IinterpNew=Inew;else,IinterpNew=fusiWarpAtlasForDisplay(origI_interp,Tgrid);end
        PSCnew=fusiWarpAtlasForDisplay(origPSC,Tgrid,true);
        I=Inew;I_interp=IinterpNew;PSC=PSCnew;
    end
    state.pendingAtlasUnderlay3D=bundle;state.atlasUnderlayKey=meta.registrationKey;state.atlasSliceSampling=gridInfo;
    if ~reuse,state.currentROIMapping=struct('kind','3D','transform',Tgrid);end
    state.isAtlasWarped=true;state.isStepMotorAtlasWarped=false;
    transformFile=fusiAtlasPairedTransformFile(meta,bundle.file);
    state.atlasTransformFile=transformFile;state.lastAtlasTransformFile=transformFile;
    par.atlasVoxelSizeYXZUm=viewMeta.voxelSizeUm;
    if ~reuse,forceStepMotorAtlasGrayUnderlayVideo();end
    bgDefaultFull=newBG;applyUnderlayMeta(viewMeta,bgDefaultFull);underSrc=1;underSrcLabel='Default(bg)';set(popUSrc,'Value',1);
    refreshAtlasUnderlayChoices();
    if ~reuse,resetAfterDataSpaceChange(true);end
    [folder,name,ext]=fileparts(transformFile);[~,version]=fileparts(folder);
    statusLine=sprintf('Atlas: %s | %s/%s%s | %d acquired slices', ...
        meta.atlasMode,version,name,ext,size(origPSC,3));
    set(btnWarpAtlas,'String','WARP TO ATLAS: CHOOSE TRANSFORM','TooltipString',transformFile);
    setappdata(fig,'FUSIAtlasAppliedTransformFile',transformFile);render();
end
function applyStepMotorUnderlayBundleVideo(bundle)
    playing=false;set(playBtn,'Value',0,'String','Play');stop(playTimer);
    reuse=state.isAtlasWarped&&state.isStepMotorAtlasWarped&&~isempty(state.currentROIMapping)&& ...
        isfield(state,'stepMotorUnderlayBundle')&&~isempty(state.stepMotorUnderlayBundle)&& ...
        strcmp(state.stepMotorUnderlayBundle.sessionFile,bundle.sessionFile)&&strcmp(state.atlasTransformFile,bundle.folder);
    sourceCount=1;if ndims(origPSC)==4,sourceCount=size(origPSC,3);end
    if ~reuse
        assert(sourceCount==bundle.sourceNSlices,'deConfUSIon:StepMotorSourceMismatch', ...
            'This registration was saved for %d source slices; the current recording has %d.',bundle.sourceNSlices,sourceCount);
        regList=askAndApply2DWarpDirectionToRegListVideo(bundle.regList,'Saved step-motor registration');
        [Inew,report]=warpDataSeriesToAtlasStepMotorVideo(origI,regList);
        if isequaln(origI,origI_interp),IinterpNew=Inew;else,IinterpNew=warpDataSeriesToAtlasStepMotorVideo(origI_interp,regList);end
        PSCnew=warpDataSeriesToAtlasStepMotorVideo(origPSC,regList);
        I=Inew;I_interp=IinterpNew;PSC=PSCnew;
        state.stepMotorAtlasTransformFiles=report.files;state.stepMotorAtlasSourceIdx=report.sourceIdx;state.stepMotorAtlasAtlasIdx=report.atlasIdx;
    end
    state.stepMotorUnderlayBundle=bundle;state.isAtlasWarped=true;state.isStepMotorAtlasWarped=true;
    state.atlasUnderlayKey=[];state.pendingAtlasUnderlay3D=[];state.atlasDisplay3D=[];state.regionContext3D=[];
    state.atlasTransformFile=bundle.folder;state.lastAtlasTransformFile=bundle.regList(1).file;state.stepMotorAtlasFolder=bundle.folder;
    entry=bundle.entries{bundle.selected};bgDefaultFull=entry.data;applyUnderlayMeta(entry.meta,bgDefaultFull);
    underSrc=1;underSrcLabel='Default(bg)';set(popUSrc,'Value',1);
    if ~reuse,forceStepMotorAtlasGrayUnderlayVideo();resetAfterDataSpaceChange(true);end
    setappdata(popAtlasChoice,'AtlasUnderlayEntries2D',bundle.entries);setappdata(popAtlasChoice,'AtlasRegionContext2D',bundle.context);
    setappdata(popAtlasChoice,'AtlasUnderlayFiles',{});set(popAtlasChoice,'String',bundle.names,'Value',bundle.selected,'Enable','on');
    set(btnWarpAtlas,'String','STEP MOTOR ATLAS-WARPED','TooltipString',bundle.sessionFile);
    statusLine=sprintf('Saved atlas session: %d/%d planes | %s. Alignment is available to all loaded scans.',numel(bundle.sourceSliceIndices),bundle.sourceNSlices,bundle.names{bundle.selected});render();
end
function loadAtlasUnderlayFolderCB(~,~,selected)
    sourceKind='';
    if nargin<3
        lastFile='';if isfield(state,'lastUnderlayFile'),lastFile=state.lastUnderlayFile;end
        dialogs=struct();if isappdata(fig,'FUSIAtlasPickerDialogs'),dialogs=getappdata(fig,'FUSIAtlasPickerDialogs');end
        [selected,options]=fusiChooseAtlasSource(par,getDatasetRootForVideoSelectors(),state.atlasTransformFile,lastFile,dialogs);
        setappdata(fig,'FUSIUnderlayPickerOptions',options);
        if isempty(selected),return;end
        sourceKind=options.sourceKind;
    end
    if isfile(selected)
        contents=whos('-file',selected);fields={contents.name};
        isTransform=any(ismember({'Transf','Reg2D'},fields))&& ...
            ~any(ismember({'atlasUnderlay','atlasUnderlayRGB','brainImage','atlasUnderlayMeta','stepMotorUnderlayMeta'},fields));
        if isTransform,warpFunctionalToAtlasCB([],[],selected);else,loadNewUnderlayCB([],[],selected);end
        return;
    end
    folder=char(selected);
    nativeRegions=fullfile(folder,'LightSuite_Native_Regions.mat');
    if ~strcmp(sourceKind,'Normal folder')&&isfile(nativeRegions),loadNewUnderlayCB([],[],nativeRegions);return;end
    options=fusiUnderlayPickerOptions(struct('underlayStartPath',folder),folder,'','');
    folder=options.startPath;
    for pattern={'Histology.mat','AtlasUnderlay_histology*.mat','Vascular.mat','AtlasUnderlay_vascular*.mat','Regions*.mat','AtlasUnderlay_regions*.mat'}
        files=dir(fullfile(folder,pattern{1}));files=files(~[files.isdir]);
        if isempty(files),continue;end
        [~,recent]=max([files.datenum]);loadNewUnderlayCB([],[],fullfile(files(recent).folder,files(recent).name));return;
    end
    if ~isempty(fusiReadStepMotorUnderlays2D(selected)),loadNewUnderlayCB([],[],selected);return;end
    files=dir(fullfile(folder,'CoronalRegistration2D*.mat'));
    if isempty(files),files=dir(fullfile(folder,'Transformation.mat'));end
    if ~isempty(files),warpFunctionalToAtlasCB([],[],fullfile(files(1).folder,files(1).name));return;end
    errordlg('No saved atlas underlay or transform was found in this folder.','Load atlas');
end

function loadNewUnderlayCB(~,~,selectedFile)
    ensureUnderlayStateFields();
    groupingOverride='';
    if nargin>=3&&isstruct(selectedFile)
        groupingOverride=selectedFile.grouping;selectedFile=selectedFile.file;
    end
    if nargin<3 || isa(selectedFile,'function_handle')
    picker=[];if nargin>=3,picker=selectedFile;end
    lastFile='';if isfield(state,'lastUnderlayFile'),lastFile=state.lastUnderlayFile;end
    [fullf,options]=fusiChooseUnderlayFile(par,getDatasetRootForVideoSelectors(),state.atlasTransformFile,lastFile,picker);
    setappdata(fig,'FUSIUnderlayPickerOptions',options);
    if isempty(fullf),return;end
    else,fullf=char(selectedFile);end

    try
        motorBundle=fusiReadStepMotorUnderlays2D(fullf);
        if ~isempty(motorBundle)
            applyStepMotorUnderlayBundleVideo(motorBundle);state.lastUnderlayFile=fullf;return;
        elseif isfolder(fullf)
            warpFunctionalToAtlasStepMotorFolder(fullf);state.lastUnderlayFile=fullf;return;
        end
        [Uraw, meta] = readUnderlayFile(fullf);
        if isfield(meta,'nativeUnderlayLibrary')
            library=meta.nativeUnderlayLibrary;
            previous=getappdata(popAtlasChoice,'AtlasUnderlayEntries2D');
            alreadyLoaded=~isempty(previous)&&any(cellfun(@(entry)isfield(entry.meta,'useViewerAnatomy'),previous));
            if ~alreadyLoaded
                setappdata(popAtlasChoice,'LightSuiteOriginal',struct('image',origBgDefaultFull, ...
                    'appearance',uState,'processed',origUnderlayProcessed));
            end
            setappdata(popAtlasChoice,'AtlasUnderlayEntries2D',library.entries);
            setappdata(popAtlasChoice,'AtlasRegionContext2D',library.context);
            setappdata(popAtlasChoice,'AtlasUnderlayFiles',{});
            set(popAtlasChoice,'String',library.names,'Value',library.selected,'Enable','on');
            state.lastUnderlayFile=fullf;atlasUnderlayChoiceCB([],[]);
            statusLine=['Loaded LightSuite native atlas: ' fullf];render();return;
        end
        if isfield(meta,'registrationBundle3D') && meta.registrationBundle3D
            [Uraw,meta]=fusiAtlasRegroupUnderlay3D(Uraw,meta,groupingOverride);
            assert(isequal(double(meta.transform.scanGeometry.originalSize),double(size(origPSC,[1 2 3]))), ...
                'deConfUSIon:AtlasGeometryMismatch','This underlay was saved for a different native recording grid.');
            bundle=struct('file',fullf,'underlay',Uraw,'meta',meta);
            apply3DAtlasWarp(bundle);
            state.lastUnderlayFile=fullf;
            return;
        end
        state.lastUnderlayFile=fullf;
        Uraw = squeeze(Uraw);

        if state.isAtlasWarped
            if doesUnderlayMatchCurrentDisplay(Uraw)
                bgDefaultFull = validateAndPrepareUnderlay(Uraw, fullf);
                applyUnderlayMeta(meta, bgDefaultFull);
                underSrc = 1;
                underSrcLabel = 'Default(bg)';
                set(popUSrc,'Value',1);
                statusLine = ['Loaded atlas-space underlay: ' fullf];
                refreshRegistered2DUnderlays();render();
                return;

            elseif doesUnderlayMatchOriginalDisplay(Uraw)
                tfFile = getBestTransformForUnderlay(fullf);
                if isempty(tfFile) || exist(tfFile,'file') ~= 2
                    error('Current video is atlas-warped, but no transform file was found to warp the selected native underlay.');
                end

                S = load(tfFile);
                T = extractAtlasWarpStruct(S);

                U = warpUnderlayForCurrentDisplay(Uraw, T, sliceIdx);
                bgDefaultFull = validateAndPrepareUnderlay(U, fullf);
                applyUnderlayMeta(meta, bgDefaultFull);

                underSrc = 1;
                underSrcLabel = 'Default(bg)';
                set(popUSrc,'Value',1);

                statusLine = ['Loaded warped atlas underlay: ' fullf];
                render();
                return;
            else
                error('Selected underlay does not match current atlas display or original native display.');
            end
        end

        % native mode
        if doesUnderlayMatchCurrentDisplay(Uraw)
            bgDefaultFull = validateAndPrepareUnderlay(Uraw, fullf);
            applyUnderlayMeta(meta, bgDefaultFull);

            origBgDefaultFull = bgDefaultFull;
            origUnderlayProcessed = false;

            underSrc = 1;
            underSrcLabel = 'Default(bg)';
            set(popUSrc,'Value',1);

            statusLine = ['Loaded native underlay: ' fullf];
            render();
            return;
        end

        % atlas underlay loaded while still in native mode -> auto warp functional
        tfFile = getBestTransformForUnderlay(fullf);
        if isempty(tfFile) || exist(tfFile,'file') ~= 2
            [ft,pt] = uigetfile({'*.mat','Transform files (*.mat)'}, ...
                'Selected underlay looks atlas-sized. Select transform file', getUnderlayStartPath());
            if isequal(ft,0)
                return;
            end
            tfFile = fullfile(pt,ft);
        end

        S = load(tfFile);
        T = extractAtlasWarpStruct(S);

        if ~doesUnderlayMatchTransformOutput(Uraw, T)
            error('Selected underlay does not match native display and also does not match transform output size.');
        end

       Inew        = warpDataSeriesToAtlas(origI,        T, sliceIdx);
IinterpNew  = warpDataSeriesToAtlas(origI_interp, T, sliceIdx);
PSCnew      = warpDataSeriesToAtlas(origPSC,      T, sliceIdx);

ndNew = ndims(PSCnew);
switch ndNew
    case 4
        [nyNew, nxNew, nZNew, ~] = size(PSCnew);
    case 3
        [nyNew, nxNew, ~] = size(PSCnew);
        nZNew = 1;
    case 2
        [nyNew, nxNew] = size(PSCnew);
        nZNew = 1;
    otherwise
        error('Warped PSC has unsupported dimensionality.');
end

bgAtlas = validateAndPrepareUnderlay(Uraw, fullf, nyNew, nxNew, nZNew);

I        = Inew;
I_interp = IinterpNew;
PSC      = PSCnew;

state.isAtlasWarped = true;
state.atlasTransformFile = tfFile;
state.lastAtlasTransformFile = tfFile;

bgDefaultFull = bgAtlas;
applyUnderlayMeta(meta, bgDefaultFull);

        underSrc = 1;
        underSrcLabel = 'Default(bg)';
        set(popUSrc,'Value',1);

        mask = [];
        maskIsInclude = true;

        resetAfterDataSpaceChange(true);

        try
            if isfield(T,'type') && strcmpi(char(T.type),'simple_coronal_2d') ...
                    && isfield(T,'atlasSliceIndex') && isfinite(T.atlasSliceIndex)
                set(txtTitle,'String',sprintf('%s | warped to atlas coronal slice %d', ...
                    safeStr(fileLabel), round(T.atlasSliceIndex)));
            else
                set(txtTitle,'String',sprintf('%s | warped to atlas', safeStr(fileLabel)));
            end
        catch
            set(txtTitle,'String',sprintf('%s | warped to atlas', safeStr(fileLabel)));
        end

        statusLine = ['Loaded atlas underlay and warped functional: ' fullf];
        render();

    catch ME
        if nargin>=3,rethrow(ME);end
        errordlg(ME.message,'Load underlay failed');
    end
end

    function U = validateAndPrepareUnderlay(U, fullf, nyTarget, nxTarget, nZTarget)
    U = squeeze(U);

    if isempty(U) || ~(isnumeric(U) || islogical(U))
        error('Loaded underlay is not numeric: %s', fullf);
    end

    if nargin < 3 || isempty(nyTarget), nyTarget = ny; end
    if nargin < 4 || isempty(nxTarget), nxTarget = nx; end
    if nargin < 5 || isempty(nZTarget), nZTarget = nZ; end

    U = double(U);
    U = fitUnderlayToCurrentDisplay(U, nyTarget, nxTarget, nZTarget);
end
    function Uout = fitUnderlayToCurrentDisplay(Uin, ny0, nx0, nZ0)
    U = squeeze(double(Uin));

    % Native RGB region stacks use [Y X color Z], as the renderer does.
    % Preserve their physical grid instead of treating a color channel as Z.
    if ndims(U)==4 && size(U,3)==3
        assert(isequal(size(U,[1 2 4]),[ny0 nx0 nZ0]), ...
            'deConfUSIon:RGBUnderlayGrid','RGB underlay stack must match the current recording grid.');
        Uout=U;
        return;
    end

    % ---------------- RGB 2D ----------------
    if ndims(U) == 3 && size(U,3) == 3
        if size(U,1) == ny0 && size(U,2) == nx0
            Uout = U;
            return;
        end

        if size(U,1) == nx0 && size(U,2) == ny0
            Uout = permute(U, [2 1 3]);
            return;
        end

        Uout = zeros(ny0, nx0, 3, 'double');
        for cc = 1:3
            Uout(:,:,cc) = centerCropPad2D(U(:,:,cc), ny0, nx0);
        end
        return;
    end

    % ---------------- 2D grayscale / labels ----------------
    if ndims(U) == 2
        if size(U,1) == ny0 && size(U,2) == nx0
            Uout = U;
            return;
        end

        if size(U,1) == nx0 && size(U,2) == ny0
            Uout = U.';
            return;
        end

        Uout = centerCropPad2D(U, ny0, nx0);
        return;
    end

    % ---------------- 3D grayscale stack ----------------
    if ndims(U) == 3
        if size(U,1) == nx0 && size(U,2) == ny0
            U = permute(U, [2 1 3]);
        end

        n3 = size(U,3);

        tmp = zeros(ny0, nx0, n3, 'double');
        for kk = 1:n3
            tmp(:,:,kk) = centerCropPad2D(U(:,:,kk), ny0, nx0);
        end

        if n3 == nZ0
            Uout = tmp;
        elseif nZ0 == 1
            Uout = tmp(:,:,max(1, min(n3, 1)));
        else
            idx = round(linspace(1, n3, nZ0));
            idx = max(1, min(n3, idx));
            Uout = tmp(:,:,idx);
        end
        return;
    end

    error('Unsupported underlay dimensionality after squeeze.');
end

function Aout = centerCropPad2D(Ain, nyT, nxT)
    Ain = double(Ain);
    [nyA, nxA] = size(Ain);

    Aout = zeros(nyT, nxT, 'double');

    yCopy = min(nyA, nyT);
    xCopy = min(nxA, nxT);

    yA1 = floor((nyA - yCopy)/2) + 1;
    xA1 = floor((nxA - xCopy)/2) + 1;

    yT1 = floor((nyT - yCopy)/2) + 1;
    xT1 = floor((nxT - xCopy)/2) + 1;

    Aout(yT1:yT1+yCopy-1, xT1:xT1+xCopy-1) = ...
        Ain(yA1:yA1+yCopy-1, xA1:xA1+xCopy-1);
end

function Lout = fitRegionLabelsToCurrentDisplay(Lin, ny0, nx0)
    L = squeeze(double(Lin));

    if isempty(L)
        Lout = [];
        return;
    end

    if ndims(L) ~= 2
        while ndims(L) > 2
            L = L(:,:,1);
        end
    end

    if size(L,1) == ny0 && size(L,2) == nx0
        Lout = L;
        return;
    end

    if size(L,1) == nx0 && size(L,2) == ny0
        Lout = L.';
        return;
    end

    Lout = imresize(L, [ny0 nx0], 'nearest');
end

    function rgb = forceRgbToSize(rgbIn, ny0, nx0)
    rgb = double(rgbIn);

    if ndims(rgb) == 3 && size(rgb,3) == 3
        if size(rgb,1) == ny0 && size(rgb,2) == nx0
            return;
        end

        if size(rgb,1) == nx0 && size(rgb,2) == ny0
            rgb = permute(rgb, [2 1 3]);
            return;
        end

        tmp = zeros(ny0, nx0, 3, 'double');
        for cc = 1:3
            tmp(:,:,cc) = centerCropPad2D(rgb(:,:,cc), ny0, nx0);
        end
        rgb = tmp;
        return;
    end

    error('forceRgbToSize expected RGB image.');
end

function applyUnderlayMeta(meta, U, processed)
    if isfield(state,'underlayRevision'),state.underlayRevision=state.underlayRevision+1;end
    state.renderedAtlasCache={};
    ensureUnderlayStateFields();
    if nargin<3,processed=false;end
    state.defaultUnderlayProcessed=logical(processed);
    state.atlasDisplay3D=[];
    if isstruct(meta) && isfield(meta,'displayProvider'),state.atlasDisplay3D=meta.displayProvider;end
    if ~(isstruct(meta)&&isfield(meta,'registrationBundle3D')&&meta.registrationBundle3D)
        state.regionContext3D=[];
        setappdata(popAtlasChoice,'AtlasUnderlayEntries2D',{});
        if exist('popAtlasChoice','var')&&isgraphics(popAtlasChoice),set(popAtlasChoice,'Enable','off');end
    end

    state.isColorUnderlay     = false;
    state.regionLabelUnderlay = [];
    state.regionColorLUT      = [];
    state.regionInfo          = struct();

    if nargin >= 1 && isstruct(meta)
        if isfield(meta,'isColor') && ~isempty(meta.isColor)
            state.isColorUnderlay = logical(meta.isColor);
        end
        if isfield(meta,'regionLabels') && ~isempty(meta.regionLabels)
    if (isfield(meta,'registrationBundle3D') && meta.registrationBundle3D)||isequal(size(meta.regionLabels,[1 2 3]),[ny nx nZ])
        state.regionLabelUnderlay=meta.regionLabels;
    else,state.regionLabelUnderlay = fitRegionLabelsToCurrentDisplay(meta.regionLabels, ny, nx);end
    state.isColorUnderlay = true;
end
        if isfield(meta,'regionInfo') && ~isempty(meta.regionInfo)
            state.regionInfo = meta.regionInfo;
        end
    end

if nargin >= 2 && ~state.isColorUnderlay
    if (nZ == 1) && ndims(U) == 3 && size(U,3) == 3
        state.isColorUnderlay = true;   % single-slice RGB
    elseif ndims(U) == 4 && size(U,3) == 3
        state.isColorUnderlay = true;   % RGB stack [Y X 3 Z]
    end
end
end

function tf = doesUnderlayMatchTransformOutput(U, T)
    tf = false;
    try
        U = squeeze(U);
        if isempty(T) || ~isfield(T,'outSize') || isempty(T.outSize)
            return;
        end
        outSize = round(double(T.outSize));
        if numel(outSize) < 2
            return;
        end
        tf = (size(U,1) == outSize(1) && size(U,2) == outSize(2));
    catch
        tf = false;
    end
end

    function tfFile = getBestTransformForUnderlay(underlayFile)

    tfFile = '';
    candFiles = {};
    candScore = [];
    candDirs = {};

    try
        if ~isempty(state.atlasTransformFile) && exist(state.atlasTransformFile,'file') == 2
            addFileCandidate(char(state.atlasTransformFile),300);
        end
    catch
    end

    try
        if ~isempty(state.lastAtlasTransformFile) && exist(state.lastAtlasTransformFile,'file') == 2
            addFileCandidate(char(state.lastAtlasTransformFile),250);
        end
    catch
    end

    try
        if nargin >= 1 && ~isempty(underlayFile)
            udir = fileparts(char(underlayFile));
            p1 = fileparts(udir);
            p2 = fileparts(p1);

            addDirCandidate(udir);
            addDirCandidate(fullfile(udir,'Registration2D'));
            addDirCandidate(fullfile(udir,'Registration'));

            addDirCandidate(fullfile(p1,'Registration2D'));
            addDirCandidate(fullfile(p1,'Registration'));
            addDirCandidate(p1);

            addDirCandidate(fullfile(p2,'Registration2D'));
            addDirCandidate(fullfile(p2,'Registration'));
            addDirCandidate(p2);
        end
    catch
    end

    try
        root = getDatasetRootForVideoSelectors();
        addDirCandidate(fullfile(root,'Registration2D'));
        addDirCandidate(fullfile(root,'Registration'));
        addDirCandidate(root);
    catch
    end

    exactNames = {'CoronalRegistration2D.mat','Transformation.mat'};
    wildNames = { ...
        'CoronalRegistration2D*.mat', ...
        '*CoronalRegistration2D*.mat', ...
        '*Registration2D*.mat', ...
        'Transformation*.mat', ...
        '*Transformation*.mat', ...
        '*source*_atlas*.mat', ...
        '*histology*.mat', ...
        '*atlas*.mat'};

    for ii = 1:numel(candDirs)
        d0 = candDirs{ii};

        if isempty(d0) || exist(d0,'dir') ~= 7
            continue;
        end

        for kk = 1:numel(exactNames)
            addFileCandidate(fullfile(d0, exactNames{kk}),120);
        end

        for kk = 1:numel(wildNames)
            dd = dir(fullfile(d0, wildNames{kk}));

            for jj = 1:numel(dd)
                if ~dd(jj).isdir
                    addFileCandidate(fullfile(dd(jj).folder,dd(jj).name),60);
                end
            end
        end
    end

    if isempty(candFiles)
        return;
    end

    [candFiles, ia] = uniquePathListVideo(candFiles);
    candScore = candScore(ia);

    bestScore = -Inf;
    bestFile = '';

    for ii = 1:numel(candFiles)
        [ok, extraScore] = scoreTransformCandidateVideo(candFiles{ii});

        if ~ok
            continue;
        end

        totalScore = candScore(ii) + extraScore;

        if totalScore > bestScore
            bestScore = totalScore;
            bestFile = candFiles{ii};
        end
    end

    tfFile = bestFile;

    function addDirCandidate(d)
        try
            if ~isempty(d) && exist(char(d),'dir') == 7
                candDirs{end+1} = char(d); %#ok<AGROW>
            end
        catch
        end
    end

    function addFileCandidate(f, baseScore)
        try
            if ~isempty(f) && exist(char(f),'file') == 2
                [~,nm,~] = fileparts(char(f));
                if ~isempty(strfind(lower(nm),'stepmotor_reg2d_session'))
                    return;
                end
                candFiles{end+1} = char(f); %#ok<AGROW>
                candScore(end+1) = baseScore; %#ok<AGROW>
            end
        catch
        end
    end
end


function [ok, score] = scoreTransformCandidateVideo(f)

    ok = false;
    score = -Inf;

    try
        S = load(f);
        T = extractAtlasWarpStruct(S);
    catch
        return;
    end

    if ~isfield(T,'warpA') || isempty(T.warpA)
        return;
    end

    A = double(T.warpA);

    if ~(isequal(size(A),[3 3]) || isequal(size(A),[4 4]))
        return;
    end

    ok = true;
    score = 0;

    [folder0,name0,~] = fileparts(f);
    nameL = lower(name0);
    folderL = lower(folder0);

    if ~isempty(strfind(nameL,'coronalregistration2d')), score = score + 100; end
    if ~isempty(strfind(nameL,'registration2d')),        score = score + 80;  end
    if ~isempty(strfind(nameL,'transformation')),         score = score + 60;  end
    if ~isempty(strfind(nameL,'source')),                 score = score + 20;  end
    if ~isempty(strfind(nameL,'atlas')),                  score = score + 20;  end
    if ~isempty(strfind(nameL,'histology')),              score = score + 25;  end
    if ~isempty(strfind(folderL,'registration2d')) && isequal(size(A),[3 3])
        score = score + 80;
    end
end


function [u, ia] = uniquePathListVideo(c)

    keys = cell(size(c));

    for qq = 1:numel(c)
        keys{qq} = char(c{qq});
        keys{qq} = strrep(keys{qq}, '/', filesep);
        keys{qq} = strrep(keys{qq}, '\', filesep);

        if ispc
            keys{qq} = lower(keys{qq});
        end
    end

    [~,ia] = unique(keys,'stable');
    u = c(ia);
end

    function startPath = getUnderlayStartPath()
    lastFile='';if isfield(state,'lastUnderlayFile'),lastFile=state.lastUnderlayFile;end
    options=fusiUnderlayPickerOptions(par,getDatasetRootForVideoSelectors(),state.atlasTransformFile,lastFile);
    startPath=options.startPath;
end

function [U, meta] = readUnderlayFile(f)
    if ~exist(f,'file')
        error('Underlay file not found: %s', f);
    end

    meta = defaultUnderlayMeta();

    isNiiGz = (numel(f) >= 7 && strcmpi(f(end-6:end), '.nii.gz'));
    if isNiiGz
        tmpDir = tempname;
        mkdir(tmpDir);
        gunzip(f, tmpDir);
        ddd = dir(fullfile(tmpDir, '*.nii'));
        if isempty(ddd)
            error('Failed to gunzip .nii.gz underlay.');
        end
        niiFile = fullfile(tmpDir, ddd(1).name);
        U = double(niftiread(niiFile));
        try, rmdir(tmpDir,'s'); catch, end
        return;
    end

    [~,~,e] = fileparts(f);
    e = lower(e);

    switch e
        case '.mat'
            [matched,U,meta]=fusiCachedAtlasUnderlay3D(f);if matched,return;end
            S = load(f);
            if isfield(S,'lightSuiteNativeMeta')
                assert(~state.isAtlasWarped && ~state.isStepMotorAtlasWarped, ...
                    'deConfUSIon:LightSuiteNativeGrid','Open the native recording view before loading LightSuite backgrounds.');
                [U,meta]=fusiLightSuiteUnderlayLibrary(S,f,[ny nx nZ]);return;
            end
            [U, meta] = extractUnderlayFromMatStruct(S);

        case '.nii'
            U = double(niftiread(f));

        case {'.png','.jpg','.jpeg','.tif','.tiff','.bmp'}
            U = imread(f);
            if ndims(U) == 3 && size(U,3) == 3
                meta.isColor = true;
            end
            U = double(U);

        otherwise
            error('Unsupported underlay file type: %s', e);
    end
end

function meta = defaultUnderlayMeta()
    meta = struct();
    meta.isColor = false;
    meta.regionLabels = [];
    meta.regionInfo = struct();
    meta.atlasMode = '';
end

    function [U, meta] = extractUnderlayFromMatStruct(S)
    if isfield(S,'lightSuiteNativeMeta')
        assert(~state.isAtlasWarped && ~state.isStepMotorAtlasWarped, ...
            'deConfUSIon:LightSuiteNativeGrid','Open the native recording view before loading LightSuite native region labels.');
        [matched,L,meta]=fusiLightSuiteRegionInput(S,[ny nx nZ]);
        if matched,U=fusiRegionLabelRGB(L,meta.regionInfo);return;end
    end
    [matched,U,meta]=fusiReadAtlasUnderlay3D(S);if matched,return;end
    meta = defaultUnderlayMeta();

    % =====================================================
    % 1) DIRECT support for Group Analysis video export MAT
    %    saved as: save(...,'E','-v7.3')
    % =====================================================
    if isfield(S,'E') && isstruct(S.E)
        [ok,U,meta] = tryExtractSpecialUnderlayStruct(S.E, meta);
        if ok
            return;
        end
    end

    % Also support files saved directly as struct fields (no E wrapper)
    [ok,U,meta] = tryExtractSpecialUnderlayStruct(S, meta);
    if ok
        return;
    end

    % =====================================================
    % 2) Existing atlas/regions logic
    % =====================================================
    if isfield(S,'atlasMode') && ~isempty(S.atlasMode)
        try
            meta.atlasMode = char(S.atlasMode);
        catch
            meta.atlasMode = '';
        end
    end

    if strcmpi(meta.atlasMode,'regions')
        if isfield(S,'atlasUnderlayRGB') && ~isempty(S.atlasUnderlayRGB)
            U = double(S.atlasUnderlayRGB);
            meta.isColor = true;
        elseif isfield(S,'brainImage') && ~isempty(S.brainImage)
            U = double(S.brainImage);
            if ndims(U) == 3 && size(U,3) == 3
                meta.isColor = true;
            end
        else
            error('Regions MAT file has no atlasUnderlayRGB / brainImage.');
        end

        if isfield(S,'atlasRegionLabels2D') && ~isempty(S.atlasRegionLabels2D)
            meta.regionLabels = double(S.atlasRegionLabels2D);
        elseif isfield(S,'atlasUnderlay') && ~isempty(S.atlasUnderlay)
            meta.regionLabels = double(S.atlasUnderlay);
        end

        if isfield(S,'atlasInfoRegions') && ~isempty(S.atlasInfoRegions)
            meta.regionInfo = S.atlasInfoRegions;
        elseif isfield(S,'infoRegions') && ~isempty(S.infoRegions)
            meta.regionInfo = S.infoRegions;
        end
        if ~isempty(meta.regionLabels),U=fusiRegionLabelRGB(meta.regionLabels,meta.regionInfo);end
        return;
    end

    % =====================================================
    % 3) Generic preferred fields
    % =====================================================
    pref = { ...
        'underlay2D', ...
        'brainImage', ...
        'atlasUnderlayRGB', ...
        'underlay', ...
        'bg', ...
        'img', ...
        'I', ...
        'atlasUnderlay', ...
        'vascular', ...
        'histology', ...
        'regions', ...
        'Data'};

    for ii = 1:numel(pref)
        fn = pref{ii};
        if isfield(S,fn)
            v = S.(fn);

            if isstruct(v) && isfield(v,'Data') && isnumeric(v.Data) && ~isempty(v.Data)
                U = double(v.Data);
                if ndims(U) == 3 && size(U,3) == 3
                    meta.isColor = true;
                end
                return;
            elseif (isnumeric(v) || islogical(v)) && ~isempty(v)
                U = double(v);
                if ndims(U) == 3 && size(U,3) == 3
                    meta.isColor = true;
                end
                return;
            end
        end
    end

    % =====================================================
    % 4) Last fallback: first usable numeric field
    % =====================================================
    fn = fieldnames(S);
    for ii = 1:numel(fn)
        v = S.(fn{ii});

        if isstruct(v)
            if isfield(v,'Data') && isnumeric(v.Data) && ~isempty(v.Data)
                U = double(v.Data);
                if ndims(U) == 3 && size(U,3) == 3
                    meta.isColor = true;
                end
                return;
            end
        elseif (isnumeric(v) || islogical(v)) && ~isempty(v)
            U = double(v);
            if ndims(U) == 3 && size(U,3) == 3
                meta.isColor = true;
            end
            return;
        end
    end

    error('MAT underlay file has no usable numeric variable.');
    end

function [ok, U, meta] = tryExtractSpecialUnderlayStruct(X, meta)
    ok = false;
    U = [];

    if ~isstruct(X)
        return;
    end

    % -----------------------------------------------
    % Group Analysis video export bundle
    % -----------------------------------------------
   if isfield(X,'kind') && strcmpi(strtrim(safeStr(X.kind)),'GA_GROUP_VIDEO_EXPORT')
        % Preferred underlay
        if isfield(X,'underlay2D') && ~isempty(X.underlay2D) && ...
                (isnumeric(X.underlay2D) || islogical(X.underlay2D))
            U = double(X.underlay2D);
            if ndims(U) == 3 && size(U,3) == 3
                meta.isColor = true;
            end
            meta.atlasMode = 'ga_group_video_export';
            ok = true;
            return;
        end

        % Fallbacks just in case
        if isfield(X,'brainImage') && ~isempty(X.brainImage) && ...
                (isnumeric(X.brainImage) || islogical(X.brainImage))
            U = double(X.brainImage);
            if ndims(U) == 3 && size(U,3) == 3
                meta.isColor = true;
            end
            meta.atlasMode = 'ga_group_video_export';
            ok = true;
            return;
        end

        if isfield(X,'groupMap2D') && ~isempty(X.groupMap2D) && ...
                (isnumeric(X.groupMap2D) || islogical(X.groupMap2D))
            U = double(X.groupMap2D);
            meta.atlasMode = 'ga_group_video_export';
            ok = true;
            return;
        end
    end

    % -----------------------------------------------
    % Generic nested struct with useful underlay names
    % -----------------------------------------------
    cand = {'underlay2D','brainImage','atlasUnderlayRGB','underlay','bg','img','I','Data'};
    for k = 1:numel(cand)
        fn = cand{k};
        if isfield(X,fn)
            v = X.(fn);
            if isstruct(v) && isfield(v,'Data') && isnumeric(v.Data) && ~isempty(v.Data)
                U = double(v.Data);
                if ndims(U) == 3 && size(U,3) == 3
                    meta.isColor = true;
                end
                ok = true;
                return;
            elseif (isnumeric(v) || islogical(v)) && ~isempty(v)
                U = double(v);
                if ndims(U) == 3 && size(U,3) == 3
                    meta.isColor = true;
                end
                ok = true;
                return;
            end
        end
    end
end


function Uout = warpUnderlayForCurrentDisplay(Uin, T, zSel)
    A = double(T.warpA);

    if isequal(size(A), [3 3])
        if isempty(T.outSize) || numel(T.outSize) < 2
            error('2D underlay warp requires output size.');
        end

        outSize2 = round(T.outSize(1:2));
        Ause = apply2DWarpDirectionToMatrixVideo(A, T);
tform2 = affine2d(Ause);
        Rout2  = imref2d(outSize2);

        if ndims(Uin) == 2
            Uout = imwarp(single(Uin), tform2, 'linear', 'OutputView', Rout2);
            return;
        end

        if ndims(Uin) == 3
            if size(Uin,3) == 3
                Uout = zeros([outSize2 3], 'single');
                for cc = 1:3
                    Uout(:,:,cc) = imwarp(single(Uin(:,:,cc)), tform2, 'linear', 'OutputView', Rout2);
                end
                return;
            else
                zSel = max(1, min(size(Uin,3), zSel));
                Uout = imwarp(single(Uin(:,:,zSel)), tform2, 'linear', 'OutputView', Rout2);
                return;
            end
        end
    end

    if isequal(size(A), [4 4])
        if isempty(T.outSize) || numel(T.outSize) < 3
            error('3D underlay warp requires output size.');
        end

        outSize3 = round(T.outSize(1:3));
        tform3 = affine3d(A);
        Rout3  = imref3d(outSize3);

        if ndims(Uin) == 3
            Uout = imwarp(single(Uin), tform3, 'linear', 'OutputView', Rout3);
            return;
        end
    end

    error('Unsupported transform matrix size for underlay warp.');
end

function tf = doesUnderlayMatchCurrentDisplay(U)
    tf = false;
    try
        U = squeeze(U);
        tf = (size(U,1) == ny && size(U,2) == nx);
    catch
        tf = false;
    end
end

function tf = doesUnderlayMatchOriginalDisplay(U)
    tf = false;
    try
        U = squeeze(U);
        tf = (size(U,1) == size(origPSC,1) && size(U,2) == size(origPSC,2));
    catch
        tf = false;
    end
end

function yes=hasAtlasDisplay()
    yes=underSrc==1 && ~isempty(state.atlasDisplay3D);
end

function resized=resizeVideoDisplayLayer(layer,shape,method)
    if nargin<3,method='linear';end
    bounds=[];if hasAtlasDisplay(),bounds=state.atlasDisplay3D;end
    resized=fusiResizeDisplayLayer(layer,shape,method,bounds);
end

function U=regionColorForDisplay(U,z,atlasHighQuality)
    if underSrc==1&&state.isColorUnderlay&&~isempty(state.regionLabelUnderlay)&&~strcmp(state.regionScheme,'Atlas')
        labelsForColor=state.regionLabelUnderlay(:,:,min(z,size(state.regionLabelUnderlay,3)));
        if atlasHighQuality,labelsForColor=state.atlasDisplay3D.getLabels(z);end
        U=fusiRegionLabelRGB(labelsForColor,state.regionInfo,state.regionScheme);
    end
end

    function restoreAtlasDisplayContext()
        if ~isfield(par,'fusiAtlasDisplayContext'),return;end
        ctx=par.fusiAtlasDisplayContext;bundle=ctx.bundle;
        [bgDefaultFull,meta,Tgrid,grid]=fusiCachedAtlasUnderlayView3D(bundle.underlay,bundle.meta,'atlas');
        assert(isequal(size(PSC,[1 2 3]),grid.outputSizeYXZ),'deConfUSIon:AtlasGeometryMismatch','Transferred atlas display and PSC grids differ.');
        origPSC=ctx.nativePSC;origI=ctx.nativePSC;origI_interp=ctx.nativePSC;origBgDefaultFull=ctx.nativeBG;
        state.currentROIMapping=struct('kind','3D','transform',Tgrid);
        if isfield(ctx,'mapping')&&~isempty(ctx.mapping),state.currentROIMapping=ctx.mapping;end
        if isfield(ctx,'nativePower')&&~isempty(ctx.nativePower)
            progress=fusiBaselineProgress('open','Preparing the shared atlas in Video');
            progressGuard=onCleanup(@()fusiBaselineProgress('close',progress)); %#ok<NASGU>
            fusiBaselineProgress('update',progress,0,'Placing absolute power on the same atlas grid...');
            origI=ctx.nativePower;origI_interp=ctx.nativePower;par.videoInputIsPSC=false;
            I=scmWarpMappedSeries(origI,state.currentROIMapping,[ny nx nZ]);I_interp=I;
            fusiBaselineProgress('update',progress,1,'Shared atlas and scan controls ready.');clear progressGuard;
        end
        shape=size(origPSC,[1 2 3]);
        [origMask,origMaskIsInclude]=normalizeMaskInputForVideo(ctx.nativeMask,ctx.nativeMaskIsInclude,ctx.nativeBG,shape(1),shape(2),shape(3),size(origPSC,4),ctx.slice);
        state.isAtlasWarped=true;state.atlasUnderlayKey=bundle.meta.registrationKey;
        state.pendingAtlasUnderlay3D=bundle;state.atlasSliceSampling=grid;
        transformFile=fusiAtlasPairedTransformFile(meta,bundle.file);
        state.atlasTransformFile=transformFile;state.lastAtlasTransformFile=transformFile;
        set(btnWarpAtlas,'String','WARP TO ATLAS: CHOOSE TRANSFORM','TooltipString',transformFile);
        setappdata(fig,'FUSIAtlasAppliedTransformFile',transformFile);
        sliceIdx=max(1,min(nZ,ctx.slice));par.atlasVoxelSizeYXZUm=meta.voxelSizeUm;
        applyUnderlayMeta(meta,bgDefaultFull);refreshAtlasUnderlayChoices();
        state.regionScheme=ctx.regionScheme;uState=ctx.appearance;
        options=get(popRegionScheme,'String');set(popRegionScheme,'Value',find(strcmp(options,state.regionScheme),1));
        set(slBri,'Value',uState.brightness);set(slCon,'Value',uState.contrast);set(slGam,'Value',uState.gamma);
        set(txtBri,'String',sprintf('%.2f',uState.brightness));set(txtCon,'String',sprintf('%.2f',uState.contrast));set(txtGam,'String',sprintf('%.2f',uState.gamma));
    end
 function rgb = renderUnderlayRGB(Uin)
    ensureUnderlayStateFields();

    isRgbImage = (ndims(Uin) == 3 && size(Uin,3) == 3);
    isRegionLabel = ~isempty(state.regionLabelUnderlay) && ismatrix(Uin);

    if isRgbImage || isRegionLabel
        rgb = convertUnderlayToColorRGB(Uin);
    else
        if state.defaultUnderlayProcessed && underSrc==1
            rgb=toRGB(Uin);
        else
            rgb = toRGB(processUnderlay(Uin));
        end
    end
end

function rgb = convertUnderlayToColorRGB(U)
    U = squeeze(U);

    if ndims(U) == 3 && size(U,3) == 3
        rgb = double(U);
        if max(rgb(:)) > 1
            rgb = rgb / 255;
        end
        rgb = min(max(rgb,0),1);
        return;
    end

    if isnumeric(U) || islogical(U)
        L = double(U);
        L(~isfinite(L)) = 0;

        maxLab = max(L(:));
        if isempty(state.regionColorLUT) || size(state.regionColorLUT,1) < max(1,maxLab)
            state.regionColorLUT = fusiRegionColorLUT(state.regionInfo,max(1,maxLab));
        end

        rgb = zeros([size(L,1) size(L,2) 3], 'double');

        zmask = (L == 0);
        % Region 0 is always black.

        pos = find(L > 0);
        if ~isempty(pos)
            labs = round(L(pos));
            labs(labs < 1) = 1;
            labs(labs > size(state.regionColorLUT,1)) = size(state.regionColorLUT,1);

            c = state.regionColorLUT(labs, :);
            tmp = reshape(rgb, [], 3);
            tmp(pos, :) = c;
            rgb = reshape(tmp, size(rgb));
        end

        rgb = min(max(rgb,0),1);
        return;
    end

    rgb = toRGB(processUnderlay(U));
end

function lut = makeRegionColorLUT(n)
    if n <= 0
        lut = zeros(1,3);
        return;
    end

    base = lines(max(n,12));
    lut = base(1:n,:);

    if n > size(base,1)
        x  = linspace(0,1,size(base,1));
        xi = linspace(0,1,n);
        tmp = zeros(n,3);
        for k = 1:3
            tmp(:,k) = interp1(x, base(:,k), xi, 'linear');
        end
        lut = min(max(tmp,0),1);
    end
end

function ensureUnderlayStateFields()
    if ~isfield(state,'isColorUnderlay') || isempty(state.isColorUnderlay)
        state.isColorUnderlay = false;
    end
    if ~isfield(state,'regionLabelUnderlay') || isempty(state.regionLabelUnderlay)
        state.regionLabelUnderlay = [];
    end
    if ~isfield(state,'regionColorLUT') || isempty(state.regionColorLUT)
        state.regionColorLUT = [];
    end
    if ~isfield(state,'regionInfo') || isempty(state.regionInfo)
        state.regionInfo = struct();
    end
end

function setPopupByName(hPop, targetName)
    try
        items = get(hPop,'String');
        if ischar(items)
            items = cellstr(items);
        end
        for ii = 1:numel(items)
            if strcmpi(strtrim(items{ii}), strtrim(targetName))
                set(hPop,'Value',ii);
                return;
            end
        end
    catch
    end
end
function T = askAndApply2DWarpDirection(T, dlgTitle)
    % Ask once whether to use saved affine matrix or its inverse.
    % For your current symptom, inverse is the first thing to test.

    try
                % Simple coronal 2D Reg2D files from registration_coronal_2d.m
        % are already saved as MATLAB affine2d source -> atlas matrices.
        % Do not ask saved/inverse and do not invert.
        if isfield(T,'type') && strcmpi(char(T.type), 'simple_coronal_2d')
            T.scmWarpDirection = 'as_saved';
            T.scmAffineChoice = 'row_saved';
            state.atlas2DWarpDirection = 'as_saved';
            return;
        end
        if isempty(T) || ~isfield(T,'warpA') || isempty(T.warpA)
            return;
        end

        A = double(T.warpA);

        if ~isequal(size(A), [3 3])
            return;
        end

        if nargin < 2 || isempty(dlgTitle)
            dlgTitle = '2D atlas transform direction';
        end

        if isfield(state,'atlas2DWarpDirection') && ...
                ~isempty(state.atlas2DWarpDirection) && ...
                ~strcmpi(state.atlas2DWarpDirection,'ask')

            T.scmWarpDirection = state.atlas2DWarpDirection;
            return;
        end

        msg = [ ...
            'Choose how Video GUI should apply the 2D affine transform.' newline newline ...
            'Use saved matrix:' newline ...
            '  Functional image is warped using T directly.' newline newline ...
            'Use inverse matrix:' newline ...
            '  Functional image is warped using inv(T).' newline ...
            '  Try this if histology appears in the right place but functional data does not align.' newline newline ...
            'Recommendation for your current problem: Use inverse matrix first.'];

        ch = questdlg(msg, dlgTitle, ...
            'Use saved matrix', 'Use inverse matrix', 'Cancel', ...
            'Use inverse matrix');

        if isempty(ch) || strcmpi(ch,'Cancel')
            error('Atlas warp cancelled.');
        end

        if strcmpi(ch,'Use inverse matrix')
            state.atlas2DWarpDirection = 'inverse';
        else
            state.atlas2DWarpDirection = 'as_saved';
        end

        T.scmWarpDirection = state.atlas2DWarpDirection;

    catch ME
        if strcmpi(ME.message,'Atlas warp cancelled.')
            rethrow(ME);
        end
        T.scmWarpDirection = 'as_saved';
    end
end




function regList = askAndApply2DWarpDirectionToRegListVideo(regList, dlgTitle)

    if isempty(regList)
        return;
    end

    T0 = regList(1).T;
    T0 = askAndApply2DWarpDirection(T0, dlgTitle);
    dirUse = T0.scmWarpDirection;

    for rr = 1:numel(regList)
        regList(rr).T.scmWarpDirection = dirUse;

        if isfield(T0,'scmAffineChoice')
            regList(rr).T.scmAffineChoice = T0.scmAffineChoice;
        end
    end
end


function Ause = apply2DWarpDirectionToMatrixVideo(Araw, T)
    % Convert saved 2D transform to a MATLAB affine2d-compatible matrix.
    %
    % MATLAB affine2d requires translation in the LAST ROW:
    %   [a b 0
    %    c d 0
    %    tx ty 1]
    %
    % Many manual registration tools save column-vector matrices:
    %   [a b tx
    %    c d ty
    %    0 0 1]
    %
    % For those, MATLAB needs Araw'.

    Araw = double(Araw);
        % New Reg2D files save A directly in MATLAB affine2d row-vector format.
    % Use it directly.
    try
        if isfield(T,'scmAffineChoice') && strcmpi(char(T.scmAffineChoice), 'row_saved')
            if ~isValidMatlabAffine2DVideo(Araw)
                error('Saved Reg2D.A is not a valid MATLAB affine2d row-vector matrix.');
            end
            Ause = Araw;
            return;
        end
    catch ME
        error(ME.message);
    end

    if ~isequal(size(Araw), [3 3])
        error('2D affine matrix must be 3x3.');
    end

    if any(~isfinite(Araw(:)))
        error('2D affine matrix contains NaN/Inf.');
    end

    cand = {};
    label = {};
    key = {};

    % Candidate 1: raw already valid for MATLAB affine2d.
    if isValidMatlabAffine2DVideo(Araw)
        cand{end+1} = Araw; %#ok<AGROW>
        label{end+1} = 'saved matrix, MATLAB row-vector format'; %#ok<AGROW>
        key{end+1} = 'row_saved'; %#ok<AGROW>

        if abs(det(Araw(1:2,1:2))) > eps
            Ai = inv(Araw);
            if isValidMatlabAffine2DVideo(Ai)
                cand{end+1} = Ai; %#ok<AGROW>
                label{end+1} = 'inverse saved matrix, MATLAB row-vector format'; %#ok<AGROW>
                key{end+1} = 'row_inverse'; %#ok<AGROW>
            end
        end
    end

    % Candidate 2: raw is column-vector style, transpose for affine2d.
    At = Araw.';
    if isValidMatlabAffine2DVideo(At)
        cand{end+1} = At; %#ok<AGROW>
        label{end+1} = 'transpose saved matrix, column-vector source -> atlas'; %#ok<AGROW>
        key{end+1} = 'col_saved_transpose'; %#ok<AGROW>

        if abs(det(At(1:2,1:2))) > eps
            Ati = inv(At);
            if isValidMatlabAffine2DVideo(Ati)
                cand{end+1} = Ati; %#ok<AGROW>
                label{end+1} = 'inverse transpose, column-vector atlas -> source'; %#ok<AGROW>
                key{end+1} = 'col_inverse_transpose'; %#ok<AGROW>
            end
        end
    end

    if isempty(cand)
        error(['No valid affine2d matrix could be made from saved A.' newline ...
               'This means A is not in a valid 2D affine format.']);
    end

    % Strong default:
    % If raw is invalid but transpose is valid, use transpose.
    useIdx = 1;
    if ~isValidMatlabAffine2DVideo(Araw) && isValidMatlabAffine2DVideo(At)
        hit = find(strcmp(key, 'col_saved_transpose'), 1);
        if ~isempty(hit), useIdx = hit; end
    end

        % Video patch: honor the dialog choice using the same candidate set.
    % This fixes cases where saved/inverse/transpose were handled differently
    % from SCM and caused weird atlas proportions in Video GUI.
    try
        if isfield(T,'scmWarpDirection') && ~isempty(T.scmWarpDirection)
            dkey = char(T.scmWarpDirection);
            if strcmpi(dkey,'inverse')
                hit = find(strcmp(key,'row_inverse'),1);
                if isempty(hit), hit = find(strcmp(key,'col_inverse_transpose'),1); end
                if ~isempty(hit), useIdx = hit; end
            elseif strcmpi(dkey,'as_saved')
                hit = find(strcmp(key,'row_saved'),1);
                if isempty(hit), hit = find(strcmp(key,'col_saved_transpose'),1); end
                if ~isempty(hit), useIdx = hit; end
            end
        end
    catch
    end

% Optional override stored in T.
    try
        if isfield(T,'scmAffineChoice') && ~isempty(T.scmAffineChoice)
            hit = find(strcmp(key, char(T.scmAffineChoice)), 1);
            if ~isempty(hit), useIdx = hit; end
        end
    catch
    end

    Ause = cand{useIdx};

    try
        fprintf('\n[Video affine2d] Using %s\n', label{useIdx});
        fprintf('[Video affine2d] Raw saved A:\n');
        disp(Araw);
        fprintf('[Video affine2d] MATLAB affine2d Ause:\n');
        disp(Ause);
    catch
    end
end




function tf = isValidMatlabAffine2DVideo(A)
    tf = false;
    try
        A = double(A);
        if ~isequal(size(A), [3 3]), return; end
        if any(~isfinite(A(:))), return; end

        % affine2d requires third column [0;0;1]
        tf = norm(A(:,3) - [0;0;1]) < 1e-8;
    catch
        tf = false;
    end
end


function X2 = prepareFunctionalSliceForReg2DVideo(X2, T, zSrc)

    if ndims(X2) == 2
        X2 = reshape(X2, size(X2,1), size(X2,2), 1);
    end

    if ~isfield(T,'sourceSize') || isempty(T.sourceSize) || numel(T.sourceSize) < 2
        return;
    end

    srcSize = round(double(T.sourceSize(1:2)));
    thisSize = [size(X2,1) size(X2,2)];

    if isequal(thisSize, srcSize)
        return;
    end

    if isequal(thisSize, fliplr(srcSize))
        choice = questdlg(sprintf([ ...
            'Functional source slice %d has size [%d %d], but the transform was made for [%d %d].\n\n' ...
            'This usually means X/Y are transposed between PSC and the registration source image.\n\n' ...
            'Transpose functional frames before warping?'], ...
            zSrc, thisSize(1), thisSize(2), srcSize(1), srcSize(2)), ...
            'Video source-size mismatch', ...
            'Transpose frames', 'Cancel', 'Transpose frames');

        if isempty(choice) || strcmpi(choice,'Cancel')
            error('Atlas warp cancelled because PSC size does not match transform sourceSize.');
        end

        X2 = permute(X2, [2 1 3]);
        return;
    end

    error(['Functional source slice %d has size [%d %d], but transform sourceSize is [%d %d].' char(10) ...
           'Register the exact same native source dimensions, or fix the orientation before registration.'], ...
           zSrc, thisSize(1), thisSize(2), srcSize(1), srcSize(2));
end


function [Uatlas, msg] = buildSingleFixedAtlasUnderlayVideo(tfFile, T, PSCnew, currentUnderlay)
% HUMOR_VIDEO_UNDERLAY_BUILDERS_PATCH_20260518B
% Single-slice Reg2D atlas warp: use fixed target underlay from the Reg2D MAT.
    Uatlas = [];
    msg = 'none';
    if isempty(PSCnew), return; end
    outSize2 = [size(PSCnew,1) size(PSCnew,2)];
    yy = outSize2(1); xx = outSize2(2);
    try
        Uplane = extractFixedAtlasUnderlayFromReg2DFileVideo(tfFile, T, outSize2);
        if ~isempty(Uplane)
            Uplane = fitPlaneToSizeVideo(Uplane, yy, xx);
            Uplane(~isfinite(Uplane)) = 0;
            if hasUsableUnderlaySignalVideo(Uplane)
                Uatlas = double(Uplane);
                msg = 'fixed atlas/histology underlay from Reg2D file';
                return;
            end
        end
    catch
    end
    try
        U = squeeze(currentUnderlay);
        if ~isempty(U) && ndims(U) == 2 && size(U,1) == yy && size(U,2) == xx && hasUsableUnderlaySignalVideo(U)
            Uatlas = double(U);
            msg = 'kept existing atlas-sized underlay';
            return;
        end
    catch
    end
    try
        Uatlas = makeFunctionalContrastFallbackUnderlayVideo(PSCnew);
        msg = 'functional contrast fallback; no fixed atlas underlay found';
    catch
        Uatlas = [];
    end
end

function [Uatlas, msg] = buildStepMotorFixedAtlasUnderlayOnlyVideo(usedRegList, outSize2, currentUnderlay)
    Uatlas = [];
    msg = 'none';
    if isempty(usedRegList) || isempty(outSize2), return; end
    yy = round(outSize2(1));
    xx = round(outSize2(2));
    nUse = numel(usedRegList);

    % Important: first try the fixed atlas/histology underlay stored in each Reg2D file.
    % This avoids resizing/zooming a native underlay after functional data enter atlas space.
    Utmp = zeros(yy, xx, nUse, 'single');
    got = false(1, nUse);
    for rr = 1:nUse
        try
            T = usedRegList(rr).T;
            Uplane = extractFixedAtlasUnderlayFromReg2DFileVideo(usedRegList(rr).file, T, [yy xx]);
            if isempty(Uplane), continue; end
            Uplane = fitPlaneToSizeVideo(Uplane, yy, xx);
            Uplane(~isfinite(Uplane)) = 0;
            if hasUsableUnderlaySignalVideo(Uplane)
                Utmp(:,:,rr) = single(Uplane);
                got(rr) = true;
            end
        catch
        end
    end
    if all(got)
        Uatlas = double(Utmp);
        msg = 'used fixed atlas/histology underlays saved in Registration2D files';
        return;
    end

    % Only keep the current underlay if it is already exactly atlas-sized.
    try
        U = squeeze(currentUnderlay);
        if ~isempty(U)
            if ndims(U) == 2 && nUse == 1 && size(U,1) == yy && size(U,2) == xx
                Uatlas = double(U);
                msg = 'kept current fixed atlas underlay';
                return;
            end
            if ndims(U) == 3 && size(U,1) == yy && size(U,2) == xx
                if size(U,3) == nUse && ~state.isColorUnderlay
                    Uatlas = double(U);
                    msg = 'kept current fixed atlas underlay stack';
                    return;
                end
            end
        end
    catch
    end
end

function Uplane = extractFixedAtlasUnderlayFromReg2DFileVideo(matFile, T, outSize2)

    Uplane = [];

    if isempty(matFile) || exist(matFile,'file') ~= 2
        return;
    end

    try
        S = load(matFile);
    catch
        return;
    end

    pref = { ...
        'fixedImage', ...
        'fixedUnderlay', ...
        'targetImage', ...
        'targetUnderlay', ...
        'atlasFixedImage', ...
        'atlasImage', ...
        'atlasImage2D', ...
        'atlasSliceImage', ...
        'atlasUnderlay', ...
        'atlasUnderlay2D', ...
        'histologyFixed', ...
        'histologyImage', ...
        'histologyUnderlay', ...
        'vascularFixed', ...
        'vascularImage', ...
        'regionsFixed', ...
        'regionsImage'};

    for ii = 1:numel(pref)
        if isfield(S, pref{ii})
            Uplane = acceptFixedAtlasCandidateVideo(S.(pref{ii}), T, outSize2);
            if ~isempty(Uplane)
                return;
            end
        end
    end

    wrappers = {'Transf','Reg2D','RegOut','Registration2D'};

    for ww = 1:numel(wrappers)
        if isfield(S, wrappers{ww}) && isstruct(S.(wrappers{ww}))
            R = S.(wrappers{ww});

            for ii = 1:numel(pref)
                if isfield(R, pref{ii})
                    Uplane = acceptFixedAtlasCandidateVideo(R.(pref{ii}), T, outSize2);
                    if ~isempty(Uplane)
                        return;
                    end
                end
            end
        end
    end
end


function Uplane = acceptFixedAtlasCandidateVideo(v, T, outSize2)

    Uplane = [];

    if isempty(v)
        return;
    end

    if isstruct(v)
        subPref = { ...
            'fixedImage', ...
            'targetImage', ...
            'atlasImage', ...
            'atlasUnderlay', ...
            'histologyImage', ...
            'vascularImage', ...
            'regionsImage', ...
            'Data', ...
            'image', ...
            'img'};

        for ss = 1:numel(subPref)
            if isfield(v, subPref{ss})
                Uplane = acceptFixedAtlasCandidateVideo(v.(subPref{ss}), T, outSize2);
                if ~isempty(Uplane)
                    return;
                end
            end
        end
        return;
    end

    if ~(isnumeric(v) || islogical(v))
        return;
    end

    U = squeeze(double(v));

    if isempty(U) || ndims(U) < 2
        return;
    end

    if size(U,1) < 16 || size(U,2) < 16
        return;
    end

    if size(U,1) ~= outSize2(1) || size(U,2) ~= outSize2(2)
        return;
    end

    if ndims(U) == 2
        Uplane = U;
        return;
    end

    if ndims(U) == 3
        if size(U,3) == 3
            Uplane = rgbToGrayVideo(U);
            return;
        end

        zPick = round(size(U,3) / 2);

        try
            if isfield(T,'atlasSliceIndex') && ~isempty(T.atlasSliceIndex) && isfinite(T.atlasSliceIndex)
                zPick = round(T.atlasSliceIndex);
            end
        catch
        end

        zPick = max(1, min(size(U,3), zPick));
        Uplane = U(:,:,zPick);
        return;
    end

    if ndims(U) == 4
        if size(U,3) == 3
            zPick = 1;

            try
                if isfield(T,'atlasSliceIndex') && ~isempty(T.atlasSliceIndex) && isfinite(T.atlasSliceIndex)
                    zPick = round(T.atlasSliceIndex);
                end
            catch
            end

            zPick = max(1, min(size(U,4), zPick));
            Uplane = rgbToGrayVideo(squeeze(U(:,:,:,zPick)));
            return;
        end
    end
end


function G = rgbToGrayVideo(RGB)

    RGB = double(RGB);

    if ndims(RGB) ~= 3 || size(RGB,3) ~= 3
        G = double(RGB);
        return;
    end

    G = 0.2989 .* RGB(:,:,1) + ...
        0.5870 .* RGB(:,:,2) + ...
        0.1140 .* RGB(:,:,3);
end


function U2 = fitPlaneToSizeVideo(U2, yy, xx)

    U2 = squeeze(double(U2));

    if ndims(U2) > 2
        U2 = U2(:,:,1);
    end

    if size(U2,1) == yy && size(U2,2) == xx
        return;
    end

    try
        U2 = imresize(U2, [yy xx], 'bilinear');
    catch
        tmp = zeros(yy, xx);
        y0 = min(yy, size(U2,1));
        x0 = min(xx, size(U2,2));
        tmp(1:y0,1:x0) = U2(1:y0,1:x0);
        U2 = tmp;
    end
end


function tf = hasUsableUnderlaySignalVideo(U)

    tf = false;

    try
        if isempty(U)
            return;
        end

        v = double(U(:));
        v = v(isfinite(v));

        if isempty(v)
            return;
        end

        lo = prctile_fallback(v, 1);
        hi = prctile_fallback(v, 99);

        tf = isfinite(lo) && isfinite(hi) && hi > lo && abs(hi - lo) > eps;
    catch
        tf = false;
    end
end


function U = makeFunctionalContrastFallbackUnderlayVideo(X)

    X = double(X);
    X(~isfinite(X)) = 0;

    if ndims(X) == 4
        U = std(X, 0, 4);

        if ~hasUsableUnderlaySignalVideo(U)
            U = mean(abs(X), 4);
        end

    elseif ndims(X) == 3
        U = std(X, 0, 3);

        if ~hasUsableUnderlaySignalVideo(U)
            U = mean(abs(X), 3);
        end

    else
        U = X;
    end

    U(~isfinite(U)) = 0;
end


function forceStepMotorAtlasGrayUnderlayVideo()

    ensureUnderlayStateFields();

    state.isColorUnderlay = false;
    state.regionLabelUnderlay = [];
    state.regionColorLUT = [];
    state.regionInfo = struct();

    uState.mode = 2;
    uState.brightness = 0;
    uState.contrast = 1;
    uState.gamma = 1;

    try
        set(popUMode, 'Value', uState.mode);
        set(slBri, 'Value', uState.brightness);
        set(slCon, 'Value', uState.contrast);
        set(slGam, 'Value', uState.gamma);

        set(txtBri, 'String', sprintf('%.2f', uState.brightness));
        set(txtCon, 'String', sprintf('%.2f', uState.contrast));
        set(txtGam, 'String', sprintf('%.2f', uState.gamma));

        updateUnderlayEnable();
    catch
    end
end

function startPath = getTransformStartPathVideo()

    startPath = getStartPath();

    try
        if isstruct(par) && isfield(par,'transformStartPath') && ...
                ~isempty(par.transformStartPath) && exist(char(par.transformStartPath),'dir') == 7
            startPath = char(par.transformStartPath);
            return;
        end
    catch
    end

    root = getDatasetRootForVideoSelectors();

    cand = { ...
        fullfile(root,'Registration2D'), ...
        fullfile(root,'Registration'), ...
        root, ...
        getStartPath(), ...
        pwd};

    startPath = firstExistingDirVideo(cand);
end


function root = getDatasetRootForVideoSelectors()

    root = '';

    try
        if isstruct(par)
            if isfield(par,'selectorRoot') && ~isempty(par.selectorRoot) && exist(char(par.selectorRoot),'dir') == 7
                root = char(par.selectorRoot);
            elseif isfield(par,'exportPath') && ~isempty(par.exportPath) && exist(char(par.exportPath),'dir') == 7
                root = char(par.exportPath);
            elseif isfield(par,'loadedPath') && ~isempty(par.loadedPath) && exist(char(par.loadedPath),'dir') == 7
                root = char(par.loadedPath);
            elseif isfield(par,'loadedFile') && ~isempty(par.loadedFile)
                lf = char(par.loadedFile);
                if exist(lf,'file') == 2
                    root = fileparts(lf);
                end
            elseif isfield(par,'rawPath') && ~isempty(par.rawPath) && exist(char(par.rawPath),'dir') == 7
                root = char(par.rawPath);
            end
        end
    catch
        root = '';
    end

    if isempty(root)
        root = pwd;
    end

    root = normalizeSelectorRootVideo(root);
end


function root = normalizeSelectorRootVideo(root)

    if isempty(root) || exist(root,'dir') ~= 7
        root = pwd;
        return;
    end

    leafFolders = {'Visualization','Masks','Mask','ROI','Registration2D','Registration','SCM','Images','Series','Timecourse','PSC','Preprocessing','QC','Bundles','Videos'};

    for kk = 1:4
        [parentDir, leafName] = fileparts(root);

        if isempty(parentDir) || strcmp(parentDir,root)
            break;
        end

        if any(strcmpi(leafName, leafFolders))
            root = parentDir;
        else
            break;
        end
    end
end


function d = firstExistingDirVideo(cand)

    d = pwd;

    for ii = 1:numel(cand)
        try
            c0 = cand{ii};

            if ~isempty(c0) && exist(c0,'dir') == 7
                d = c0;
                return;
            end
        catch
        end
    end
end
function s = compactIndexListVideo(v)

    if isempty(v)
        s = '<none>';
        return;
    end

    v = unique(sort(round(v(:).')));

    parts = {};
    i = 1;

    while i <= numel(v)
        j = i;

        while j < numel(v) && v(j+1) == v(j) + 1
            j = j + 1;
        end

        if i == j
            parts{end+1} = sprintf('%d', v(i)); %#ok<AGROW>
        else
            parts{end+1} = sprintf('%d-%d', v(i), v(j)); %#ok<AGROW>
        end

        i = j + 1;
    end

    s = strjoin(parts, ', ');
end

    function s = safeStr(x)
        s = '';
        try
            if isempty(x), return; end
            if isstring(x), x = char(x); end
            if iscell(x), x = x{1}; end
            s = char(x);
        catch
            s = '';
        end
    end

end
