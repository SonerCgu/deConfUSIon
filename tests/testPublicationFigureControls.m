function tests=testPublicationFigureControls
tests=functiontests(localfunctions);
end
function setupOnce(~)
root=fileparts(fileparts(mfilename('fullpath')));addpath(root);deConfUSIon_setup();
end
function testMeasuredClockAndIncompleteEvent(t)
clock=[0 1 3 4 6 7.5 9 11 12 14]';y=[2*clock -clock];
r=fusiEventAlignedResponses(clock,y,[4 9 13],int64([-2 3]),int64([-2 0]),1);
t.verifyEqual(r.eventIndices,[1;2]);t.verifySize(r.responses,[6 2 2]);
t.verifyEqual(r.baselineMeans,[6 -3;15 -7.5]);
t.verifyEqual(r.meanResponse(:,1),mean(r.responses(:,:,1),2),'AbsTol',1e-10);
t.verifyEqual(r.responses(:,2,2),-(r.phaseSeconds+9)+7.5,'AbsTol',1e-10);
end
function testUndefinedLocalReference(t)
t.verifyError(@()fusiEventAlignedResponses([0 1 2 3]',[1 2 3 4]',1,[-.9 1],[-.9 -.5],.5),'deConfUSIon:NoCompleteEvents');
end
function testFixedTissueWindow(t)
values=single([0 16 153 255 300]);g=fusiLightHistology(values,[16 255]);
t.verifyEqual(g(1:2),single([.16 .16]),'AbsTol',single(2e-5));
t.verifyEqual(g(3),single(.74580177),'AbsTol',single(2e-5));
t.verifyEqual(g(4:5),single([.96 .96]),'AbsTol',single(2e-5));
end


function testCoronalRimUsesAdjacentMeasuredSignal(t)
% A response behind an uncolored face must only paint the exposed rim.
ny=32; nx=48;
mask=false(ny,nx);mask(5:28,6:43)=true;
s.signed_display_percent=zeros(1,1,ny,nx,'single');
s.atlas_reference_10um=uint16(150*ones(1,2,ny,nx));
s.atlas_mask_10um=reshape(cat(3,mask,mask),ny,nx,2);
s.atlas_mask_10um=permute(s.atlas_mask_10um,[4 3 1 2]);
s.atlas_display_lut=linspace(0,1,256);
s.coverage=reshape(mask,1,ny,nx);s.lut=[linspace(0,1,256)' zeros(256,2)];
s.positive_range=[0 25];s.opacity_bounds_percent=[3 10];s.opacity_max=.7;
s.atlas_AP_mm=.1;s.reference_depth_offsets_mm=[0 .2];s.rim_step_mm=.1;
s.rim_volumes=zeros(1,7,5,7,'single');s.rim_volumes(1,4,:,:)=25;
s.rim_coverage=true(7,5,7);
painted=fusiPublicationCoronalPlate(s);
s.rim_coverage(:)=false;
uncovered=fusiPublicationCoronalPlate(s);
t.verifyTrue(any(double(painted(:,:,1))-double(painted(:,:,3))>10,'all'));
t.verifyEqual(uncovered(:,:,1),uncovered(:,:,3));
end
