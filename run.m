initialize();

configuration_path = "configuration.json";
configuration = load_configuration(project_root,configuration_path);
dataset = load_dataset(configuration.Dataset);

[results,result_directory] = execute_measures(configuration,dataset,project_root,configuration_path);

families = get_measure_families();
enabled = arrayfun(@(family)configuration.Measures.(family.Name).Enabled,families);

if (all(isfield(results,{families(enabled).Name})))
    smoothing_window = configuration.Analysis.SmoothingWindow;
    
    for i = 1:numel(families)
        family = families(i);
        family_config = configuration.Measures.(family.Name);

        if (family_config.Analyze && isfield(results,family.Name))
            family.Analyze(results.(family.Name),dataset,family_config,smoothing_window);
        end
    end
end

clear enabled families family i smoothing_window;