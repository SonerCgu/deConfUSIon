function selection = fusiAdaptiveMaskDialog(U, brain, seedPlane, options)
% Preview adaptive outlines before committing selected native slices.
% seedPlane(z) is called only where no existing brain outline is available.
selection = [];
dims = size(U, [1 2 3]);
z = options.slice;
hasBrain = ~isempty(brain) && any(brain(:));
edgeMode=isfield(options,'edgeMode') && options.edgeMode;
shapeNames = {'Brain outline','Smoothed contour','Convex hull'};
selected = find(strcmp(options.shape,shapeNames), 1);
C = deConfUSIon_ui('palette');
f = figure('Name',['Automatic mask preview - ' options.target], ...
    'NumberTitle','off','MenuBar','none','ToolBar','none','WindowStyle','modal', ...
    'Units','pixels','Position',[120 80 1080 720],'Color',C.background, ...
    'Visible','off','Tag','FUSIAdaptiveMaskDialog','CloseRequestFcn',@cancel, ...
    'WindowScrollWheelFcn',@wheel,'WindowKeyPressFcn',@key);
guard = onCleanup(@()closeIfPresent(f)); %#ok<NASGU>
try, movegui(f,'center'); catch, end
ax = axes(f,'Units','normalized','Position',[.035 .13 .67 .80], ...
    'Color',[0 0 0],'XColor',C.text,'YColor',C.text);
underlay = imagesc(ax, zeros(dims(1:2)), [0 1]);
colormap(ax,gray(256)); hold(ax,'on'); axis(ax,'image'); axis(ax,'off');
ax.DataAspectRatio = options.aspect;
ax.XLim = [.5 dims(2)+.5];
ax.YLim = [.5 dims(1)+.5];
if options.flipUD, ax.YDir='reverse'; else, ax.YDir='normal'; end
tint = image(ax,zeros([dims(1:2) 3]),'AlphaData',zeros(dims(1:2)), ...
    'HitTest','off','PickableParts','none');

field('text','Fit automatic outline', [.74 .88 .235 .065], [], 'MaskAdaptiveTitle');
shape = field('popupmenu', shapeNames, [.74 .795 .235 .060], @refresh, 'MaskAdaptiveShape');
shape.Value = selected;
if edgeMode
    shape.Visible='off';
    field('text','Doppler-edge outline',[.74 .795 .235 .060],[],'');
end
field('text','Margin (negative = shrink)', [.74 .72 .235 .042], [], '');
margin = field('edit','0', [.74 .66 .235 .055], @refresh, 'MaskAdaptiveMargin');
field('text','Contour smoothing (pixels)', [.74 .595 .235 .042], [], '');
smoothing = field('edit',num2str(1.5*strcmp(options.shape,'Smoothed contour')), ...
    [.74 .535 .235 .055], @refresh, 'MaskAdaptiveSmoothing');
bound = field('checkbox','Keep inside underlay mask', [.74 .468 .235 .054], @refresh, 'MaskAdaptiveRestrict');
bound.Value = hasBrain;
prefer = [];
if edgeMode && hasBrain
    prefer=field('checkbox','Use existing brain mask as outline',[.74 .279 .235 .045],@refresh,'MaskAdaptiveUseExisting');
end
if ~hasBrain, bound.Enable='off'; end
scope = field('popupmenu',{'Current slice','All slices'}, [.74 .395 .235 .055], [], 'MaskAdaptiveScope');
if dims(3)==1, scope.Enable='off'; end
field('text','Teal: proposal    Amber: drawn brain', [.74 .327 .235 .045], [], '');
note = field('text','', [.74 .147 .235 .114], [], 'MaskAdaptiveNote');
applyBtn = field('pushbutton','Apply mask', [.74 .068 .14 .064], @apply, 'MaskAdaptiveApply');
applyBtn.BackgroundColor = C.success;
cancelBtn=field('pushbutton','Cancel', [.887 .068 .088 .064], @cancel, 'MaskAdaptiveCancel');
cancelBtn.BackgroundColor=C.danger;
slider = field('slider','', [.08 .059 .59 .035], @slide, 'MaskAdaptiveSlice');
if dims(3)>1
    set(slider,'Min',1,'Max',dims(3),'Value',z, ...
        'SliderStep',[1/(dims(3)-1),min(1,5/(dims(3)-1))]);
else
    slider.Enable = 'off';
end
cache = cell(1,dims(3));
lastImage = 0;
refresh();
setappdata(f,'FUSIAdaptiveMaskReady',true);
f.Visible = 'on';
uiwait(f);
closeIfPresent(f);

    function h = field(style, str, pos, cb, tag)
        bg = C.panel;
        if any(strcmp(style,{'edit','popupmenu'})), bg=C.input; end
        h = uicontrol(f,'Style',style,'String',str,'Units','normalized','Position',pos, ...
            'BackgroundColor',bg,'ForegroundColor',C.text,'FontSize',11,'Tag',tag, ...
            'HorizontalAlignment','left');
        if ~isempty(cb), h.Callback = cb; end
    end

    function [pixels, sigma] = parameters()
        pixels = str2double(margin.String);
        sigma = str2double(smoothing.String);
        if ~isfinite(pixels) || abs(pixels)>20 || ~isfinite(sigma) || sigma<0 || sigma>10
            error('deConfUSIon:AdaptiveMaskSettings', ...
                'Use a margin between -20 and 20 pixels and smoothing between 0 and 10 pixels.');
        end
    end

    function [proposal, reference, source] = candidate(slice, pixels, sigma)
        reference = false(dims(1:2));
        if hasBrain, reference = brain(:,:,slice); end
        if any(reference(:)) && (~edgeMode || (~isempty(prefer) && prefer.Value))
            seed = reference;
            source = 'Existing brain outline';
        elseif bound.Value && ~any(reference(:))
            proposal = reference;
            source = 'No drawn brain outline on this slice';
            return;
        else
            if isempty(cache{slice}), cache{slice} = seedPlane(slice); end
            seed = cache{slice};
            source = 'Doppler anatomy';
            if edgeMode,source='Local Doppler contrast';end
        end
        limit = [];
        if bound.Value, limit = reference; end
        proposal = fusiAdaptiveMaskPlane(seed, shapeNames{shape.Value}, pixels, sigma, limit);
    end

    function refresh(~,~)
        if z ~= lastImage
            plane = double(U(:,:,z));
            finite = plane(isfinite(plane));
            if isempty(finite)
                limits = [0 1];
            else
                limits = prctile(finite,[1 99]);
                if limits(2)<=limits(1), limits = [limits(1) limits(1)+1]; end
            end
            underlay.CData = plane;
            ax.CLim = limits;
            lastImage = z;
        end
        title(ax,sprintf('Native slice %d / %d',z,dims(3)),'Color',C.text);
        try
            [pixels,sigma] = parameters();
            [proposal,reference,source] = candidate(z,pixels,sigma);
            interior = imerode(padarray(reference,[1 1],false),strel('diamond',1));
            edge = reference & ~interior(2:end-1,2:end-1);
        catch ME
            % A parameter or toolbox error stays in the preview.
            note.String = ME.message;
            tint.AlphaData = zeros(dims(1:2));
            return;
        end
        rgb = zeros([dims(1:2) 3]);
        for channel = 1:3
            plane = rgb(:,:,channel);
            teal = [.15 .88 .77];
            amber = [1 .73 .30];
            plane(proposal) = teal(channel);
            plane(edge) = amber(channel);
            rgb(:,:,channel) = plane;
        end
        alpha = .34*double(proposal);
        alpha(edge) = .90;
        set(tint,'CData',rgb,'AlphaData',alpha);
        if any(proposal(:))
            note.String = {source;sprintf('%d proposed pixels',nnz(proposal))};
        else
            note.String = {source;'Empty proposal. This slice will stay unchanged.'};
        end
    end

    function slide(~,~)
        z = round(slider.Value);
        refresh();
    end

    function wheel(eventSource,eventData) %#ok<INUSD>
        if dims(3)==1, return; end
        z = min(dims(3),max(1,z-eventData.VerticalScrollCount));
        slider.Value = z;
        refresh();
    end

    function key(~,event)
        if strcmp(event.Key,'escape'), cancel(); end
    end

    function apply(~,~)
        try
            [pixels,sigma] = parameters();
            indices = z;
            if scope.Value==2, indices=1:dims(3); end
            masks = false([dims(1:2) numel(indices)]);
            use = false(size(indices));
            for i = 1:numel(indices)
                masks(:,:,i) = candidate(indices(i),pixels,sigma);
                use(i) = any(any(masks(:,:,i)));
            end
        catch ME
            note.String = ME.message;
            return;
        end
        if ~any(use)
            note.String = 'No valid outlines to apply. Try a smaller inset or check the brain mask.';
            return;
        end
        selection = struct('mask',masks(:,:,use),'slices',indices(use), ...
            'skipped',indices(~use),'previewSlice',z,'shape',shapeNames{shape.Value}, ...
            'margin',pixels,'smoothing',sigma,'restricted',logical(bound.Value), ...
            'usedExistingOutline',~isempty(prefer) && logical(prefer.Value));
        uiresume(f);
    end

    function cancel(~,~)
        selection = [];
        uiresume(f);
    end
end

function closeIfPresent(f)
if isgraphics(f), delete(f); end
end
