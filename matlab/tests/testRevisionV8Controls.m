function tests=testRevisionV8Controls
tests=functiontests(localfunctions);
end
function setupOnce(t)
root=fileparts(fileparts(mfilename('fullpath')));addpath(root);deConfUSIon_setup();
t.TestData.folder=fullfile(tempdir,['deConfUSIon_v8_tests_' datestr(now,'yyyymmdd_HHMMSS_FFF')]);mkdir(t.TestData.folder);
end
function testFilledOutlineScopeAndClipping(t)
v=[4 3;12 3;12 10;4 10];sz=[15 18 4];
[m,r]=fusiDrawnMaskVolume(sz,v,1:4,struct());
t.verifyEqual(m(:,:,1),m(:,:,4));t.verifyTrue(m(5,7,2));t.verifyFalse(m(2,7,2));t.verifyFalse(r.imagesResampled);
initial=true(sz);restriction=false(sz);restriction(:,1:8,:)=true;
o=struct('initialMask',initial,'restriction',restriction);one=fusiDrawnMaskVolume(sz,v,2,o);
t.verifyTrue(all(one(:,:,1),'all'));t.verifyFalse(any(one(:,9:end,2),'all'));
o.mode='erase';erased=fusiDrawnMaskVolume(sz,v,3,o);t.verifyFalse(erased(5,7,3));t.verifyTrue(erased(1,2,3));
end
function testInvalidOutlineAndValidSlices(t)
t.verifyError(@()fusiDrawnMaskVolume([10 10 2],[1 1;2 2],1,struct()),'deConfUSIon:OutlineVertices');
o=struct('validSlices',[true false]);m=fusiDrawnMaskVolume([10 10 2],[2 2;8 2;8 8;2 8],1:2,o);
t.verifyTrue(any(m(:,:,1),'all'));t.verifyFalse(any(m(:,:,2),'all'));
end
function testSourceTimeInterpolationAndUndefinedDvars(t)
clock=[0 1 2 4 7 8 9 11 13 16]';y=100+2*clock;y(5)=1000;I=reshape(repmat(y',4,1),2,2,10);
c=struct('method','Global Signal','scrubInterpolation','Linear','doTrim',false,'showProgress',false,'timeSeconds',clock,'thresholdMAD',2.5,'mask',true(2,2));
[out,s]=scrubbing(I,1,t.TestData.folder,'irregular',c);
t.verifyEqual(s.badIndices,5);t.verifyEqual(out(:,:,5),single(114*ones(2)),'AbsTol',1e-5);t.verifyEqual(s.finalVolumes,10);
for theme={'dark','white'}
    png=fullfile(s.qcFolder,theme{1},'before_after_scrubbing_qc.png');
    pdf=fullfile(s.qcFolder,theme{1},'before_after_scrubbing_qc.pdf');
    t.verifyTrue(isfile(pdf));
    t.verifyGreaterThan(size(imread(png),1),200);
end
c.method='DVARS';[~,s]=scrubbing(I,1,t.TestData.folder,'dvars',c);t.verifyTrue(isnan(s.metric(1)));t.verifyFalse(ismember(1,s.badIndices));
end
function testSecondsMinutesHoursEquivalent(t)
x=[0 30 60 1800];t.verifyEqual(gaTimeUnits('convert',x,'s','min'),x/60);
t.verifyEqual(gaTimeUnits('fromMinutes',gaTimeUnits('toMinutes',x,'h'),'h'),x,'AbsTol',1e-10);
t.verifyError(@()gaTimeUnits('convert',1,'frames','s'),'GroupAnalysis:TimeUnit');
end
function testGroupTraceAndBandsUseSelectedUnits(t)
f=figure('Visible','off');guard=onCleanup(@()close(f)); %#ok<NASGU>
ax=axes(f);R=struct('tMin',[0 .5 1]);R.group=struct('name','A','mean',[1 2 3],'sem',[.1 .2 .1],'n',2);R.groupNames={'A'};
S=struct('roiTimeUnit','s','tc_showSEM',true,'tc_timecourseView','Group mean','tc_errorBand','SEM');
GroupAnalysis_Common('drawROITimecourseCurves',ax,R,S,[.1 .5 .7],1,.2);
h=findobj(ax,'Tag','GroupROI_GroupMean');t.verifyEqual(h.XData,[0 30 60]);
S.roiTimeUnit='h';cla(ax);GroupAnalysis_Common('drawROITimecourseCurves',ax,R,S,[.1 .5 .7],1,.2);
h=findobj(ax,'Tag','GroupROI_GroupMean');t.verifyEqual(h.XData,[0 .5 1]/60,'AbsTol',1e-12);
end
function testMotionCanRetainEveryTemporalObservation(t)
[x,y]=meshgrid(1:12);image=single(exp(-((x-6).^2+(y-6).^2)/5));I=repmat(image,1,1,4);
o=struct('nsub',1,'regSmooth',1.3,'saveQC',false,'showQC',false,'showProgress',false);
r=imregdemons_preprocess(I,.4,o);t.verifyEqual(r.nVols,4);t.verifyEqual(r.TR,.4);t.verifySize(r.I,size(I));
o.nsub=1.5;t.verifyError(@()imregdemons_preprocess(I,.4,o),'imregdemons:BlockSize');
end
function testPcaInspectionDoesNotRemoveComponents(t)
clock=0:39;[x,y]=meshgrid(1:6);I=zeros(6,6,40,'single');
for k=1:40,I(:,:,k)=100+single(x*cos(clock(k)/7)+y*sin(clock(k)/3));end
o=struct('computeOnly',true,'captureComponents',true,'nCompMax',3,'basisMethod','exact','autoApply',true,'showProgress',false);
[out,s]=pca_denoise(I,t.TestData.folder,'inspect_only',o);
t.verifyEqual(out.I,I);t.verifyFalse(s.applied);t.verifySize(s.componentTimecourses,[40 2]);
t.verifySize(s.componentMaps,[6 6 1 2]);t.verifyEmpty(s.selectedComponents);
end
