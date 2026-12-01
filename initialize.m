%% VERSION CHECK

%if (verLessThan('MATLAB','23.2'))
%    error('SystemicRisk:UnsupportedMATLABVersion','The minimum required MATLAB version is R2023b.');
%end

%% CLEANUP

clc();
clearvars();
clear global;

close('all','force');
delete(allchild(groot()));

fclose('all');

rng('default');

%% ENVIRONMENT

project_root = string(fileparts(mfilename('fullpath')));

restoredefaultpath();
cd(project_root);

clear RESTOREDEFAULTPATH_EXECUTED;

%% PATHS

source_paths = {
    fullfile(project_root,'Core','Metrics')
    fullfile(project_root,'Core','Models')
    fullfile(project_root,'Core','Utilities')
    fullfile(project_root,'Functions','Data')
    fullfile(project_root,'Functions','Dataset')
    fullfile(project_root,'Functions','Measures')
    fullfile(project_root,'Functions','Plotting')
    fullfile(project_root,'Functions','Utilities')
    fullfile(project_root,'Functions','Validation')
};

if (~all(isfolder([source_paths{:}])))
    error('SystemicRisk:InvalidProjectRoot','The project root does not contain all required source directories.');
end

addpath(project_root,source_paths{:});
rehash();

clear source_paths;