% Validates a finite double scalar against an interval and optional integrality constraint.

function value = validate_number(value,path,lower,upper,lower_closed,upper_closed,integer)

    if (~isa(value,'double') || ~isscalar(value) || ~isreal(value) || ~isfinite(value))
        invalid_value(path,'a finite real double scalar is required');
    end

    if (integer && value ~= fix(value))
        invalid_value(path,'an integer is required');
    end

    if (value < lower || (~lower_closed && value == lower) || value > upper || (~upper_closed && value == upper))
        left = '(';
        right = ')';

        if (lower_closed)
            left = '[';
        end

        if (upper_closed)
            right = ']';
        end

        invalid_value(path,sprintf('expected a value in %s%g, %g%s',left,lower,upper,right));
    end

end
