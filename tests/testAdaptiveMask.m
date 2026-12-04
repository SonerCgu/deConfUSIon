function testAdaptiveMask(previewFile)
% Check asymmetric native contours and exercise the real preview dialog.
if nargin==0, previewFile=''; end
addpath(fileparts(fileparts(mfilename('fullpath'))));
deConfUSIon_setup();
warmup=figure('Visible','off');axes('Parent',warmup);drawnow;delete(warmup);
[Y,X]=ndgrid(1:52,1:63);
brain=false(52,63,3);
brain(:,:,1)=((Y-28)/15).^2+((X-29)/21).^2<=1 & ~(Y<31 & X>34 & X<43);
brain(:,:,2)=((Y-25)/13).^2+((X-36)/22).^2<=1;
seed=brain(:,:,1);
expanded=fusiAdaptiveMaskPlane(seed,'Brain outline',2,0);
shrunk=fusiAdaptiveMaskPlane(seed,'Brain outline',-2,0);
assert(isequal(seed,fusiAdaptiveMaskPlane(seed,'Brain outline',0,0)));
assert(nnz(expanded)>nnz(seed) && nnz(shrunk)<nnz(seed));
assert(all(expanded(seed)) && all(seed(shrunk)));
hull=fusiAdaptiveMaskPlane(seed,'Convex hull',0,0);
assert(nnz(hull)>nnz(seed));
assert(isequal(seed,fusiAdaptiveMaskPlane(seed,'Convex hull',3,0,seed)));
hole=brain(:,:,2);hole(25,36)=false;
smooth=fusiAdaptiveMaskPlane(hole,'Smoothed contour',0,0);
original=fusiAdaptiveMaskPlane(hole,'Brain outline',0,0);
assert(smooth(25,36) && ~original(25,36));
U=.07+double(brain)+.03*repmat(X/63,1,1,3);
U(:,:,3)=.07+double(brain(:,:,2));
options=struct('slice',1,'aspect',[1 1 1],'flipUD',true,'shape','Brain outline','target','overlay / signal');
callbackError=[];
action='apply';
result=run();
assert(isequal(result.slices,[1 2]) && isequal(result.skipped,3));
assert(isequal(result.mask(:,:,1),shrunk));
assert(isequal(result.mask(:,:,2),fusiAdaptiveMaskPlane(brain(:,:,2),'Brain outline',-2,0)));
assert(result.restricted && result.margin==-2 && result.previewSlice==2);
action='cancel';
assert(isempty(run()));
fprintf('PASS: brain outline, convex hull, inset/outset, selected native slices and preview apply/cancel.\n');

    function selection=run()
        t=timer('ExecutionMode','fixedSpacing','Period',.4,'StartDelay',.3,'TimerFcn',@tick);
        guard=onCleanup(@()disposeTimer(t)); %#ok<NASGU>
        start(t);
        selection=fusiAdaptiveMaskDialog(U,brain,@(z)U(:,:,z)>.5,options);
        disposeTimer(t);
        assert(isempty(findall(0,'Tag','FUSIAdaptiveMaskDialog')),'The preview did not close.');
        if ~isempty(callbackError), rethrow(callbackError); end
    end

    function tick(~,~)
        f=findall(0,'Tag','FUSIAdaptiveMaskDialog');
        if isempty(f) || ~isappdata(f,'FUSIAdaptiveMaskReady'), return; end
        try
            if strcmp(action,'cancel')
                close(f);
                return;
            end
            margin=findobj(f,'Tag','MaskAdaptiveMargin');
            margin.String='-2';invoke(margin);
            slice=findobj(f,'Tag','MaskAdaptiveSlice');
            slice.Value=2;invoke(slice);
            scope=findobj(f,'Tag','MaskAdaptiveScope');
            scope.Value=2;
            assert(any(contains(string(findobj(f,'Tag','MaskAdaptiveNote').String),"proposed pixels")), ...
                'No proposal was shown in the preview.');
            if ~isempty(previewFile)
                drawnow;frame=getframe(f);imwrite(frame.cdata,previewFile);
            end
            invoke(findobj(f,'Tag','MaskAdaptiveApply'));
        catch ME
            callbackError=ME;
            fprintf(2,'%s\n',getReport(ME,'extended','hyperlinks','off'));
            if isgraphics(f), close(f); end
        end
    end
end

function invoke(h)
cb=h.Callback;cb(h,[]);
end

function disposeTimer(t)
if isvalid(t),stop(t);delete(t);end
end
