% ========= Task-Modulated Functional Connectivity (TMFC) toolbox =========
% Usage example for TMFC toolbox v1.9.8
% Run one section at a time. Comment out the active code before using an
% alternative shown in the comments.

clc; clear; close all

% BEFORE RUNNING THIS SCRIPT:
% 1) Set path to SPM12/25
% 2) Set path to TMFC_toolbox (Add with subfolders)
% 3) Change current working directory to: '...\TMFC_toolbox\examples'
% This example uses a few optional selection dialogs. For non-interactive
% computation, specify paths and conditions directly and set headless = true.

example_dir = fileparts(which('TMFC_01_usage_example'));
cd(example_dir);

%% Prepare example data and calculate basic first-level GLMs

data.SF  = 1;         % Scaling Factor (SF) for co-activations: SF = SD_oscill/SD_coact
data.SNR = 1;         % Signal-to-noise ratio (SNR): SNR = SD_signal/SD_noise
data.STP_delay = 0.2; % Short-term synaptic plasticity (STP) delay, [s]
data.N = 20;          % Sample size (Select 20 subjects out of 100 to reduce computations)
data.N_ROIs = 100;    % Number of ROIs
data.dummy = 3;       % Remove first M dummy scans
data.TR = 2;          % Repetition time (TR), [s]
data.model = 'AR(1)'; % Autocorrelation modeling

% Set path for stats folder
spm('defaults','fmri');
spm_jobman('initcfg');
data.stat_path = spm_select(1,'dir','Select a folder for data extraction and statistical analysis');
% Alternatively, specify the path directly (use an existing absolute path):
% data.stat_path = 'D:\TMFC_example';
assert(~isempty(data.stat_path) && isfolder(data.stat_path),'Select an existing output folder.');

% Set path for simulated BOLD time series *.mat file
data.sim_path = fullfile(example_dir,'simulated_data','SIMULATED_BOLD_EVENT_RELATED_[2s_TR]_[1s_DUR]_[6s_ISI]_[40_TRIALS].mat');

% Set path for task design *.mat file (stimulus onset times, SOTs)
data.sots_path = fullfile(example_dir,'simulated_data','TASK_DESIGN_EVENT_RELATED_[2s_TR]_[1s_DUR]_[6s_ISI]_[40_TRIALS].mat');

% tmfc_prepare_example_data creates a subfolder for the simulated experiment.
exp_folder = ['Example_data_SF_[' num2str(data.SF,'%.2f') ']_SNR_[' ...
    num2str(data.SNR,'%.2f') ']_STP_[' num2str(data.STP_delay,'%.2f') ']_' data.model];
example_path = fullfile(data.stat_path,exp_folder);

% Generate *.nii images and estimate first-level GLMs.
% Use a fresh output folder to avoid overwriting a previous example.
assert(~isfolder(example_path),'Example folder already exists. Select a fresh output folder.');
parallel = 1;         % Parallel (1, requires Parallel Computing Toolbox) or serial (0)
% The data preparation helper uses the existing/default MATLAB pool.
tmfc_prepare_example_data(data,parallel);

% Change current directory to the new TMFC project folder
cd(example_path)


%% Setting up computation parameters

% Sequential (0) or automatic parallel computing (1)
tmfc.defaults.parallel = 1;
tmfc.defaults.nWorkers = 4;        % Maximum number of parallel workers
tmfc.defaults.maxmem = 2^32;       % Working memory budget per worker: 4 GiB
tmfc.defaults.headless = false;    % true: disable computation GUIs and waitbars

% Analysis mode (gPPI, gPPI-FIR, BSC-LSS):
%   1 = ROI-to-ROI and seed-to-voxel
%   2 = ROI-to-ROI only
%   3 = seed-to-voxel only
% This example calculates both.
tmfc.defaults.analysis = 1;

% F-test p-threshold for ReML voxel selection in TMFC GLMs
tmfc.defaults.ufp = 0.001;          % Standard SPM default
% If no voxels pass, TMFC can relax the threshold to 0.05 and then 1.

% Run (SPM session) mode:
% 'strict'   - use when runs represent different experimental tasks or
%              when run-specific connectivity estimates are of interest.
%              All subjects must have the same number of runs, with the
%              same experimental conditions in corresponding runs.
% 'repeated' - use when the same experimental task is repeated across
%              multiple runs and run-averaged connectivity estimates
%              are of interest. The number of runs may vary across subjects.
tmfc.session_mode = 'strict';   % Each subject has one functional run in this example

%% Setting up paths

% The path where all results will be saved
tmfc.project_path = example_path;

% For your own study, you can define paths and subject names directly
% instead of using the GUI and the subject selection loop below.
% Define paths to individual subject SPM.mat files
% tmfc.subjects(1).path = '...\Your_study\Subjects\sub_001\stat\Standard_GLM\SPM.mat';
% tmfc.subjects(2).path = '...\Your_study\Subjects\sub_002\stat\Standard_GLM\SPM.mat';
% tmfc.subjects(3).path = '...\Your_study\Subjects\sub_003\stat\Standard_GLM\SPM.mat';
% etc

% Define subject names:
%
% Original names:
% tmfc.subjects(1).name = 'sub_001';
% tmfc.subjects(2).name = 'sub_002';
% tmfc.subjects(3).name = 'sub_003';
% etc
%
% OR
%
% TMFC standard naming format:
% tmfc.subjects(1).name = 'Subject_0001';
% tmfc.subjects(2).name = 'Subject_0002';
% tmfc.subjects(3).name = 'Subject_0003';
% etc

% For the generated example data, use tmfc_select_subjects_GUI to select subjects.
% Go to the GLMs subfolder and select 20 subjects and their SPM.mat files.
SPM_check = 1;                     % Check SPM.mat files
[SPM_paths,subject_paths,~,session_mode,metadata] = tmfc_select_subjects_GUI(SPM_check);
assert(~isempty(SPM_paths),'No subjects selected.');
assert(numel(SPM_paths) >= 2,'Select at least two subjects for group-level analysis.');
% Use the session mode selected in the GUI
tmfc.session_mode = session_mode;

% Alternatively, obtain the paths to the generated example SPM.mat files
% without the selection GUI (replace the GUI call and lines above):
% SPM_paths = cell(data.N,1);
% subject_paths = cell(data.N,1);
% metadata = [];
% for iSub = 1:data.N
%     subject_paths{iSub} = fullfile(example_path,'GLMs',sprintf('Sub_%03d',iSub));
%     SPM_paths{iSub} = fullfile(subject_paths{iSub},'SPM.mat');
% end

% Subject naming:
% 'standard' - assign sequential names (Subject_0001, Subject_0002, ...)
% 'original' - use the original subject folder names
tmfc.subject_naming = 'original'; 
for iSub = 1:numel(SPM_paths)
    tmfc.subjects(iSub).path = SPM_paths{iSub};
    if strcmp(tmfc.subject_naming,'original')
        subject_path = subject_paths{iSub};
        if subject_path(end)==filesep, subject_path(end)=[]; end
        [~,sub] = fileparts(subject_path);
        tmfc.subjects(iSub).name = sub;
    else
        tmfc.subjects(iSub).name = sprintf('Subject_%04d',iSub);
    end
    % Optional metadata (returned by the GUI when SPM_check = 1)
    if ~isempty(metadata)
        tmfc.subjects(iSub).nScan = metadata(iSub).nScan;     % Total number of scans
        tmfc.subjects(iSub).nVox = metadata(iSub).nVox;       % Number of voxels in the GLM mask
        tmfc.subjects(iSub).nSess = metadata(iSub).nSess;     % Number of runs (SPM sessions)
        tmfc.subjects(iSub).nTrials = metadata(iSub).nTrials; % Total number of trials
    end
end

% Next available subject number for future subject additions (only for standard naming)
if strcmp(tmfc.subject_naming,'standard')
    tmfc.next_subject = numel(tmfc.subjects)+1;
end

data.N = numel(tmfc.subjects);
start_sub = 1;
% By default, computations run from start_sub to the last subject.
% Alternatively, specify end_sub or an explicit list of subject indices.
% To process all subjects, set start_sub = 1.
% If using a range, change the corresponding completion loop to
% for iSub = start_sub:end_sub. For an explicit list, use for iSub = subjects.
% Group-level examples below assume all subjects have been processed.
clear SPM_check SPM_paths subject_paths session_mode metadata sub subject_path

%% Select ROIs

% Define ROI set
ROI_definition.set_name = '100_ROIs';
ROI_definition.type = 'binary_images';
ROI_definition.crop_threshold = [];

% Define ROI names and paths
ROI_dir = fullfile(example_path,'ROI_masks');
ROI_paths = spm_select('FPList',ROI_dir,'.*\.nii$');

for iROI = 1:size(ROI_paths,1)
    [~, ROI_name, ~] = fileparts(deblank(ROI_paths(iROI,:)));
    ROI_definition.ROIs(iROI).name = ROI_name;
    ROI_definition.ROIs(iROI).path = deblank(ROI_paths(iROI,:));
end

% Create ROI set
[ROI_set,empty_ROI_list] = tmfc_create_ROI_set(tmfc,ROI_definition);

% Alternatively, use tmfc_select_ROIs_GUI to select ROIs via GUI:
% 1) Enter a name for the ROI set: "100_ROIs"
% 2) Select ROI set type: binary images
% 3) Go to ROI_masks subfolder and select 100 ROIs
% ROI_set = tmfc_select_ROIs_GUI(tmfc);

% Store the ROI set in the project
assert(~isempty(ROI_set),'ROI set was not created.');
ROI_set_number = 1;
tmfc.ROI_set(ROI_set_number) = ROI_set;
tmfc.ROI_set_number = ROI_set_number;
clear ROI_set

% The example uses single-voxel ROIs. TMFC may warn that these seeds
% are excluded from ReML covariance estimation in gPPI/gPPI-FIR, but
% they remain in the connectivity analysis.


%% LSS regression

% Define conditions of interest
condition_names = {'Task_A','Task_B'};
bf = 1; % Basis functions: canonical HRF only
conditions = tmfc_get_conditions(tmfc.subjects(1).path,condition_names,bf,tmfc.session_mode);

% Alternatively, use tmfc_conditions_GUI to select conditions of interest via GUI
% conditions = tmfc_conditions_GUI(tmfc.subjects(1).path,3,tmfc.session_mode);

% For this example, keep Task_A and Task_B in that order (contrast weights below).
assert(~isempty(conditions) && isequal({conditions.name},{'Task_A','Task_B'}), ...
    'Select Task_A and Task_B in that order.');
tmfc.LSS.conditions = conditions;

% Alternatively, define the LSS condition structure manually:
% tmfc.LSS.conditions(1).sess = 1;
% tmfc.LSS.conditions(1).number = 1;
% tmfc.LSS.conditions(1).name = 'Task_A';
% tmfc.LSS.conditions(1).file_name = '[Run_1]_[Cond_1]_[Task_A]';
% tmfc.LSS.conditions(2).sess = 1;
% tmfc.LSS.conditions(2).number = 2;
% tmfc.LSS.conditions(2).name = 'Task_B';
% tmfc.LSS.conditions(2).file_name = '[Run_1]_[Cond_2]_[Task_B]';

% Run LSS regression for all subjects
sub_check = tmfc_LSS(tmfc,start_sub);

% Alternatively, process a specific range of subjects
% start_sub = 3;
% end_sub = 10;
% sub_check = tmfc_LSS(tmfc,start_sub,end_sub);

% Alternatively, process an explicit list of subjects
% subjects = [1 3 5];
% sub_check = tmfc_LSS(tmfc,[],[],subjects);

% Store trial-level completion information (one structure per subject)
for iSub = start_sub:data.N
    tmfc.subjects(iSub).LSS = sub_check(iSub);
end

clear conditions condition_names

%% BSC-LSS

% Extract and correlate beta series for conditions of interest.
tmfc.ROI_set(ROI_set_number).BSC = 'mean';
% Alternatively, extract the first eigenvariate:
% tmfc.ROI_set(ROI_set_number).BSC = 'first_eigenvariate';

% Beta scrubbing is disabled for the simulated data (no head motion).
perform_beta_scrubbing = 0;
beta_scrubbing_options = struct('FD_thr',[],'time_window',[],'min_flagged_TRs',[]);
motion_options = [];

% Optional beta scrubbing for REAL data:
% Remove trial-wise beta values when FD exceeds a threshold within a
% post-onset time window for at least the specified number of scans.
% perform_beta_scrubbing = 1;
% beta_scrubbing_options.FD_thr = 0.5;         % FD threshold [mm]
% beta_scrubbing_options.time_window = 12;     % Time window [s]
% beta_scrubbing_options.min_flagged_TRs = 1;
%
% Valid FD.mat files from TMFC_denoise are reused if available.
% Otherwise, specify the columns in SPM.Sess.C.C containing head motion
% regressors (the indices below are examples, check your own design):
% motion_options = struct();
% motion_options.translation_idx = [1 2 3];
% motion_options.rotation_idx = [4 5 6];
% motion_options.rotation_unit = 'rad';        % 'rad' or 'deg'
% motion_options.head_radius = 50;             % [mm]

% Store the selected settings BEFORE computation, so they are not lost
% if MATLAB is interrupted (Ctrl+C).
tmfc.ROI_set(ROI_set_number).BSC_beta_scrubbing = beta_scrubbing_options;
tmfc.ROI_set(ROI_set_number).BSC_beta_scrubbing.perform = perform_beta_scrubbing;
if ~isempty(motion_options)
    tmfc.FD_options = motion_options;
end
save(fullfile(tmfc.project_path,'TMFC_project.mat'),'tmfc');

% clear_BSC = 0 preserves the existing BSC folder; 1 clears it when
% processing all subjects. Use the same settings when continuing a partial
% calculation. If settings change, all subjects must be recomputed.
clear_BSC = 0;
[sub_check,contrasts,beta_scrubbing_summary,FD_options] = tmfc_BSC( ...
    tmfc,ROI_set_number,clear_BSC,perform_beta_scrubbing,beta_scrubbing_options, ...
    motion_options,start_sub);
% Alternatively, process a specific range of subjects:
% start_sub = 3;
% end_sub = 10;
% [sub_check,contrasts,beta_scrubbing_summary,FD_options] = tmfc_BSC( ...
%     tmfc,ROI_set_number,clear_BSC,perform_beta_scrubbing,beta_scrubbing_options, ...
%     motion_options,start_sub,end_sub);

% Alternatively, process an explicit list of subjects:
% subjects = [1 3 5];
% [sub_check,contrasts,beta_scrubbing_summary,FD_options] = tmfc_BSC( ...
%     tmfc,ROI_set_number,clear_BSC,perform_beta_scrubbing,beta_scrubbing_options, ...
%     motion_options,[],[],subjects);

% Update the saved BSC settings and default contrasts (one per condition)
tmfc.ROI_set(ROI_set_number).BSC_beta_scrubbing = beta_scrubbing_summary;
if ~isempty(FD_options)
    tmfc.FD_options = FD_options;
end
for iSub = start_sub:data.N
    tmfc.ROI_set(ROI_set_number).subjects(iSub).BSC = sub_check(iSub);
end
tmfc.ROI_set(ROI_set_number).contrasts.BSC = contrasts;

% Define new contrasts:
tmfc.ROI_set(ROI_set_number).contrasts.BSC(3).title = 'TaskA_vs_TaskB';
tmfc.ROI_set(ROI_set_number).contrasts.BSC(4).title = 'TaskB_vs_TaskA';
tmfc.ROI_set(ROI_set_number).contrasts.BSC(3).weights = [1 -1];
tmfc.ROI_set(ROI_set_number).contrasts.BSC(4).weights = [-1 1];

% Calculate new contrasts
type = 3;                           % BSC-LSS
contrast_number = [3,4];            % Calculate contrasts #3 and #4
sub_check = tmfc_ROI_to_ROI_contrast(tmfc,type,contrast_number,ROI_set_number,start_sub);
sub_check = tmfc_seed_to_voxel_contrast(tmfc,type,contrast_number,ROI_set_number,start_sub);

% Alternatively, process a specific range of subjects:
% start_sub = 3;
% end_sub = 10;
% sub_check = tmfc_ROI_to_ROI_contrast(tmfc,type,contrast_number,ROI_set_number,start_sub,end_sub);
% sub_check = tmfc_seed_to_voxel_contrast(tmfc,type,contrast_number,ROI_set_number,start_sub,end_sub);

% Alternatively, process an explicit list of subjects:
% subjects = [1 3 5];
% sub_check = tmfc_ROI_to_ROI_contrast(tmfc,type,contrast_number,ROI_set_number,[],[],subjects);
% sub_check = tmfc_seed_to_voxel_contrast(tmfc,type,contrast_number,ROI_set_number,[],[],subjects);

%% BSC-LSS: Results

% Load BSC-LSS matrices for the 'TaskA_vs_TaskB' contrast (contrast #3)
nROI = numel(tmfc.ROI_set(ROI_set_number).ROIs);
matrices = zeros(nROI,nROI,data.N);
for iSub = 1:data.N
    file = fullfile(tmfc.project_path,'ROI_sets',tmfc.ROI_set(ROI_set_number).set_name,'BSC_LSS','ROI_to_ROI', ...
                    [tmfc.subjects(iSub).name '_Contrast_0003_[TaskA_vs_TaskB].mat']);
    S = load(file,'z_matrix');
    matrices(:,:,iSub) = S.z_matrix;
end
clear S file

% Perform two directional one-sample t-tests (FDR correction in each tail)
contrast = 1;                       % A > B effect
alpha = 0.001/2;                    % Split the nominal alpha between the two tails
correction = 'FDR';                 % False Discovery Rate (FDR) correction (Benjamini-Hochberg procedure)
[thresholded_1,pval,tval,conval_1] = tmfc_ttest(matrices,contrast,alpha,correction);
contrast = -1;                      % B > A effect
[thresholded_2] = tmfc_ttest(matrices,contrast,alpha,correction);

% Plot BSC-LSS results (optional; requires graphics)
f1 = figure(1); f1.Position = [382,422,1063,299];
try
    sgtitle('BSC-LSS results');
catch
    suptitle('BSC-LSS results');
end
subplot(1,3,1); imagesc(conval_1);        title('Group mean'); axis square; colorbar; caxis(tmfc_axis(conval_1,1));
subplot(1,3,2); imagesc(thresholded_1);   title('A>B (pFDR<0.0005)'); axis square; colorbar;
subplot(1,3,3); imagesc(thresholded_2);   title('B>A (pFDR<0.0005)'); axis square; colorbar;
colormap(subplot(1,3,2),'parula')
colormap(subplot(1,3,3),'parula')
colormap(subplot(1,3,1),'redblue')
set(findall(gcf,'-property','FontSize'),'FontSize',16)

clear type contrasts contrast_number

% Full list of functions for statistical inference:
% 1) tmfc_ttest        - parametric edge-wise one-sample and paired sample t-tests
% 2) tmfc_ttest2       - parametric edge-wise two-sample t-test
% 3) tmfc_ttest_perm   - non-parametric edge-wise one-sample and paired sample t-tests
% 4) tmfc_ttest2_perm  - non-parametric edge-wise two-sample t-test
% 5) tmfc_ttest_nbs    - one-sample and paired sample network-based statistics (NBS-extent and NBS-intensity)
% 6) tmfc_ttest2_nbs   - two-sample network-based statistics (NBS-extent and NBS-intensity)
% 7) tmfc_ttest_tfnbs  - one-sample and paired sample threshold-free network-based statistics (TFNBS)
% 8) tmfc_ttest2_tfnbs - two-sample threshold-free network-based statistics (TFNBS)
% 9) tmfc_glm          - classical GLM-based edgewise inference
% 10) tmfc_glm_perm    - non-parametric GLM-based edgewise inference
% 11) tmfc_glm_nbs     - non-parametric GLM-based network based statistics (NBS-extent and NBS-intensity)
% 12) tmfc_glm_tfnbs   - non-parametric GLM-based threshold-free network-based statistics (TFNBS)
%
% Alternatively, use TMFC_statistics


%% FIR regression

% FIR window length [s] and number of time bins
tmfc.FIR.window = 24;
tmfc.FIR.bins = 24;

% Run FIR task regression. BGFC reconstructs the residual time series
% from the FIR GLM; writing residual images to disk is optional.
sub_check = tmfc_FIR(tmfc,start_sub);

% Alternatively, specify a subject range and whether to save residual images:
% start_sub = 3;
% end_sub = 10;
% write_residuals = 0; % 1 = save residual images
% sub_check = tmfc_FIR(tmfc,start_sub,end_sub,write_residuals);

% Alternatively, process an explicit list of subjects:
% subjects = [1 3 5];
% sub_check = tmfc_FIR(tmfc,[],[],0,subjects);

for iSub = start_sub:data.N
    tmfc.subjects(iSub).FIR = sub_check(iSub);
end


%% BGFC

% Calculate background functional connectivity (BGFC)
sub_check = tmfc_BGFC(tmfc,ROI_set_number,start_sub);

% Alternatively, process a specific range of subjects:
% start_sub = 3;
% end_sub = 10;
% sub_check = tmfc_BGFC(tmfc,ROI_set_number,start_sub,end_sub);

% Alternatively, process an explicit list of subjects:
% subjects = [1 3 5];
% sub_check = tmfc_BGFC(tmfc,ROI_set_number,[],[],subjects);

for iSub = start_sub:data.N
    tmfc.ROI_set(ROI_set_number).subjects(iSub).BGFC = sub_check(iSub);
end


%% gPPI condition specification

% Define conditions of interest
condition_names = {'Task_A','Task_B'};
conditions = tmfc_get_conditions(tmfc.subjects(1).path,condition_names,1,tmfc.session_mode);

% Alternatively, use tmfc_conditions_GUI to select conditions of interest via GUI
% conditions = tmfc_conditions_GUI(tmfc.subjects(1).path,2,tmfc.session_mode);

% For this example, keep Task_A and Task_B in that order (contrast weights below).
assert(~isempty(conditions) && isequal({conditions.name},{'Task_A','Task_B'}), ...
    'Select Task_A and Task_B in that order.');
tmfc.ROI_set(ROI_set_number).gPPI.conditions = conditions;

clear conditions condition_names

%==========================================================================
% Example of the conditions structure (see tmfc_get_conditions):
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(1).sess   = 1; % see SPM.Sess
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(1).number = 1; % see SPM.Sess.U
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(1).pmod   = 1; % see SPM.Sess.U.P
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(1).bf     = 1; % 1 = HRF, 2 = time derivative, 3 = dispersion derivative
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(1).name = 'Task_A'; % see SPM.Sess.U.name(kPmod)
%--------------------------------------------------------------------------
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(1).file_name = '[Run_1]_[Cond_1]_[Task_A]';
%
% Canonical HRF file name:
%
% ['[Run_' num2str(iSess) ']_[Cond_' num2str(jCond) ']_[' ...
%  regexprep(char(SPM.Sess(iSess).U(jCond).name(kPmod)),' ','_') ']']
%
% Derivative file name:
%
% ['[Run_' num2str(iSess) ']_[Cond_' num2str(jCond) ']_[' ...
%  regexprep(char(SPM.Sess(iSess).U(jCond).name(kPmod)),' ','_') ']_[' ...
%  bf_file{kBF} ']']
%
% where bf_file{kBF} is:
%   'TimeDeriv' - time derivative
%   'DispDeriv' - dispersion derivative
%--------------------------------------------------------------------------
%
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(2).sess   = 1;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(2).number = 2;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(2).pmod   = 1;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(2).bf     = 1;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(2).name = 'Task_B';
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(2).file_name = '[Run_1]_[Cond_2]_[Task_B]';
%
% If GLMs contain parametric or time modulators, pmod selects the main
% condition or parametric modulator:
%   pmod = 1  main condition
%   pmod = 2  first parametric modulator
%   pmod = 3  second parametric modulator
%
% The following modulators/derivatives are hypothetical examples for other
% datasets, not part of the simulated GLMs above. The names and indices
% must match the original SPM.mat files.
% First modulator for second condition:
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(3).sess   = 1;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(3).number = 2;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(3).pmod   = 2;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(3).bf     = 1;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(3).name = 'Task_BxModulator1^1';
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(3).file_name = '[Run_1]_[Cond_2]_[Task_BxModulator1^1]';
% Second modulator for second condition:
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(4).sess   = 1;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(4).number = 2;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(4).pmod = 3;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(4).name = 'Task_BxModulator2^1';
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(4).file_name = '[Run_1]_[Cond_2]_[Task_BxModulator2^1]';
%
% Example with two conditions and canonical HRF, time derivative, and
% dispersion derivative:
%
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(1).sess   = 1;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(1).number = 1;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(1).pmod   = 1;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(1).bf     = 1;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(1).name = 'Task_A';
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(1).file_name = '[Run_1]_[Cond_1]_[Task_A]';
%
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(2).sess   = 1;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(2).number = 1;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(2).pmod   = 1;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(2).bf     = 2;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(2).name = 'Task_A';
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(2).file_name = '[Run_1]_[Cond_1]_[Task_A]_[TimeDeriv]';
%
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(3).sess   = 1;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(3).number = 1;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(3).pmod   = 1;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(3).bf     = 3;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(3).name = 'Task_A';
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(3).file_name = '[Run_1]_[Cond_1]_[Task_A]_[DispDeriv]';
%
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(4).sess   = 1;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(4).number = 2;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(4).pmod   = 1;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(4).bf     = 1;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(4).name = 'Task_B';
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(4).file_name = '[Run_1]_[Cond_2]_[Task_B]';
%
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(5).sess   = 1;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(5).number = 2;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(5).pmod   = 1;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(5).bf     = 2;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(5).name = 'Task_B';
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(5).file_name = '[Run_1]_[Cond_2]_[Task_B]_[TimeDeriv]';
%
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(6).sess   = 1;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(6).number = 2;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(6).pmod   = 1;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(6).bf     = 3;
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(6).name = 'Task_B';
% tmfc.ROI_set(ROI_set_number).gPPI.conditions(6).file_name = '[Run_1]_[Cond_2]_[Task_B]_[DispDeriv]';
%==========================================================================


%% VOI extraction
sub_check = tmfc_VOI(tmfc,ROI_set_number,start_sub);

% Alternatively, process a specific range of subjects:
% start_sub = 3;
% end_sub = 10;
% sub_check = tmfc_VOI(tmfc,ROI_set_number,start_sub,end_sub);

% Alternatively, process an explicit list of subjects:
% subjects = [1 3 5];
% sub_check = tmfc_VOI(tmfc,ROI_set_number,[],[],subjects);

for iSub = start_sub:data.N
    tmfc.ROI_set(ROI_set_number).subjects(iSub).VOI = sub_check(iSub);
end

%% PPI calculation
tmfc.ROI_set(ROI_set_number).PPI_centering = 'with_mean_centering';
% Mean centering is enabled by default
% To disable mean centering of PSY before PPI term calculation:
% tmfc.ROI_set(ROI_set_number).PPI_centering = 'no_mean_centering';
%
% Note: Inverse whitening has been deprecated since v1.9.0.
% The same whitening transform is applied to the seed signal and deconvolution matrix,
% consistent with SPM PEB assumptions. In subsequent gPPI model estimation, PHYS is derived
% from unwhitened and unfiltered BOLD data adjusted for regressors of no interest,
% avoiding double whitening (Masharipov & Kireev, 2026).
sub_check = tmfc_PPI(tmfc,ROI_set_number,start_sub);

% Alternatively, process a specific range of subjects:
% start_sub = 3;
% end_sub = 10;
% sub_check = tmfc_PPI(tmfc,ROI_set_number,start_sub,end_sub);

% Alternatively, process an explicit list of subjects:
% subjects = [1 3 5];
% sub_check = tmfc_PPI(tmfc,ROI_set_number,[],[],subjects);

for iSub = start_sub:data.N
    tmfc.ROI_set(ROI_set_number).subjects(iSub).PPI = sub_check(iSub);
end

%% gPPI calculation
[sub_check,contrasts] = tmfc_gPPI(tmfc,ROI_set_number,start_sub);

% Alternatively, process a specific range of subjects:
% start_sub = 3;
% end_sub = 10;
% [sub_check,contrasts] = tmfc_gPPI(tmfc,ROI_set_number,start_sub,end_sub);

% Alternatively, process an explicit list of subjects:
% subjects = [1 3 5];
% [sub_check,contrasts] = tmfc_gPPI(tmfc,ROI_set_number,[],[],subjects);

for iSub = start_sub:data.N
    tmfc.ROI_set(ROI_set_number).subjects(iSub).gPPI = sub_check(iSub);
end

% Update contrasts info
% The tmfc_gPPI function creates default contrasts for each
% condition of interest (i.e., Condition > Baseline)
tmfc.ROI_set(ROI_set_number).contrasts.gPPI = contrasts;

% Define new contrasts
tmfc.ROI_set(ROI_set_number).contrasts.gPPI(3).title = 'TaskA_vs_TaskB';
tmfc.ROI_set(ROI_set_number).contrasts.gPPI(4).title = 'TaskB_vs_TaskA';
tmfc.ROI_set(ROI_set_number).contrasts.gPPI(3).weights = [1 -1];
tmfc.ROI_set(ROI_set_number).contrasts.gPPI(4).weights = [-1 1];

% Calculate new contrasts
type = 1;                           % gPPI
contrast_number = [3,4];            % Calculate contrasts #3 and #4
sub_check = tmfc_ROI_to_ROI_contrast(tmfc,type,contrast_number,ROI_set_number,start_sub);
sub_check = tmfc_seed_to_voxel_contrast(tmfc,type,contrast_number,ROI_set_number,start_sub);

%% gPPI: Results

% Load gPPI matrices for the 'TaskA_vs_TaskB' contrast (contrast #3)
clear conval_1 thresholded_1
nROI = numel(tmfc.ROI_set(ROI_set_number).ROIs);
matrices = zeros(nROI,nROI,data.N);
for iSub = 1:data.N
    file = fullfile(tmfc.project_path,'ROI_sets',tmfc.ROI_set(ROI_set_number).set_name,'gPPI','ROI_to_ROI','symmetrical', ...
                    [tmfc.subjects(iSub).name '_Contrast_0003_[TaskA_vs_TaskB].mat']);
    S = load(file,'symm_ppi_matrix');
    matrices(:,:,iSub) = S.symm_ppi_matrix;
end
clear S file

% Perform two directional one-sample t-tests (FDR correction in each tail)
contrast = 1;                       % A > B effect
alpha = 0.001/2;
correction = 'FDR';
[thresholded_1,pval,tval,conval_1] = tmfc_ttest(matrices,contrast,alpha,correction);
contrast = -1;                      % B > A effect
[thresholded_2] = tmfc_ttest(matrices,contrast,alpha,correction);

% Plot gPPI results (optional; requires graphics)
f2 = figure(2); f2.Position = [382,422,1063,299];
try
    sgtitle('gPPI results');
catch
    suptitle('gPPI results');
end
subplot(1,3,1); imagesc(conval_1);        title('Group mean'); axis square; colorbar; caxis(tmfc_axis(conval_1,1));
subplot(1,3,2); imagesc(thresholded_1);   title('A>B (pFDR<0.0005)'); axis square; colorbar;
subplot(1,3,3); imagesc(thresholded_2);   title('B>A (pFDR<0.0005)'); axis square; colorbar;
colormap(subplot(1,3,2),'parula')
colormap(subplot(1,3,3),'parula')
colormap(subplot(1,3,1),'redblue')
set(findall(gcf,'-property','FontSize'),'FontSize',16)

clear type contrasts contrast_number


%% gPPI-FIR (gPPI model with psychological regressors defined by FIR functions)

% Define FIR parameters for gPPI-FIR
tmfc.ROI_set(ROI_set_number).gPPI_FIR.window = 24;   % FIR window length in [s]
tmfc.ROI_set(ROI_set_number).gPPI_FIR.bins = 24;     % Number of FIR time bins

% gPPI-FIR calculation (uses the same VOIs, PPIs and condition selection)
[sub_check,contrasts] = tmfc_gPPI_FIR(tmfc,ROI_set_number,start_sub);

% Alternatively, process a specific range of subjects:
% start_sub = 3;
% end_sub = 10;
% [sub_check,contrasts] = tmfc_gPPI_FIR(tmfc,ROI_set_number,start_sub,end_sub);

% Alternatively, process an explicit list of subjects:
% subjects = [1 3 5];
% [sub_check,contrasts] = tmfc_gPPI_FIR(tmfc,ROI_set_number,[],[],subjects);

for iSub = start_sub:data.N
    tmfc.ROI_set(ROI_set_number).subjects(iSub).gPPI_FIR = sub_check(iSub);
end

% Update contrasts info
% The tmfc_gPPI_FIR function creates default contrasts for each
% condition of interest (i.e., Condition > Baseline)
tmfc.ROI_set(ROI_set_number).contrasts.gPPI_FIR = contrasts;

% Define new contrasts:
tmfc.ROI_set(ROI_set_number).contrasts.gPPI_FIR(3).title = 'TaskA_vs_TaskB';
tmfc.ROI_set(ROI_set_number).contrasts.gPPI_FIR(4).title = 'TaskB_vs_TaskA';
tmfc.ROI_set(ROI_set_number).contrasts.gPPI_FIR(3).weights = [1 -1];
tmfc.ROI_set(ROI_set_number).contrasts.gPPI_FIR(4).weights = [-1 1];

% Calculate new contrasts
type = 2;                           % gPPI-FIR
contrast_number = [3,4];            % Calculate contrasts #3 and #4
sub_check = tmfc_ROI_to_ROI_contrast(tmfc,type,contrast_number,ROI_set_number,start_sub);
sub_check = tmfc_seed_to_voxel_contrast(tmfc,type,contrast_number,ROI_set_number,start_sub);

%% gPPI-FIR: Results

% Load gPPI-FIR matrices for the 'TaskA_vs_TaskB' contrast (contrast #3)
clear conval_1 thresholded_1
nROI = numel(tmfc.ROI_set(ROI_set_number).ROIs);
matrices = zeros(nROI,nROI,data.N);
for iSub = 1:data.N
    file = fullfile(tmfc.project_path,'ROI_sets',tmfc.ROI_set(ROI_set_number).set_name,'gPPI_FIR','ROI_to_ROI','symmetrical', ...
                    [tmfc.subjects(iSub).name '_Contrast_0003_[TaskA_vs_TaskB].mat']);
    S = load(file,'symm_ppi_matrix');
    matrices(:,:,iSub) = S.symm_ppi_matrix;
end
clear S file

% Perform two directional one-sample t-tests (FDR correction in each tail)
contrast = 1;                       % A > B effect
alpha = 0.001/2;
correction = 'FDR';
[thresholded_1,pval,tval,conval_1] = tmfc_ttest(matrices,contrast,alpha,correction);
contrast = -1;                      % B > A effect
[thresholded_2] = tmfc_ttest(matrices,contrast,alpha,correction);

% Plot gPPI-FIR results (optional; requires graphics)
f3 = figure(3); f3.Position = [382,422,1063,299];
try
    sgtitle('gPPI-FIR results');
catch
    suptitle('gPPI-FIR results');
end
subplot(1,3,1); imagesc(conval_1);        title('Group mean'); axis square; colorbar; caxis(tmfc_axis(conval_1,1));
subplot(1,3,2); imagesc(thresholded_1);   title('A>B (pFDR<0.0005)'); axis square; colorbar;
subplot(1,3,3); imagesc(thresholded_2);   title('B>A (pFDR<0.0005)'); axis square; colorbar;
colormap(subplot(1,3,2),'parula')
colormap(subplot(1,3,3),'parula')
colormap(subplot(1,3,1),'redblue')
set(findall(gcf,'-property','FontSize'),'FontSize',16)

clear type contrasts contrast_number

%% Save TMFC project *.mat file

% The project can also be opened in the main TMFC GUI (Load project).
save(fullfile(tmfc.project_path,'TMFC_project.mat'),'tmfc');
