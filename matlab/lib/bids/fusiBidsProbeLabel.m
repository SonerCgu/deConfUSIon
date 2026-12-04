function label=fusiBidsProbeLabel(data)
% File format is not the imaging modality; do not call a pwd file fMRI.
label='fUSI-BIDS recording';
if isfield(data,'bids')&&isfield(data.bids,'metadata')&&isfield(data.bids.metadata,'ProbeType')
 label=['fUSI-BIDS / ' char(data.bids.metadata.ProbeType) ' probe'];
end
if isfield(data,'bids')&&isfield(data.bids.entities,'chunk'),label=[label ' / separate probe pose'];end
end
