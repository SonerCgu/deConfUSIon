function [file,problem]=fusiSaveStageTraceQC(root,operation,tag,before,after,TR,nOut,blockSize,z)
% Compare the same native voxels and place block averages on the acquired clock.
file=''; problem='';
try
    data=before;
    if isstruct(data),before=data.I;end
    nIn=size(before,ndims(before));
    t=(0:nIn-1)'*TR;
    if isstruct(data)
        for field={'sourceTsec','tsec'}
            if isfield(data,field{1})
                recorded=double(data.(field{1})(:));
                if numel(recorded)==nIn && all(isfinite(recorded)) && all(diff(recorded)>0)
                    t=recorded;break;
                end
            end
        end
    end
    tOut=mean(reshape(t(1:nOut*blockSize),blockSize,nOut),1);
    nVox=numel(before)/nIn;
    first=1; last=nVox;
    if nargin>=9 && ~isempty(z)
        plane=size(before,1)*size(before,2);
        first=(z-1)*plane+1;last=z*plane;
    end
    count=min([4096,last-first+1,max(1,floor(2^20/max(nIn,nOut)))]);
    rows=round(linspace(first,last,count));
    input=reshape(before,nVox,nIn);
    output=reshape(after,nVox,nOut);
    fig=figure('Visible','off','Color','w','Position',[100 100 950 480]);
    guard=onCleanup(@()close(fig)); %#ok<NASGU>
    plot(t,meanFinite(input(rows,:)),'Color',[.20 .42 .65]); hold on;
    plot(tOut,meanFinite(output(rows,:)),'Color',[.75 .32 .18]);
    xlabel('Acquisition time (s)'); ylabel('Mean signal (input units)');
    title(sprintf('%s QC | %d sampled voxels',operation,count),'Interpreter','none');
    legend({'Input','Processed'},'Location','best');grid on;
    file=fusiSaveQCPlot(fig,fusiQCFolder(root,operation,tag),'QC_before_after.png');
catch ME
    problem=ME.message;
    warning('deConfUSIon:StageQC','%s QC export failed: %s',operation,problem);
end
end

function y=meanFinite(block)
block=double(block);
block(~isfinite(block))=NaN;
y=mean(block,1,'omitnan');
end
