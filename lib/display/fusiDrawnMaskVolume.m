function [out,report]=fusiDrawnMaskVolume(volumeSize,vertices,slices,options)
% Rasterize a filled native-XY outline without moving or resampling images.
% vertices is N-by-2 [column,row]; slices are explicit one-based indices.
% options.mode = replace/add/erase, .initialMask, .restriction, .validSlices.
if nargin<4,options=struct();end
validateattributes(volumeSize,{'numeric'},{'vector','numel',3,'integer','positive','finite'});
sz=double(volumeSize(:)');
validateattributes(vertices,{'numeric'},{'2d','ncols',2,'finite','real'});
assert(size(vertices,1)>=3,'deConfUSIon:OutlineVertices','A filled outline needs at least three vertices.');
validateattributes(slices,{'numeric'},{'vector','integer','positive','<=',sz(3),'finite'});
slices=unique(double(slices(:)'));
out=false(sz);restriction=true(sz);valid=true(1,sz(3));mode='replace';
if isfield(options,'initialMask')&&~isempty(options.initialMask)
 assert(isequal(size(options.initialMask,[1 2 3]),sz),'deConfUSIon:OutlineSize','Initial mask must match the image grid.');
 out=isfinite(options.initialMask)&options.initialMask~=0;
end
if isfield(options,'restriction')&&~isempty(options.restriction)
 assert(isequal(size(options.restriction,[1 2 3]),sz),'deConfUSIon:OutlineRestriction','Restriction must match the image grid.');
 restriction=isfinite(options.restriction)&options.restriction~=0;
end
if isfield(options,'validSlices')
 assert(numel(options.validSlices)==sz(3),'deConfUSIon:OutlineSlices','Slice support must match the image grid.');
 valid=logical(options.validSlices(:)');
end
if isfield(options,'mode'),mode=lower(char(options.mode));end
assert(any(strcmp(mode,{'replace','add','erase'})),'deConfUSIon:OutlineMode','Mode must be replace, add or erase.');
% poly2mask clips at the native field boundary; vertices are never shifted.
plane=poly2mask(double(vertices(:,1)),double(vertices(:,2)),sz(1),sz(2));
assert(any(plane(:)),'deConfUSIon:OutlineEmpty','The outline contains no image pixels.');
for z=slices
 if ~valid(z),out(:,:,z)=false;continue;end
 switch mode
  case 'replace',out(:,:,z)=plane;
  case 'add',out(:,:,z)=out(:,:,z)|plane;
  case 'erase',out(:,:,z)=out(:,:,z)&~plane;
 end
 out(:,:,z)=out(:,:,z)&restriction(:,:,z);
end
report=struct('method','filled native XY outline','verticesXY',double(vertices), ...
 'slices',slices,'mode',mode,'voxelCount',nnz(out),'coordinateOrder','column,row', ...
 'imagesResampled',false,'restrictionApplied',isfield(options,'restriction')&&~isempty(options.restriction));
end
