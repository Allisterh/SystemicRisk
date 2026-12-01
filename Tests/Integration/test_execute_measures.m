function tests = test_execute_measures()

    tests = functiontests(localfunctions);

end

function setupOnce(test_case)

    root = string(fileparts(fileparts(fileparts(mfilename('fullpath')))));
    paths = {
        fullfile(root,'Core','Metrics')
        fullfile(root,'Core','Models')
        fullfile(root,'Core','Utilities')
        fullfile(root,'Functions','Data')
        fullfile(root,'Functions','Measures')
        fullfile(root,'Functions','Utilities')
        fullfile(root,'Functions','Validation')
    };

    for i = 1:numel(paths)
        test_case.applyFixture(matlab.unittest.fixtures.PathFixture(paths{i}));
    end

    test_case.TestData.Source = fileread(fullfile(root,'Tests','Integration','Fixtures','configuration.json'));

end

function setup(test_case)

    fixture = test_case.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture());
    root = string(fixture.Folder);
    dataset = struct();
    dataset.SchemaVersion = 1;
    dataset.Dates = datetime(2020,1,(1:5).');
    dataset.FirmNames = ["A","B","C"];
    dataset.Returns = zeros(5,3);
    dataset.DefaultDates = NaT(1,3);
    dataset_path = fullfile(root,'source.mat');
    save(dataset_path,'dataset');

    raw = jsondecode(test_case.TestData.Source);
    raw.dataset = 'source.mat';
    raw.execution.mode = 'serial';
    raw.execution.show_progress = false;
    raw.measures.component.analyze = false;
    raw.output.output_directory = 'Results';
    raw.output.save = true;
    test_case.TestData.Root = root;
    test_case.TestData.Path = fullfile(root,'configuration.json');
    test_case.TestData.Raw = raw;
    test_case.TestData.Dataset = load_dataset(dataset_path);
    test_case.TestData.Configuration = write_configuration(test_case,raw);

end

function test_unmigrated_family(test_case)

    configuration = test_case.TestData.Configuration;
    configuration.Measures.CrossQuantilogram.Enabled = true;
    verifyError(test_case,@()execute(test_case,configuration),'SystemicRisk:UnsupportedExecution');
    verifyFalse(test_case,isfolder(configuration.Output.OutputDirectory));

end

function test_unmigrated_operations(test_case)

    configuration = test_case.TestData.Configuration;
    configuration.Comparison.Enabled = true;
    verifyError(test_case,@()execute(test_case,configuration),'SystemicRisk:UnsupportedExecution');
    configuration.Comparison.Enabled = false;
    configuration.Analysis.Dataset = true;
    verifyError(test_case,@()execute(test_case,configuration),'SystemicRisk:UnsupportedExecution');

end

function test_insufficient_component_sample(test_case)

    configuration = test_case.TestData.Configuration;
    rng_before = rng();
    verifyError(test_case,@()execute(test_case,configuration),'SystemicRisk:InvalidComponentDataset');
    verifyEqual(test_case,rng(),rng_before);
    verifyEqual(test_case,load_dataset(configuration.Dataset),test_case.TestData.Dataset);
    entries = dir(fullfile(configuration.Output.OutputDirectory,'*','execution.mat'));
    assertEqual(test_case,numel(entries),1);
    directory = string(entries(1).folder);
    contents = load(fullfile(directory,'execution.mat'),'execution');
    verifyEqual(test_case,contents.execution.Status,"failed");
    verifyEqual(test_case,contents.execution.ErrorIdentifier,"SystemicRisk:InvalidComponentDataset");
    verifyEqual(test_case,read_bytes(fullfile(directory,'dataset.mat')),read_bytes(configuration.Dataset));
    verifyEqual(test_case,read_bytes(fullfile(directory,'configuration.json')),read_bytes(test_case.TestData.Path));
    verifyFalse(test_case,isfile(fullfile(directory,'component.mat')));
    verifyError(test_case,@()load_execution(test_case.TestData.Root,"latest",configuration.Output.OutputDirectory),'SystemicRisk:NoCompletedExecution');
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:IncompleteExecution');

end

function test_unsaved_failure(test_case)

    raw = test_case.TestData.Raw;
    raw.output.save = false;
    configuration = write_configuration(test_case,raw);
    verifyError(test_case,@()execute(test_case,configuration),'SystemicRisk:InvalidComponentDataset');
    verifyFalse(test_case,isfolder(configuration.Output.OutputDirectory));

end

function test_changed_configuration(test_case)

    configuration = test_case.TestData.Configuration;
    raw = test_case.TestData.Raw;
    raw.execution.random_seed = raw.execution.random_seed + 1;
    write_configuration(test_case,raw);
    verifyError(test_case,@()execute(test_case,configuration),'SystemicRisk:ExecutionInputChanged');
    verifyEmpty(test_case,dir(fullfile(configuration.Output.OutputDirectory,'*','execution.mat')));

end

function test_changed_dataset(test_case)

    configuration = test_case.TestData.Configuration;
    dataset = test_case.TestData.Dataset;
    dataset.Returns(1,1) = 0.01;
    save(configuration.Dataset,'dataset');
    verifyError(test_case,@()execute(test_case,configuration),'SystemicRisk:ExecutionInputChanged');
    verifyEqual(test_case,load_dataset(configuration.Dataset),dataset);
    verifyEmpty(test_case,dir(fullfile(configuration.Output.OutputDirectory,'*','execution.mat')));

end

function test_failed_executions_are_distinct(test_case)

    configuration = test_case.TestData.Configuration;
    verifyError(test_case,@()execute(test_case,configuration),'SystemicRisk:InvalidComponentDataset');
    verifyError(test_case,@()execute(test_case,configuration),'SystemicRisk:InvalidComponentDataset');
    entries = dir(fullfile(configuration.Output.OutputDirectory,'*','execution.mat'));
    assertEqual(test_case,numel(entries),2);
    first = load(fullfile(entries(1).folder,'execution.mat'),'execution');
    second = load(fullfile(entries(2).folder,'execution.mat'),'execution');
    verifyNotEqual(test_case,first.execution.ExecutionSerial,second.execution.ExecutionSerial);

end

function test_completed_execution_round_trip(test_case)

    % Test the persistence layer with a deterministic family fixture, not the
    % expensive financial estimators. The real runner is exercised by the
    % insufficient-sample tests and the separate numerical regression test.
    raw = test_case.TestData.Raw;
    raw.output.output_directory = 'Archived Results';
    test_case.TestData.Raw = raw;
    [configuration,fixture_result] = install_component_fixture(test_case,false);
    [results,directory] = execute(test_case,configuration);
    assertTrue(test_case,isfolder(directory));
    verifyEqual(test_case,string(fileparts(directory)),configuration.Output.OutputDirectory);
    verifyTrue(test_case,isfile(fullfile(directory,'component.mat')));
    verifyEqual(test_case,read_bytes(fullfile(directory,'dataset.mat')),read_bytes(configuration.Dataset));
    verifyEqual(test_case,read_bytes(fullfile(directory,'configuration.json')),read_bytes(test_case.TestData.Path));
    variables = whos('-file',fullfile(directory,'component.mat'));
    verifyEqual(test_case,{variables.name},{'result'});
    verifyEqual(test_case,results.Component.AbsorptionRatio,fixture_result.AbsorptionRatio);
    verifyFalse(test_case,isfield(results.Component,'Returns'));
    verifyFalse(test_case,isfield(results.Component,'BW'));
    delete(configuration.Dataset);
    delete(test_case.TestData.Path);
    [manifest,dataset,archived,loaded,selected] = load_execution(test_case.TestData.Root,"latest",configuration.Output.OutputDirectory);
    verifyEqual(test_case,selected,directory);
    verifyEqual(test_case,manifest.Status,"completed");
    local_date = datetime('now','TimeZone','local');
    verifyEqual(test_case,manifest.ExecutionDate.TimeZone,local_date.TimeZone);
    verifyEqual(test_case,manifest.ExecutionEndDate.TimeZone,local_date.TimeZone);
    verifyEqual(test_case,loaded.Component.ExecutionDate.TimeZone,local_date.TimeZone);
    verifyEqual(test_case,loaded.Component.ResultDate.TimeZone,local_date.TimeZone);
    verifyNotEmpty(test_case,regexp(char(manifest.ExecutionSerial),'^[0-9a-f]{32}$','once'));
    [~,directory_name] = fileparts(directory);
    verifyNotEmpty(test_case,regexp(char(directory_name),'^[0-9]{8}_[0-9]{6}_[0-9]{3}_[0-9a-f]{32}$','once'));
    verifyEqual(test_case,directory_name,string(manifest.ExecutionDate,"yyyyMMdd_HHmmss_SSS") + "_" + manifest.ExecutionSerial);
    verifyEqual(test_case,dataset,test_case.TestData.Dataset);
    verifyEqual(test_case,archived,configuration);
    verifyEqual(test_case,loaded,results);
    relative_directory = fullfile("Archived Results",directory_name);
    [~,~,~,explicit_results,explicit_directory] = load_execution(test_case.TestData.Root,relative_directory,configuration.Output.OutputDirectory);
    verifyEqual(test_case,explicit_directory,directory);
    verifyEqual(test_case,explicit_results,results);
    verifyEqual(test_case,loaded.Component.ExecutionSerial,manifest.ExecutionSerial);
    verifyEqual(test_case,loaded.Component.ExecutionDate,manifest.ExecutionDate);
    verifyTrue(test_case,loaded.Component.ResultDate <= manifest.ExecutionEndDate);

    % A newer interrupted execution must not replace the latest completed one.
    execution = manifest;
    execution.ExecutionSerial = "0123456789abcdef0123456789abcdef";
    execution.ExecutionDate = manifest.ExecutionEndDate + seconds(1);
    execution.ExecutionEndDate = NaT('TimeZone',execution.ExecutionDate.TimeZone);
    execution.Status = "running";
    execution.CompletedFamilies = strings(1,0);
    interrupted = fullfile(configuration.Output.OutputDirectory,'interrupted_fixture');
    mkdir(interrupted);
    save(fullfile(interrupted,'execution.mat'),'execution');
    [~,~,~,~,selected] = load_execution(test_case.TestData.Root,"latest",configuration.Output.OutputDirectory);
    verifyEqual(test_case,selected,directory);

    % An archive created in another time zone remains analyzable.
    execution = manifest;
    alternate_zone = 'Pacific/Auckland';

    if (strcmp(manifest.ExecutionDate.TimeZone,alternate_zone))
        alternate_zone = 'America/New_York';
    end

    execution.ExecutionDate.TimeZone = alternate_zone;
    execution.ExecutionEndDate.TimeZone = alternate_zone;
    result = results.Component;
    result.ExecutionDate.TimeZone = alternate_zone;
    result.ResultDate.TimeZone = alternate_zone;
    save(fullfile(directory,'execution.mat'),'execution');
    save(fullfile(directory,'component.mat'),'result');
    [alternate_manifest,~,~,alternate_results] = load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory);
    verifyEqual(test_case,alternate_manifest.ExecutionDate.TimeZone,alternate_zone);
    verifyEqual(test_case,alternate_results.Component.ResultDate.TimeZone,alternate_zone);
    verifyTrue(test_case,alternate_manifest.ExecutionDate == manifest.ExecutionDate);

    % Unzoned timestamps are not valid execution metadata.
    result.ResultDate.TimeZone = '';
    save(fullfile(directory,'component.mat'),'result');
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidExecution');
    result.ResultDate = alternate_results.Component.ResultDate;
    result.ExecutionSerial = "wrong_execution";
    save(fullfile(directory,'component.mat'),'result');
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidExecution');

end

function test_invalid_execution_serial(test_case)

    [configuration,~] = install_component_fixture(test_case,false);
    [results,directory] = execute(test_case,configuration);
    contents = load(fullfile(directory,'execution.mat'),'execution');
    execution = contents.execution;
    result = results.Component;
    invalid_serials = ["0123456789abcdef0123456789abcde", ...
        "0123456789abcdef0123456789abcdef0", ...
        "0123456789ABCDEF0123456789ABCDEF", ...
        "0123456789abcdef0123456789abcdeg"];

    for i = 1:numel(invalid_serials)
        execution.ExecutionSerial = invalid_serials(i);
        result.ExecutionSerial = invalid_serials(i);
        save(fullfile(directory,'execution.mat'),'execution');
        save(fullfile(directory,'component.mat'),'result');
        verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidExecution');
    end

end

function test_workspace_only_result(test_case)

    [~,fixture_result] = install_component_fixture(test_case,false);
    raw = test_case.TestData.Raw;
    raw.output.save = false;
    configuration = write_configuration(test_case,raw);
    [results,directory] = execute(test_case,configuration);
    verifyEqual(test_case,directory,"");
    verifyEqual(test_case,results.Component.CATFIN,fixture_result.CATFIN);
    verifyFalse(test_case,isfolder(configuration.Output.OutputDirectory));

end

function test_cancelled_execution(test_case)

    [configuration,~] = install_component_fixture(test_case,true);
    [results,directory] = execute(test_case,configuration);
    verifyEmpty(test_case,fieldnames(results));
    contents = load(fullfile(directory,'execution.mat'),'execution');
    verifyEqual(test_case,contents.execution.Status,"cancelled");
    verifyFalse(test_case,isfile(fullfile(directory,'component.mat')));
    verifyError(test_case,@()load_execution(test_case.TestData.Root,"latest",configuration.Output.OutputDirectory),'SystemicRisk:NoCompletedExecution');

end

function test_connectedness_execution_round_trip(test_case)

    configuration = install_connectedness_dataset(test_case,false);
    dataset = test_case.TestData.Dataset;
    [results,directory] = execute(test_case,configuration);
    assertEqual(test_case,fieldnames(results),{'Connectedness'});
    verifyTrue(test_case,isfile(fullfile(directory,'connectedness.mat')));
    verifyFalse(test_case,isfile(fullfile(directory,'component.mat')));
    result = results.Connectedness;
    settings = configuration.Measures.Connectedness;
    returns = dataset.Returns;
    returns(12:end,3) = NaN;
    windows = extract_rolling_windows(returns,settings.WindowLength);
    cross_group = dataset.Groups.Membership(:) ~= dataset.Groups.Membership;

    for i = 1:numel(windows)
        am = causal_adjacency(windows{i},settings.GrangerSignificance,settings.RobustPValues);
        verifyEqual(test_case,result.AdjacencyMatrices{i},am);
        verifyEqual(test_case,result.DCI(i),sum(am(:)) / 6);
        verifyEqual(test_case,result.ConnectionsInOut(i),sum(am(:)) / 2);
        verifyEqual(test_case,result.ConnectionsInOutOther(i),sum(am(cross_group)) / 3);
    end

    verifyEqual(test_case,result.ObservationIndices,extract_rolling_windows((1:22).',settings.WindowLength));
    verifyEqual(test_case,load_dataset(configuration.Dataset),dataset);
    verifyEqual(test_case,read_bytes(fullfile(directory,'dataset.mat')),read_bytes(configuration.Dataset));
    verifyEqual(test_case,read_bytes(fullfile(directory,'configuration.json')),read_bytes(test_case.TestData.Path));
    delete(configuration.Dataset);
    delete(test_case.TestData.Path);
    [manifest,archived_dataset,archived_configuration,loaded] = load_execution(test_case.TestData.Root,"latest",configuration.Output.OutputDirectory);
    verifyEqual(test_case,manifest.ExpectedFamilies,"connectedness");
    verifyEqual(test_case,manifest.CompletedFamilies,"connectedness");
    verifyEqual(test_case,manifest.Status,"completed");
    verifyEqual(test_case,archived_dataset,dataset);
    verifyEqual(test_case,archived_configuration,configuration);
    verifyTrue(test_case,isequaln(loaded,results));

    result.AdjacencyMatrices{1} = zeros(2);
    save(fullfile(directory,'connectedness.mat'),'result');
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidConnectednessResult');

end

function test_connectedness_group_delimiter(test_case)

    am = [0 1 1 0;0 0 0 1;0 1 0 1;0 0 0 0];
    [dci,cio,cioo] = connectedness_metrics(am,2);
    verifyEqual(test_case,dci,5 / 12);
    verifyEqual(test_case,cio,5 / 3);
    verifyEqual(test_case,cioo,3 / 4);

end

function test_connectedness_group_availability(test_case)

    configuration = install_connectedness_dataset(test_case,false);
    configuration.Output.Save = false;
    dataset = test_case.TestData.Dataset;
    dataset = rmfield(dataset,'Groups');
    [result,stopped] = run_connectedness(dataset,configuration,[]);
    verifyFalse(test_case,stopped);
    verifyTrue(test_case,all(isnan(result.ConnectionsInOutOther)));
    dataset.Groups = struct('Names',"Group A",'ShortNames',"GA",'Membership',[1 1 1]);
    [result_single,stopped] = run_connectedness(dataset,configuration,[]);
    verifyFalse(test_case,stopped);
    verifyEqual(test_case,result_single.ConnectionsInOutOther,zeros(22,1));
    verifyEqual(test_case,result_single.AdjacencyMatrices,result.AdjacencyMatrices);

end

function test_connectedness_workspace_only(test_case)

    configuration = install_connectedness_dataset(test_case,false);
    raw = test_case.TestData.Raw;
    raw.output.save = false;
    configuration = write_configuration(test_case,raw);
    [results,directory] = execute(test_case,configuration);
    verifyEqual(test_case,directory,"");
    verifyEqual(test_case,fieldnames(results),{'Connectedness'});
    verifyFalse(test_case,isfolder(configuration.Output.OutputDirectory));

end

function test_multi_family_execution(test_case)

    [~,fixture_result] = install_component_fixture(test_case,false);
    configuration = install_connectedness_dataset(test_case,true);
    [results,directory] = execute(test_case,configuration);
    assertEqual(test_case,fieldnames(results),{'Component';'Connectedness'});
    verifyTrue(test_case,isfile(fullfile(directory,'component.mat')));
    verifyTrue(test_case,isfile(fullfile(directory,'connectedness.mat')));
    verifyEqual(test_case,results.Component.AbsorptionRatio,fixture_result.AbsorptionRatio);
    verifyEqual(test_case,results.Component.ExecutionSerial,results.Connectedness.ExecutionSerial);
    verifyEqual(test_case,results.Component.ExecutionDate,results.Connectedness.ExecutionDate);
    [manifest,~,~,loaded] = load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory);
    verifyEqual(test_case,manifest.ExpectedFamilies,["component","connectedness"]);
    verifyEqual(test_case,manifest.CompletedFamilies,manifest.ExpectedFamilies);
    verifyEqual(test_case,manifest.Status,"completed");
    verifyTrue(test_case,isequaln(loaded,results));
    result = results.Connectedness;
    result.ExecutionSerial = "0123456789abcdef0123456789abcdef";
    save(fullfile(directory,'connectedness.mat'),'result');
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidExecution');
    delete(fullfile(directory,'connectedness.mat'));
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidExecution');

end

function test_multi_family_failure(test_case)

    install_component_fixture(test_case,false);
    install_connectedness_dataset(test_case,true);
    raw = test_case.TestData.Raw;
    raw.measures.connectedness.window_length = 252;
    configuration = write_configuration(test_case,raw);
    verifyError(test_case,@()execute(test_case,configuration),'SystemicRisk:InvalidConnectednessDataset');
    entries = dir(fullfile(configuration.Output.OutputDirectory,'*','execution.mat'));
    assertEqual(test_case,numel(entries),1);
    directory = string(entries(1).folder);
    contents = load(fullfile(directory,'execution.mat'),'execution');
    verifyEqual(test_case,contents.execution.Status,"failed");
    verifyEqual(test_case,contents.execution.ExpectedFamilies,["component","connectedness"]);
    verifyEqual(test_case,contents.execution.CompletedFamilies,"component");
    verifyTrue(test_case,isfile(fullfile(directory,'component.mat')));
    verifyFalse(test_case,isfile(fullfile(directory,'connectedness.mat')));
    verifyError(test_case,@()load_execution(test_case.TestData.Root,"latest",configuration.Output.OutputDirectory),'SystemicRisk:NoCompletedExecution');

end

function test_multi_family_cancellation(test_case)

    install_component_fixture(test_case,false);
    configuration = install_connectedness_dataset(test_case,true);
    stub_directory = fullfile(test_case.TestData.Root,'connectedness_stub');
    mkdir(stub_directory);
    stub_path = fullfile(stub_directory,'run_connectedness.m');
    file_id = fopen(stub_path,'wt');
    assert(file_id ~= -1);
    cleanup = onCleanup(@()fclose(file_id));
    fprintf(file_id,'function [result,stopped] = run_connectedness(~,~,~)\n    result = [];\n    stopped = true;\nend\n');
    clear cleanup;
    test_case.applyFixture(matlab.unittest.fixtures.PathFixture(stub_directory));
    clear run_connectedness;
    test_case.addTeardown(@()clear_connectedness_runner());
    assertEqual(test_case,string(which('run_connectedness')),stub_path);
    [results,directory] = execute(test_case,configuration);
    verifyEqual(test_case,fieldnames(results),{'Component'});
    contents = load(fullfile(directory,'execution.mat'),'execution');
    verifyEqual(test_case,contents.execution.Status,"cancelled");
    verifyEqual(test_case,contents.execution.CompletedFamilies,"component");
    verifyTrue(test_case,isfile(fullfile(directory,'component.mat')));
    verifyFalse(test_case,isfile(fullfile(directory,'connectedness.mat')));
    verifyError(test_case,@()load_execution(test_case.TestData.Root,"latest",configuration.Output.OutputDirectory),'SystemicRisk:NoCompletedExecution');

end

function test_spillover_execution_round_trip(test_case)

    configuration = install_spillover_dataset(test_case,false);
    dataset = test_case.TestData.Dataset;
    settings = configuration.Measures.Spillover;
    rng_before = rng();
    [results,directory] = execute(test_case,configuration);
    verifyEqual(test_case,rng(),rng_before);
    assertEqual(test_case,fieldnames(results),{'Spillover'});
    verifyTrue(test_case,isfile(fullfile(directory,'spillover.mat')));
    result = results.Spillover;

    indices = [1 11 21 22];
    verifyEqual(test_case,result.WindowsIndices,indices);
    windows = extract_rolling_windows((1:22).',settings.WindowLength);
    verifyEqual(test_case,result.ObservationIndices,windows(indices));
    returns = dataset.Returns;
    returns(22,3) = NaN;
    windows = extract_rolling_windows(returns,settings.WindowLength);

    previous_stream = RandStream.getGlobalStream();
    cleanup_stream = onCleanup(@()RandStream.setGlobalStream(previous_stream));
    for i = indices
        stream = RandStream('Threefry','Seed',configuration.Execution.RandomSeed);
        stream.Substream = i;
        RandStream.setGlobalStream(stream);
        vd = variance_decomposition(windows{i},'G',settings.VARLags,settings.ForecastHorizon);
        verifyEqual(test_case,result.VarianceDecompositions{i},vd,AbsTol=1e-10);
    end
    clear cleanup_stream;

    x = datenum(dataset.Dates); %#ok<DATNM>
    for i = setdiff(1:22,indices)
        expected = zeros(3);
        for j = 1:3
            for k = 1:3
                values = cellfun(@(vd)vd(j,k),result.VarianceDecompositions(indices));
                expected(j,k) = spline(x(indices),values,x(i));
            end
        end
        expected = expected ./ sum(expected,2);
        verifyEqual(test_case,result.VarianceDecompositions{i},expected,AbsTol=1e-10);
    end

    for i = 1:22
        [sf,st,sn,si] = spillover_metrics(result.VarianceDecompositions{i});
        if (i == 22)
            sf(3) = NaN;
            st(3) = NaN;
            sn(3) = NaN;
        end
        verifyTrue(test_case,isequaln(result.SpilloversFrom(i,:),sf));
        verifyTrue(test_case,isequaln(result.SpilloversTo(i,:),st));
        verifyTrue(test_case,isequaln(result.SpilloversNet(i,:),sn));
        verifyEqual(test_case,result.SpilloverIndex(i),si);
    end

    verifyEqual(test_case,load_dataset(configuration.Dataset),dataset);
    verifyEqual(test_case,read_bytes(fullfile(directory,'dataset.mat')),read_bytes(configuration.Dataset));
    verifyEqual(test_case,read_bytes(fullfile(directory,'configuration.json')),read_bytes(test_case.TestData.Path));
    delete(configuration.Dataset);
    delete(test_case.TestData.Path);
    [manifest,archived_dataset,archived_configuration,loaded] = load_execution(test_case.TestData.Root,"latest",configuration.Output.OutputDirectory);
    verifyEqual(test_case,manifest.ExpectedFamilies,"spillover");
    verifyEqual(test_case,manifest.CompletedFamilies,"spillover");
    verifyEqual(test_case,manifest.Status,"completed");
    verifyEqual(test_case,archived_dataset,dataset);
    verifyEqual(test_case,archived_configuration,configuration);
    verifyTrue(test_case,isequaln(loaded,results));

    original_result = result;
    result.WindowsIndices(end) = 21;
    save(fullfile(directory,'spillover.mat'),'result');
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidSpilloverResult');
    result = original_result;
    result.SpilloversFrom(end,3) = 0;
    save(fullfile(directory,'spillover.mat'),'result');
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidSpilloverResult');

end

function test_spillover_workspace_only(test_case)

    configuration = install_spillover_dataset(test_case,false);
    raw = test_case.TestData.Raw;
    raw.output.save = false;
    raw.measures.spillover.fevd_type = 'orthogonal';
    raw.measures.spillover.window_step = 1;
    configuration = write_configuration(test_case,raw);
    [results,directory] = execute(test_case,configuration);
    verifyEqual(test_case,directory,"");
    verifyEqual(test_case,fieldnames(results),{'Spillover'});
    verifyEqual(test_case,results.Spillover.WindowsIndices,1:22);
    verifyFalse(test_case,isfolder(configuration.Output.OutputDirectory));

end

function test_spillover_invalid_dataset(test_case)

    configuration = install_spillover_dataset(test_case,false);
    dataset = test_case.TestData.Dataset;
    dataset.Returns(:,1) = NaN;
    verifyError(test_case,@()run_spillover(dataset,configuration,[]),'SystemicRisk:InvalidSpilloverDataset');
    dataset = test_case.TestData.Dataset;
    configuration.Measures.Spillover.WindowLength = 22;
    verifyError(test_case,@()run_spillover(dataset,configuration,[]),'SystemicRisk:InvalidSpilloverDataset');

end

function test_spillover_multi_family_execution(test_case)

    install_component_fixture(test_case,false);
    configuration = install_spillover_dataset(test_case,true);
    [results,directory] = execute(test_case,configuration);
    assertEqual(test_case,fieldnames(results),{'Component';'Connectedness';'Spillover'});
    verifyEqual(test_case,results.Component.ExecutionSerial,results.Spillover.ExecutionSerial);
    verifyEqual(test_case,results.Connectedness.ExecutionSerial,results.Spillover.ExecutionSerial);
    [manifest,~,~,loaded] = load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory);
    verifyEqual(test_case,manifest.ExpectedFamilies,["component","connectedness","spillover"]);
    verifyEqual(test_case,manifest.CompletedFamilies,manifest.ExpectedFamilies);
    verifyTrue(test_case,isequaln(loaded,results));

end

function test_tail_dependence_execution_round_trip(test_case)

    configuration = install_tail_dependence_dataset(test_case,false);
    dataset = test_case.TestData.Dataset;
    settings = configuration.Measures.TailDependence;
    rng_before = rng();
    [results,directory] = execute(test_case,configuration);
    verifyEqual(test_case,rng(),rng_before);
    assertEqual(test_case,fieldnames(results),{'TailDependence'});
    verifyTrue(test_case,isfile(fullfile(directory,'tail_dependence.mat')));
    result = results.TailDependence;
    verifyEqual(test_case,result.EffectiveTailWindowLength,42);

    % Compare the scheduled pair calculations with the full matrix estimator.
    returns = dataset.Returns;
    returns(46:end,3) = NaN;
    [chi,~] = asymptotic_tail_dependence(returns,'L',settings.WindowLength,settings.TailFraction,settings.InitialSamplePenalty);
    [achi,adr] = chi_metrics(chi);
    verifyTrue(test_case,isequaln(result.AverageChi,achi));
    verifyTrue(test_case,isequaln(result.AsymptoticDependenceRate,adr));

    % Independently reconstruct the legacy firm tasks, including distress
    % masking and the seed/substream used by each task.
    previous_stream = RandStream.getGlobalStream();
    cleanup_stream = onCleanup(@()RandStream.setGlobalStream(previous_stream));
    expected = NaN(48,3);
    for i = 1:3
        stream = RandStream('Threefry','Seed',configuration.Execution.RandomSeed);
        stream.Substream = i;
        RandStream.setGlobalStream(stream);
        offset = 48;
        if (i == 3)
            offset = 45;
        end
        y = extract_rolling_windows(returns(1:offset,i),settings.WindowLength);
        x = extract_rolling_windows(returns(1:offset,[1:i-1 i+1:3]),settings.WindowLength);
        for j = 1:offset
            predictors = x{j};
            predictors(isnan(predictors)) = 0;
            [~,lambda] = lasso_quantile_regression(y{j},predictors,settings.FRMQuantile,settings.FRMMaxSteps);
            expected(j,i) = abs(lambda);
        end
    end
    clear cleanup_stream;
    verifyTrue(test_case,isequaln(result.FRMLambdas,expected));
    verifyTrue(test_case,isequaln(result.FinancialRiskMeter,mean(expected,2,'omitnan')));
    verifyTrue(test_case,all(isnan(result.FRMLambdas(46:end,3))));
    verifyEqual(test_case,load_dataset(configuration.Dataset),dataset);
    verifyEqual(test_case,read_bytes(fullfile(directory,'dataset.mat')),read_bytes(configuration.Dataset));
    verifyEqual(test_case,read_bytes(fullfile(directory,'configuration.json')),read_bytes(test_case.TestData.Path));
    delete(configuration.Dataset);
    delete(test_case.TestData.Path);
    [manifest,archived_dataset,archived_configuration,loaded] = load_execution(test_case.TestData.Root,"latest",configuration.Output.OutputDirectory);
    verifyEqual(test_case,manifest.ExpectedFamilies,"tail_dependence");
    verifyEqual(test_case,manifest.CompletedFamilies,"tail_dependence");
    verifyEqual(test_case,manifest.Status,"completed");
    verifyEqual(test_case,archived_dataset,dataset);
    verifyEqual(test_case,archived_configuration,configuration);
    verifyTrue(test_case,isequaln(loaded,results));

    original_result = result;
    result.FRMLambdas(end,3) = 0;
    save(fullfile(directory,'tail_dependence.mat'),'result');
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidTailDependenceResult');
    result = original_result;
    result.EffectiveTailWindowLength = 21;
    save(fullfile(directory,'tail_dependence.mat'),'result');
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidTailDependenceResult');

end

function test_tail_dependence_distress_alignment(test_case)

    install_tail_dependence_dataset(test_case,false);
    returns = test_case.TestData.Dataset.Returns;
    [chi,chi_bar] = asymptotic_tail_dependence(returns,'L',21,0.1,0.5);
    returns(46:end,3) = NaN;
    [masked,masked_bar] = asymptotic_tail_dependence(returns,'L',21,0.1,0.5);

    % A missing observation must not invalidate earlier date pages.
    verifyTrue(test_case,isequaln(masked(:,:,1:45),chi(:,:,1:45)));
    verifyTrue(test_case,isequaln(masked_bar(:,:,1:45),chi_bar(:,:,1:45)));
    verifyTrue(test_case,all(isnan(masked(3,:,46:end)),'all'));
    verifyTrue(test_case,all(isnan(masked(:,3,46:end)),'all'));
    verifyTrue(test_case,all(isnan(masked_bar(3,:,46:end)),'all'));
    verifyTrue(test_case,all(isnan(masked_bar(:,3,46:end)),'all'));
    verifyTrue(test_case,isequaln(masked(1:2,1:2,:),chi(1:2,1:2,:)));
    verifyTrue(test_case,isequaln(masked_bar(1:2,1:2,:),chi_bar(1:2,1:2,:)));

end

function test_tail_dependence_workspace_only(test_case)

    install_tail_dependence_dataset(test_case,true);
    raw = test_case.TestData.Raw;
    raw.output.save = false;
    configuration = write_configuration(test_case,raw);
    rng_before = rng();
    [first,directory] = execute(test_case,configuration);
    [second,second_directory] = execute(test_case,configuration);
    verifyEqual(test_case,rng(),rng_before);
    verifyEqual(test_case,directory,"");
    verifyEqual(test_case,second_directory,"");
    verifyEqual(test_case,fieldnames(first),{'TailDependence'});
    verifyTrue(test_case,isequaln(first.TailDependence.FRMLambdas,second.TailDependence.FRMLambdas));
    verifyTrue(test_case,isequaln(first.TailDependence.FinancialRiskMeter,second.TailDependence.FinancialRiskMeter));
    verifyFalse(test_case,isfolder(configuration.Output.OutputDirectory));

end

function test_tail_dependence_invalid_dataset(test_case)

    configuration = install_tail_dependence_dataset(test_case,false);
    dataset = test_case.TestData.Dataset;
    dataset.Returns(10,1) = NaN;
    verifyError(test_case,@()run_tail_dependence(dataset,configuration,[]),'SystemicRisk:InvalidTailDependenceDataset');
    dataset = test_case.TestData.Dataset;
    dataset.DefaultDates(3) = dataset.Dates(22);
    verifyError(test_case,@()run_tail_dependence(dataset,configuration,[]),'SystemicRisk:InvalidTailDependenceDataset');
    dataset = test_case.TestData.Dataset;
    configuration.Measures.TailDependence.WindowLength = 24;
    verifyError(test_case,@()run_tail_dependence(dataset,configuration,[]),'SystemicRisk:InvalidTailDependenceDataset');

end

function test_tail_dependence_multi_family_execution(test_case)

    install_tail_dependence_dataset(test_case,false);
    raw = test_case.TestData.Raw;
    raw.measures.connectedness.enabled = true;
    raw.measures.connectedness.analyze = false;
    raw.measures.connectedness.window_length = 21;
    raw.measures.spillover.enabled = true;
    raw.measures.spillover.analyze = false;
    raw.measures.spillover.window_length = 21;
    raw.measures.spillover.var_lags = 1;
    configuration = write_configuration(test_case,raw);
    [results,directory] = execute(test_case,configuration);
    assertEqual(test_case,fieldnames(results),{'Connectedness';'Spillover';'TailDependence'});
    verifyEqual(test_case,results.Connectedness.ExecutionSerial,results.TailDependence.ExecutionSerial);
    verifyEqual(test_case,results.Spillover.ExecutionSerial,results.TailDependence.ExecutionSerial);
    [manifest,~,~,loaded] = load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory);
    verifyEqual(test_case,manifest.ExpectedFamilies,["connectedness","spillover","tail_dependence"]);
    verifyEqual(test_case,manifest.CompletedFamilies,manifest.ExpectedFamilies);
    verifyTrue(test_case,isequaln(loaded,results));

end

function [results,directory] = execute(test_case,configuration)

    [results,directory] = execute_measures(configuration,test_case.TestData.Dataset,test_case.TestData.Root,test_case.TestData.Path);

end

function configuration = write_configuration(test_case,raw)

    file_id = fopen(test_case.TestData.Path,'wb');
    assert(file_id ~= -1);
    cleanup = onCleanup(@()fclose(file_id));
    fwrite(file_id,unicode2native(jsonencode(raw),'UTF-8'),'uint8');
    clear cleanup;
    configuration = load_configuration(test_case.TestData.Root,test_case.TestData.Path);

end

function bytes = read_bytes(path)

    file_id = fopen(path,'rb');
    assert(file_id ~= -1);
    cleanup = onCleanup(@()fclose(file_id));
    bytes = fread(file_id,Inf,'*uint8');

end

function [configuration,result] = install_component_fixture(test_case,stopped)

    root = test_case.TestData.Root;
    raw = test_case.TestData.Raw;
    raw.measures.component.window_length = 21;
    test_case.TestData.Raw = raw;
    configuration = write_configuration(test_case,raw);
    dataset = test_case.TestData.Dataset;
    t = 22;
    n = 3;
    dataset.Dates = datetime(2020,1,(1:t).');
    dataset.Returns = zeros(t,n);
    save(configuration.Dataset,'dataset');
    test_case.TestData.Dataset = load_dataset(configuration.Dataset);

    result = struct();
    result.TailProbability = 1 - configuration.Measures.Component.CATFINConfidenceLevel;
    result.AbsorptionRatio = zeros(t,1);
    result.CATFIN = zeros(t,1);
    result.CorrelationSurprise = zeros(t,1);
    result.TurbulenceIndex = zeros(t,1);
    result.CATFINReturns = zeros(t,1);
    result.CATFINVaRs = zeros(t,4);
    result.CATFINFirstCoefficients = [1 0 0 0];
    result.CATFINFirstExplained = 100;
    result.CATFINPCAIndices = 1:4;
    result.PCAObservationIndices = extract_rolling_windows((1:t).',21);
    result.PCAFirmIndices = repmat({1:n},t,1);
    result.PCACoefficients = repmat({eye(n)},t,1);
    result.PCAExplained = repmat({[100;0;0]},t,1);
    result.PCAScores = cellfun(@(indices)zeros(numel(indices),n),result.PCAObservationIndices,'UniformOutput',false);
    result.PCACoefficientsOverall = eye(n);
    result.PCAExplainedOverall = [100;0;0];
    result.PCAScoresOverall = zeros(t,n);

    stub_directory = fullfile(root,'stub');
    mkdir(stub_directory);
    save(fullfile(stub_directory,'fixture.mat'),'result','stopped');
    stub_path = fullfile(stub_directory,'run_component.m');
    file_id = fopen(stub_path,'wt');
    assert(file_id ~= -1);
    cleanup = onCleanup(@()fclose(file_id));
    fprintf(file_id,'function [result,stopped] = run_component(~,~,~)\n    data = load(fullfile(fileparts(mfilename(''fullpath'')),''fixture.mat''));\n    result = data.result;\n    stopped = data.stopped;\nend\n');
    clear cleanup;
    test_case.applyFixture(matlab.unittest.fixtures.PathFixture(stub_directory));
    clear run_component;
    test_case.addTeardown(@()clear_runner());
    assertEqual(test_case,string(which('run_component')),stub_path);

end

function configuration = install_connectedness_dataset(test_case,component)

    raw = test_case.TestData.Raw;
    raw.measures.component.enabled = component;
    raw.measures.component.analyze = false;
    raw.measures.connectedness.enabled = true;
    raw.measures.connectedness.analyze = false;
    raw.measures.connectedness.window_length = 21;
    test_case.TestData.Raw = raw;
    configuration = write_configuration(test_case,raw);

    dataset = test_case.TestData.Dataset;
    dataset.Dates = datetime(2020,1,(1:22).');
    stream = RandStream('mt19937ar','Seed',23);
    dataset.Returns = 0.01 .* randn(stream,22,3);
    dataset.DefaultDates(3) = dataset.Dates(12);
    dataset.Groups = struct('Names',["Group A";"Group B"],'ShortNames',["GA";"GB"],'Membership',[1 2 1]);
    save(configuration.Dataset,'dataset');
    test_case.TestData.Dataset = load_dataset(configuration.Dataset);

end

function configuration = install_spillover_dataset(test_case,component)

    raw = test_case.TestData.Raw;
    raw.measures.component.enabled = component;
    raw.measures.component.analyze = false;
    raw.measures.connectedness.enabled = component;
    raw.measures.connectedness.analyze = false;
    raw.measures.connectedness.window_length = 21;
    raw.measures.spillover.enabled = true;
    raw.measures.spillover.analyze = false;
    raw.measures.spillover.window_length = 21;
    raw.measures.spillover.window_step = 10;
    raw.measures.spillover.var_lags = 1;
    test_case.TestData.Raw = raw;
    configuration = write_configuration(test_case,raw);

    dataset = test_case.TestData.Dataset;
    dataset.Dates = datetime(2020,1,(1:22).');
    stream = RandStream('mt19937ar','Seed',23);
    dataset.Returns = 0.01 .* randn(stream,22,3);
    dataset.DefaultDates(3) = dataset.Dates(22);
    save(configuration.Dataset,'dataset');
    test_case.TestData.Dataset = load_dataset(configuration.Dataset);

end

function configuration = install_tail_dependence_dataset(test_case,state_variables)

    raw = test_case.TestData.Raw;
    raw.measures.component.enabled = false;
    raw.measures.component.analyze = false;
    raw.measures.tail_dependence.enabled = true;
    raw.measures.tail_dependence.analyze = false;
    raw.measures.tail_dependence.window_length = 21;
    raw.measures.tail_dependence.frm_max_steps = 50;
    test_case.TestData.Raw = raw;
    configuration = write_configuration(test_case,raw);

    dataset = test_case.TestData.Dataset;
    dataset.Dates = datetime(2020,1,(1:48).');
    stream = RandStream('mt19937ar','Seed',23);
    dataset.Returns = 0.01 .* randn(stream,48,3);
    dataset.Returns(2,1) = dataset.Returns(1,1);
    dataset.DefaultDates(3) = dataset.Dates(46);

    if (state_variables)
        dataset.StateVariableNames = "State";
        dataset.StateVariables = randn(stream,48,1);
    end

    save(configuration.Dataset,'dataset');
    test_case.TestData.Dataset = load_dataset(configuration.Dataset);

end

function clear_runner()

    clear run_component;

end

function clear_connectedness_runner()

    clear run_connectedness;

end
