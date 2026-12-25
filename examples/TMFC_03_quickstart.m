%% TMFC quickstart (v1.9.8)
% Analyse existing estimated SPM GLMs. Add SPM and TMFC (with subfolders) to the MATLAB path.
% Use a new project folder. For more options, see TMFC_01_usage_example and TMFC_02_batch_example.
clear
clc

%% Create project and select subjects
spm('defaults','fmri');
tmfc.project_path = uigetdir(pwd,'Select an empty project folder');
assert(~isequal(tmfc.project_path,0),'Project folder selection cancelled.');
[SPM_paths,subject_paths,~,tmfc.session_mode,metadata] = tmfc_select_subjects_GUI(1);
assert(~isempty(SPM_paths),'Subject selection cancelled.');
tmfc.subject_naming = 'original';
tmfc.subjects = metadata;
for iSub = 1:numel(SPM_paths)
    tmfc.subjects(iSub).path = SPM_paths{iSub};
    subject_path = subject_paths{iSub};
    if ~isempty(subject_path) && subject_path(end) == filesep
        subject_path(end) = [];
    end
    [~,subject_name] = fileparts(subject_path);
    tmfc.subjects(iSub).name = subject_name;
end
nSub = numel(SPM_paths);
tmfc.next_subject = nSub+1;
tmfc.defaults = struct('analysis',1,'parallel',1,'nWorkers',4,'maxmem',2^32,'ufp',0.001);
% analysis: 1 = both, 2 = ROI-to-ROI, 3 = seed-to-voxel (use 2 for native-space RtR).

%% Select ROIs and conditions
tmfc.ROI_set = tmfc_select_ROIs_GUI(tmfc);
assert(isstruct(tmfc.ROI_set) && ~isempty(tmfc.ROI_set), ...
    'ROI set creation failed or was cancelled.');
tmfc.ROI_set_number = 1;
tmfc.LSS.conditions = tmfc_conditions_GUI(SPM_paths{1},3,tmfc.session_mode);
assert(isstruct(tmfc.LSS.conditions) && ~isempty(tmfc.LSS.conditions), ...
    'LSS condition selection failed or was cancelled.');
tmfc.ROI_set(1).gPPI.conditions = tmfc_conditions_GUI(SPM_paths{1},2,tmfc.session_mode);
assert(isstruct(tmfc.ROI_set(1).gPPI.conditions) && ...
    numel(tmfc.ROI_set(1).gPPI.conditions) >= 2, ...
    'Select at least two gPPI conditions.');

% Alternatively, define ROIs and conditions without GUI:
% ROI_definition.set_name = 'My_ROIs';
% ROI_definition.type = 'binary_images';
% ROI_definition.crop_threshold = [];
% ROI_definition.GUI = 0;
% ROI_definition.ROIs(1).name = 'Left_M1';
% ROI_definition.ROIs(1).path = '\path\to\Left_M1.nii';
% ROI_definition.ROIs(2).name = 'Right_M1';
% ROI_definition.ROIs(2).path = '\path\to\Right_M1.nii';
% tmfc.ROI_set = tmfc_create_ROI_set(tmfc,ROI_definition);
%
% Use exact condition names from the original SPM GLMs (SPM.Sess.U.name).
% tmfc.LSS.conditions = tmfc_get_conditions(SPM_paths{1},{'Task_A','Task_B'},1,tmfc.session_mode);
% tmfc.ROI_set(1).gPPI.conditions = tmfc.LSS.conditions;

%% BSC-LSS (without beta scrubbing)
sub_check = tmfc_LSS(tmfc,1);
for iSub = 1:nSub, tmfc.subjects(iSub).LSS = sub_check(iSub); end
tmfc.ROI_set(1).BSC = 'mean';
[sub_check,contrasts,scrubbing,FD_options] = tmfc_BSC(tmfc,1,0,0);
for iSub = 1:nSub, tmfc.ROI_set(1).subjects(iSub).BSC = sub_check(iSub); end
tmfc.ROI_set(1).contrasts.BSC = contrasts;
tmfc.ROI_set(1).BSC_beta_scrubbing = scrubbing;

%% FIR regression and BGFC
tmfc.FIR.window = 24; tmfc.FIR.bins = 24; % Adapt to task design and TR
sub_check = tmfc_FIR(tmfc,1);
for iSub = 1:nSub, tmfc.subjects(iSub).FIR = sub_check(iSub); end
sub_check = tmfc_BGFC(tmfc,1,1);
for iSub = 1:nSub, tmfc.ROI_set(1).subjects(iSub).BGFC = sub_check(iSub); end

%% VOI and PPI
tmfc.ROI_set(1).PPI_centering = 'with_mean_centering';
sub_check = tmfc_VOI(tmfc,1,1);
for iSub = 1:nSub, tmfc.ROI_set(1).subjects(iSub).VOI = sub_check(iSub); end
sub_check = tmfc_PPI(tmfc,1,1);
for iSub = 1:nSub, tmfc.ROI_set(1).subjects(iSub).PPI = sub_check(iSub); end

%% gPPI and gPPI-FIR
[sub_check,contrasts] = tmfc_gPPI(tmfc,1,1);
for iSub = 1:nSub, tmfc.ROI_set(1).subjects(iSub).gPPI = sub_check(iSub); end
tmfc.ROI_set(1).contrasts.gPPI = contrasts;
tmfc.ROI_set(1).gPPI_FIR.window = 24; tmfc.ROI_set(1).gPPI_FIR.bins = 24;
[sub_check,contrasts] = tmfc_gPPI_FIR(tmfc,1,1);
for iSub = 1:nSub, tmfc.ROI_set(1).subjects(iSub).gPPI_FIR = sub_check(iSub); end
tmfc.ROI_set(1).contrasts.gPPI_FIR = contrasts;

%% Custom gPPI contrast (first condition minus second condition)
% Select at least two gPPI conditions; adapt weights to their order.
k = numel(tmfc.ROI_set(1).contrasts.gPPI)+1;
tmfc.ROI_set(1).contrasts.gPPI(k).title = 'Condition1_vs_Condition2';
tmfc.ROI_set(1).contrasts.gPPI(k).weights = [1 -1 zeros(1,k-3)];
tmfc.ROI_set(1).contrasts.gPPI(k).analysis = tmfc.defaults.analysis;
% type: 1 = gPPI, 2 = gPPI-FIR, 3 = BSC-LSS
if ismember(tmfc.defaults.analysis,[1 2]), tmfc_ROI_to_ROI_contrast(tmfc,1,k,1,1); end
if ismember(tmfc.defaults.analysis,[1 3]), tmfc_seed_to_voxel_contrast(tmfc,1,k,1,1); end

%% Save project (can be opened in TMFC GUI)
save(fullfile(tmfc.project_path,'TMFC_project.mat'),'tmfc');
