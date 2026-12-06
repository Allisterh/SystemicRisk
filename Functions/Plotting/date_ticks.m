% [INPUT]
% axes = A vector containing the axes on which the date ticks must be applied.
% monthly_ticks = A logical scalar indicating whether month/year or year tick labels are used.

function date_ticks(varargin)

    persistent ip;

    if (isempty(ip))
        ip = inputParser();
        ip.addRequired('axes',@(x)validateattributes(x,{'matlab.graphics.axis.Axes'},{'vector' 'nonempty'}));
        ip.addRequired('monthly_ticks',@(x)validateattributes(x,{'logical'},{'scalar'}));
    end

    ip.parse(varargin{:});
    ipr = ip.Results;

    nargoutchk(0,0);

    date_ticks_internal(ipr.axes,ipr.monthly_ticks);

end

function date_ticks_internal(axes,monthly_ticks)

    if (monthly_ticks)
        tick_format = 'MM/yyyy';
    else
        tick_format = 'yyyy';
    end

    for i = 1:numel(axes)
        xtickformat(axes(i),tick_format);
    end

end
