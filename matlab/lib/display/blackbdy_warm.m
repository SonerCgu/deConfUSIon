function cm=blackbdy_warm(n)
% Blackbody palette with an amber upper end for positive response maps.
if nargin<1,n=256;end
validateattributes(n,{'numeric'},{'scalar','integer','positive'});
base=blackbdy_iso(256);
cm=base(round(linspace(1,222,n)),:);
end
