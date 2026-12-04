function [plate,geometry] = fusiCoronalStackPlate(faces,masks,spacing,columns,outputWidth,backings)
% Render pre-coloured DV-by-LR coronal sections on a white publication plate.
% Cells run from front to back across columns; rows share section geometry.
% Respect the supplied left/right convention. spacing = [row, column].
% Optional backings is a 1-by-N cell of structures with uint8 gray and
% logical mask arrays [DV,LR,depth], ordered from the front towards the back.
% A backing may supply measured RGB samples [DV,LR,3,depth] at those depths.
if nargin<4 || isempty(columns), columns=min(6,size(faces,2)); end
if nargin<5 || isempty(outputWidth), outputWidth=2400; end
if nargin<6, backings={}; end
validateattributes(spacing,{'numeric'},{'vector','numel',2,'positive','finite'});
validateattributes(outputWidth,{'numeric'},{'scalar','integer','>=',64,'<=',8000});
validateattributes(columns,{'numeric'},{'scalar','integer','positive'});
assert(iscell(faces)&&~isempty(faces)&&isequal(size(faces),size(masks)), ...
    'deConfUSIon:PlateInputs','Provide one face and mask for each time and section.');
[nTimes,nSections]=size(faces); [ny,nx,channels]=size(faces{1}); columns=min(columns,nSections);
bounds=false(ny,nx);
for i=1:numel(faces)
    assert(channels==3 && isequal(size(faces{i}),[ny nx 3]) && isequal(size(masks{i}),[ny nx]), ...
        'deConfUSIon:PlateSize','All sections must use the same spatial grid and RGB channels.');
    bounds=bounds|logical(masks{i});
end
assert(any(bounds(:)),'deConfUSIon:PlateEmpty','The selected sections contain no visible anatomy.');
[by,bx]=find(bounds); bx=[min(bx) max(bx)]; by=[min(by) max(by)];
center=[mean(bx) mean(by)]; aspect=spacing(1)/spacing(2);
width=max(2,diff(bx)+1); height=max(2,diff(by)+1)*aspect;
roll=11; dx=.67*width; dy=-.30*height; rim=.057*width;
% These are drawing offsets. Atlas positions and measured values stay fixed.
corners=[bx([1 2 1 2])' by([1 1 2 2])']; transforms=cell(1,columns);
allPoints=[];
for k=1:columns
    scale=max(.66,1-.045*(k-1));
    linear=scale*[.94*cosd(roll) -.90*aspect*sind(roll); .94*sind(roll) .90*aspect*cosd(roll)];
    offset=[(k-1)*dx;(k-1)*dy]-linear*center';
    transforms{k}=[linear offset];
    pts=corners*linear'+offset';
    allPoints=[allPoints;pts;pts+[1 -.78]*rim*scale]; %#ok<AGROW>
end
lo=min(allPoints,[],1);hi=max(allPoints,[],1);margin=.018*width;
zoom=(outputWidth-1)/(hi(1)-lo(1)+2*margin); strips=ceil(nSections/columns);
stripHeight=ceil(zoom*(hi(2)-lo(2)+2*margin))+1; gap=round(.035*width*zoom);
nRows=nTimes*strips;plate=uint8(255*ones(nRows*stripHeight+(nRows-1)*gap,outputWidth,3,'uint8'));
for ti=1:nTimes
    for section=nSections:-1:1
        col=mod(section-1,columns)+1; row=(ti-1)*strips+floor((section-1)/columns);
        tr=transforms{col};scale=max(.66,1-.045*(col-1));offset=(tr(:,3)-lo'+margin)*zoom+1;
        offset(2)=offset(2)+row*(stripHeight+gap);A=tr(:,1:2)*zoom;
        face=im2uint8(faces{ti,section});mask=logical(masks{ti,section});
        if ~any(mask(:)),continue;end
        useLayers=~isempty(backings)&&numel(backings)>=section&&~isempty(backings{section});
        if useLayers
            b=backings{section}; nDepth=size(b.gray,3);
            assert(isequal(size(b.gray),size(b.mask))&&size(b.gray,1)==ny&&size(b.gray,2)==nx,...
                'deConfUSIon:PlateBacking','Anatomical depth samples must match the section grid.');
        else
            nDepth=1;grade=rgb2gray(face);
        end
        % Fill spaces between depth samples at output-pixel resolution.
        depthPixels=zoom*rim*scale; samples=max(2,ceil(depthPixels));
        for step=samples:-1:0
            f=step/samples;
            if step==0,texture=face;alpha=mask;
            else
                if useLayers
                    ix=1+round(f*(nDepth-1));shade=im2single(b.gray(:,:,ix));alpha=logical(b.mask(:,:,ix));
                else
                    shade=im2single(grade);alpha=mask;
                end
                value=uint8(255*min(1,(.34+.60*shade).*(1-.13*f)));
                if useLayers && isfield(b,'rgb')
                    texture=uint8(double(b.rgb(:,:,:,ix))*(1-.13*f));
                else
                    texture=repmat(value,1,1,3);
                end
            end
            % Between depth layers only the exposed rim contributes. Warp
            % the back-to-front composite in source resolution only once.
            delta=A\([1;-.78]*depthPixels*f);
            if step==samples
                pad=ceil(abs(A\([1;-.78]*depthPixels)))+3;
                plane=zeros(ny+2*pad(2),nx+2*pad(1),4,'uint8');
            end
            y=pad(2)+round(delta(2))+(1:ny); x=pad(1)+round(delta(1))+(1:nx);
            block=plane(y,x,:);
            for ch=1:3
                dst=block(:,:,ch);src=texture(:,:,ch);dst(alpha)=src(alpha);block(:,:,ch)=dst;
            end
            dst=block(:,:,4);dst(alpha)=255;block(:,:,4)=dst;plane(y,x,:)=block;
        end
        pos=offset-A*pad;[ay,ax]=find(plane(:,:,4));
        if isempty(ay),continue;end
        xl=[min(ax) max(ax)];yl=[min(ay) max(ay)]; corners=[xl([1 2 1 2])' yl([1 1 2 2])'];
        edge=corners*A'+pos'; low=max([1 1],floor(min(edge,[],1))-2);
        high=min([size(plate,2) size(plate,1)],ceil(max(edge,[],1))+2);
        x=low(1):high(1);y=low(2):high(2);
        ref=imref2d([numel(y) numel(x)],[x(1)-.5 x(end)+.5],[y(1)-.5 y(end)+.5]);
        out=imwarp(plane,affine2d([A' [0;0];pos' 1]),'linear','OutputView',ref);
        opacity=single(out(:,:,4))/255;
        % RGB is premultiplied by the object mask before interpolation.
        plate(y,x,:)=uint8(single(out(:,:,1:3))+(1-opacity).*single(plate(y,x,:)));
    end
end
geometry=struct('clockwiseRollDeg',roll,'horizontalStepFraction',.67,'riseFraction',.30, ...
    'depthCueWidthFraction',.057,'columnsPerStrip',columns,'timeRows',nTimes,'stripHeightPx',stripHeight, ...
    'stripGapPx',gap,'sectionOrder','First section at lower left, subsequent sections recede to upper right.');
end
