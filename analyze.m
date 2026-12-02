initialize();

configuration_path = "configuration.json";
configuration = load_configuration(project_root,configuration_path);

[execution,dataset,archived_configuration,results,result_directory] = load_execution(project_root,configuration.Analysis.ResultDirectory,configuration.Output.OutputDirectory);

families = get_measure_families();
family_names = fieldnames(configuration.Measures);

for i = 1:numel(family_names)
    family_name = family_names{i};

    if (configuration.Measures.(family_name).Analyze)
        if (~ismember(family_name,{families.Name}))
            error('SystemicRisk:UnsupportedAnalysis','The requested measure family has not yet been migrated.');
        end

        if (~isfield(results,family_name))
            error('SystemicRisk:MissingResult','The selected execution does not contain a %s result.',family_name);
        end
    end
end

if (configuration.Comparison.Analyze || configuration.Analysis.Dataset)
    error('SystemicRisk:UnsupportedAnalysis','Saved comparison and dataset analysis have not yet been migrated.');
end

validate_analysis_smoothing(configuration,dataset);

for i = 1:numel(families)
    family = families(i);

    if (configuration.Measures.(family.Name).Analyze)
        family.Analyze(results.(family.Name),dataset,archived_configuration.Measures.(family.Name),configuration.Analysis.SmoothingWindow);
    end
end

clear families family_names family_name family i;
