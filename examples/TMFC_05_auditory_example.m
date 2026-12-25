%% TMFC toolbox: Auditory dataset (block design)

% This example demonstrates task-modulated and background functional
% connectivity analyses using the single-subject auditory fMRI dataset
% provided by SPM.
%
% The experiment uses a block design in which periods of listening to
% spoken words alternate with periods of rest.
%
% The analysis pipeline includes:
%   1. Automatic dataset download, spatial preprocessing and GLM estimation.
%   2. TMFC denoise using motion regressors (6HMP) and aCompCor50 with
%      pre-orthogonalization, including FD and DVARS calculations.
%   3. Definition of ROIs using the Seitzman 300-ROI functional atlas.
%   4. ROI-to-ROI connectivity estimation using gPPI, gPPI-FIR and BGFC.
%   5. Visualization of individual connectivity matrices.
%
% All connectivity analyses use the updated GLM containing nuisance
% regressors. The original GLM is preserved.
%
% Add SPM and TMFC toolbox (with subfolders) to the MATLAB path before
% running this script. Select a working directory when prompted.
% Previously prepared data can be reused to avoid redundant computations.
% Use a new TMFC project directory for a fresh connectivity analysis.
%
% This example is intended to demonstrate the analysis workflow rather
% than provide population-level statistical inference.

clear; clc;

%% Prepare empirical fMRI data
work_dir = uigetdir(pwd,'Select a working directory');
if isequal(work_dir,0), return; end

spm('Defaults','fMRI');
data_dir = fullfile(work_dir,'auditory','sub-01');
project_path = fullfile(work_dir,'auditory','TMFC_project');
if isfolder(project_path)
    error('TMFC_project already exists. Rename it before starting a fresh analysis.');
end
% Always call the resumable preparation function, even if data_dir exists.
prepare_auditory_dataset(work_dir);
original_SPM_path = fullfile(data_dir,'GLM','SPM.mat');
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
anat = cellstr(spm_select('FPList',fullfile(data_dir,'sM00223'),'^sM.*\.img$'));
if numel(anat) ~= 1 || isempty(anat{1}) || ~isfile(anat{1})
    error('Expected one native-space structural image.');
end
anat_paths = anat(:);
% Derive unsmoothed image paths from the original GLM scan order.
func_paths(1).fname = cell(numel(original_SPM.xY.VY),1);
for iScan = 1:numel(original_SPM.xY.VY)
    [folder,name,ext] = fileparts(original_SPM.xY.VY(iScan).fname);
    if ~startsWith(name,'swfM')
        error('Unexpected functional image prefix: %s',name);
    end
    func_paths(1).fname{iScan} = fullfile(folder,[name(2:end) ext]);
    if ~isfile(func_paths(1).fname{iScan})
        error('Missing unsmoothed functional image: %s',func_paths(1).fname{iScan});
    end
end

%% Calculate noise regressors and estimate updated GLM
% The original GLM remains in sub-01/GLM. Denoising outputs are stored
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

%% Specify condition of interest
% 'active' is retained in the updated SPM GLM.
% Rest is the implicit baseline, not a separate modeled condition.
tmfc.ROI_set(1).gPPI.conditions = tmfc_get_conditions(SPM_path,{'active'},1,tmfc.session_mode);

%% VOI and PPI
% Extract adjusted ROI time series and calculate PPI regressors.
tmfc.ROI_set(1).PPI_centering = 'with_mean_centering';
sub_check = tmfc_VOI(tmfc,ROI_set_number,start_sub);
tmfc.ROI_set(1).subjects(1).VOI = sub_check(1);
sub_check = tmfc_PPI(tmfc,ROI_set_number,start_sub);
tmfc.ROI_set(1).subjects(1).PPI = sub_check(1);

%% gPPI
[sub_check,contrasts] = tmfc_gPPI(tmfc,ROI_set_number,start_sub);
tmfc.ROI_set(1).subjects(1).gPPI = sub_check(1);
tmfc.ROI_set(1).contrasts.gPPI = contrasts;

%% gPPI-FIR
% TR = 7 s, stimulation blocks = 42 s, cycle = 84 s.
% Model the block response and subsequent return toward baseline.
tmfc.ROI_set(1).gPPI_FIR.window = 70; % Seconds
tmfc.ROI_set(1).gPPI_FIR.bins = 10;   % One bin per TR
[sub_check,contrasts] = tmfc_gPPI_FIR(tmfc,ROI_set_number,start_sub);
tmfc.ROI_set(1).subjects(1).gPPI_FIR = sub_check(1);
tmfc.ROI_set(1).contrasts.gPPI_FIR = contrasts;

%% FIR regression and BGFC
% Remove task-related responses and estimate residual connectivity.
tmfc.FIR.window = 70;
tmfc.FIR.bins = 10;
sub_check = tmfc_FIR(tmfc,start_sub);
tmfc.subjects(1).FIR = sub_check(1);
sub_check = tmfc_BGFC(tmfc,ROI_set_number,start_sub);
tmfc.ROI_set(1).subjects(1).BGFC = sub_check(1);

%% Save project (can be opened in TMFC GUI)
save(fullfile(tmfc.project_path,'TMFC_project.mat'),'tmfc');

%% Display individual ROI-to-ROI connectivity matrices
ROI_path = fullfile(tmfc.project_path,'ROI_sets',tmfc.ROI_set(1).set_name);
nROI = numel(tmfc.ROI_set(1).ROIs);
condition_file = tmfc.ROI_set(1).gPPI.conditions(1).file_name;
contrast_file = ['sub-01_Contrast_0001_' condition_file '.mat'];
A = load(fullfile(ROI_path,'gPPI','ROI_to_ROI','symmetrical',contrast_file),'symm_ppi_matrix');
B = load(fullfile(ROI_path,'gPPI_FIR','ROI_to_ROI','symmetrical',contrast_file),'symm_ppi_matrix');
C = load(fullfile(ROI_path,'BGFC','ROI_to_ROI','sub-01_Run_1.mat'),'z_matrix');
matrices = {A.symm_ppi_matrix,B.symm_ppi_matrix,C.z_matrix};
titles = {'gPPI: Listening > Rest', ...
          'gPPI-FIR: Listening > Rest', ...
          'BGFC (Fisher z)'};
figure('Name','Auditory dataset: individual connectivity');
for i = 1:3
    subplot(1,3,i);
    imagesc(matrices{i},'AlphaData',isfinite(matrices{i}));
    axis square;
    xlabel('ROI index');
    ylabel('ROI index');
    xlim([0.5 nROI+0.5]);
    ylim([0.5 nROI+0.5]);
    title(titles{i});
    colorbar;
end
% PPI coefficients and BGFC Fisher-z values are different quantities.
% These are individual estimates, not group-level statistical results.
% Only ROI-to-ROI connectivity is calculated.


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
