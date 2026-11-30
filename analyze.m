%% INITIALIZATION

reset_parallel_pool = false;
initialize();

%% CONFIGURATION

configuration_path = "configuration.json";
configuration = load_configuration(project_root,configuration_path);

%% ANALYSIS

family_names = fieldnames(configuration.Measures);

for i = 1:numel(family_names)
    family = family_names{i};

    if (~strcmp(family,'Component') && configuration.Measures.(family).Analyze)
        error('SystemicRisk:UnsupportedAnalysis','Only saved Component Measures analysis has been migrated.');
    end
end

if (configuration.Comparison.Analyze || configuration.Analysis.Dataset)
    error('SystemicRisk:UnsupportedAnalysis','Saved comparison and dataset analysis have not yet been migrated.');
end

if (configuration.Measures.Component.Analyze)
    result_component = select_component_result(configuration.Output.ResultDirectory,configuration.Analysis.ResultSerial);

    if (isempty(result_component))
        warning('MATLAB:SystemicRisk','No matching saved Component Measures result was found.');
    else
        analyze_component_result(result_component,configuration.Analysis.SmoothingWindow);
    end
else
    warning('MATLAB:SystemicRisk','No migrated measure family has analysis enabled.');
end

clear family_names family i;

function result = select_component_result(result_directory,target_serial)

    result = [];
    latest_date = -Inf;
    files = dir(fullfile(result_directory,'*.mat'));

    for i = 1:numel(files)
        file_path = fullfile(files(i).folder,files(i).name);

        try
            variables = whos('-file',file_path);

            if (numel(variables) ~= 1 || ~strcmp(variables.name,'result_component') || ~strcmp(variables.class,'struct') || ~isequal(variables.size,[1 1]))
                continue;
            end

            contents = load(file_path,'-mat','result_component');
            candidate = contents.result_component;

            if (~all(isfield(candidate,{'Result','ResultDate','ResultSerial'})) || ~isequal(candidate.Result,'Component'))
                continue;
            end

            validateattributes(candidate.ResultDate,{'double'},{'real' 'finite' 'scalar'});
            serial = validate_text(candidate.ResultSerial,'ResultSerial');
        catch exception
            warning('MATLAB:SystemicRisk','Cannot inspect saved result "%s": %s',file_path,exception.message);
            continue;
        end

        if (target_serial ~= "latest" && serial ~= target_serial)
            continue;
        end

        if (candidate.ResultDate > latest_date)
            result = candidate;
            latest_date = candidate.ResultDate;
        end
    end

end