function [med,low,high,flag,normSignal,sigma]=fusiFrameQCLimits(values,k,direction)
% Full-volume frame rejection shared with deConfUSIon Python.
if nargin<2,k=3;end
if nargin<3,direction='both';end
g=double(values(:));finite=g(isfinite(g));
if isempty(finite),g(:)=1;finite=g;end
med=median(finite);
if ~isfinite(med)||med==0,med=mean(finite)+eps;end
normSignal=g./(med+eps);normSignal(~isfinite(normSignal))=1;
lower=normSignal(normSignal<1);
if isempty(lower),lower=normSignal;end
sigma=sqrt(mean((lower-1).^2));
if ~isfinite(sigma)||sigma<=0,sigma=std(normSignal);end
if ~isfinite(sigma)||sigma<=0,sigma=.02;end
low=1-k*sigma;high=1+k*sigma;
direction=lowercase(direction);
flag=(~strcmp(direction,'low') & normSignal>high) | (~strcmp(direction,'high') & normSignal<low);
end

function key=lowercase(direction)
key=lower(char(direction));
if any(strcmp(key,{'high only','upper'})),key='high';end
if any(strcmp(key,{'low only','lower'})),key='low';end
end
