function outline = fusiRefineDopplerOutline(plane, seed)
% Refine a coarse native mask where local Doppler contrast supports an edge.
% The three-pixel band limits movement even in the presence of bright vessels.
outline=logical(seed);
valid=isfinite(plane);
if ~any(outline(:)) || all(outline(:)) || ~any(valid(:)),return;end
plane=double(plane);
limits=prctile(plane(valid),[2 99.5]);
if limits(2)<=limits(1),return;end
plane(~valid)=limits(1);
intensity=min(1,max(0,(plane-limits(1))/diff(limits)));
signal=gaussian(log1p(9*intensity)/log(10),1);
inward=bwdist(~outline);
outward=bwdist(outline);
fore=inward>=2 & valid;
back=outward>=2 & valid;
if ~any(fore(:)) || ~any(back(:)),return;end
foreWeight=gaussian(double(fore),3);
backWeight=gaussian(double(back),3);
inside=gaussian(signal.*fore,3)./max(foreWeight,1e-8);
outside=gaussian(signal.*back,3)./max(backWeight,1e-8);
adjust=valid & inward+outward<=3 & foreWeight>.025 & backWeight>.025 & inside-outside>=.08;
candidate=outline;
candidate(adjust)=signal(adjust)>=(inside(adjust)+outside(adjust))/2;
candidate=candidate & valid;
connected=imreconstruct(fore & candidate,candidate,8);
outline=imfill(connected | (candidate & outline & ~adjust),'holes') & valid;
end

function out=gaussian(plane,sigma)
x=-ceil(3*sigma):ceil(3*sigma);
kernel=exp(-x.^2/(2*sigma^2));kernel=kernel/sum(kernel);
out=imfilter(imfilter(plane,kernel,'replicate'),kernel','replicate');
end
