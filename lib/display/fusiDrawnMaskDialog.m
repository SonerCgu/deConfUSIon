function selection=fusiDrawnMaskDialog(U,seed,options)
% Review an editable brain-shaped outline or draw a freehand filled region.
% Cancel returns [] and never edits the calling Mask Editor's masks.
if nargin<3,options=struct();end
assert(exist('drawpolygon','file')==2 && exist('drawfreehand','file')==2, ...
 'deConfUSIon:DrawnMaskROI','Filled outlines require drawpolygon/drawfreehand (Image Processing Toolbox, MATLAB R2018b+). Use the existing geometric mask or painting controls in older releases.');
selection=[];sz=size(U,[1 2 3]);z=ceil(sz(3)/2);
if isfield(options,'slice'),z=max(1,min(sz(3),round(options.slice)));end
if ~isfield(options,'flipUD'),options.flipUD=true;end
if ~isfield(options,'target'),options.target='active mask';end
if ~isfield(options,'aspect'),options.aspect=[1 1 1];end
if ~isfield(options,'hasRestriction'),options.hasRestriction=false;end
C=deConfUSIon_ui('palette');
f=figure('Name',['Refine outline - ' options.target],'NumberTitle','off', ...
 'Tag','FUSIDrawnMaskDialog','Color',C.background,'MenuBar','none','ToolBar','none', ...
 'Units','pixels','Position',[120 80 1080 760],'WindowStyle','modal','CloseRequestFcn',@cancel, ...
 'DefaultUicontrolFontName','Arial','DefaultUicontrolFontSize',11);
movegui(f,'center');
guard=onCleanup(@()deleteDrawnMaskFigure(f)); %#ok<NASGU>
ax=axes(f,'Units','normalized','Position',[.035 .17 .69 .76]);
plane=double(U(:,:,z));ok=isfinite(plane);limits=prctile(plane(ok),[2 99.5]);
if isempty(limits) || limits(2)<=limits(1),limits=[0 1];end
tone=zeros(size(plane));
tone(ok)=sqrt(min(1,max(0,(plane(ok)-limits(1))/diff(limits))));
imagesc(ax,tone,[0 1]);colormap(ax,gray(256));axis(ax,'image');ax.DataAspectRatio=options.aspect;
ax.XColor=C.text;ax.YColor=C.text;
ax.XLim=[.5 sz(2)+.5];ax.YLim=[.5 sz(1)+.5];
if options.flipUD,ax.YDir='reverse';else,ax.YDir='normal';end
title(ax,sprintf('Native slice %d / %d | drag vertices to edit',z,sz(3)),'Color',C.text);
uicontrol(f,'Style','text','String',{'Refine outline';'Review against the Doppler image.'}, ...
 'Units','normalized','Position',[.75 .84 .22 .10],'BackgroundColor',C.background,'ForegroundColor',C.text,'FontSize',12);
uicontrol(f,'Style','pushbutton','String','Reset outline guide','Units','normalized','Position',[.75 .73 .22 .065], ...
 'Callback',@guide,'Tag','MaskOutlineGuide','BackgroundColor',C.button,'ForegroundColor',C.text);
uicontrol(f,'Style','pushbutton','String','Draw freehand','Units','normalized','Position',[.75 .64 .22 .065], ...
 'Callback',@freehand,'Tag','MaskOutlineFreehand','BackgroundColor',C.button,'ForegroundColor',C.text);
scope=uicontrol(f,'Style','popupmenu','String',{'Current slice','All slices (same XY outline)'}, ...
 'Units','normalized','Position',[.75 .52 .22 .055],'Tag','MaskOutlineScope','BackgroundColor',C.input,'ForegroundColor',C.text);
mode=uicontrol(f,'Style','popupmenu','String',{'Replace selected slices','Add to selected slices','Erase from selected slices'}, ...
 'Units','normalized','Position',[.75 .43 .22 .055],'Tag','MaskOutlineMode','BackgroundColor',C.input,'ForegroundColor',C.text);
restrict=[];
if options.hasRestriction
 restrict=uicontrol(f,'Style','checkbox','String','Keep inside underlay mask','Value',1, ...
  'Units','normalized','Position',[.75 .355 .22 .05],'BackgroundColor',C.background, ...
  'ForegroundColor',C.text,'Tag','MaskOutlineRestrict');
end
uicontrol(f,'Style','text','String',{'Drag the handles to edit the edge.';'All slices copies the same outline.'}, ...
 'Units','normalized','Position',[.75 .19 .22 .12],'BackgroundColor',C.background,'ForegroundColor',C.text,'FontSize',11);
uicontrol(f,'Style','pushbutton','String','Cancel','Units','normalized','Position',[.65 .045 .13 .065],'Callback',@cancel,'BackgroundColor',C.danger,'ForegroundColor',C.text);
uicontrol(f,'Style','pushbutton','String','Apply outline','Units','normalized','Position',[.81 .045 .16 .065], ...
 'Callback',@apply,'Tag','MaskOutlineApply','BackgroundColor',C.success,'ForegroundColor',C.text);
roi=[];guide();setappdata(f,'FUSIDrawnMaskReady',true);uiwait(f);
deleteDrawnMaskFigure(f);
 function removeROI()
  if ~isempty(roi)&&isvalid(roi),delete(roi);end
  roi=[];
 end
 function guide(~,~)
  removeROI();
  paths=bwboundaries(seed(:,:,z),8,'noholes');
  v=[];
  if ~isempty(paths)
   [~,k]=max(cellfun(@(p)size(p,1),paths));
   points=double(paths{k}(:,[2 1]));
   if size(points,1)>3
    distance=[0;cumsum(sqrt(sum(diff(points).^2,2)))];
    [distance,idx]=unique(distance,'stable');
    if distance(end)>0
     count=min(32,max(4,round(distance(end)/2)));
     v=interp1(distance,points(idx,:),(0:count-1)'*distance(end)/count);
    end
   end
  end
  if isempty(v)
   v=[.50 .12;.25 .15;.12 .34;.09 .52;.16 .76;.34 .88;.63 .90;.83 .76;.91 .47;.84 .25;.67 .14];
   v(:,1)=1+v(:,1)*(sz(2)-1);v(:,2)=1+v(:,2)*(sz(1)-1);
  end
  roi=drawpolygon(ax,'Position',v,'Color',[.1 .8 1],'FaceAlpha',.15,'Tag','MaskOutlineROI');
 end
 function freehand(~,~)
  removeROI();roi=drawfreehand(ax,'Color',[.1 .8 1],'FaceAlpha',.15,'Closed',true,'Tag','MaskOutlineROI');
 end
 function apply(~,~)
  if isempty(roi)||~isvalid(roi),return;end
  vertices=roi.Position;modes={'replace','add','erase'};slices=z;
  if scope.Value==2,slices=1:sz(3);end
  try
   fusiDrawnMaskVolume(sz,vertices,slices,struct('mode',modes{mode.Value}));
  catch ME,errordlg(ME.message,'Invalid outline');return;end
  selection=struct('verticesXY',vertices,'slices',slices,'mode',modes{mode.Value},'previewSlice',z,'restricted',~isempty(restrict)&&logical(restrict.Value));
  uiresume(f);
 end
 function cancel(~,~),selection=[];uiresume(f);end
end
function deleteDrawnMaskFigure(fig)
if isgraphics(fig),delete(fig);end
end
