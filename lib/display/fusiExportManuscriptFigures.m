function outputDirectory = fusiExportManuscriptFigures(sourceFile,outputDirectory,pythonCommand)
% Rebuild the worked example from measured arrays, the recorded clock and
% the recorded SCM screenshot in a supported scan-8 figure source (v23–v30).
% MATLAB + Image Processing Toolbox; see examples/publication/scan8/README.md.
deConfUSIon_setup();
if ~isfile(sourceFile),error('deConfUSIon:FigureSource','Figure source MAT not found.');end
if isfolder(outputDirectory)||isfile(outputDirectory)
    error('deConfUSIon:FigureOutput','Choose a new output folder. It will be created when the export is complete.');
end
[parent,leaf,ext]=fileparts(char(outputDirectory));if isempty(parent),parent=pwd;end
if ~isfolder(parent)||isempty([leaf ext]),error('deConfUSIon:FigureOutput','Choose a new folder within an existing parent.');end
outputDirectory=fullfile(parent,[leaf ext]);
sourceFile=char(java.io.File(char(sourceFile)).getCanonicalPath());
recipe=fullfile(deConfUSIon_root(),'examples','publication','scan8','render_figures.py');
if nargin<3 || isempty(pythonCommand)
    pythonCommand=getenv('DECONFUSION_PYTHON');
    if isempty(pythonCommand)
        pythonCommand='python3';if ispc,pythonCommand='python';end
    end
end
manifest=load(sourceFile,'publication');
if ~isfield(manifest,'publication') || ~isfield(manifest.publication,'schema_version') || ...
        ~ismember(double(manifest.publication.schema_version),1:6) || ~strcmp(manifest.publication.recipe,'deConfUSIon-scan8')
    error('deConfUSIon:FigureSchema','Select a supported scan-8 figure source MAT from the manuscript package.');
end
version=double(manifest.publication.schema_version);
if version==2
    recipe=fullfile(deConfUSIon_root(),'examples','publication','scan8_v24','render_v24.py');
elseif version==3
    recipe=fullfile(deConfUSIon_root(),'examples','publication','scan8_v25','render_v25.py');
elseif version==4
    recipe=fullfile(deConfUSIon_root(),'examples','publication','scan8_v28','render_v28.py');
elseif version==5
    recipe=fullfile(deConfUSIon_root(),'examples','publication','scan8_v29','render_v29.py');
elseif version==6
    recipe=fullfile(deConfUSIon_root(),'examples','publication','scan8_v30','render_v30.py');
end
clear manifest
scratch=tempname(parent);mkdir(scratch);
cleanup=onCleanup(@()removeScratch(scratch));
prepared=fullfile(scratch,'views');mkdir(prepared);
product=fullfile(scratch,'figures');mkdir(product);
runRecipe({char(pythonCommand),recipe,'--check'},scratch);
if version==1
    source=load(sourceFile,'block_time_s','adjusted_psc','train_onsets_s','figure1','figure4');
    f=source.figure1;
    aligned=fusiEventAlignedResponses(source.block_time_s,source.adjusted_psc(:,1:2), ...
        source.train_onsets_s,f.event_window_seconds,f.local_baseline_seconds,f.display_step_seconds);
    save(fullfile(prepared,'aligned.mat'),'-struct','aligned');
else
    source=load(sourceFile,'figure4');
end
[plate,layout]=fusiPublicationCoronalPlate(source.figure4);
for j=1:size(source.figure4.signed_display_percent,1)
    rows=(1:layout.stripHeightPx)+(j-1)*(layout.stripHeightPx+layout.stripGapPx);
    imwrite(plate(rows,:,:),fullfile(prepared,sprintf('row%d.png',j)));
end
clear source plate
runRecipe({char(pythonCommand),recipe,sourceFile,prepared,product},scratch);
if isfolder(outputDirectory)||isfile(outputDirectory),error('deConfUSIon:FigureOutput','The output folder was created by another process. Choose a new name.');end
[ok,message]=movefile(product,outputDirectory);if ~ok,error('deConfUSIon:FigureOutput','%s',message);end
end
function runRecipe(args,scratch)
% Pass literal arguments to the OS, including paths containing shell characters.
list=java.util.ArrayList();for k=1:numel(args),list.add(java.lang.String(args{k}));end
builder=java.lang.ProcessBuilder(list);builder.redirectErrorStream(true);
logFile=fullfile(scratch,'renderer.log');builder.redirectOutput(java.io.File(logFile));
try
    process=builder.start();
catch err
    error('deConfUSIon:FigurePython','Could not start Python. Set DECONFUSION_PYTHON to the Python executable. %s',err.message);
end
guard=onCleanup(@()process.destroy());status=process.waitFor();
if status~=0,error('deConfUSIon:FigureRender','%s',strtrim(fileread(logFile)));end
end
function removeScratch(folder)
if isfolder(folder),rmdir(folder,'s');end
end
