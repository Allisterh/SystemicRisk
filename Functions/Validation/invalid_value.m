% Raises an invalid value error for a named input.

function invalid_value(path,message)

    error('SystemicRisk:InvalidValue','Invalid value for "%s": %s.',path,message);

end
