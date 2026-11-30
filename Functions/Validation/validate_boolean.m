% Validates a logical scalar.

function value = validate_boolean(value,path)

    if (~islogical(value) || ~isscalar(value))
        invalid_value(path,'a logical scalar is required');
    end

end
