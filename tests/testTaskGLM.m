function tests=testTaskGLM
tests=functiontests(localfunctions);
end
function setupOnce(t)
root=fileparts(fileparts(mfilename('fullpath')));addpath(root);deConfUSIon_setup();
t.TestData.root=root;
end
function testKnownTaskAndDriftSeparated(t)
clock=(0:.5:119.5)';o=struct('onsetsSec',[20 50 80],'durationsSec',10, ...
 'drift','polynomial','polyOrder',1,'baselineSec',[0 15]);
[X,d]=fusiGLMDesign(clock,o);b=[100;8;4];y=X*b;
[clean,s]=fusiGLM(y',clock,o);
t.verifyEqual(s.coefficients,b','AbsTol',1e-11);
expected=100+X(:,d.taskColumns)*4+mean(X(clock<15,2)*8);
t.verifyEqual(clean,expected','AbsTol',1e-11);
t.verifyEqual(mean(clean(clock<15)),mean(y(clock<15)),'AbsTol',1e-11);
t.verifyEmpty(s.contrasts.p);t.verifyEqual(s.clockSource,'explicit timestamps');
end
function testFIRAtIrregularTimesAndCensoring(t)
rng(103);clock=cumsum(.35+.2*rand(300,1));clock=clock-clock(1);
o=struct('onsetsSec',[20 50 80],'durationsSec',12,'taskBasis','fir', ...
 'firEdgesSec',0:4:20,'drift','dct','cutoffSec',70,'baselineSec',[0 15]);
o.keepSamples=true(300,1);o.keepSamples([4 55 100])=false;
[X,d]=fusiGLMDesign(clock,o);b=(1:size(X,2))';y=X*b;y(~o.keepSamples)=1e5;
[~,s]=fusiGLM(y',clock,o);
t.verifyEqual(s.coefficients,b','AbsTol',1e-10);
t.verifyEqual(s.residualDOF,nnz(o.keepSamples)-size(X,2));
t.verifyEqual(s.timeSeconds,clock);t.verifyFalse(s.canonicalHRFAssumed);
t.verifyEqual(numel(d.taskColumns),5);
end
function testContrastsMatchFitlm(t)
rng(13);clock=(0:149)';o=struct('onsetsSec',[20 60 100],'durationsSec',15, ...
 'drift','polynomial','polyOrder',1,'baselineSec',[0 15],'contrasts',1);
[X,d]=fusiGLMDesign(clock,o);y=X*[20;2;3]+.3*randn(150,1);
[~,s]=fusiGLM(y',clock,o);model=fitlm(X(:,2:end),y);
j=d.taskColumns;t.verifyEqual(s.contrasts.effect,model.Coefficients.Estimate(j),'AbsTol',1e-11);
t.verifyEqual(s.contrasts.t,model.Coefficients.tStat(j),'AbsTol',1e-10);
t.verifyEqual(s.contrasts.p,model.Coefficients.pValue(j),'AbsTol',1e-12);
end
function testMovieShapeMaskAndUntouchedBackground(t)
clock=(0:79)';o=struct('onsetsSec',[15 45],'durationsSec',8,'baselineSec',[0 10]);
[X,~]=fusiGLMDesign(clock,o);y=X*[100;4;2];I=repmat(reshape(single(y),1,1,1,80),3,4,2,1);
mask=false(3,4,2);mask(2,2,1)=true;o.mask=mask;
[out,s]=Drift('taskglm',I,clock,o);
t.verifySize(out,size(I));t.verifyClass(out,'single');t.verifyEqual(out(1,1,2,:),I(1,1,2,:));
t.verifyEqual(nnz(s.eligibleMask),1);t.verifyEqual(s.taskCoefficients(mask(:)),2,'AbsTol',1e-5);
end
function testInvalidDesignAndClockFailClearly(t)
clock=(0:49)';o=struct('onsetsSec',200,'durationsSec',5);
t.verifyError(@()fusiGLMDesign(clock,o),'deConfUSIon:GLMRank');
o.onsetsSec=10;o.nuisance=ones(50,1);
t.verifyError(@()fusiGLMDesign(clock,o),'deConfUSIon:GLMRank');
t.verifyError(@()fusiGLMDesign([clock(1:10);clock(10:end)],o),'deConfUSIon:GLMTime');
o=struct('onsetsSec',10,'durationsSec',5);t.verifyError(@()fusiGLM(ones(2,50),clock(1:40),o),'deConfUSIon:GLMTime');
end
function testClockMetadataNeverResized(t)
d=struct('I',zeros(2,3,10),'TR',1,'meta',struct('rawMetadata',struct( ...
 'sourceTimestamps',(0:19)','timestampScaleToSeconds',.1)));
[clock,~]=fusiGLMTimeFromData(d);t.verifyEmpty(clock);
d.meta.rawMetadata.sourceTimestamps=(0:9)';[clock,~]=fusiGLMTimeFromData(d);t.verifyEqual(clock,(0:.1:.9)','AbsTol',1e-12);
end
