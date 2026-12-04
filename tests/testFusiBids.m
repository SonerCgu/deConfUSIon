function tests=testFusiBids
tests=functiontests(localfunctions);
end
function setupOnce(t)
root=fileparts(fileparts(mfilename('fullpath')));addpath(root);deConfUSIon_setup();
t.TestData.root=root;
end
function setup(t)
t.TestData.work=tempname;mkdir(t.TestData.work);
t.TestData.data=struct('I',reshape(single(1:5*7*3*8),5,7,3,8),'TR',.4,'tsec',(0:7)*.4);
t.TestData.options=struct('sub','01','task','rest','run','01','Species','mus musculus', ...
 'VoxelToScanner',[.2 0 0 3;0 0 .3 4;0 .1 0 5;0 0 0 1]);
end
function teardown(t)
p=t.TestData.work;[~,a]=fileattrib(p);[~,b]=fileattrib(tempdir);
assert(startsWith(a.Name,[b.Name filesep],'IgnoreCase',true));rmdir(p,'s');
end
function testRawRoundTripAndGeometry(t)
r=export(t,'raw');[d,m]=loadFUSIData(r.file,[]);
t.verifyEqual(d.I,t.TestData.data.I);t.verifyEqual(d.TR,.4,'AbsTol',1e-6);
t.verifyEqual(d.tsec,(0:7)*.4,'AbsTol',1e-6);t.verifyTrue(d.regularSampling);
t.verifyEqual(d.voxelSize,[.1 .2 .3],'AbsTol',1e-6);t.verifyEqual(lower(d.voxelSizeUnit),'millimeter');
t.verifyTrue(contains(m.rawMetadata.probeTypeAutoDetected,'fUSI-BIDS'));
ni=niftiinfo(r.file);t.verifyEqual(ni.raw.qform_code,1);t.verifyEqual(ni.raw.sform_code,1);
t.verifyEqual(ni.Transform.T',t.TestData.options.VoxelToScanner,'AbsTol',1e-5);
t.verifyEqual(fusiBidsCatalog(r.datasetRoot),{r.file});
end
function testSinglePlaneAndStaticAngio(t)
d=t.TestData.data;d.I=d.I(:,:,1,:);d.I=reshape(d.I,5,7,8);
r=fusiBidsExport(d,struct(),fullfile(t.TestData.work,'plane'),t.TestData.options);
loaded=loadFUSIData(r.file,[]);t.verifyEqual(loaded.I,d.I);
o=t.TestData.options;o.Datatype='angio';o=rmfield(o,'task');d.I=reshape(single(1:105),5,7,3);
r=fusiBidsExport(d,struct(),fullfile(t.TestData.work,'angio'),o);
b=fusiBidsRead(r.file);t.verifyEqual(b.datatype,'angio');t.verifyEmpty(b.timing.tsec);
t.verifyError(@()loadFUSIData(r.file,[]),'deConfUSIon:StaticNifti');
end
function testInheritanceAndUnknownMetadata(t)
r=export(t,'inherit');file=regexprep(r.file,'\.nii.gz$','.json');
m=jsondecode(fileread(file));m=rmfield(m,'RepetitionTime');m.CustomLabField=struct('arousal','awake');write(file,m);
write(fullfile(r.datasetRoot,'task-rest_pwd.json'),struct('RepetitionTime',.4,'Manufacturer','root vendor'));
b=fusiBidsRead(r.file);t.verifyEqual(b.metadata.Manufacturer,'root vendor');
t.verifyEqual(b.metadata.CustomLabField.arousal,'awake');t.verifyNumElements(b.sidecarFiles,2);
write(fullfile(fileparts(file),'task-rest_pwd.json'),struct('Manufacturer','ambiguous'));
t.verifyError(@()fusiBidsRead(r.file),'deConfUSIon:BidsInheritance');
end
function testEventsPrecisionAndMissingValues(t)
o=t.TestData.options;o.Events=table([0;1.234567890123;NaN],[.5;0;NaN], ...
 ["PACAP";"vehicle";"unknown"],'VariableNames',{'onset','duration','trial_type'});
o.EventsMetadata=struct('trial_type',struct('Description','Infusion identity'));
r=fusiBidsExport(t.TestData.data,struct(),fullfile(t.TestData.work,'events'),o);
b=fusiBidsRead(r.file);t.verifyEqual(b.events.onset,o.Events.onset,'AbsTol',1e-12);
t.verifyEqual(b.eventsMetadata.trial_type.Description,'Infusion identity');
t.verifyTrue(contains(fileread(b.eventsFile),'n/a'));t.verifyFalse(contains(fileread(b.eventsFile),'NaN'));
end
function testIrregularTimeAndExplicitResample(t)
d=t.TestData.data;d.tsec=[0 .4 .9 1.3 1.7 2.1 2.5 3];
o=t.TestData.options;o.Metadata=struct('FrameAcquisitionDuration',.2);
r=fusiBidsExport(d,struct(),fullfile(t.TestData.work,'irregular'),o);d=loadFUSIData(r.file,[]);
t.verifyEqual(d.tsec,[0 .4 .9 1.3 1.7 2.1 2.5 3],'AbsTol',1e-12);t.verifyFalse(d.regularSampling);
t.verifyError(@()fusiBidsRequireUniform(d),'deConfUSIon:BidsIrregularAnalysis');
before=d;out=fusiBidsResample(d,.4);t.verifyEqual(d,before);t.verifyEqual(out.tsec,0:.4:2.8,'AbsTol',1e-12);
expected=single(interp1(d.tsec,double(squeeze(d.I(2,3,1,:))),out.tsec));
t.verifyEqual(reshape(out.I(2,3,1,:),1,[]),expected,'AbsTol',1e-4);fusiBidsRequireUniform(out);
t.verifyTrue(out.bids.isDerivative);t.verifyError(@()fusiBidsConfirmTiming(d,.6),'deConfUSIon:BidsTimingOverride');
t.verifyError(@()fusiBidsResample(d,1),'deConfUSIon:BidsResample');
end
function testTimingValidation(t)
r=export(t,'timing');f=regexprep(r.file,'\.nii.gz$','.json');m=jsondecode(fileread(f));
m.VolumeTiming=(0:7)*.4;write(f,m);t.verifyError(@()fusiBidsRead(r.file),'deConfUSIon:BidsTiming');
m=rmfield(m,'VolumeTiming');m.RepetitionTime=.8;write(f,m);
t.verifyError(@()fusiBidsRead(r.file),'deConfUSIon:BidsTiming');
m.RepetitionTime=.4;m.SliceTiming=[0 .1];write(f,m);
t.verifyError(@()fusiBidsRead(r.file),'deConfUSIon:BidsTiming');
end
function testSourceVolumeTimingOriginAndSeparateTransforms(t)
r=export(t,'source');f=regexprep(r.file,'\.nii.gz$','.json');m=jsondecode(fileread(f));
m=rmfield(m,'RepetitionTime');m.VolumeTiming=3+(0:7)*.4;m.FrameAcquisitionDuration=.2;write(f,m);
header=niftiinfo(r.file);header.raw.sform_code=4;header.raw.srow_x(4)=42;
V=readFMRINifti(r.file);file=fullfile(fileparts(r.file),'rewritten.nii.gz');fusiBidsWriteNifti(V,file,.4,header);
ni=niftiinfo(file);t.verifyEqual(ni.raw.qform_code,1);t.verifyEqual(ni.raw.sform_code,4);
t.verifyEqual(ni.raw.qoffset_x,3,'AbsTol',1e-6);t.verifyEqual(ni.raw.srow_x(4),42,'AbsTol',1e-6);
d=loadFUSIData(r.file,[]);options=t.TestData.options;out=fusiBidsExport(d,struct(),fullfile(t.TestData.work,'preserve'),options);
b=fusiBidsRead(out.file);t.verifyEqual(b.metadata.VolumeTiming(:)',m.VolumeTiming,'AbsTol',1e-12);t.verifyFalse(isfield(b.metadata,'RepetitionTime'));
end
function testSparseChunksStaySeparateAndProtected(t)
o=t.TestData.options;o.chunk='01';o.Metadata=struct('DelayAfterTrigger',0);
root=fullfile(t.TestData.work,'chunks');a=fusiBidsExport(t.TestData.data,struct(),root,o);
o.chunk='02';o.VoxelToScanner(2,4)=7;b=fusiBidsExport(t.TestData.data,struct(),root,o);
d=loadFUSIData(a.file,[]);t.verifyEqual(d.I,t.TestData.data.I);t.verifyNumElements(d.bids.chunkFiles,2);
ni=niftiinfo(b.file);t.verifyEqual(ni.raw.qoffset_y,7,'AbsTol',1e-6);
before=fileread(fullfile(root,'participants.tsv'));bytes=dir(a.file);
t.verifyError(@()fusiBidsExport(t.TestData.data,struct(),root,o),'deConfUSIon:BidsExists');
t.verifyEqual(fileread(fullfile(root,'participants.tsv')),before);after=dir(a.file);t.verifyEqual(after.bytes,bytes.bytes);
end
function testProcessedAndPSCExport(t)
d=t.TestData.data;d.preprocessing='PC1_imreg50';d.pcaStats=struct('selectedComponents',1);
o=t.TestData.options;o.Derivative=false;
t.verifyError(@()fusiBidsExport(d,struct(),fullfile(t.TestData.work,'bad'),o),'deConfUSIon:BidsRaw');
o=rmfield(o,'Derivative');r=fusiBidsExport(d,struct(),fullfile(t.TestData.work,'processed'),o);
b=fusiBidsRead(r.file);t.verifyTrue(b.isDerivative);t.verifyTrue(isfield(b.metadata,'DeconfusionProcessing'));
t.verifyEqual(b.metadata.DeconfusionProcessing.Dataset.preprocessing,'PC1_imreg50');
d.I=d.I-500;d.inputIsPSC=true;o.SignalType='PercentSignalChange';
r=fusiBidsExport(d,struct(),fullfile(t.TestData.work,'psc'),o);[loaded,meta]=loadFUSIData(r.file,[]);
t.verifyEqual(loaded.I,d.I);t.verifyTrue(loaded.inputIsPSC);t.verifyTrue(meta.inputIsPSC);
end
function testBidsMATMetadataRoundTrip(t)
d=t.TestData.data;d.tsec=[0 .4 .9 1.3 1.7 2.1 2.5 3];o=t.TestData.options;o.Metadata=struct('FrameAcquisitionDuration',.2);
r=fusiBidsExport(d,struct(),fullfile(t.TestData.work,'raw'),o);newData=loadFUSIData(r.file,[]);
file=fullfile(t.TestData.work,'saved.mat');save(file,'newData','-v7.3');loaded=loadFUSIData(file,[]);
t.verifyEqual(loaded.I,newData.I);t.verifyEqual(loaded.tsec,newData.tsec);t.verifyFalse(loaded.regularSampling);
t.verifyEqual(loaded.bids.metadata,newData.bids.metadata);
end
function testGeometryRequiredAndNoSourceEdits(t)
o=rmfield(t.TestData.options,'VoxelToScanner');root=fullfile(t.TestData.work,'missing');
t.verifyError(@()fusiBidsExport(t.TestData.data,struct(),root,o),'deConfUSIon:BidsGeometry');t.verifyFalse(isfolder(root));
r=export(t,'raw');P=fusiResolveAnalysisFolder(r.file);
t.verifyFalse(startsWith(P.datasetFolder,[r.datasetRoot filesep],'IgnoreCase',true));
end
function testStudioMenuAndBidsLoad(t)
r=export(t,'studio');visible=get(0,'DefaultFigureVisible');set(0,'DefaultFigureVisible','off');
owned=onCleanup(@()restore(visible)); %#ok<NASGU>
runtime=fullfile(t.TestData.work,'runtime');mkdir(runtime);addpath(runtime);c=onCleanup(@()rmpath(runtime)); %#ok<NASGU>
file=fullfile(runtime,'fusi_studio_runtime.m');fid=fopen(file,'w');fprintf(fid,'%s\n%s',fusi_studio_GUI('source'),fusi_studio_callback('source'));fclose(fid);
clear fusi_studio_runtime;fusi_studio_runtime;
fig=getappdata(0,'deConfUSIonMainFigure');closeFig=onCleanup(@()delete(fig)); %#ok<NASGU>
t.verifyNotEmpty(findobj(fig,'Tag','FUSIBidsMenu'));
load=getappdata(fig,'FUSIBidsLoadDataset');load(r.file,struct('TR',.4,'datasetFolder',fullfile(t.TestData.work,'analysis')));
s=guidata(fig);t.verifyTrue(s.isLoaded);t.verifyEqual(s.datasets.raw.I,t.TestData.data.I);
t.verifyEqual(s.datasets.raw.TR,.4,'AbsTol',1e-6);t.verifyTrue(isfield(s.datasets.raw,'bids'));
% Failed timing validation must roll back the real Studio transaction.
before=s.datasets;beforeFigures=findall(0,'Type','figure');f=regexprep(r.file,'\.nii.gz$','.json');m=jsondecode(fileread(f));m.RepetitionTime=.8;write(f,m);
load(r.file,struct('TR',.4,'datasetFolder',fullfile(t.TestData.work,'analysis')));
s=guidata(fig);t.verifyEqual(s.datasets,before);
dialogs=setdiff(findall(0,'Type','figure'),beforeFigures);delete(dialogs);
end
function r=export(t,name)
r=fusiBidsExport(t.TestData.data,struct(),fullfile(t.TestData.work,name),t.TestData.options);
end
function write(file,m),fid=fopen(file,'w');fprintf(fid,'%s',jsonencode(m));fclose(fid);end
function restore(visible),set(0,'DefaultFigureVisible',visible);end
