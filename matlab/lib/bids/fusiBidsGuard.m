function fusiBidsGuard(fig,callback,label,src,evt)
% Only BIDS datasets are gated. Every legacy callback retains its old path.
s=guidata(fig);
if isstruct(s)&&isfield(s,'datasets')&&isfield(s,'activeDataset')&&isfield(s.datasets,s.activeDataset)
 d=s.datasets.(s.activeDataset);check=isfield(d,'bids');
 if ~check&&isfield(s.datasets,'raw'),check=isfield(s.datasets.raw,'bids');end
 if check
  try
   [d,~]=fusiBidsActive(fig);fusiBidsRequireUniform(d);
  catch ME
   errordlg(ME.message,['BIDS timing: ' label]);return;
  end
 end
end
callback(src,evt);
end
