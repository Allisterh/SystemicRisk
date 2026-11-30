% Raises an invalid configuration value error.

function invalid_configuration_value(path,message)

    error('SystemicRisk:InvalidConfigurationValue','Invalid value for "%s": %s.',path,message);

end
