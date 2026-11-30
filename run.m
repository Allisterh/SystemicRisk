reset_parallel_pool = true;
initialize();

configuration = load_configuration(project_root,"configuration.json");
dataset = load_dataset(configuration.Dataset);

results = execute_measures(configuration,dataset);