function gray = fusiLightHistology(reference,window)
% Fixed light tissue window. Apply to anatomy before functional compositing.
validateattributes(window,{'numeric'},{'vector','numel',2,'increasing','finite'});
u=min(1,max(0,(single(reference)-window(1))/diff(window)));
gray=.16+.80*u.^.56;
end
