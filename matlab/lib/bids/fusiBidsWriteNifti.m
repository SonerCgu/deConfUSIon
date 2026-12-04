function info=fusiBidsWriteNifti(V,file,TR,original,voxelToScanner)
% Write physical single values, preserving BOTH NIfTI-1 spatial transforms.
% voxelToScanner maps zero-based EXPORTED NIfTI indices to scanner mm.
if nargin<4,original=[];end
if nargin<5,voxelToScanner=[];end
plain=regexprep(file,'\.gz$','');
if isempty(original)
 niftiwrite(single(V),plain);info=niftiinfo(plain);
else
 info=original;
end
shape=size(V);info.ImageSize=shape;info.Datatype='single';info.BitsPerPixel=32;
info.MultiplicativeScaling=1;info.AdditiveOffset=0;
info.PixelDimensions(end+1:numel(shape))=1;info.PixelDimensions=info.PixelDimensions(1:numel(shape));
info.TimeUnits='Second';
if numel(shape)>=4,info.PixelDimensions(4)=TR;end
spatial=[];
if ~isempty(voxelToScanner)
 M=double(voxelToScanner);
 assert(isequal(size(M),[4 4])&&all(isfinite(M(:)))&&norm(M(4,:)-[0 0 0 1])<1e-9, ...
  'deConfUSIon:BidsGeometry','VoxelToScanner must be a finite 4x4 homogeneous matrix in millimeters.');
 spacing=sqrt(sum(M(1:3,1:3).^2,1));
 assert(all(spacing>0),'deConfUSIon:BidsGeometry','VoxelToScanner has a degenerate axis.');
 R=M(1:3,1:3)./spacing;
 assert(norm(R'*R-eye(3),'fro')<1e-5,'deConfUSIon:BidsGeometry','qform cannot encode shears. Supply an orthogonal voxel grid or export the original spatial header.');
 qfac=1;if det(R)<0,qfac=-1;R(:,3)=-R(:,3);end
 q=rotationQuaternion(R);spatial=struct('qform_code',1,'sform_code',1, ...
  'quatern_b',q(2),'quatern_c',q(3),'quatern_d',q(4), ...
  'qoffset_x',M(1,4),'qoffset_y',M(2,4),'qoffset_z',M(3,4), ...
  'srow_x',M(1,:),'srow_y',M(2,:),'srow_z',M(3,:),'qfac',qfac);
 info.Transform=affine3d(M');info.TransformName='Sform';info.SpaceUnits='Millimeter';
 info.PixelDimensions(1:min(3,numel(shape)))=spacing(1:min(3,numel(shape)));
elseif ~isempty(original)&&isfield(original,'raw')
 spatial=original.raw;spatial.qfac=double(original.raw.pixdim(1));
else
 error('deConfUSIon:BidsGeometry','Provide a confirmed VoxelToScanner matrix; geometry is never guessed from array dimensions.');
end
niftiwrite(single(V),plain,info);
% niftiwrite selects one Transform. Restore the original qform AND sform,
% or the confirmed new scanner transform, without touching voxel values.
fid=fopen(plain,'r+','ieee-le');assert(fid>=0,'deConfUSIon:BidsWrite','Cannot reopen staged NIfTI.');
guard=onCleanup(@()fclose(fid));
assert(fread(fid,1,'int32')==348,'deConfUSIon:BidsNiftiVersion','Expected a NIfTI-1 header.');
fseek(fid,76,'bof');fwrite(fid,spatial.qfac,'single');
fseek(fid,252,'bof');fwrite(fid,[spatial.qform_code spatial.sform_code],'int16');
fwrite(fid,[spatial.quatern_b spatial.quatern_c spatial.quatern_d spatial.qoffset_x spatial.qoffset_y spatial.qoffset_z],'single');
fwrite(fid,[spatial.srow_x spatial.srow_y spatial.srow_z],'single');
clear guard;
if endsWith(file,'.gz'),gzip(plain,fileparts(file));delete(plain);end
info=niftiinfo(file);
end
function q=rotationQuaternion(R)
if trace(R)>0
 s=2*sqrt(trace(R)+1);q=[s/4 (R(3,2)-R(2,3))/s (R(1,3)-R(3,1))/s (R(2,1)-R(1,2))/s];
else
 [~,i]=max(diag(R));
 switch i
  case 1,s=2*sqrt(1+R(1,1)-R(2,2)-R(3,3));q=[(R(3,2)-R(2,3))/s s/4 (R(1,2)+R(2,1))/s (R(1,3)+R(3,1))/s];
  case 2,s=2*sqrt(1+R(2,2)-R(1,1)-R(3,3));q=[(R(1,3)-R(3,1))/s (R(1,2)+R(2,1))/s s/4 (R(2,3)+R(3,2))/s];
  case 3,s=2*sqrt(1+R(3,3)-R(1,1)-R(2,2));q=[(R(2,1)-R(1,2))/s (R(1,3)+R(3,1))/s (R(2,3)+R(3,2))/s s/4];
 end
end
q=q/norm(q);if q(1)<0,q=-q;end
end
