function tests=testNativeLateralityAndGroupSpread
% Exercise the live interfaces and physical-size group export.
tests=functiontests(localfunctions);
end

function setupOnce(t)
root=fileparts(fileparts(mfilename('fullpath'))); addpath(root); deConfUSIon_setup();
visible=get(groot,'DefaultFigureVisible');set(groot,'DefaultFigureVisible','off');
t.addTeardown(@()set(groot,'DefaultFigureVisible',visible));
end

function setup(t)
f=t.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
t.TestData.work=f.Folder;
end

function testRecordingMenuNeverFlipsViewerData(t)
[ny,nx,nz,nt]=deal(20,24,4,80);
[y,x,z,time]=ndgrid(1:ny,1:nx,1:nz,1:nt);
I=single(30+y+2*x+3*z+.1*time.*(1+x/nx));
source=fullfile(t.TestData.work,'scan.mat');save(source,'I');
meta=struct('loadedFile',source,'exportPath',t.TestData.work);
live=fUSI_Live_Studio(I,1,meta,'Laterality test'); own(t,live);
baseline=struct('start',0,'end',10,'sigStart',40,'sigEnd',60,'mode','sec');
mask=false(ny,nx,nz);mask(3:15,2:8,:)=true;
scm=SCM_gui(I,mean(I,4),1,meta,baseline,nt,[],[],10,60,mask,true);
own(t,scm);
m=getMenu(live);q=getMenu(scm);t.assertNotEmpty(m);t.assertNotEmpty(q);
key=getappdata(m,'RecordingKey');t.assertNotEmpty(key);
t.verifyEqual(key,getappdata(q,'RecordingKey'));t.addTeardown(@()forget(key));
t.verifyEqual(getappdata(live,'FUSINativeColumnOneSide'),'unverified');
chooseROI=getappdata(live,'FUSISelectDisplayROI');chooseROI(6,11,4);
readLive=getappdata(live,'FUSILiveDisplay');readSCM=getappdata(scm,'FUSIUnderlayData');
originalLive=readLive();originalSCM=readSCM();
frameAxes=findall(live,'Type','axes');axisDirections=get(frameAxes,'XDir');
traces=findall(live,'Type','line');tracesBefore=get(traces,'YData');
choose(m,'RIGHT');t.verifyEqual(getappdata(scm,'FUSINativeColumnOneSide'),'right');
choose(q,'LEFT');t.verifyEqual(getappdata(live,'FUSINativeColumnOneSide'),'left');
t.verifyEqual(readLive(),originalLive);after=readSCM();
for name={'PSC','underlay','mask','roiDefinitions','imageGeometry','displayRGB'}
    t.verifyEqual(after.(name{1}),originalSCM.(name{1}));
end
t.verifyEqual(get(frameAxes,'XDir'),axisDirections);
t.verifyEqual(get(traces,'YData'),tracesBefore);
folder=fullfile(t.TestData.work,'second');mkdir(folder);
other=fullfile(folder,'scan.mat');save(other,'I');meta.loadedFile=other;
otherLive=fUSI_Live_Studio(I,1,meta,'Other recording');own(t,otherLive);
t.verifyNotEqual(getappdata(getMenu(otherLive),'RecordingKey'),key);
t.verifyEqual(getappdata(otherLive,'FUSINativeColumnOneSide'),'unverified');
close(live);meta.loadedFile=source;
reopened=fUSI_Live_Studio(I,1,meta,'Reopened');own(t,reopened);
t.verifyEqual(getappdata(reopened,'FUSINativeColumnOneSide'),'left');
choose(getMenu(reopened),'unverified');
t.verifyEqual(getappdata(scm,'FUSINativeColumnOneSide'),'unverified');
t.verifyEqual(load(source,'I').I,I);
end

function testLegacyInputsAndInMemoryAnnotation(t)
movie=single(reshape(1:20*24*80,20,24,80));baseline=struct('start',0,'end',10,'sigStart',40,'sigEnd',60,'mode','sec');
f=fUSI_Live_Studio(movie,1);own(t,f);t.verifyEmpty(getMenu(f));
s=SCM_gui(movie,mean(movie,3),1,struct('exportPath',t.TestData.work),baseline,80);
own(t,s);t.verifyEmpty(getMenu(s));
volume=repmat(reshape(movie,20,24,1,80),1,1,4,1);
meta=struct('loadedFile',["bad1","bad2"],'nativeColumnOneSide','RIGHT');
v=fUSI_Live_Studio(volume,1,meta,'In memory');own(t,v);
t.verifyEqual(getappdata(v,'FUSINativeColumnOneSide'),'right');t.verifyEmpty(getappdata(getMenu(v),'RecordingKey'));
meta.nativeColumnOneSide=string(missing);invalid=fUSI_Live_Studio(volume,1,meta,'Unknown');
own(t,invalid);t.verifyEqual(getappdata(invalid,'FUSINativeColumnOneSide'),'unverified');
choose(getMenu(v),'LEFT');t.verifyEqual(getappdata(invalid,'FUSINativeColumnOneSide'),'unverified');
end

function testTiedSubjectsAndPublicationExport(t)
folder=t.TestData.work;n=80;f=GroupAnalysis('startDir',folder);own(t,f);
S=guidata(f);groups={'A','B'};rows=cell(2*n,9);
for g=1:2
    file=fullfile(folder,[groups{g} '.txt']);
    minutes=(0:.25:20)';values=g+.01*sin(minutes);
    fid=fopen(file,'w');fprintf(fid,'# PSC_REBASED: 1\n# columns: time_sec time_min PSC\n');
    fprintf(fid,'%.8g %.8g %.12g\n',[60*minutes minutes values]');fclose(fid);
    for k=1:n
        id=sprintf('Mouse%d',1000+k);
        rows((g-1)*n+k,:)={true,id,groups{g},'Awake',id,'',file,'','Ready'};
    end
end
S.subj=rows;guidata(f,S);
buttons=S.hPrevConnectAnimals;buttons.Value=0;invoke(buttons);
R=getappdata(S.ax2,'GroupROIResult');t.assertNotEmpty(R);
t.verifyEqual(R.metricVals(1:n),repmat(R.metricVals(1),n,1));t.verifyEmpty(findall(S.ax2,'Tag','GA_ROI_ANIMAL_PAIR'));
verifyPoints(t,S.ax2,n,false);
buttons.Value=1;invoke(buttons);paired=getappdata(S.ax2,'GroupROIResult');
t.verifyEqual(paired.metricVals,R.metricVals);verifyPoints(t,S.ax2,n,true);
% Exercise the group's actual modal preview and export callback. Only the
% OS directory chooser is replaced; outputs go to this test's private folder.
picker=fullfile(folder,'picker');mkdir(picker);fid=fopen(fullfile(picker,'uigetdir.m'),'w');
fprintf(fid,'function out=uigetdir(varargin)\nout=''%s'';\nend\n',strrep(folder,'''',''''''));fclose(fid);
t.applyFixture(matlab.unittest.fixtures.PathFixture(picker));
reviewed=false;failure='';started=tic;
clock=timer('ExecutionMode','fixedSpacing','Period',.4,'TimerFcn',@review);
t.addTeardown(@()delete(clock));start(clock);
invoke(S.hPrevExportBot);stop(clock);t.assertEmpty(failure);t.assertTrue(reviewed);
png=dir(fullfile(folder,'ROIPreview_Bottom_*.png'));pdf=dir(fullfile(folder,'ROIPreview_Bottom_*.pdf'));
t.assertNumElements(png,1);t.assertNumElements(pdf,1);
info=imfinfo(fullfile(folder,png.name));t.verifyGreaterThan(info.Width,900);t.verifyGreaterThan(pdf.bytes,1000);
    function review(~,~)
        dialog=findall(groot,'Tag','GA_TitrationExportDialog');
        if isempty(dialog),return;end
        apply=findall(dialog,'Tag','GA_TitrationExportApply');
        ax=findall(dialog,'Tag','GA_TitrationPublicationAxes');
        if ~isempty(ax)&&strcmp(dialog.WindowStyle,'modal')&&strcmp(apply.Enable,'on')
            try
                verifyPoints(t,ax,n,true);
                format=findall(dialog,'Tag','GA_TitrationExportFormat');format.Value=3;
                reviewed=true;invoke(apply);
            catch err
                failure=getReport(err,'basic','hyperlinks','off');
                invoke(findall(dialog,'Tag','GA_TitrationExportCancel'));
            end
        elseif toc(started)>90
            status=findall(dialog,'Tag','GA_TitrationExportStatus');
            failure=string(status.String);invoke(findall(dialog,'Tag','GA_TitrationExportCancel'));
        end
    end
end

function testIndependentRowsAndMissingValues(t)
f=figure('Visible','off');own(t,f);ax=axes(f);
groups={'A','B'};T=cell(8,9);
T(:,2)=arrayfun(@(i)sprintf('Mouse%d',i),1:8,'UniformOutput',false)';
T(:,3)=[repmat(groups(1),4,1);repmat(groups(2),4,1)];
R=struct('mode','ROI Timecourse','subjTable',{T},'metricVals',[2;2;2;NaN;3;3;3;4], ...
    'groupNames',{groups},'groupDisplayNames',{groups});
S=struct('lastROI',R,'previewConnectAnimals',true);
GroupAnalysis_Common('exportOnePreview',ax,2,S,'Light');
t.verifyEmpty(findall(ax,'Tag','GA_ROI_ANIMAL_PAIR'));
h=findall(ax,'Tag','GA_ROI_Animals');t.assertNumElements(h,2);
xs=arrayfun(@(q)q.XData(:),h,'UniformOutput',false);
ys=arrayfun(@(q)q.YData(:),h,'UniformOutput',false);
t.verifyNumElements(unique(vertcat(xs{:})),7);
t.verifyEqual(sort(vertcat(ys{:})),[2;2;2;3;3;3;4]);
renderer=@(parent,opt)gaGroupPublication('render',parent, ...
    @(target,theme)GroupAnalysis_Common('exportOnePreview',target,2,S,theme),opt);
options=struct('preset',1,'preview',false,'theme','Light','showLegend',false,'format','Both');
paths=gaPublicationExport(fullfile(t.TestData.work,'independent'),renderer,options);
t.verifyEqual(numel(paths),2);t.verifyTrue(all(isfile(paths)));
end

function verifyPoints(t,ax,n,paired)
h=findall(ax,'Tag','GA_ROI_Animals');t.assertNumElements(h,2*n);
xy=[arrayfun(@(q)q.XData,h),arrayfun(@(q)q.YData,h)];
box=getpixelposition(ax,true);ppi=get(groot,'ScreenPixelsPerInch');
for g=1:2
    idx=round(xy(:,1))==g;x=sort(xy(idx,1));
    t.verifyNumElements(unique(x),n);
    spacing=min(diff(x))*box(3)/diff(xlim(ax))*72/ppi;
    diameter=arrayfun(@(q)sqrt(q.SizeData)+q.LineWidth,h(idx));
    t.verifyLessThanOrEqual(max(diameter),spacing*(1+1e-8));
end
pairs=findall(ax,'Tag','GA_ROI_ANIMAL_PAIR');
means=findall(ax,'Tag','GA_ROI_Mean');
for k=1:numel(means)
    segments=means(k).XData;group=round(segments(1));
    t.verifyTrue(any(isnan(segments)));
    t.verifyGreaterThan(min(abs(segments(isfinite(segments))-group)),.25);
end
if ~paired,t.verifyEmpty(pairs);return;end
t.verifyNumElements(pairs,n);
for k=1:numel(pairs)
    ends=[pairs(k).XData(:),pairs(k).YData(:)];
    t.verifyTrue(all(ismember(ends,xy,'rows')));
end
end

function m=getMenu(f),m=findall(f,'Type','uimenu','Tag','FUSINativeLaterality');end
function choose(m,side)
items=findall(m,'Type','uimenu','-regexp','Label',['(is anatomical |laterality )' side '$']);
assert(isscalar(items));invoke(items);
end
function invoke(h),callback=get(h,'Callback');callback(h,[]);drawnow;end
function own(t,f),t.addTeardown(@()discard(f));end
function discard(f),if isgraphics(f),close(f);end,end
function forget(key),if ispref('deConfUSIonNativeLaterality',key),rmpref('deConfUSIonNativeLaterality',key);end,end
