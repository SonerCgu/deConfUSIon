function [x,area] = gaSpreadGroupPoints(ax,values,nGroups,nominalArea)
% Distinct horizontal positions within one bar. Equal values get neighboring lanes.
values=values(:);n=numel(values);
x=zeros(n,1);area=nominalArea;
if n<2,return;end
% Interlace ranks so adjacent values are separated across the bar, even for ties.
[~,order]=sort(values,'ascend');
lanes=linspace(-.25,.25,n)';
weave=[1:2:n,2:2:n];x(order(weave))=lanes;
pos=getpixelposition(ax,true);
if pos(3)>0
    % Group axes run from 0.4 to nGroups + 0.6. A one-point lower
    % bound would merge ties in a compact export or a large cohort.
    pointsPerUnit=pos(3)*72/get(groot,'ScreenPixelsPerInch')/(nGroups+.2);
    area=min(nominalArea,(.8*pointsPerUnit*.5/(n-1))^2);
end
end
