% Rejects missing or unknown structure fields.

function validate_fields(value,expected,path)

    if (~isstruct(value) || ~isscalar(value))
        invalid_value(path,'a scalar structure is required');
    end

    actual = fieldnames(value);
    missing = setdiff(expected,actual,'stable');
    unknown = setdiff(actual,expected,'stable');

    if (~isempty(missing))
        error('SystemicRisk:MissingField','Missing field "%s.%s".',path,missing{1});
    end

    if (~isempty(unknown))
        error('SystemicRisk:UnknownField','Unknown field "%s.%s".',path,unknown{1});
    end

end
