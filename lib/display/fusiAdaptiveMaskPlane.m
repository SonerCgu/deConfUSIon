function mask = fusiAdaptiveMaskPlane(seed, shape, margin, smoothing, restriction)
% Fit a filled 2-D proposal on the native XY grid. Margin is signed pixels.
if nargin < 5
    restriction = [];
end
assert(ismatrix(seed) && ~isempty(seed), 'deConfUSIon:AdaptiveMaskSeed', ...
    'Supply a nonempty 2-D seed mask.');
assert(any(strcmp(shape, {'Brain outline','Smoothed contour','Convex hull'})), ...
    'deConfUSIon:AdaptiveMaskShape', 'Choose Brain outline, Smoothed contour, or Convex hull.');
assert(isscalar(margin) && isfinite(margin) && abs(margin) <= 20 && ...
    isscalar(smoothing) && isfinite(smoothing) && smoothing >= 0 && smoothing <= 10, ...
    'deConfUSIon:AdaptiveMaskSettings', 'Use a margin between -20 and 20 pixels and smoothing between 0 and 10 pixels.');
mask = isfinite(seed) & seed ~= 0;
if ~any(mask(:))
    return;
end
switch shape
    case 'Smoothed contour'
        mask = imfill(mask, 4, 'holes');
    case 'Convex hull'
        mask = bwconvhull(mask, 'union');
end
if smoothing > 0
    mask = imgaussfilt(double(mask), smoothing, 'Padding', 0) >= .5;
end
if any(mask(:)) && margin > 0
    mask = bwdist(mask) <= margin;
elseif any(mask(:)) && margin < 0
    padded = padarray(mask, [1 1], false);
    distance = bwdist(~padded);
    mask = distance(2:end-1,2:end-1) > -margin;
end
if ~isempty(restriction)
    assert(isequal(size(restriction), size(mask)), 'deConfUSIon:AdaptiveMaskRestriction', ...
        'The brain mask must match the native image grid.');
    mask = mask & isfinite(restriction) & restriction ~= 0;
end
end
