function [plate,layout] = fusiPublicationCoronalPlate(s,limit,alphaBounds)
% Render a whole series of registered sections from calibrated numeric arrays.
% s supplies signed_display_percent [epoch,AP,DV,ML], atlas_reference_10um,
% brain masks, coverage, functional palette and the fixed anatomy lookup table.
if nargin<2 || isempty(limit),limit=s.positive_range(end);end
if nargin<3 || isempty(alphaBounds),alphaBounds=s.opacity_bounds_percent;end
limit=double(limit); alphaBounds=double(alphaBounds);
validateattributes(limit,{'numeric'},{'scalar','real','positive','finite'});
validateattributes(alphaBounds,{'numeric'},{'real','vector','numel',2,'nonnegative','finite'});
assert(alphaBounds(2)>alphaBounds(1),'The upper opacity bound must exceed the lower bound.');
[nr,ns,ny,nx]=size(s.signed_display_percent);
faces=cell(nr,ns);masks=cell(nr,ns);backings=cell(1,ns);
leftOnLeft=isfield(s,'left_on_left') && logical(s.left_on_left);
colOrder=nx:-1:1;
if leftOnLeft,colOrder=1:nx;end
for k=1:ns
    % Atlas columns increase from anatomical left to right.
    % colOrder keeps the historic view for older figure archives.
    h=permute(s.atlas_reference_10um(k,:,:,:),[3 4 2 1]);
    brain=logical(permute(s.atlas_mask_10um(k,:,:,:),[3 4 2 1]));
    gray=uint8(255*reshape(s.atlas_display_lut(1+double(h(:))),size(h)));
    backings{k}=struct('gray',gray(:,colOrder,:),'mask',brain(:,colOrder,:));
    support=logical(reshape(s.coverage(k,:,:),ny,nx));
    for row=1:nr
        value=double(reshape(s.signed_display_percent(row,k,:,:),ny,nx));
        alpha=s.opacity_max*min(1,max(0,(value-alphaBounds(1))/diff(alphaBounds))).*support;
        idx=1+round((size(s.lut,1)-1)*min(1,max(0,value/limit)));
        color=reshape(s.lut(idx(:),:),ny,nx,3);
        rgb=uint8((1-alpha).*double(gray(:,:,1))+255*alpha.*color);
        faces{row,k}=rgb(:,colOrder,:);
        masks{row,k}=brain(:,colOrder,1);
    end
end
if isfield(s,'rim_volumes')
    % Render each phase separately so the RGB sidewall textures have bounded memory.
    [xx,yy]=meshgrid(1+(0:nx-1)*.01/s.rim_step_mm,1+(0:ny-1)*.01/s.rim_step_mm);
    rows=cell(nr,1);
    for row=1:nr
        layers=backings;
        for k=1:ns
            layer=layers{k};
            layer.rgb=zeros(ny,nx,3,numel(s.reference_depth_offsets_mm),'uint8');
            for depth=1:numel(s.reference_depth_offsets_mm)
                ap=1+(s.atlas_AP_mm(k)+s.reference_depth_offsets_mm(depth))/s.rim_step_mm;
                aa=floor(ap);bb=ceil(ap);f=ap-aa;
                ca=double(squeeze(s.rim_coverage(aa,:,:)));cb=double(squeeze(s.rim_coverage(bb,:,:)));
                support=interp2((1-f)*ca+f*cb,xx,yy,'linear',0);
                va=double(squeeze(s.rim_volumes(row,aa,:,:)));vb=double(squeeze(s.rim_volumes(row,bb,:,:)));
                value=interp2((1-f)*ca.*va+f*cb.*vb,xx,yy,'linear',0)./max(support,eps);
                alpha=s.opacity_max*min(1,max(0,(value-alphaBounds(1))/diff(alphaBounds))).*(support>=.5);
                idx=1+round((size(s.lut,1)-1)*min(1,max(0,value/limit)));
                color=reshape(s.lut(idx(:),:),ny,nx,3);
                gray=double(layer.gray(:,colOrder,depth));
                rgb=uint8((1-alpha).*gray+255*alpha.*color);
                layer.rgb(:,:,:,depth)=rgb(:,colOrder,:);
            end
            layers{k}=layer;
        end
        [rows{row},layout]=fusiCoronalStackPlate(faces(row,:),masks(row,:),[.01 .01],ns,2080,layers);
    end
    gap=repmat(uint8(255),layout.stripGapPx,size(rows{1},2),3);
    plate=rows{1};
    for row=2:nr,plate=cat(1,plate,gap,rows{row});end
    layout.timeRows=nr;
else
    [plate,layout]=fusiCoronalStackPlate(faces,masks,[.01 .01],ns,2080,backings);
end
end
