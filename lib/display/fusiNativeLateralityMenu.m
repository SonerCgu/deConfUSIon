function menu = fusiNativeLateralityMenu(fig, meta, nPlanes)
% Record the anatomical side of native column 1 without transforming pixels or ROIs.
menu=findall(fig,'Type','uimenu','Tag','FUSINativeLaterality');
if ~isempty(menu), delete(menu); end
setappdata(fig,'FUSINativeColumnOneSide','unverified');
if nPlanes<2, menu=[]; return; end
menu=uimenu(fig,'Label','Native L/R: unverified','Tag','FUSINativeLaterality');
prompt=['A matrix transducer can put the animal''s right on the left of a native coronal image. ' ...
 'Check a known unilateral landmark to identify native column 1. In rotated or registered views use the atlas axes. ' ...
 'Earlier spreadsheets may record image side. Confirm the convention for each recording before combining sides.'];
uimenu(menu,'Label','How to read left and right...','Callback',@(~,~)helpdlg(prompt,'Native left and right'));
sides={'right','left','unverified'};
items=gobjects(size(sides));
labels={'Landmark confirms column 1 is anatomical RIGHT','Landmark confirms column 1 is anatomical LEFT','Mark native laterality unverified'};
for k=1:numel(sides)
    items(k)=uimenu(menu,'Label',labels{k},'Callback',@(~,~)choose(sides{k}));
end
key='';
for f={'rawFile','loadedFile'}
    if isfield(meta,f{1}) && textScalar(meta.(f{1})) && isfile(meta.(f{1}))
        file=char(java.io.File(char(meta.(f{1}))).getCanonicalPath());
        if ispc,file=lower(file);end
        dig=java.security.MessageDigest.getInstance('SHA-256');
        bytes=typecast(dig.digest(uint8(unicode2native(file,'UTF-8'))),'uint8');
        key=['scan_' lower(reshape(dec2hex(bytes(1:16),2).',1,[]))];
        break
    end
end
side='unverified';
if isfield(meta,'nativeColumnOneSide') && textScalar(meta.nativeColumnOneSide) ...
        && any(strcmpi(meta.nativeColumnOneSide,sides))
    side=lower(char(meta.nativeColumnOneSide));
end
if ~isempty(key) && ispref('deConfUSIonNativeLaterality',key)
    saved=getpref('deConfUSIonNativeLaterality',key);
    if textScalar(saved) && any(strcmpi(saved,sides)),side=lower(char(saved));end
end

update(side);
    function choose(value)
        if ~isempty(key),setpref('deConfUSIonNativeLaterality',key,value);end
        % Synchronize other open views of this specific acquisition.
        update(value);
        if ~isempty(key)
            others=findall(groot,'Type','uimenu','Tag','FUSINativeLaterality');
            for obj=reshape(others,1,[])
                if obj~=menu && isequal(getappdata(obj,'RecordingKey'),key)
                    refresh=getappdata(obj,'RefreshSide'); refresh(value);
                end
            end
        end
    end
    function update(value)
        set(items,'Checked','off');set(items(strcmp(sides,value)),'Checked','on');
        label='Native L/R: unverified';
        if ~strcmp(value,'unverified'),label=['Native column 1: anatomical ' upper(value)];end
        set(menu,'Label',label);setappdata(fig,'FUSINativeColumnOneSide',value);
        setappdata(menu,'RecordingKey',key);setappdata(menu,'RefreshSide',@update);
    end
end

function tf=textScalar(value)
tf=(ischar(value) && isrow(value) && ~isempty(value)) || ...
    (isstring(value) && isscalar(value) && ~ismissing(value) && strlength(value)>0);
end
