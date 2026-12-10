function tests=testReleaseQC
tests=functiontests(localfunctions);
end

function setupOnce(t)
root=fileparts(fileparts(mfilename('fullpath')));
addpath(root); deConfUSIon_setup;
t.TestData.recording=fullfile(fileparts(root),'examples','synthetic_scan1.mat');
end

function testSharedExampleThroughRecordingLoader(t)
[data,~]=loadFUSIData(t.TestData.recording,[]);
t.verifySize(data.I,[24 30 3 80]);
t.verifyEqual(double(data.TR),.5,'AbsTol',1e-10);
[~,~,~,flag]=fusiFrameQCLimits(fusiFrameSignal(data.I),3,'both');
t.verifyEqual(find(flag),31);
end

function testShortAndConstantPcaExports(t)
root=t.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture).Folder;
data=struct('I',single(ones(4,5,4)),'TR',.5);
opts=struct('frequency',false,'spatial',false,'temporal',false,'motion',false, ...
    'stability',false,'framerate',false,'cnr',false,'commonmode',false, ...
    'outlierframes',false,'reliability',false,'burst',false,'pca',true, ...
    'maxVoxPCA',1,'datasetTag','constant');
for hasVariation=[false true]
    if hasVariation
        data.I(:,:,3)=3;
        opts.datasetTag='single_voxel';
    end
    folder=qc_fusi(data,struct(),root,opts);
    stats=load(fullfile(folder,'mat','qc_pca.mat'));
    t.verifyEqual(stats.nComp,double(hasVariation));
    for theme={'dark','white'}
        png=imread(fullfile(folder,theme{1},'QC_pca_variance.png'));
        t.verifyGreaterThan(size(png,1),50);
    end
end
end

function testFilteringReportsUnwritablePlotDirectory(t)
root=t.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture).Folder;
folder=fusiQCFolder(root,'Filtering','blocked'); mkdir(folder);
fid=fopen(fullfile(folder,'dark'),'w'); fclose(fid);
input=rand(8,7,48,'single');
opts=struct('type','low','FcHigh',.2,'order',2,'saveQC',true,'tag','blocked','showProgress',false);
[out,stats]=filtering(input,.5,root,opts);
t.verifySize(out,size(input));
t.verifyNumElements(stats.qcErrors,3);
t.verifyEmpty(stats.qcFolder);
end

function testPcaAndTemporalReportsUseOperationFolders(t)
fixture=t.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
data=load(t.TestData.recording,'I','TR','tsec');
opts=struct('nCompMax',3,'autoApply',true,'autoSelect',1,'basisMethod','exact','showProgress',false);
[out,stats]=pca_denoise(data,fixture.Folder,'example',opts);
t.verifyTrue(stats.applied);
t.verifySize(out.I,size(data.I));
t.verifyTrue(isfile(stats.qcFile),stats.qcError);
[reduced,timing]=temporalsmoothing(data.I,data.TR,1.5,struct('mode','block','blockMethod','mean'));
[png,problem]=fusiSaveStageTraceQC(fixture.Folder,'TemporalInterpolation','example',data,reduced, ...
    data.TR,timing.nVolsOut,timing.winVol,[]);
t.verifyTrue(isfile(png),problem);
for operation={'PCA','TemporalInterpolation'}
    folder=fusiQCFolder(fixture.Folder,operation{1},'example');
    for theme={'dark','white'}
        t.verifyGreaterThan(size(imread(fullfile(folder,theme{1},'QC_before_after.png')),1),100);
    end
end
end

function testApplyFromNewlyDrawnIcaGrid(t)
fixture=t.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
data=load(t.TestData.recording,'I','TR','tsec');
opts=struct('nCompMax',3,'maxDisplayPoints',60);
click=timer('ExecutionMode','fixedSpacing','Period',.2,'TimerFcn',@applyFirstComponent);
t.addTeardown(@()delete(click));
start(click);
[out,stats]=ica_denoise(data,fixture.Folder,'interactive',opts);
t.verifyTrue(stats.applied);
t.verifyEqual(stats.selectedComponents,1);
t.verifySize(out.I,size(data.I));
t.verifyTrue(isfile(stats.qcFile),stats.qcError);
t.verifyTrue(isfile(fullfile(fusiQCFolder(fixture.Folder,'ICA','interactive'),'dark','QC_before_after.png')));

    function applyFirstComponent(clock,~)
        buttons=findall(groot,'Type','uicontrol','String','Apply & Close');
        for button=buttons(:)'
            fig=ancestor(button,'figure');
            if ~startsWith(fig.Name,'ICA'),continue;end
            labels=findall(fig,'Type','text');
            for label=labels(:)'
                if ischar(label.String) && startsWith(label.String,'IC1 ')
                    stop(clock);
                    ax=ancestor(label,'axes');
                    feval(ax.ButtonDownFcn,ax,[]);feval(button.Callback,button,[]);
                    return;
                end
            end
            if clock.TasksExecuted>=150,stop(clock);close(fig);end
        end
    end
end
