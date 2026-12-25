function prepare_facerep_dataset(work_dir)
% Prepare face repetition fMRI dataset from the SPM website: 
% http://www.fil.ion.ucl.ac.uk/spm/data/face_rep/
%
% The dataset is described in the SPM manual:
% http://www.fil.ion.ucl.ac.uk/spm/doc/spm12_manual.pdf#Chap:data:faces
%
% Reference:
% Henson, R.N.A., Shallice, T., Gorno-Tempini, M.-L. and Dolan, R.J. (2002)
% Face repetition effects in implicit and explicit memory tests as 
% measured by fMRI. Cerebral Cortex, 12, 178-186.
%==========================================================================

% work_dir - Working directory for the dataset and preprocessing results.
% If omitted, select a working directory interactively.
if nargin < 1 || isempty(work_dir)
    work_dir = uigetdir(pwd,'Select a working directory');
    if isequal(work_dir,0), return; end
end
if ~isfolder(work_dir)
    error('Select an existing working directory.');
end

%==========================================================================
% Data preparation steps are adapted from the face_rep_spm12_batch.m script:
% 
% Directory containing the facerep data
%--------------------------------------------------------------------------
dataset_dir = fullfile(work_dir,'facerep');
data_path = fullfile(dataset_dir,'sub-01');
if ~isfolder(data_path), mkdir(data_path); end
archive = fullfile(dataset_dir,'facerep.zip');
state_dir = fullfile(data_path,'.tmfc_prepare');
if ~isfolder(state_dir), mkdir(state_dir); end

% Reuse complete raw data, including previously separated dummy scans.
if ~raw_complete(data_path)
    if ~isfile(archive)
        fprintf('Downloading facerep dataset ...\n');
        websave([archive '.part'],'http://www.fil.ion.ucl.ac.uk/spm/download/data/face_rep/face_rep.zip');
        movefile([archive '.part'],archive,'f');
    end
    % Extract into a temporary directory, never over preprocessed images.
    tmp = tempname(dataset_dir); mkdir(tmp);
    cleanup = onCleanup(@() rmdir(tmp,'s'));
    unzip(archive,tmp);
    source = fullfile(tmp,'face_rep');
    if ~raw_complete(source), error('Incomplete dataset archive: %s',archive); end
    % A partial extraction is safe to repair only before preprocessing.
    if isfile(fullfile(state_dir,'preprocessing_started.mat')) || ...
            ~isempty(dir(fullfile(data_path,'RawEPI','rp_*.txt')))
        error('Raw data are incomplete after preprocessing started. Restore the missing raw files manually.');
    end
    copyfile(fullfile(source,'*'),data_path);
    clear cleanup
end

%--------------------------------------------------------------------------
% Initialise SPM
%--------------------------------------------------------------------------
spm('Defaults','fMRI');
spm_jobman('initcfg');

%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
%% SPATIAL PREPROCESSING
%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%

clear matlabbatch

% Select functional and structural scans
%--------------------------------------------------------------------------
f = spm_select('FPList', fullfile(data_path,'RawEPI'), '^sM.*\.img$');
a = spm_select('FPList', fullfile(data_path,'Structural'), '^sM.*\.img$');

% Reuse a complete existing GLM and its functional inputs (including
% unsmoothed normalized scans required by TMFC denoise).
glm_dir = fullfile(data_path,'GLM_categorical');
if glm_complete(glm_dir,numel(cellstr(f))) && ...
        images_exist(cellstr(spm_file(f,'prefix','swar'))) && ...
        images_exist(cellstr(spm_file(f,'prefix','war')))
    fprintf('Reusing prepared facerep dataset.\n');
    return
end

if ~isfile(fullfile(state_dir,'preprocessing_started.mat')) && ...
        ~isempty(dir(fullfile(data_path,'RawEPI','rp_*.txt')))
    error(['Existing partial preprocessing has no checkpoints. ' ...
        'Use a fresh subject folder with the original raw images to avoid repeating geometry changes.']);
end

% Realign
%--------------------------------------------------------------------------
matlabbatch{1}.spm.spatial.realign.estwrite.data{1} = cellstr(f);

% Slice Timing Correction
%--------------------------------------------------------------------------
matlabbatch{2}.spm.temporal.st.scans{1} = cellstr(spm_file(f,'prefix','r'));
matlabbatch{2}.spm.temporal.st.nslices = 24;
matlabbatch{2}.spm.temporal.st.tr = 2;
matlabbatch{2}.spm.temporal.st.ta = 2-2/24;
matlabbatch{2}.spm.temporal.st.so = 24:-1:1;
matlabbatch{2}.spm.temporal.st.refslice = 12;

% Coregister
%--------------------------------------------------------------------------
matlabbatch{3}.spm.spatial.coreg.estimate.ref    = cellstr(spm_file(f(1,:),'prefix','mean'));
matlabbatch{3}.spm.spatial.coreg.estimate.source = cellstr(a);

% Segment
%--------------------------------------------------------------------------
matlabbatch{4}.spm.spatial.preproc.channel.vols  = cellstr(a);
matlabbatch{4}.spm.spatial.preproc.channel.write = [0 1];
matlabbatch{4}.spm.spatial.preproc.warp.write    = [0 1];

% Normalise: Write
%--------------------------------------------------------------------------
matlabbatch{5}.spm.spatial.normalise.write.subj.def      = cellstr(spm_file(a,'prefix','y_','ext','nii'));
matlabbatch{5}.spm.spatial.normalise.write.subj.resample = cellstr(char(spm_file(f,'prefix','ar'),spm_file(f(1,:),'prefix','mean')));
matlabbatch{5}.spm.spatial.normalise.write.woptions.vox  = [3 3 3];

matlabbatch{6}.spm.spatial.normalise.write.subj.def      = cellstr(spm_file(a,'prefix','y_','ext','nii'));
matlabbatch{6}.spm.spatial.normalise.write.subj.resample = cellstr(spm_file(a,'prefix','m','ext','nii'));
matlabbatch{6}.spm.spatial.normalise.write.woptions.vox  = [1 1 1.5];

% Smooth
%--------------------------------------------------------------------------
matlabbatch{7}.spm.spatial.smooth.data = cellstr(spm_file(f,'prefix','war'));
matlabbatch{7}.spm.spatial.smooth.fwhm = [8 8 8];

% Each successful SPM job is checkpointed. Restore original headers before
% retrying realignment/coregistration, which modify input geometry in place.
started = fullfile(state_dir,'preprocessing_started.mat');
if ~isfile(started), save(started,'data_path'); end
for step = 1:numel(matlabbatch)
    marker = fullfile(state_dir,sprintf('preprocess_%02d.mat',step));
    if isfile(marker), continue; end
    if step == 1
        backup_geometry(cellstr(f),fullfile(state_dir,'realign_backup'));
    elseif step == 3
        backup_geometry(cellstr(a),fullfile(state_dir,'coreg_backup'));
    end
    spm_jobman('run',matlabbatch(step));
    save(marker,'step');
end


%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
%% CLASSICAL STATISTICAL ANALYSIS (CATEGORICAL)
%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%

clear matlabbatch

% Load onsets
%--------------------------------------------------------------------------
onsets    = load(fullfile(data_path,'sots.mat'));
condnames = {'N1' 'N2' 'F1' 'F2'};

% Output directory
if ~isfolder(glm_dir), mkdir(glm_dir); end
if glm_complete(glm_dir,numel(cellstr(f)))
    fprintf('Reusing estimated GLM.\n');
    return
end

% Model Specification
%--------------------------------------------------------------------------
matlabbatch{1}.spm.stats.fmri_spec.dir = cellstr(fullfile(data_path,'GLM_categorical'));
matlabbatch{1}.spm.stats.fmri_spec.timing.units = 'scans';
matlabbatch{1}.spm.stats.fmri_spec.timing.RT = 2;
matlabbatch{1}.spm.stats.fmri_spec.timing.fmri_t = 24;
matlabbatch{1}.spm.stats.fmri_spec.timing.fmri_t0 = 12;
matlabbatch{1}.spm.stats.fmri_spec.sess.scans = cellstr(spm_file(f,'prefix','swar'));
for i=1:numel(condnames)
    matlabbatch{1}.spm.stats.fmri_spec.sess.cond(i).name = condnames{i};
    matlabbatch{1}.spm.stats.fmri_spec.sess.cond(i).onset = onsets.sot{i};
    matlabbatch{1}.spm.stats.fmri_spec.sess.cond(i).duration = 0;
end
matlabbatch{1}.spm.stats.fmri_spec.sess.multi_reg   = cellstr(spm_file(f(1,:),'prefix','rp_','ext','txt'));
matlabbatch{1}.spm.stats.fmri_spec.fact(1).name     = 'Fame';
matlabbatch{1}.spm.stats.fmri_spec.fact(1).levels   = 2;
matlabbatch{1}.spm.stats.fmri_spec.fact(2).name     = 'Rep';
matlabbatch{1}.spm.stats.fmri_spec.fact(2).levels   = 2;
matlabbatch{1}.spm.stats.fmri_spec.bases.hrf.derivs = [1 1];

% Model Estimation
%--------------------------------------------------------------------------
matlabbatch{2}.spm.stats.fmri_est.spmmat = cellstr(fullfile(data_path,'GLM_categorical','SPM.mat'));


spm_jobman('run',matlabbatch);
if ~glm_complete(glm_dir,numel(cellstr(f)))
    error('GLM estimation did not produce all expected files.');
end
close all

end


function ok = raw_complete(root)
f = dir(fullfile(root,'RawEPI','sM*.img'));
a = dir(fullfile(root,'Structural','s*.img'));
ok = numel(unique({f.name})) == 351 && numel(a) == 1;
ok = ok && isfile(fullfile(root,'sots.mat'));
if ~ok, return; end
files = [f; a];
ok = images_exist(arrayfun(@(x) fullfile(x.folder,x.name),files,'UniformOutput',false));
end

function ok = images_exist(files)
ok = ~isempty(files);
for k = 1:numel(files)
    [folder,name,ext] = fileparts(files{k});
    d = dir(files{k});
    ok = ok && isscalar(d) && d.bytes > 0;
    if strcmpi(ext,'.img')
        h = dir(fullfile(folder,[name '.hdr']));
        ok = ok && isscalar(h) && h.bytes > 0;
    end
    if ~ok, return; end
end
end

function ok = glm_complete(folder,nscan)
ok = false;
try
    x = load(fullfile(folder,'SPM.mat'),'SPM');
    SPM = x.SPM;
    if sum(SPM.nscan) ~= nscan || isempty(SPM.Vbeta), return; end
    files = {'mask.nii','ResMS.nii','RPV.nii'};
    for k = 1:numel(SPM.Vbeta)
        [~,name,ext] = fileparts(SPM.Vbeta(k).fname);
        files{end+1} = [name ext];
    end
    ok = images_exist(cellfun(@(x) fullfile(folder,x),files,'UniformOutput',false));
catch
    % Missing or incomplete GLM.
end
end

function backup_geometry(files,folder)
% SPM changes Analyze headers and/or .mat sidecars, not raw voxel values.
% A ready marker distinguishes a complete backup from an interrupted copy.
ready = fullfile(folder,'ready.mat');
if ~isfile(ready)
    if ~isfolder(folder), mkdir(folder); end
    for k = 1:numel(files)
        [p,n] = fileparts(files{k});
        for ext = {'.hdr','.mat'}
            src = fullfile(p,[n ext{1}]);
            if isfile(src), copyfile(src,fullfile(folder,[n ext{1}]),'f'); end
        end
    end
    save(ready,'files');
else
    for k = 1:numel(files)
        [p,n] = fileparts(files{k});
        for ext = {'.hdr','.mat'}
            src = fullfile(folder,[n ext{1}]);
            dst = fullfile(p,[n ext{1}]);
            if isfile(src)
                copyfile(src,dst,'f');
            elseif isfile(dst)
                delete(dst);
            end
        end
    end
end
end
