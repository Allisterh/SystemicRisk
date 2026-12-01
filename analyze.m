reset_parallel_pool = false;
initialize();

configuration_path = "configuration.json";
configuration = load_configuration(project_root,configuration_path);

[execution,dataset,archived_configuration,results,execution_directory] = load_execution(project_root,configuration.Analysis.ExecutionDirectory,configuration.Output.ResultDirectory);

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
    if (~isfield(results,'Component'))
        error('SystemicRisk:MissingResult','The selected execution does not contain a Component result.');
    end

    analyze_component_result(results.Component,dataset,archived_configuration.Measures.Component,configuration.Analysis.SmoothingWindow);
end

clear family_names family i;
