initialize();

configuration_path = "configuration.json";
configuration = load_configuration(project_root,configuration_path);
dataset = load_dataset(configuration.Dataset);

[results,result_directory] = execute_measures(configuration,dataset,project_root,configuration_path);

families = get_measure_families();
enabled = arrayfun(@(family)configuration.Measures.(family.Name).Enabled,families);

if (all(isfield(results,{families(enabled).Name})))
    for i = 1:numel(families)
        family = families(i);

        if (configuration.Measures.(family.Name).Analyze && isfield(results,family.Name))
            family.Analyze(results.(family.Name),dataset,configuration.Measures.(family.Name),configuration.Analysis.SmoothingWindow);
        end
    end
end

clear families enabled family i;
