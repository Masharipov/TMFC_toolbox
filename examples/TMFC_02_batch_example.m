%% TMFC batch example (v1.9.8)
% Analyse existing estimated first-level SPM GLMs without interactive dialogs.
% Add SPM and TMFC toolbox (including its subfolders) to the MATLAB path.
% Edit the settings below. Run in MATLAB or use:
% matlab -batch "run('\path\to\TMFC_batch_example.m')"
% Ensure that subject-level GLMs are compatible with the selected session mode.
clear
clc

%% User settings

study_dir = '\path\to\study\Subjects';
project_dir = '\path\to\study\TMFC_project';
subject_names = {'sub-001','sub-002','sub-003'};
glm_subfolder = fullfile('stats','Standard_GLM');

% Select subjects by their indices in the project
subjects = [];             % All subjects
% subjects = 3:10;         % A range of subjects
% subjects = [1 3 5];      % An explicit list of subjects

% Select stages to run. Remove stages that are not needed.
% BSC requires LSS.
% BGFC requires FIR. 
% gPPI and gPPI-FIR require VOI and PPI.
% Custom contrasts require the corresponding connectivity results.
stages = {'LSS','BSC','FIR','BGFC','VOI','PPI','gPPI','gPPI_FIR', ...
          'BSC_contrasts','gPPI_contrasts','gPPI_FIR_contrasts'};

% Set to true to load a project previously created by this example.
% Keep scientific settings unchanged; select only unfinished stages/subjects.
resume_project = false;


% Project settings
%--------------------------------------------------------------------------
session_mode = 'strict';   % 'strict': same number and order of runs across subjects
                           % 'repeated': same conditions across runs; run counts may vary
analysis = 1;              % 1 = both, 2 = ROI-to-ROI, 3 = seed-to-voxel
parallel = 1;              % 0 = serial, 1 = parallel mode
nWorkers = 4;              % Maximum number of parallel workers
maxmem = 2^32;             % Working memory budget per worker (4 GiB)
ufp = 0.001;               % Uncorrected p-value threshold for ReML estimation


% ROI set specification
% Uncomment one ROI type below and comment out the others.
%--------------------------------------------------------------------------
ROI_definition.set_name = 'My_ROIs';
ROI_definition.crop_threshold = []; % Remove ROIs with retained volume <= threshold (%); [] = disabled
ROI_definition.GUI = 0;             % No interactive dialogs

% =====================[Type 1: Binary ROI images]=========================
% The same binary ROI images are used for all subjects.
ROI_definition.type = 'binary_images';
ROI_dir = '\path\to\study\ROI_masks';
ROI_files = {'ROI_1.nii','ROI_2.nii'};

for iROI = 1:numel(ROI_files)
    [~,ROI_definition.ROIs(iROI).name] = fileparts(ROI_files{iROI});
    ROI_definition.ROIs(iROI).path = fullfile(ROI_dir,ROI_files{iROI});
end

% ==============[Type 2: Subject-specific binary ROI images]===============
% Individual ROI images with the same ROI names and order across subjects.
% Supports both MNI and native-space analyses.
% For native-space ROI-to-ROI analysis, set analysis = 2.
%
% ROI_definition.type = 'subject_specific_binary_images';
% ROI_subfolder = 'ROI_masks';
% ROI_files = {'ROI_1.nii','ROI_2.nii'};
% for iROI = 1:numel(ROI_files)
%     [~,ROI_definition.ROIs(iROI).name] = fileparts(ROI_files{iROI});
%     for iSub = 1:numel(subject_names)
%         ROI_definition.ROIs(iROI).path(iSub).subjects = ...
%             fullfile(study_dir,subject_names{iSub},ROI_subfolder,ROI_files{iROI});
%     end
% end

% =======================[Type 3: Fixed spheres]===========================
% Spheres centred at predefined coordinates (mm).
%
% ROI_definition.type = 'fixed_spheres';
% ROI_names = {'Left_M1','Right_M1'};
% ROI_centres = [-38 -22 56; 38 -22 56];
% ROI_radii = [6 6];
% for iROI = 1:numel(ROI_names)
%     ROI_definition.ROIs(iROI).name = ROI_names{iROI};
%     ROI_definition.ROIs(iROI).X = ROI_centres(iROI,1);
%     ROI_definition.ROIs(iROI).Y = ROI_centres(iROI,2);
%     ROI_definition.ROIs(iROI).Z = ROI_centres(iROI,3);
%     ROI_definition.ROIs(iROI).radius = ROI_radii(iROI);
% end

% =============[Type 4: Moving spheres inside fixed spheres]===============
% Subject-specific activation peaks are searched within fixed spheres.
%
% ROI_definition.type = 'moving_spheres_inside_fixed_spheres';
% ROI_names = {'Left_M1','Right_M1'};
% ROI_centres = [-38 -22 56; 38 -22 56];
% fixed_radii = [12 12]; % Search region radii (mm)
% moving_radii = [6 6]; % Moving sphere radii (mm)
% for iROI = 1:numel(ROI_names)
%     ROI_definition.ROIs(iROI).name = ROI_names{iROI};
%     ROI_definition.ROIs(iROI).X = ROI_centres(iROI,1);
%     ROI_definition.ROIs(iROI).Y = ROI_centres(iROI,2);
%     ROI_definition.ROIs(iROI).Z = ROI_centres(iROI,3);
%     ROI_definition.ROIs(iROI).fixed_radius = fixed_radii(iROI);
%     ROI_definition.ROIs(iROI).moving_radius = moving_radii(iROI);
% end

% ============[Type 5: Moving spheres inside binary ROI images]============
% Subject-specific activation peaks are searched within binary ROI masks.
%
% ROI_definition.type = 'moving_spheres_inside_binary_images';
% ROI_dir = '\path\to\study\ROI_masks';
% ROI_files = {'ROI_1.nii','ROI_2.nii'};
% moving_radii = [6 6];
% for iROI = 1:numel(ROI_files)
%     [~,ROI_definition.ROIs(iROI).name] = fileparts(ROI_files{iROI});
%     ROI_definition.ROIs(iROI).path = fullfile(ROI_dir,ROI_files{iROI});
%     ROI_definition.ROIs(iROI).radius = moving_radii(iROI);
% end

% F-contrast settings (required for ROI types 4 and 5)
% F_condition_names = {'Task_A','Task_B'};
% ROI_definition.F.conditions = tmfc_get_conditions( ...
%     fullfile(study_dir,subject_names{1},glm_subfolder,'SPM.mat'), ...
%     F_condition_names,1,session_mode);
% ROI_definition.F.threshold = 0.005; % Uncorrected voxel-level p-value
% ROI_definition.F.mask = 0;          % 0 = no masking, 1 = mask by thresholded F-map


% Conditions and custom contrasts (canonical HRF only).
%--------------------------------------------------------------------------
% This example assumes two conditions in one run (strict), or two conditions
% per run (repeated). For other designs, inspect conditions and edit weights.

% Exact condition names as specified in the original SPM GLMs (SPM.Sess.U.name)
condition_names = {'Task_A','Task_B'}; 

% User-defined contrast name and contrast weights
contrast_title = 'TaskA_vs_TaskB';
contrast_weights = [1 -1];

% BSC settings
%--------------------------------------------------------------------------
BSC_summary = 'mean';         % or 'first_eigenvariate'

% Beta scrubbing settings
perform_beta_scrubbing = 1; % 1 = enabled, 0 = disabled
beta_scrubbing_options = struct('FD_thr',0.5,'time_window',12,'min_flagged_TRs',1);

% Head motion parameters (check actual motion columns in SPM.Sess.C.C)
motion_options = struct('translation_idx',[1 2 3],'rotation_idx',[4 5 6], ...
    'rotation_unit','rad','head_radius',50);

% Valid FD.mat files from TMFC_denoise can be reused.

% Alternatively, disable beta scrubbing:
% perform_beta_scrubbing = 0;

% PPI settings
%--------------------------------------------------------------------------
PPI_centering = 'with_mean_centering'; % or 'no_mean_centering'

% FIR settings
%--------------------------------------------------------------------------
FIR_window = 24;      % FIR window length (seconds)
FIR_bins = 24;        % Number of FIR time bins
write_residuals = 0;  % 1 = save residual images

% gPPI-FIR settings
%--------------------------------------------------------------------------
gPPI_FIR_window = 24;
gPPI_FIR_bins = 24;

%% Initialize or load project

spm('defaults','fmri');
spm_get_defaults('cmdline',true);
spm_jobman('initcfg');
project_file = fullfile(project_dir,'TMFC_project.mat');

if resume_project
    load(project_file,'tmfc');
    assert(strcmp(tmfc.project_path,project_dir),'Use the original project path.');
    ROI_set_number = tmfc.ROI_set_number;
else
    assert(~isfolder(project_dir) && ~isfile(project_dir),'Choose a new project folder.');
    tmfc.project_path = project_dir;
    tmfc.session_mode = session_mode;
    tmfc.subject_naming = 'original';
    tmfc.defaults = struct('headless',true, ...
                           'parallel',parallel, ...
                           'nWorkers',nWorkers, ...
                           'maxmem',maxmem, ...
                           'analysis',analysis, ...
                           'ufp',ufp);

    % Define the full cohort, even when processing only selected subjects.
    for iSub = 1:numel(subject_names)
        tmfc.subjects(iSub).name = subject_names{iSub};
        tmfc.subjects(iSub).path = fullfile(study_dir,subject_names{iSub},glm_subfolder,'SPM.mat');

        % Subject metadata for workload and memory estimation (optional)
        SPM = load(tmfc.subjects(iSub).path,'SPM').SPM;
        tmfc.subjects(iSub).nScan = SPM.nscan(:)';   % Number of scans per run
        tmfc.subjects(iSub).nVox = SPM.xVol.S;       % Number of in-mask voxels
        tmfc.subjects(iSub).nSess = numel(SPM.Sess); % Number of runs
        tmfc.subjects(iSub).nTrials = arrayfun(@(s) ...
            arrayfun(@(u) numel(u.ons),s.U),SPM.Sess,'UniformOutput',false); % Trials per condition and run
    end
    clear SPM

    % Define conditions in SPM design order.
    conditions = tmfc_get_conditions(tmfc.subjects(1).path,condition_names,1,session_mode);
    assert(~isempty(conditions) && isequal({conditions.name},condition_names), ...
        'Check condition names/order and contrast weights.');
    tmfc.LSS.conditions = conditions;
    tmfc.FIR.window = FIR_window;
    tmfc.FIR.bins = FIR_bins;

    % Create ROI set for all subjects
    mkdir(project_dir);
    ROI_set_number = 1;
    tmfc.ROI_set = tmfc_create_ROI_set(tmfc,ROI_definition);
    tmfc.ROI_set_number = ROI_set_number;
    tmfc.ROI_set(ROI_set_number).gPPI.conditions = conditions;
    tmfc.ROI_set(ROI_set_number).PPI_centering = PPI_centering;
    tmfc.ROI_set(ROI_set_number).gPPI_FIR.window = gPPI_FIR_window;
    tmfc.ROI_set(ROI_set_number).gPPI_FIR.bins = gPPI_FIR_bins;
    tmfc.ROI_set(ROI_set_number).BSC = BSC_summary;
    tmfc.ROI_set(ROI_set_number).BSC_beta_scrubbing = beta_scrubbing_options;
    tmfc.ROI_set(ROI_set_number).BSC_beta_scrubbing.perform = perform_beta_scrubbing;
    tmfc.FD_options = motion_options;
end

% Computational settings may be changed on resume.
tmfc.defaults.headless = true;
tmfc.defaults.parallel = parallel;
tmfc.defaults.nWorkers = nWorkers;
tmfc.defaults.maxmem = maxmem;
if isempty(subjects), subjects = 1:numel(tmfc.subjects); end
subjects = subjects(:)';
save(project_file,'tmfc');

%% LSS regression and BSC-LSS

if ismember('LSS',stages)
    sub_check = tmfc_LSS(tmfc,[],[],subjects);
    for iSub = subjects
        tmfc.subjects(iSub).LSS = sub_check(iSub);
    end
    save(project_file,'tmfc');
end

if ismember('BSC',stages)
    beta_scrubbing_options = tmfc.ROI_set(ROI_set_number).BSC_beta_scrubbing;
    [sub_check,contrasts,beta_scrubbing_summary,FD_options] = tmfc_BSC( ...
        tmfc,ROI_set_number,0,beta_scrubbing_options.perform, ...
        beta_scrubbing_options,[],[],[],subjects);
    tmfc.ROI_set(ROI_set_number).BSC_beta_scrubbing = beta_scrubbing_summary;
    if ~isempty(FD_options), tmfc.FD_options = FD_options; end
    for iSub = subjects
        tmfc.ROI_set(ROI_set_number).subjects(iSub).BSC = sub_check(iSub);
    end
    if ~isfield(tmfc.ROI_set(ROI_set_number),'contrasts') || ~isfield(tmfc.ROI_set(ROI_set_number).contrasts,'BSC')
        tmfc.ROI_set(ROI_set_number).contrasts.BSC = contrasts;
    end
    save(project_file,'tmfc');
end

%% FIR regression and BGFC

if ismember('FIR',stages)
    sub_check = tmfc_FIR(tmfc,[],[],write_residuals,subjects);
    for iSub = subjects
        tmfc.subjects(iSub).FIR = sub_check(iSub);
    end
    save(project_file,'tmfc');
end
if ismember('BGFC',stages)
    sub_check = tmfc_BGFC(tmfc,ROI_set_number,[],[],subjects);
    for iSub = subjects
        tmfc.ROI_set(ROI_set_number).subjects(iSub).BGFC = sub_check(iSub);
    end
    save(project_file,'tmfc');
end

%% VOI and PPI (shared by gPPI and gPPI-FIR)

if ismember('VOI',stages)
    sub_check = tmfc_VOI(tmfc,ROI_set_number,[],[],subjects);
    for iSub = subjects
        tmfc.ROI_set(ROI_set_number).subjects(iSub).VOI = sub_check(iSub);
    end
    save(project_file,'tmfc');
end
if ismember('PPI',stages)
    sub_check = tmfc_PPI(tmfc,ROI_set_number,[],[],subjects);
    for iSub = subjects
        tmfc.ROI_set(ROI_set_number).subjects(iSub).PPI = sub_check(iSub);
    end
    save(project_file,'tmfc');
end

%% gPPI and gPPI-FIR

if ismember('gPPI',stages)
    [sub_check,contrasts] = tmfc_gPPI(tmfc,ROI_set_number,[],[],subjects);
    for iSub = subjects
        tmfc.ROI_set(ROI_set_number).subjects(iSub).gPPI = sub_check(iSub);
    end
    if ~isfield(tmfc.ROI_set(ROI_set_number),'contrasts') || ~isfield(tmfc.ROI_set(ROI_set_number).contrasts,'gPPI')
        tmfc.ROI_set(ROI_set_number).contrasts.gPPI = contrasts;
    end
    save(project_file,'tmfc');
end
if ismember('gPPI_FIR',stages)
    [sub_check,contrasts] = tmfc_gPPI_FIR(tmfc,ROI_set_number,[],[],subjects);
    for iSub = subjects
        tmfc.ROI_set(ROI_set_number).subjects(iSub).gPPI_FIR = sub_check(iSub);
    end
    if ~isfield(tmfc.ROI_set(ROI_set_number),'contrasts') || ~isfield(tmfc.ROI_set(ROI_set_number).contrasts,'gPPI_FIR')
        tmfc.ROI_set(ROI_set_number).contrasts.gPPI_FIR = contrasts;
    end
    save(project_file,'tmfc');
end

%% Custom contrasts

% type: 1 = gPPI, 2 = gPPI-FIR, 3 = BSC-LSS
methods = {'gPPI','gPPI_FIR','BSC'};
for type = 1:3
    method = methods{type};
    if ~ismember([method '_contrasts'],stages), continue; end
    contrasts = tmfc.ROI_set(ROI_set_number).contrasts.(method);
    if type == 3
        nDefault = numel(tmfc.LSS.conditions);
    else
        nDefault = numel(tmfc.ROI_set(ROI_set_number).gPPI.conditions);
    end
    % Reuse the same contrast number when continuing a partial calculation.
    contrast_number = nDefault+1;
    if numel(contrasts) >= contrast_number
        assert(strcmp(contrasts(contrast_number).title,contrast_title) && ...
            isequal(contrasts(contrast_number).weights,contrast_weights), ...
            'Keep the original custom contrast when resuming this example.');
    else
        contrasts(contrast_number).title = contrast_title;
        contrasts(contrast_number).weights = contrast_weights;
        contrasts(contrast_number).analysis = tmfc.defaults.analysis;
    end
    tmfc.ROI_set(ROI_set_number).contrasts.(method) = contrasts;
    save(project_file,'tmfc');
    if ismember(tmfc.defaults.analysis,[1 2])
        sub_check = tmfc_ROI_to_ROI_contrast(tmfc,type,contrast_number,ROI_set_number,[],[],subjects);
    end
    if ismember(tmfc.defaults.analysis,[1 3])
        sub_check = tmfc_seed_to_voxel_contrast(tmfc,type,contrast_number,ROI_set_number,[],[],subjects);
    end
end

%% Save project
save(project_file,'tmfc');
% Open TMFC_project.mat in the GUI for further analysis.
% To resume: set resume_project = true, choose unfinished stages and subjects.
% The project is saved after each returned stage. If interrupted within a
% stage, inspect its output files before selecting the remaining subjects.
% Do not change scientific settings when continuing an existing analysis.
