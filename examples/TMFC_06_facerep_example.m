%% TMFC toolbox: Face repetition dataset (event-related design)
% This single-subject example uses the SPM face repetition fMRI dataset.
% Famous and non-famous faces are presented for the first or second time.
% The pipeline includes automatic data preparation, TMFC denoise (6HMP
% and pre-orthogonalized aCompCor50, with FD and DVARS), and ROI-to-ROI
% gPPI, BSC-LSS and BGFC using the Seitzman 300 ROI atlas.
% The original GLM is preserved; connectivity uses the updated GLM.
% Add SPM and TMFC toolbox (with subfolders) to the MATLAB path.
% Select a working directory when prompted. Prepared data can be reused.
% Rename an existing TMFC_project folder before starting a fresh analysis.
% Individual connectivity maps are illustrative, not group-level inference.

clear; clc;

%% Prepare empirical fMRI data
work_dir = uigetdir(pwd,'Select a working directory');
if isequal(work_dir,0), return; end

spm('Defaults','fMRI');
data_dir = fullfile(work_dir,'facerep','sub-01');
project_path = fullfile(work_dir,'facerep','TMFC_project');
if isfolder(project_path)
    error('TMFC_project already exists. Rename it before starting a fresh analysis.');
end
% Always call the resumable preparation function, even if data_dir exists.
prepare_facerep_dataset(work_dir);
original_SPM_path = fullfile(data_dir,'GLM_categorical','SPM.mat');
original_SPM = check_estimated_GLM(original_SPM_path);

%% TMFC denoise: define options
options.motion = '6HMP';
options.translation_idx = [1 2 3];
options.rotation_idx = [4 5 6];
options.rotation_unit = 'rad';
options.head_radius = 50;
options.DVARS = 1;
options.aCompCor = [0.5 0.5];
options.aCompCor_ort = 1;
options.rWLS = 0;
options.spikereg = 0;
options.spikeregFDthr = 0.5;
options.WM_CSF = 'none';
options.GSR = 'none';
options.parallel = 0;
options.space = 'MNI';
options.GMmask.prob = 0.99;
options.WMmask.prob = 0.95;
options.CSFmask.prob = 0.95;
options.GMmask.dilate = 1;
options.WMmask.erode = 2;
options.CSFmask.erode = 2;
options.reuse_existing_masks = 1;
% Set true to inspect the interactive FD and DVARS windows.
% These windows must be closed before the script continues.
display_QC = false;

%% Select inputs for denoising
SPM_paths = {original_SPM_path};
subject_paths = {data_dir};
anat = cellstr(spm_select('FPList',fullfile(data_dir,'Structural'),'^sM.*\.img$'));
if numel(anat) ~= 1 || isempty(anat{1}) || ~isfile(anat{1})
    error('Expected one native-space structural image.');
end
anat_paths = anat(:);
% Derive unsmoothed image paths from the original GLM scan order.
func_paths(1).fname = cell(numel(original_SPM.xY.VY),1);
for iScan = 1:numel(original_SPM.xY.VY)
    [folder,name,ext] = fileparts(original_SPM.xY.VY(iScan).fname);
    if ~startsWith(name,'swarsM')
        error('Unexpected functional image prefix: %s',name);
    end
    func_paths(1).fname{iScan} = fullfile(folder,[name(2:end) ext]);
    if ~isfile(func_paths(1).fname{iScan})
        error('Missing unsmoothed functional image: %s',func_paths(1).fname{iScan});
    end
end

%% Calculate noise regressors and estimate updated GLM
% The original GLM remains in sub-01/GLM_categorical. Denoising outputs are stored
% in its TMFC_denoise subfolder. Existing compatible outputs are reused
% by the denoising functions.
FD = tmfc_head_motion(SPM_paths,subject_paths,options);
if display_QC
    tmfc_plot_FD(FD,options,SPM_paths,subject_paths,anat_paths,func_paths);
end
masks = tmfc_create_masks(SPM_paths,subject_paths,anat_paths,func_paths,options,'auto');
tmfc_physioreg(SPM_paths,subject_paths,func_paths,masks,options);
output_paths = tmfc_estimate_updated_GLMs(SPM_paths,masks,options);
if numel(output_paths) ~= 1 || isempty(output_paths{1})
    error('Denoising did not return an updated GLM directory.');
end
SPM_path = fullfile(output_paths{1},'SPM.mat');
if strcmpi(SPM_path,original_SPM_path)
    error('The updated GLM must be separate from the original GLM.');
end
SPM = check_estimated_GLM(SPM_path);
if ~isequal(SPM.nscan,original_SPM.nscan) || ...
        numel(SPM.Sess) ~= numel(original_SPM.Sess) || ...
        ~any(strcmp(SPM.Sess(1).C.name,'aCompCor')) || ...
        size(SPM.Sess(1).C.C,2) <= size(original_SPM.Sess(1).C.C,2)
    error('The updated GLM does not contain the expected additional aCompCor regressors.');
end
[preDVARS,postDVARS] = tmfc_calculate_DVARS(FD,SPM_paths,options,masks,output_paths);
if display_QC
    tmfc_plot_DVARS(preDVARS,postDVARS,FD,options,SPM_paths,subject_paths,anat_paths,func_paths,masks);
end
clear original_SPM
fprintf('Using denoised GLM for TMFC:\n%s\n',SPM_path);

%% Initialize project
tmfc.project_path = project_path;
if exist(tmfc.project_path,'dir')
    error('TMFC_project already exists. Rename it before starting a fresh analysis.');
end
mkdir(tmfc.project_path);
tmfc.session_mode = 'strict'; % Single run
tmfc.subject_naming = 'original';
tmfc.subjects(1).name = 'sub-01';
tmfc.subjects(1).path = SPM_path;
tmfc.subjects(1).nScan = SPM.nscan(:)';
tmfc.subjects(1).nVox = SPM.xVol.S;
tmfc.subjects(1).nSess = numel(SPM.Sess);
tmfc.subjects(1).nTrials = arrayfun(@(s) ...
    arrayfun(@(u) numel(u.ons),s.U),SPM.Sess,'UniformOutput',false);
clear SPM
tmfc.defaults = struct('analysis',2,'parallel',1,'nWorkers',4, ...
    'maxmem',2^32,'ufp',0.001);
% analysis = 2: ROI-to-ROI analysis only
ROI_set_number = 1;
start_sub = 1;

%% Define Seitzman 300 ROIs
% Use the atlas distributed with the TMFC toolbox.
atlas_file = fullfile(fileparts(which('TMFC')),'atlases', ...
    '01_Seitzman 300_ROIs','Seitzman_300ROIs_cell.mat');
if ~isfile(atlas_file)
    error('Atlas file not found: %s',atlas_file);
end
atlas = load(atlas_file);
fields = fieldnames(atlas);
values = atlas.(fields{1});
if ~iscell(values) || size(values,1) ~= 300 || size(values,2) < 5
    error('Unexpected Seitzman atlas format.');
end
ROI_definition.set_name = 'Seitzman_300ROIs';
ROI_definition.type = 'fixed_spheres';
ROI_definition.GUI = 0;
for iROI = 1:size(values,1)
    ROI_definition.ROIs(iROI) = struct('name',char(values{iROI,1}), ...
        'X',values{iROI,2},'Y',values{iROI,3},'Z',values{iROI,4}, ...
        'radius',values{iROI,5});
end
tmfc.ROI_set = tmfc_create_ROI_set(tmfc,ROI_definition);
tmfc.ROI_set_number = ROI_set_number;

%% Specify conditions of interest
% N1/N2: non-famous faces; F1/F2: famous faces; 1/2: first/repeated.
% Select canonical HRF interactions only (the original GLM also has derivatives).
condition_names = {'N1','N2','F1','F2'};
conditions = tmfc_get_conditions(SPM_path,condition_names,1,tmfc.session_mode);
assert(~isempty(conditions) && isequal({conditions.name},condition_names), ...
    'Expected conditions N1, N2, F1, F2 in this order.');
tmfc.ROI_set(1).gPPI.conditions = conditions;
tmfc.LSS.conditions = conditions;

%% VOI and PPI
tmfc.ROI_set(1).PPI_centering = 'with_mean_centering';
sub_check = tmfc_VOI(tmfc,ROI_set_number,start_sub);
tmfc.ROI_set(1).subjects(1).VOI = sub_check(1);
sub_check = tmfc_PPI(tmfc,ROI_set_number,start_sub);
tmfc.ROI_set(1).subjects(1).PPI = sub_check(1);

%% gPPI
[sub_check,contrasts] = tmfc_gPPI(tmfc,ROI_set_number,start_sub);
tmfc.ROI_set(1).subjects(1).gPPI = sub_check(1);
tmfc.ROI_set(1).contrasts.gPPI = contrasts;

%% LSS regression
sub_check = tmfc_LSS(tmfc,start_sub);
tmfc.subjects(1).LSS = sub_check(1);

%% BSC-LSS
% Use mean beta series; beta scrubbing is disabled in this example.
tmfc.ROI_set(1).BSC = 'mean';
perform_beta_scrubbing = 0;
beta_scrubbing_options = struct('FD_thr',[],'time_window',[],'min_flagged_TRs',[]);
motion_options = [];
tmfc.ROI_set(1).BSC_beta_scrubbing = beta_scrubbing_options;
tmfc.ROI_set(1).BSC_beta_scrubbing.perform = perform_beta_scrubbing;
save(fullfile(tmfc.project_path,'TMFC_project.mat'),'tmfc');
clear_BSC = 0;
[sub_check,contrasts,beta_scrubbing_summary,FD_options] = tmfc_BSC( ...
    tmfc,ROI_set_number,clear_BSC,perform_beta_scrubbing,beta_scrubbing_options, ...
    motion_options,start_sub);
tmfc.ROI_set(1).BSC_beta_scrubbing = beta_scrubbing_summary;
if ~isempty(FD_options), tmfc.FD_options = FD_options; end
tmfc.ROI_set(1).subjects(1).BSC = sub_check(1);
tmfc.ROI_set(1).contrasts.BSC = contrasts;

%% Factorial connectivity contrasts (ROI-to-ROI only)
% Condition order: N1 N2 F1 F2.
% Interaction: (F1-F2) - (N1-N2).
contrast_titles = {'Famous_vs_Nonfamous','Nonfamous_vs_Famous', ...
    'First_vs_Repeated','Repeated_vs_First','Fame_x_Repetition'};
weights = [-0.5 -0.5 0.5 0.5; 0.5 0.5 -0.5 -0.5; ...
    0.5 -0.5 0.5 -0.5; -0.5 0.5 -0.5 0.5; -1 1 1 -1];
assert(numel(tmfc.ROI_set(1).contrasts.gPPI)==4 && ...
    numel(tmfc.ROI_set(1).contrasts.BSC)==4,'Expected four default contrasts.');
for k = 1:numel(contrast_titles)
    idx = 4+k;
    tmfc.ROI_set(1).contrasts.gPPI(idx).title = contrast_titles{k};
    tmfc.ROI_set(1).contrasts.gPPI(idx).weights = weights(k,:);
    tmfc.ROI_set(1).contrasts.BSC(idx).title = contrast_titles{k};
    tmfc.ROI_set(1).contrasts.BSC(idx).weights = weights(k,:);
end
contrast_number = 5:9;
sub_check = tmfc_ROI_to_ROI_contrast(tmfc,1,contrast_number,ROI_set_number,start_sub);
sub_check = tmfc_ROI_to_ROI_contrast(tmfc,3,contrast_number,ROI_set_number,start_sub);

%% FIR regression and BGFC
% TR = 2 s. Model condition-specific evoked responses over 24 seconds.
% One FIR bin per TR; residual connectivity is estimated across the run.
tmfc.FIR.window = 24;
tmfc.FIR.bins = 12;
sub_check = tmfc_FIR(tmfc,start_sub);
tmfc.subjects(1).FIR = sub_check(1);
sub_check = tmfc_BGFC(tmfc,ROI_set_number,start_sub);
tmfc.ROI_set(1).subjects(1).BGFC = sub_check(1);

%% Save project (can be opened in TMFC GUI)
save(fullfile(tmfc.project_path,'TMFC_project.mat'),'tmfc');

%% Display individual ROI-to-ROI connectivity matrices
% Default: First > Repeated (contrast 7). Change idx to inspect other contrasts.
idx = 7;
ROI_path = fullfile(tmfc.project_path,'ROI_sets',tmfc.ROI_set(1).set_name);
nROI = numel(tmfc.ROI_set(1).ROIs);
stem = sprintf('sub-01_Contrast_%04d_[%s].mat',idx,contrast_titles{idx-4});
A = load(fullfile(ROI_path,'gPPI','ROI_to_ROI','symmetrical',stem),'symm_ppi_matrix');
B = load(fullfile(ROI_path,'BSC_LSS','ROI_to_ROI',stem),'z_matrix');
C = load(fullfile(ROI_path,'BGFC','ROI_to_ROI','sub-01_Run_1.mat'),'z_matrix');
matrices = {A.symm_ppi_matrix,B.z_matrix,C.z_matrix};
label = strrep(contrast_titles{idx-4},'_',' ');
titles = {['gPPI: ' label],['BSC-LSS: ' label],'BGFC (Fisher z)'};
figure('Name','Face repetition dataset: individual connectivity');
for i = 1:3
    subplot(1,3,i);
    imagesc(matrices{i},'AlphaData',isfinite(matrices{i}));
    axis square;
    xlabel('ROI index'); ylabel('ROI index');
    xlim([0.5 nROI+0.5]); ylim([0.5 nROI+0.5]);
    title(titles{i}); colorbar;
end
% gPPI coefficients, BSC Fisher-z differences and BGFC Fisher-z values
% are different quantities. These are individual estimates, not T-values.

%% Local helper
function SPM = check_estimated_GLM(SPM_path)
if ~isfile(SPM_path)
    error('Missing SPM.mat: %s',SPM_path);
end
SPM = load(SPM_path,'SPM').SPM;
if ~isfield(SPM,'Vbeta') || isempty(SPM.Vbeta)
    error('GLM is not estimated: %s',SPM_path);
end
folder = fileparts(SPM_path);
files = {'mask.nii','ResMS.nii','RPV.nii'};
for k = 1:numel(SPM.Vbeta)
    [~,name,ext] = fileparts(SPM.Vbeta(k).fname);
    files{end+1} = [name ext];
end
for k = 1:numel(files)
    if ~isfile(fullfile(folder,files{k}))
        error('Incomplete GLM: missing %s',fullfile(folder,files{k}));
    end
end
end
