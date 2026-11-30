function tests = test_validators()
% TEST_VALIDATORS Validate reusable value validators independently of JSON.

    tests = functiontests(localfunctions);

end

function setupOnce(test_case)

    test_directory = fileparts(mfilename('fullpath'));
    project_root = fileparts(fileparts(test_directory));
    test_case.applyFixture(matlab.unittest.fixtures.PathFixture(fullfile(project_root,'Functions','Validation')));

end

function test_boolean(test_case)

    verifyTrue(test_case,validate_boolean(true,'value'));
    verifyFalse(test_case,validate_boolean(false,'value'));
    invalid = {1,0,"true",[true false],false(0,0)};

    for i = 1:numel(invalid)
        verifyError(test_case,@()validate_boolean(invalid{i},'value'),'SystemicRisk:InvalidValue');
    end

end

function test_text(test_case)

    verifyEqual(test_case,validate_text('example','value'),"example");
    verifyEqual(test_case,validate_text("example",'value'),"example");
    invalid = {'',""," example","example ",string(missing),["a","b"],['a';'b'],['a' char(0)],1,true};

    for i = 1:numel(invalid)
        verifyError(test_case,@()validate_text(invalid{i},'value'),'SystemicRisk:InvalidValue');
    end

end

function test_number_type(test_case)

    verifyEqual(test_case,validate_number(0.5,'value',0,1,true,true,false),0.5);
    invalid = {true,"1",single(1),int32(1),[0 1],[],NaN,Inf,-Inf,1i};

    for i = 1:numel(invalid)
        verifyError(test_case,@()validate_number(invalid{i},'value',0,1,true,true,false),'SystemicRisk:InvalidValue');
    end

end

function test_number_bounds(test_case)

    verifyEqual(test_case,validate_number(0,'value',0,1,true,true,false),0);
    verifyEqual(test_case,validate_number(1,'value',0,1,true,true,false),1);
    verifyEqual(test_case,validate_number(0.5,'value',0,1,false,false,false),0.5);
    verifyError(test_case,@()validate_number(0,'value',0,1,false,true,false),'SystemicRisk:InvalidValue');
    verifyError(test_case,@()validate_number(1,'value',0,1,true,false,false),'SystemicRisk:InvalidValue');
    verifyError(test_case,@()validate_number(-1,'value',0,1,true,true,false),'SystemicRisk:InvalidValue');
    verifyError(test_case,@()validate_number(2,'value',0,1,true,true,false),'SystemicRisk:InvalidValue');
    verifyEqual(test_case,validate_number(500,'value',500,Inf,true,false,true),500);
    verifyError(test_case,@()validate_number(500.5,'value',500,Inf,true,false,true),'SystemicRisk:InvalidValue');

end

function test_discrete(test_case)

    verifyEqual(test_case,validate_discrete(0.05,'value',[0.01,0.05,0.10]),0.05);
    verifyError(test_case,@()validate_discrete(0.03,'value',[0.01,0.05,0.10]),'SystemicRisk:InvalidValue');
    verifyError(test_case,@()validate_discrete(true,'value',[0,1]),'SystemicRisk:InvalidValue');

end

function test_enum(test_case)

    verifyEqual(test_case,validate_enum('parallel','value',["serial","parallel"]),"parallel");
    verifyEqual(test_case,validate_enum("serial",'value',["serial","parallel"]),"serial");
    verifyError(test_case,@()validate_enum("Parallel",'value',["serial","parallel"]),'SystemicRisk:InvalidValue');
    verifyError(test_case,@()validate_enum("other",'value',["serial","parallel"]),'SystemicRisk:InvalidValue');
    verifyError(test_case,@()validate_enum(1,'value',"1"),'SystemicRisk:InvalidValue');

end

function test_fields(test_case)

    value = struct('First',1,'Second',2);
    validate_fields(value,{'Second','First'},'value');
    verifyError(test_case,@()validate_fields(value,{'First','Third'},'value'),'SystemicRisk:MissingField');
    verifyError(test_case,@()validate_fields(value,{'First'},'value'),'SystemicRisk:UnknownField');
    verifyError(test_case,@()validate_fields(value,{'first','Second'},'value'),'SystemicRisk:MissingField');
    verifyError(test_case,@()validate_fields([value value],{'First','Second'},'value'),'SystemicRisk:InvalidValue');
    verifyError(test_case,@()validate_fields(1,{'First'},'value'),'SystemicRisk:InvalidValue');

end

function test_filename_component(test_case)

    verifyEqual(test_case,validate_filename_component("Result-1",'value'),"Result-1");
    invalid = {".","..","a/b","a\b",['a' char(10) 'b'],""};

    if (ispc())
        invalid = [invalid {"CON","NUL.txt","COM1","a:b","a.","a?b"}];
    end

    for i = 1:numel(invalid)
        verifyError(test_case,@()validate_filename_component(invalid{i},'value'),'SystemicRisk:InvalidValue');
    end

end

function test_path_text(test_case)

    must_be_path_text("example");
    invalid = {'example',""," example",string(missing),["a","b"],1};

    for i = 1:numel(invalid)
        verifyError(test_case,@()must_be_path_text(invalid{i}),'SystemicRisk:InvalidPath');
    end

end
