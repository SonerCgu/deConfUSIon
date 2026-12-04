function fusiPublicationMenu(fig)
% Studio entry point for the downloadable scan-8 publication data.
menu=uimenu(fig,'Label','Figures','Tag','FUSIPublicationMenu');
uimenu(menu,'Label','Export manuscript figures from source MAT...', ...
    'Tag','FUSIExportManuscriptFigures','Callback',@chooseSource);
setappdata(fig,'FUSIExportManuscriptFigures',@fusiExportManuscriptFigures);
    function chooseSource(~,~)
        [file,folder]=uigetfile('*.mat','Choose the manuscript figure source MAT');
        if isequal(file,0),return;end
        parent=uigetdir(folder,'Choose a parent folder for a new figure export');
        if isequal(parent,0),return;end
        [~,stamp]=fileparts(tempname(parent));dest=fullfile(parent,['deConfUSIon_figures_' datestr(now,'yyyymmdd_HHMMSS') '_' stamp(end-3:end)]);
        previous=fig.Pointer;fig.Pointer='watch';reset=onCleanup(@()set(fig,'Pointer',previous));drawnow;
        try
            fusiExportManuscriptFigures(fullfile(folder,file),dest);
            count=numel(dir(fullfile(dest,'panels','Figure_*.png')));
            msgbox(sprintf('Exported manuscript figures and %d individual panels to\n%s',count,dest),'Figure export');
        catch err
            errordlg(err.message,'Figure export');
        end
    end
end
