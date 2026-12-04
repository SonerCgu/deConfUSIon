function menu=fusiBidsMenu(fig,loadFile)
% Opt-in interchange tools; existing controls and MAT saves remain intact.
menu=uimenu(fig,'Label','BIDS','Tag','FUSIBidsMenu');
uimenu(menu,'Label','Open fUSI-BIDS dataset...','Tag','FUSIBidsOpen','Callback',@openDataset);
uimenu(menu,'Label','Inspect metadata and events','Tag','FUSIBidsInspect','Callback',@inspect);
uimenu(menu,'Label','Export selected dataset...','Tag','FUSIBidsExport','Separator','on','Callback',@(~,~)fusiBidsExportDialog(fig));
uimenu(menu,'Label','Resample to uniform timing...','Tag','FUSIBidsResample','Callback',@resample);
uimenu(menu,'Label','BIDS guide and test checklist','Callback',@(~,~)edit(fullfile(deConfUSIon_root(),'docs','fUSI_BIDS.md')));
setappdata(fig,'FUSIBidsLoadFile',loadFile);
    function openDataset(~,~)
        root=uigetdir(pwd,'Select the BIDS dataset root');if isequal(root,0),return;end
        try
            files=fusiBidsCatalog(root);assert(~isempty(files),'deConfUSIon:BidsEmpty','No functional 4D fUSI recordings were found.');
            labels=cellfun(@(p)p(numel(root)+2:end),files,'UniformOutput',false);
            [pick,ok]=listdlg('ListString',labels,'SelectionMode','single','ListSize',[950 420],'Name','fUSI-BIDS recordings');
            if ok,loadFile(files{pick});end
        catch ME,errordlg(ME.message,'Open fUSI-BIDS');end
    end
    function inspect(~,~)
        try
            [d,~]=fusiBidsActive(fig);assert(isfield(d,'bids'),'deConfUSIon:BidsData','This dataset has no BIDS metadata.');
            b=d.bids;f=figure('Name','fUSI-BIDS metadata and events','NumberTitle','off','MenuBar','none','Position',[100 100 1050 720]);
            text=jsonencode(b.metadata,'PrettyPrint',true);
            uicontrol(f,'Style','edit','Max',2,'Min',0,'String',text,'Units','normalized','Position',[.02 .38 .96 .60], ...
                'FontName','Consolas','FontSize',11,'HorizontalAlignment','left','Enable','inactive');
            if ~isempty(b.events),uitable(f,'Data',table2cell(b.events),'ColumnName',b.events.Properties.VariableNames,'Units','normalized','Position',[.02 .03 .96 .32]);end
        catch ME,errordlg(ME.message,'BIDS metadata');end
    end
    function resample(~,~)
        try
            [d,~]=fusiBidsActive(fig);assert(isfield(d,'bids'),'deConfUSIon:BidsData','Select a BIDS recording.');
            value=inputdlg({'Uniform interval in seconds (linear interpolation, no extrapolation). Source data are retained:'}, ...
                'Create a resampled BIDS derivative',1,{num2str(min(diff(d.tsec)),12)});
            if isempty(value),return;end
            out=fusiBidsResample(d,str2double(value{1}));s=guidata(fig);
            label='bids_resampled';key=matlab.lang.makeUniqueStrings(label,fieldnames(s.datasets));
            name=s.activeDataset;if isfield(d,'displayNameFull')&&~isempty(d.displayNameFull),name=d.displayNameFull;end
            out.displayNameFull=[name '_bidsResampleLinear'];out.sourceDatasetKey=s.activeDataset;out.isLazy=false;
            folder=fullfile(s.exportPath,'Preprocessing');out.savedFile=deConfUSIon_safe_preproc_save_path(folder,out.displayNameFull,key,'bidsResample');out.lazyFile=out.savedFile;
            s.datasets.(key)=out;s.activeDataset=key;s=studioSaveDataset(fig,s,key);
            dropdown=findobj(fig,'Tag','datasetDropdown');
            if ~isempty(dropdown)
                keys=fieldnames(s.datasets);labels=keys;
                for i=1:numel(keys)
                    entry=s.datasets.(keys{i});
                    if isfield(entry,'displayNameFull')&&~isempty(entry.displayNameFull),labels{i}=entry.displayNameFull;end
                end
                set(dropdown,'String',labels,'UserData',keys,'Value',find(strcmp(keys,key),1));
            end
            fusiExportSavedDialog(out.savedFile,[]);
        catch ME,errordlg(ME.message,'BIDS resampling');end
    end
end
