function tests = test_execute_measures()

    tests = functiontests(localfunctions);

end

function setupOnce(test_case)

    root = string(fileparts(fileparts(fileparts(mfilename('fullpath')))));
    paths = {
        fullfile(root,'Core','Metrics')
        fullfile(root,'Core','Utilities')
        fullfile(root,'Functions','Data')
        fullfile(root,'Functions','Measures')
        fullfile(root,'Functions','Utilities')
        fullfile(root,'Functions','Validation')
    };

    for i = 1:numel(paths)
        test_case.applyFixture(matlab.unittest.fixtures.PathFixture(paths{i}));
    end

    test_case.TestData.Root = root;

end

function setup(test_case)

    fixture = test_case.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture());
    root = test_case.TestData.Root;
    configuration = load_configuration(root,fullfile(root,'Tests','Integration','Fixtures','configuration.json'));
    configuration.Execution.Mode = "serial";
    configuration.Execution.ShowProgress = false;
    configuration.Analysis.Dataset = false;
    configuration.Measures.Component.Analyze = false;
    configuration.Output.ResultDirectory = string(fixture.Folder);
    configuration.Output.SaveMAT = true;
    configuration.Output.SaveExcel = false;
    configuration.Output.Overwrite = false;

    dataset = struct();
    dataset.SchemaVersion = 1;
    dataset.Dates = datetime(2020,1,(1:5).');
    dataset.FirmNames = ["A","B","C"];
    dataset.Returns = zeros(5,3);
    dataset.DefaultDates = NaT(1,3);
    dataset_path = fullfile(string(fixture.Folder),'dataset.mat');
    save(dataset_path,'dataset');
    configuration.Dataset = dataset_path;
    test_case.TestData.Configuration = configuration;
    test_case.TestData.Dataset = load_dataset(dataset_path);

end

function test_unmigrated_family(test_case)

    configuration = test_case.TestData.Configuration;
    configuration.Measures.Connectedness.Enabled = true;
    verifyError(test_case,@()execute_measures(configuration,test_case.TestData.Dataset),'SystemicRisk:UnsupportedExecution');

end

function test_unmigrated_operations(test_case)

    configuration = test_case.TestData.Configuration;
    configuration.Comparison.Enabled = true;
    verifyError(test_case,@()execute_measures(configuration,test_case.TestData.Dataset),'SystemicRisk:UnsupportedExecution');
    configuration.Comparison.Enabled = false;
    configuration.Analysis.Dataset = true;
    verifyError(test_case,@()execute_measures(configuration,test_case.TestData.Dataset),'SystemicRisk:UnsupportedExecution');

end

function test_output_collision(test_case)

    configuration = test_case.TestData.Configuration;
    result_path = fullfile(configuration.Output.ResultDirectory,configuration.Output.ResultPrefix + "Component.mat");
    sentinel = 42;
    save(result_path,'sentinel');
    verifyError(test_case,@()execute_measures(configuration,test_case.TestData.Dataset),'SystemicRisk:OutputExists');
    contents = load(result_path,'sentinel');
    verifyEqual(test_case,contents.sentinel,sentinel);

end

function test_missing_template(test_case)

    configuration = test_case.TestData.Configuration;
    configuration.Output.SaveMAT = false;
    configuration.Output.SaveExcel = true;
    configuration.Output.TemplateDirectory = configuration.Output.ResultDirectory;
    verifyError(test_case,@()execute_measures(configuration,test_case.TestData.Dataset),'SystemicRisk:InvalidTemplate');

end

function test_insufficient_component_sample(test_case)

    configuration = test_case.TestData.Configuration;
    rng_before = rng();
    dataset = test_case.TestData.Dataset;
    verifyError(test_case,@()execute_measures(configuration,dataset),'SystemicRisk:InvalidComponentDataset');
    verifyEqual(test_case,rng(),rng_before);
    verifyEqual(test_case,test_case.TestData.Dataset,dataset);
    result_path = fullfile(configuration.Output.ResultDirectory,configuration.Output.ResultPrefix + "Component.mat");
    verifyFalse(test_case,isfile(result_path));
    files = dir(fullfile(configuration.Output.ResultDirectory,'*.mat'));
    verifyEqual(test_case,{files.name},{'dataset.mat'});

end

function test_input_collision(test_case)

    configuration = test_case.TestData.Configuration;
    configuration.Output.Overwrite = true;
    configuration.Dataset = fullfile(configuration.Output.ResultDirectory,configuration.Output.ResultPrefix + "Component.mat");
    dataset = test_case.TestData.Dataset;
    save(configuration.Dataset,'dataset');
    verifyError(test_case,@()execute_measures(configuration,dataset),'SystemicRisk:InvalidOutputPath');
    contents = load(configuration.Dataset,'dataset');
    verifyEqual(test_case,contents.dataset,dataset);

end
