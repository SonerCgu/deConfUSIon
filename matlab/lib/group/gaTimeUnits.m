function value=gaTimeUnits(action,value,unit,toUnit)
% ROI calculations/exports retain canonical minutes; display units may vary.
if nargin<3||isempty(unit),unit='min';end
switch lower(char(action))
 case 'label',value=label(unit);
 case 'normalize',value=label(unit);
 case 'fromminutes',value=double(value)*60/seconds(unit);
 case 'tominutes',value=double(value)*seconds(unit)/60;
 case 'convert',value=double(value)*seconds(unit)/seconds(toUnit);
 otherwise,error('GroupAnalysis:TimeUnitAction','Unknown time-unit action.');
end
end
function scale=seconds(unit)
switch lower(strtrim(char(unit)))
 case {'s','sec','second','seconds'},scale=1;
 case {'min','minute','minutes'},scale=60;
 case {'h','hr','hour','hours'},scale=3600;
 otherwise,error('GroupAnalysis:TimeUnit','Choose seconds, minutes or hours.');
end
end
function name=label(unit)
s=seconds(unit);if s==1,name='s';elseif s==60,name='min';else,name='h';end
end
