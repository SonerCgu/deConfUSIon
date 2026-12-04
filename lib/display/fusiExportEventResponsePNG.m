function result = fusiExportEventResponsePNG(filename,time,traces,onsets,duration,names,window,baseline,step)
% Export individual event responses with a common amplitude axis and stimulus band.
if nargin<7 || isempty(window),window=[-10 duration+15];end
if nargin<8 || isempty(baseline),baseline=[-10 0];end
if nargin<9,step=[];end
validateattributes(duration,{'numeric'},{'scalar','positive','finite'});
assert(numel(names)==size(traces,2),'Supply one label for each time course.');
result=fusiEventAlignedResponses(time,traces,onsets,window,baseline,step);
f=figure('Visible','off','Color','w','Units','centimeters','Position',[2 2 15 max(7,4.7*numel(names))]);
closeFigure=onCleanup(@()close(f));
layout=tiledlayout(f,numel(names),1,'TileSpacing','compact','Padding','compact');
palette=[.11 .36 .55;.75 .31 .14;lines(max(1,numel(names)-2))];
bounds=result.responses(isfinite(result.responses));limits=[min([0;bounds]) max([0;bounds])];
margin=max(.15,.07*diff(limits));limits=limits+[-margin margin];
for i=1:numel(names)
    ax=nexttile(layout);hold(ax,'on');color=palette(i,:);
    band=[max(0,window(1)) min(duration,window(2))];
    if band(2)>band(1)
        patch(ax,band([1 2 2 1]),limits([1 1 2 2]),[.97 .93 .87],'EdgeColor','none');
    end
    yline(ax,0,'Color',[.70 .74 .76]);
    plot(ax,result.phaseSeconds,result.responses(:,:,i),'Color',.65+.35*color,'LineWidth',.6);
    plot(ax,result.phaseSeconds,result.meanResponse(:,i),'Color',color,'LineWidth',2.0);
    title(ax,char(names{i}),'Interpreter','none','HorizontalAlignment','left');
    ylabel(ax,'\DeltaI/I (percentage points)');xlim(ax,window);ylim(ax,limits);
    set(ax,'FontName','Arial','Box','off','TickDir','out');
end
xlabel(ax,'Time from stimulation onset (s)');
title(layout,sprintf('%d complete events   |   individual traces and mean',numel(result.eventIndices)),'FontName','Arial');
exportgraphics(f,filename,'Resolution',350,'BackgroundColor','white');
end
