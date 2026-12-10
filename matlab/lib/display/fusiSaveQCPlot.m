function whiteFile=fusiSaveQCPlot(fig,folder,name)
% Export each diagnostic for light and dark slides without recoloring image data.
objects=findall(fig);
saved=cell(0,3);
if ~isfolder(folder),mkdir(folder);end
stage=tempname;
mkdir(stage);
cleanup=onCleanup(@()removeStage(stage)); %#ok<NASGU>
for dark=[false true]
    if dark
        theme='dark'; bg=[16 21 28]/255; ink=[239 244 249]/255; muted=[124 146 165]/255;
    else
        theme='white'; bg=[1 1 1]; ink=[22 38 56]/255; muted=[129 147 163]/255;
    end
    try
        change(fig,'Color',bg);
        for i=1:numel(objects)
            obj=objects(i);
            switch get(obj,'Type')
                case 'axes'
                    if isnumeric(obj.Color),change(obj,'Color',bg);end
                    for prop={'XColor','YColor','ZColor'}
                        if isnumeric(obj.(prop{1})),change(obj,prop{1},ink);end
                    end
                    change(obj,'GridColor',muted);
                    change(obj,'GridAlpha',.19);
                    change(obj,'TickDir','out');
                    change(obj,'LineWidth',.8);
                case 'legend'
                    change(obj,'Color',bg);
                    change(obj,'TextColor',ink);
                    change(obj,'EdgeColor',muted);
                case 'colorbar'
                    change(obj,'Color',ink);
                case {'text','textboxshape'}
                    change(obj,'Color',ink);
                    if isnumeric(obj.BackgroundColor),change(obj,'BackgroundColor',bg);end
                case {'line','stem','constantline','scatter','bar','histogram','patch'}
                    for prop={'Color','FaceColor','EdgeColor','MarkerFaceColor','MarkerEdgeColor'}
                        if ~isprop(obj,prop{1}),continue;end
                        color=obj.(prop{1});
                        if ~isnumeric(color)||numel(color)~=3,continue;end
                        if dark && dot(color,[.2126 .7152 .0722])<.45
                            if max(color)-min(color)<.10
                                change(obj,prop{1},ink);
                            else
                                change(obj,prop{1},color+.48*(1-color));
                            end
                        elseif ~dark && min(color)>.85
                            change(obj,prop{1},ink);
                        end
                    end
            end
        end
        dest=fullfile(stage,theme);
        if ~isfolder(dest),mkdir(dest);end
        if exist('exportgraphics','file')==2
            exportgraphics(fig,fullfile(dest,name),'BackgroundColor',bg,'Resolution',180);
        else
            change(fig,'InvertHardcopy','off');
            change(fig,'PaperPositionMode','auto');
            print(fig,fullfile(dest,name),'-dpng','-r180');
        end
    catch ME
        restoreAppearance();
        rethrow(ME);
    end
    restoreAppearance();
end
for theme={'white','dark'}
    dest=fullfile(folder,theme{1});
    if ~isfolder(dest),mkdir(dest);end
end
for theme={'white','dark'}
    dest=fullfile(folder,theme{1});
    [ok,message]=movefile(fullfile(stage,theme{1},name),fullfile(dest,name),'f');
    assert(ok,'deConfUSIon:QCExport','%s',message);
end
whiteFile=fullfile(folder,'white',name);
    function change(target,property,value)
        original=target.(property);
        target.(property)=value;
        saved(end+1,:)={target,property,original};
    end
    function restoreAppearance()
        for j=size(saved,1):-1:1
            target=saved{j,1};
            if isgraphics(target),target.(saved{j,2})=saved{j,3};end
        end
        saved=cell(0,3);
    end
end

function removeStage(stage)
if isfolder(stage),rmdir(stage,'s');end
end
