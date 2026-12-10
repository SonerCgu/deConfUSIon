function out=fusiSaveFrameQCComparison(folder,t,values,k,direction,clean,scrub)
% Publish a complete before/after motion QC report as PNG, PDF and CSV.
if nargin<4,k=3;end
if nargin<5,direction='both';end
t=double(t(:)); values=double(values(:));
stem='before_after_frame_qc';
limits=[];
if nargin<7
    [med,lo,hi,flag]=fusiFrameQCLimits(values,k,direction);
    limits=[lo hi];
    if nargin<6
        good=isfinite(values)&~flag;
        assert(nnz(good)>=2,'deConfUSIon:FrameQC','Keep at least two finite frames.');
        clean=values;
        retained=find(good);
        query=max(min(find(flag),retained(end)),retained(1));
        clean(flag)=interp1(retained,values(good),query,'linear');
    end
    scrub=[];
else
    [med,~,~,~]=fusiFrameQCLimits(values);
    flag=logical(scrub.flagged(:));
    stem='before_after_scrubbing_qc';
end
t=t-t(1);
out=[t values./(med+eps) double(clean(:))./(med+eps) double(flag)];
parent=fileparts(folder);
if isempty(parent),parent=pwd;folder=fullfile(parent,folder);end
if ~isfolder(parent),mkdir(parent);end
stage=tempname(parent);
mkdir(stage);
guard=onCleanup(@()removeStage(stage)); %#ok<NASGU>
csv='frame_qc.csv';
writeTrace(fullfile(stage,csv),out);
for theme={'dark','white'}
    dest=fullfile(stage,theme{1});
    mkdir(dest);
    renderReport(dest,theme{1},stem,out,limits,scrub);
end
if isfolder(folder)
    % Explicit rerenders can update an existing report after every file is ready.
    moveChecked(fullfile(stage,csv),fullfile(folder,csv));
    for theme={'dark','white'}
        dest=fullfile(folder,theme{1});
        if ~isfolder(dest),mkdir(dest);end
        for ext={'.png','.pdf'}
            name=[stem ext{1}];
            moveChecked(fullfile(stage,theme{1},name),fullfile(dest,name));
        end
    end
else
    moveChecked(stage,folder);
end
end

function writeTrace(path,out)
file=fopen(path,'w');
assert(file>=0,'deConfUSIon:FrameQC','Could not write frame_qc.csv.');
guard=onCleanup(@()fclose(file)); %#ok<NASGU>
fprintf(file,'time_s,original_normalized,scrubbed_normalized,flagged\n');
fprintf(file,'%.17g,%.17g,%.17g,%d\n',out');
end

function renderReport(dest,theme,stem,out,limits,scrub)
if strcmp(theme,'dark')
    c=[16 21 28;239 244 249;124 146 165;113 201 252;104 225 170;255 130 118]/255;
else
    c=[255 255 255;22 38 56;129 147 163;19 107 156;20 117 83;190 67 59]/255;
end
hasDetector=~isempty(scrub);
height=400+160*hasDetector;
fig=figure('Visible','off','Color',c(1,:),'InvertHardcopy','off','Position',[40 40 1080 height]);
closeFig=onCleanup(@()delete(fig)); %#ok<NASGU>
t=out(:,1)/60;
flag=logical(out(:,4));
values=[reshape(out(:,2:3),[],1);limits(:)];
values=values(isfinite(values));
range=[0 1];
if ~isempty(values),range=[min(values) max(values)];end
logScale=range(1)>0&&range(2)/range(1)>30;
rows=[.60 .16];panel=.275;
if hasDetector, rows=[.41 .105];panel=.212;end
labels={sprintf('Before  |  %d of %d volumes flagged',nnz(flag),numel(flag)), ...
    'After  |  flagged volumes interpolated'};
signalLabel='Normalized Doppler intensity';
if hasDetector,signalLabel='Normalized masked Doppler';end
if logScale,signalLabel=[signalLabel ' (log scale)'];end
for i=1:2
    ax=makeAxes(fig,[.095 rows(i) .878 panel],c,t);
    plot(ax,t,out(:,i+1),'Color',c(i+3,:),'LineWidth',1.05);
    for bound=limits
        plot(ax,[0 t(end)],[bound bound],'--','Color',c(6,:),'LineWidth',.7);
    end
    if i==1,scatter(ax,t(flag),out(flag,2),7,c(6,:),'filled');end
    if logScale
        delta=range.*[1/1.055 1.07];
        set(ax,'YScale','log','YLim',delta,'YMinorTick','off');
        ticks=reshape([1;3].*10.^(floor(log10(delta(1))):ceil(log10(delta(2)))-1),1,[]);
        ticks=ticks(ticks>=delta(1)&ticks<=delta(2));
        set(ax,'YTick',ticks,'YTickLabel',compose('%g',ticks));
    else
        set(ax,'YLim',range+[-.035 .035]);
    end
    panelTitle(ax,labels{i},c);
    if i==1
        ax.XTickLabel={};
    else
        xlabel(ax,'Acquisition time (min)','Color',c(2,:),'FontSize',11);
    end
end
if hasDetector
    ax=makeAxes(fig,[.095 .714 .878 panel],c,t);
    plot(ax,t,scrub.metric,'Color',c(4,:),'LineWidth',1);
    if isfinite(scrub.threshold)
        plot(ax,[0 t(end)],[scrub.threshold scrub.threshold],'--','Color',c(6,:));
    end
    scatter(ax,t(flag),scrub.metric(flag),7,c(6,:),'filled');
    panelTitle(ax,['Detection metric  |  ' scrub.metricName],c);
    ax.XTickLabel={};
end
overlay=axes(fig,'Position',[0 0 1 1],'Visible','off');
text(overlay,.028,.53-.17*hasDetector,signalLabel,'Rotation',90, ...
    'Color',c(2,:),'HorizontalAlignment','center','FontSize',11);
if exist('exportgraphics','file')==2
    exportgraphics(fig,fullfile(dest,[stem '.png']),'BackgroundColor',c(1,:),'Resolution',180);
    exportgraphics(fig,fullfile(dest,[stem '.pdf']),'BackgroundColor',c(1,:),'ContentType','vector');
else
    sizeIn=[10.8 height/100];
    set(fig,'PaperUnits','inches','PaperSize',sizeIn,'PaperPositionMode','manual','PaperPosition',[0 0 sizeIn]);
    print(fig,fullfile(dest,[stem '.png']),'-dpng','-r180');
    print(fig,fullfile(dest,[stem '.pdf']),'-dpdf','-painters');
end
end

function ax=makeAxes(fig,pos,c,t)
ax=axes(fig,'Position',pos,'Color',c(1,:),'XColor',c(2,:),'YColor',c(2,:), ...
    'GridColor',c(3,:),'GridAlpha',.19,'FontSize',10,'Box','off','TickDir','out', ...
    'XLim',[0 max(eps,t(end))]);
hold(ax,'on');grid(ax,'on');
end

function panelTitle(ax,label,c)
title(ax,label,'Color',c(2,:),'HorizontalAlignment','left','Units','normalized','Position',[0 1.04 0],'FontSize',14);
end

function moveChecked(source,target)
[ok,message]=movefile(source,target,'f');
assert(ok,'deConfUSIon:FrameQC','%s',message);
end

function removeStage(stage)
if isfolder(stage),rmdir(stage,'s');end
end
