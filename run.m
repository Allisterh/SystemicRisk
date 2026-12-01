reset_parallel_pool = true;
initialize();

configuration_path = "configuration.json";
configuration = load_configuration(project_root,configuration_path);
dataset = load_dataset(configuration.Dataset);

[results,execution_directory] = execute_measures(configuration,dataset,project_root,configuration_path);

if (configuration.Measures.Component.Analyze && isfield(results,'Component'))
    analyze_component_result(results.Component,dataset,configuration.Measures.Component,configuration.Analysis.SmoothingWindow);
end
