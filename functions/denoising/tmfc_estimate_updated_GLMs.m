function output_paths = tmfc_estimate_updated_GLMs(SPM_paths,masks,options)

% =======[ Task-Modulated Functional Connectivity Denoise Toolbox ]========
% 
% (1) Estimates updated GLMs with noise regressors. The noise regressors
%     and the updated model are saved in the TMFC_denoise subfolder.
%
% (2) Supports robust weighted least squares (rWLS) estimation.
%     It assumes that each image has its own variance parameter, i.e. some
%     scans may be disrupted by noise. With this option, SPM will 
%     estimates the noise variances in the first pass and then re-weights each
%     image by the inverse of the variance in the second pass.
%
% NOTE: The original first-level GLMs must not be estimated with rWLS.
%
% Model specification and estimation are performed in memory. Standard
% SPM outputs and the original specification batch are saved to disk.
% Optional options fields: nWorkers (4), maxmem (2^32 bytes per worker),
% ufp (SPM default), headless (false).
%
% =========================================================================
% Copyright (C) 2026 Ruslan Masharipov
% License: GPL-3.0-or-later
% Contact: masharipov@ihb.spb.ru

% Paths to updated GLMs
%--------------------------------------------------------------------------
if strcmpi(options.motion,'6HMP') && options.spikereg == 0 && sum(options.aCompCor)==0 && strcmpi(options.WM_CSF,'none') && strcmpi(options.GSR,'none') && options.rWLS == 0 
    output_paths = [];
    shortwarn('Only 6 motion regressors are selected as noise regressors. No new models will be created.'); return;
elseif strcmpi(options.motion,'6HMP') && options.spikereg == 0 && sum(options.aCompCor)==0 && strcmpi(options.WM_CSF,'none') && strcmpi(options.GSR,'none') && options.rWLS == 1
    new_GLM_subfolder = ['GLM_[6HMP]_[rWLS]'];
elseif (~strcmpi(options.motion,'6HMP') || options.spikereg == 1 || options.rWLS == 1) && (sum(options.aCompCor)==0 && strcmpi(options.WM_CSF,'none') && strcmpi(options.GSR,'none')) 
    new_GLM_subfolder = ['GLM_[' options.motion ']'];
    if options.rWLS == 1; new_GLM_subfolder = strcat(new_GLM_subfolder,'_[rWLS]'); end
    if options.spikereg == 1; new_GLM_subfolder = strcat(new_GLM_subfolder,['_[SpikeReg_' num2str(options.spikeregFDthr,'%.2f') 'mm]']); end
elseif sum(options.aCompCor)~=0 || ~strcmpi(options.WM_CSF,'none') || ~strcmpi(options.GSR,'none')
    new_GLM_subfolder = ['[WM' num2str(round(options.WMmask.prob*100)) 'e' num2str(options.WMmask.erode) ...
        ']_[CSF' num2str(round(options.CSFmask.prob*100)) 'e' num2str(options.CSFmask.erode) ...
        ']_[GM' num2str(round(options.GMmask.prob*100)) 'd' num2str(options.GMmask.dilate) ']'];
    GLM_name = ['GLM_[' options.motion ']']; 
    if options.rWLS == 1; GLM_name = strcat(GLM_name,['_[rWLS]']); end
    if (options.aCompCor(1) >= 1 || options.aCompCor(2) >= 1) && options.aCompCor_ort == 0
        aCompCor_fname = ['[aCompCor_' num2str(options.aCompCor(1)) 'WM_' num2str(options.aCompCor(2)) 'CSF]'];
    elseif (options.aCompCor(1) >= 1 || options.aCompCor(2) >= 1) && options.aCompCor_ort == 1
        aCompCor_fname = ['[aCompCor_' num2str(options.aCompCor(1)) 'WM_' num2str(options.aCompCor(2)) 'CSF_Ort]'];
    elseif options.aCompCor(1) == 0.5 && options.aCompCor_ort == 0
        aCompCor_fname = '[aCompCor50]';
    elseif options.aCompCor(1) == 0.5 && options.aCompCor_ort == 1
        aCompCor_fname = ['[aCompCor50_Ort]'];
    end
    if options.spikereg == 1; GLM_name = strcat(GLM_name,['_[SpikeReg_' num2str(options.spikeregFDthr,'%.2f') 'mm]']); end
    if ~strcmpi(options.GSR,'none'); GLM_name = strcat(GLM_name,['_[' options.GSR ']']); end
    if ~strcmpi(options.WM_CSF,'none'); GLM_name = strcat(GLM_name,['_[' options.WM_CSF ']']); end
    if sum(options.aCompCor)~=0; GLM_name = strcat(GLM_name,['_' aCompCor_fname]); end
    % Use motion-specific aCompCor files for pre-orthogonalized PCs
    if sum(options.aCompCor)~=0 && options.aCompCor_ort == 1
        aCompCor_fname = [aCompCor_fname(1:end-1) '_' upper(options.motion) ']'];
    end
    new_GLM_subfolder = fullfile(new_GLM_subfolder,GLM_name);
end

native_space = isfield(options,'space') && strcmpi(options.space,'Native');
if native_space
    new_GLM_subfolder = ['[Native]_' new_GLM_subfolder];
end

output_paths = cell(numel(SPM_paths),1);
for iSub = 1:length(SPM_paths)
    old_GLM_subfolder = fileparts(SPM_paths{iSub});
    output_paths{iSub,1} = fullfile(old_GLM_subfolder,'TMFC_denoise',new_GLM_subfolder);
    clear old_GLM_subfolder
end

if ispc
    unique_paths = unique(cellfun(@lower,output_paths,'UniformOutput',false));
else
    unique_paths = unique(output_paths);
end
if numel(unique_paths) ~= numel(output_paths)
    error('tmfc_estimate_updated_GLMs:DuplicatePaths','Multiple subjects have the same output GLM directory.');
end

% Specify and estimate GLMs with noise regressors
%--------------------------------------------------------------------------
% Check options
if ~isfield(options,'parallel') || isempty(options.parallel), options.parallel = 0; end
if ~isfield(options,'nWorkers') || isempty(options.nWorkers), options.nWorkers = 4; end
if ~isfield(options,'maxmem') || isempty(options.maxmem), options.maxmem = 2^32; end
if ~isfield(options,'headless') || isempty(options.headless), options.headless = false; end
if ~isfield(options,'ufp') || isempty(options.ufp)
    try
        options.ufp = spm_get_defaults('stats.fmri.ufp');
        validateattributes(options.ufp,{'numeric'},{'real','finite','scalar','>=',0,'<=',1});
    catch
        options.ufp = 0.001;
    end
else
    validateattributes(options.ufp,{'numeric'},{'real','finite','scalar','>=',0,'<=',1});
end
validateattributes(options.parallel,{'numeric','logical'},{'real','finite','scalar'});
validateattributes(options.headless,{'numeric','logical'},{'real','finite','scalar'});
if ~ismember(options.parallel,[0 1]) || ~ismember(options.headless,[0 1])
    error('tmfc_estimate_updated_GLMs:Options','parallel and headless must be 0 or 1.');
end
validateattributes(options.nWorkers,{'numeric'},{'real','finite','scalar','integer','positive'});
validateattributes(options.maxmem,{'numeric'},{'real','finite','scalar','positive'});
defaults = struct('maxmem',double(options.maxmem),'ufp',double(options.ufp));
showGUI = ~options.headless && usejava('desktop');

% Initialize SPM 
spm('defaults','fmri');
spm_get_defaults('cmdline',true);

jobs = {};
for iSub = 1:numel(SPM_paths)
    % Keep previously completed GLMs
    %----------------------------------------------------------------------
    SPM_file = fullfile(output_paths{iSub},'SPM.mat');
    if exist(SPM_file,'file')
        complete = false;
        try
            SPMnew = load(SPM_file,'SPM');
            complete = isfield(SPMnew.SPM,'Vbeta') && ~isempty(SPMnew.SPM.Vbeta);
        catch
            % An unreadable or incomplete SPM.mat will be rebuilt
        end
        clear SPMnew
        if complete && native_space
            batch_file = fullfile(output_paths{iSub},'GLM_batch.mat');
            if ~exist(batch_file,'file')
                error('tmfc_estimate_updated_GLMs:NativeBatch', ...
                    'Completed native-space GLM has no GLM_batch.mat: %s',output_paths{iSub});
            end
            marker = load(batch_file,'space');
            if ~isfield(marker,'space') || ~strcmpi(marker.space,'Native')
                error('tmfc_estimate_updated_GLMs:NativeBatch', ...
                    'The existing GLM is not marked as a native-space GLM: %s',output_paths{iSub});
            end
        end
        % Check if the existing GLM was estimated with L2 normalization
        if complete
            batch_file = fullfile(output_paths{iSub},'GLM_batch.mat');
            complete = false;
            if exist(batch_file,'file')
                if ~isempty(whos('-file',batch_file,'L2_normalization'))
                    metadata = load(batch_file,'L2_normalization');
                    complete = isequal(metadata.L2_normalization,true);
                end
            end
        end
        % Check if pre-orthogonalized aCompCor regressors have been updated
        if complete && sum(options.aCompCor)~=0 && options.aCompCor_ort == 1
            aCompCor_file = fullfile(masks.glm_paths{iSub},[aCompCor_fname '.mat']);
            if exist(aCompCor_file,'file')
                aCompCor_info = dir(aCompCor_file);
                batch_info = dir(batch_file);
                complete = batch_info.datenum >= aCompCor_info.datenum;
            else
                complete = false;
            end
        end
        % Check if spike regressors have been updated
        if complete && options.spikereg == 1
            old_GLM_subfolder = fileparts(SPM_paths{iSub});
            spike_file = fullfile(old_GLM_subfolder,'TMFC_denoise',sprintf('SpikeReg_[FDthr_%.2fmm].mat',options.spikeregFDthr));
            if exist(spike_file,'file')
                spike_info = dir(spike_file);
                batch_info = dir(batch_file);
                complete = batch_info.datenum >= spike_info.datenum;
            else
                complete = false;
            end
        end
        if complete, continue; end
    end

    % Specify GLM with noise regressors
    %----------------------------------------------------------------------
    old_GLM_subfolder = fileparts(SPM_paths{iSub});

    % Load HMP
    %----------------------------------------------------------------------
    if strcmpi(options.motion,'12HMP')
        HMP = load(fullfile(old_GLM_subfolder,'TMFC_denoise','12HMP.mat')).HMP12;
    elseif strcmpi(options.motion,'24HMP')
        HMP = load(fullfile(old_GLM_subfolder,'TMFC_denoise','24HMP.mat')).HMP24;
    end

    % Load spike regressors
    %----------------------------------------------------------------------
    if options.spikereg == 1
        SpikeReg = load(fullfile(old_GLM_subfolder,'TMFC_denoise',sprintf('SpikeReg_[FDthr_%.2fmm].mat', options.spikeregFDthr))).SpikeReg;
    end

    % Load GSR
    %----------------------------------------------------------------------
    if strcmpi(options.GSR,'GSR')
        GSR = load(fullfile(masks.glm_paths{iSub},[options.GSR '.mat'])).GSR;
    elseif strcmpi(options.GSR,'2GSR')
        GSR = load(fullfile(masks.glm_paths{iSub},[options.GSR '.mat'])).GSR2;
    elseif strcmpi(options.GSR,'4GSR')
        GSR = load(fullfile(masks.glm_paths{iSub},[options.GSR '.mat'])).GSR4;    
    end

    % Load Phys
    %----------------------------------------------------------------------
    if strcmpi(options.WM_CSF,'2Phys')
        Phys = load(fullfile(masks.glm_paths{iSub},[options.WM_CSF '.mat'])).Phys2;
    elseif strcmpi(options.WM_CSF,'4Phys')
        Phys = load(fullfile(masks.glm_paths{iSub},[options.WM_CSF '.mat'])).Phys4;
    elseif strcmpi(options.WM_CSF,'8Phys')
        Phys = load(fullfile(masks.glm_paths{iSub},[options.WM_CSF '.mat'])).Phys8;
    end

    % Load aCompCor
    %----------------------------------------------------------------------
    if (options.aCompCor(1) >= 1 || options.aCompCor(2) >= 1) 
        aCompCor = load(fullfile(masks.glm_paths{iSub},[aCompCor_fname '.mat'])).aCompCor;
    elseif options.aCompCor(1) == 0.5
        aCompCor = load(fullfile(masks.glm_paths{iSub},[aCompCor_fname '.mat'])).aCompCor50;
    end

    % Prepare SPM specification
    %----------------------------------------------------------------------
    SPM = load(SPM_paths{iSub}).SPM;

    % Check if SPM.mat has concatenated sessions 
    % (if spm_fmri_concatenate.m script was used)
    isConcat = numel(SPM.nscan) ~= numel(SPM.Sess);
    concatScans = SPM.nscan(:)';
    job = struct();

    job.dir = output_paths(iSub);
    job.timing.units = SPM.xBF.UNITS;
    job.timing.RT = SPM.xY.RT;
    job.timing.fmri_t = SPM.xBF.T;
    job.timing.fmri_t0 = SPM.xBF.T0;

    % Loop through sessions
    %----------------------------------------------------------------------
    for jSess = 1:length(SPM.Sess)

        % Functional images from the original GLM 
        for kImage = 1:numel(SPM.Sess(jSess).row)
            kScan = SPM.Sess(jSess).row(kImage);
            job.sess(jSess).scans{kImage,1} = [SPM.xY.VY(kScan).fname ',' num2str(SPM.xY.VY(kScan).n(1))];
        end

        job.sess(jSess).cond = struct('name',{},'onset',{},'duration',{},'tmod',{},'pmod',{},'orth',{});
        job.sess(jSess).regress = struct('name',{},'val',{});

        % Conditions
        for kCond = 1:length(SPM.Sess(jSess).U)
            job.sess(jSess).cond(kCond).name = SPM.Sess(jSess).U(kCond).name{1};
            job.sess(jSess).cond(kCond).onset = SPM.Sess(jSess).U(kCond).ons;
            job.sess(jSess).cond(kCond).duration = SPM.Sess(jSess).U(kCond).dur;
            job.sess(jSess).cond(kCond).tmod = 0;
            if length(SPM.Sess(jSess).U(kCond).name)>1
                for PM_number = 1:length(SPM.Sess(jSess).U(kCond).P)
                    job.sess(jSess).cond(kCond).pmod(PM_number).name = SPM.Sess(jSess).U(kCond).P(PM_number).name;
                    job.sess(jSess).cond(kCond).pmod(PM_number).param = SPM.Sess(jSess).U(kCond).P(PM_number).P;
                    job.sess(jSess).cond(kCond).pmod(PM_number).poly = SPM.Sess(jSess).U(kCond).P(PM_number).h;
                end
            else
                job.sess(jSess).cond(kCond).pmod = struct('name', {}, 'param', {}, 'poly', {});
            end
            job.sess(jSess).cond(kCond).orth = SPM.Sess(jSess).U(kCond).orth;
        end
        
        % Original confounds
        nOldConf = length(SPM.Sess(jSess).C.name);
        for kConf = 1:nOldConf
            job.sess(jSess).regress(kConf).name = SPM.Sess(jSess).C.name{kConf};
            job.sess(jSess).regress(kConf).val = SPM.Sess(jSess).C.C(:,kConf);
        end

        % Add new noise regressors
        %------------------------------------------------------------------
        Conf = []; ConfName = {};
        % HMP
        if ~strcmpi(options.motion,'6HMP')
            Conf = [Conf HMP(jSess).Sess(:,7:end)]; % Start with 7th HMP, since 6HMP is already added
            C = cell(size(HMP(jSess).Sess(:,7:end),2),1); C(:) = {'HMP'};
            ConfName = [ConfName; C]; clear C
        end
        % SpikeReg
        if options.spikereg == 1
            Conf = [Conf SpikeReg(jSess).Sess];
            C = cell(size(SpikeReg(jSess).Sess,2),1); C(:) = {'SpikeReg'};
            ConfName = [ConfName; C]; clear C
        end
        % GSR
        if ~strcmpi(options.GSR,'none')
            Conf = [Conf GSR(jSess).Sess];
            C = cell(size(GSR(jSess).Sess,2),1); C(:) = {'GSR'};
            ConfName = [ConfName; C]; clear C
        end
        % Phys
        if ~strcmpi(options.WM_CSF,'none')
            Conf = [Conf Phys(jSess).Sess];
            C = cell(size(Phys(jSess).Sess,2),1); C(:) = {'WM_CSF'};
            ConfName = [ConfName; C]; clear C
        end
        % aCompCor
        if sum(options.aCompCor)~=0 
            Conf = [Conf aCompCor.Sess(jSess).WM_PCs aCompCor.Sess(jSess).CSF_PCs];
            C = cell(size(aCompCor.Sess(jSess).WM_PCs,2)+size(aCompCor.Sess(jSess).CSF_PCs,2),1); C(:) = {'aCompCor'};
            ConfName = [ConfName; C]; clear C
        end
        
        nNewConf = size(Conf,2);
        if nNewConf ~= 0
            for kConf = 1:nNewConf
                % Scale only newly added confounds by their centered L2 norm
                % SPM centers the regressors during model specification
                v = double(Conf(:,kConf));
                if any(~isfinite(v))
                    error('tmfc_estimate_updated_GLMs:NonfiniteConfound', ...
                        'Nonfinite %s regressor in subject %d, session %d.',ConfName{kConf},iSub,jSess);
                end
                scale = norm(v-mean(v));
                if isfinite(scale) && scale > 0 && any(v ~= v(1))
                    v = v/scale;
                end
                job.sess(jSess).regress(kConf+nOldConf).name = ConfName{kConf};
                job.sess(jSess).regress(kConf+nOldConf).val = v;
            end
        end

        clear Conf ConfName
        %------------------------------------------------------------------

        job.sess(jSess).multi = {''};
        job.sess(jSess).multi_reg = {''};
        job.sess(jSess).hpf = SPM.xX.K(jSess).HParam;            
    end 
    %---------------------------------------------------End of session loop

    job.fact = struct('name', {}, 'levels', {});

    % Basis functions
    if strcmpi(SPM.xBF.name,'hrf')
        job.bases.hrf.derivs = [0 0];
    elseif strcmpi(SPM.xBF.name,'hrf (with time derivative)')
        job.bases.hrf.derivs = [1 0];
    elseif strcmpi(SPM.xBF.name,'hrf (with time and dispersion derivatives)')
        job.bases.hrf.derivs = [1 1];
    elseif strcmpi(SPM.xBF.name,'Fourier set')
        job.bases.fourier.length = SPM.xBF.length;
        job.bases.fourier.order = SPM.xBF.order;
    elseif strcmpi(SPM.xBF.name,'Fourier set (Hanning)')
        job.bases.fourier_han.length = SPM.xBF.length;
        job.bases.fourier_han.order = SPM.xBF.order;
    elseif strcmpi(SPM.xBF.name,'Gamma functions')
        job.bases.gamma.length = SPM.xBF.length;
        job.bases.gamma.order = SPM.xBF.order;
    elseif strcmpi(SPM.xBF.name,'Finite Impulse Response')
        job.bases.fir.length = SPM.xBF.length;
        job.bases.fir.order = SPM.xBF.order;
    else
        error('Unsupported basis functions: %s',SPM.xBF.name);
    end
    job.volt = 1;
    job.global = SPM.xGX.iGXcalc;
    job.mthresh = SPM.xM.gMT;

    if isfield(SPM.xM,'VM') && ~isempty(SPM.xM.VM)
        job.mask = {SPM.xM.VM.fname};
    else
        job.mask = {''};
    end

    if any(strcmpi(SPM.xVi.form,{'i.i.d','i.i.d.','none'}))
        job.cvi = 'None';
    elseif strcmpi(SPM.xVi.form,'FAST')
        job.cvi = 'FAST';
    else
        job.cvi = 'AR(1)';
    end

    % Store GLM specification and subject information
    jobs{end+1} = struct('spec',job,'isConcat',isConcat, ...
        'concatScans',concatScans,'isRWLS',options.rWLS == 1, ...
        'native_space',native_space,'source_dir',old_GLM_subfolder,'subject',iSub);
    clear job SPM HMP SpikeReg GSR Phys aCompCor
end

nJobs = numel(jobs);
if nJobs == 0, return; end
nW = double(options.nWorkers);
useParSub = false;
if options.parallel == 1 && nW > 1 && nJobs > 1
    nW = tmfc_denoise_parallel_workers(options,defaults.maxmem,nJobs,showGUI);
    useParSub = nW > 1;
end

% Parallelize across subjects only, as in FIR.
D = [];
if showGUI && nJobs > 1
    tmfc_progress('init',nJobs,'Model estimation');
    progressCleanup = onCleanup(@() tmfc_progress('done'));
    if useParSub
        try
            D = parallel.pool.DataQueue;
            afterEach(D,@(~) tmfc_progress('tick'));
        catch
            D = [];
        end
    end
end
if useParSub
    parfor (jSub = 1:nJobs,nW)
        tmfc_estimate_one_GLM(jobs{jSub},defaults);
        if ~isempty(D), try, send(D,[]); end, end
    end
else
    for jSub = 1:nJobs
        tmfc_estimate_one_GLM(jobs{jSub},defaults);
        if showGUI && nJobs > 1, tmfc_progress('tick'); end
    end
end
end

% Estimate GLM
%--------------------------------------------------------------------------
function tmfc_estimate_one_GLM(task,defaults)
    job = task.spec;
    subdir = job.dir{1};
    original_dir = pwd;
    restoreDir = onCleanup(@() tmfc_restore_directory(original_dir,task.source_dir));
    cd(task.source_dir);

    % Discard incomplete outputs, including stale temporary files
    if exist(subdir,'dir'), rmdir(subdir,'s'); end
    mkdir(subdir);
    cd(subdir);
    SPM = tmfc_fmri_spec(job);
    if task.isConcat, SPM = tmfc_fmri_concatenate(SPM,task.concatScans); end
    SPM.swd = subdir;
    if task.isRWLS
        SPM.xVi.form = 'wls';
        nScan = size(SPM.xX.X,1);
        SPM.xVi.Vi = cell(1,nScan);
        for j = 1:nScan
            SPM.xVi.Vi{j} = sparse(j,j,1,nScan,nScan);
        end
        if isfield(SPM.xVi,'V'), SPM.xVi = rmfield(SPM.xVi,'V'); end
    end

    % Full estimation with standard SPM outputs, without Res_*.nii
    SPM = tmfc_GLM_estimate(SPM,defaults,task.isRWLS,0);
    if task.native_space
        space = 'Native';
        SPM.space = space;
    end
    info = whos('SPM');
    if info.bytes >= 2^31
        save('_tmp_SPM.mat','SPM','-v7.3');
    else
        save('_tmp_SPM.mat','SPM','-v6');
    end

    % Preserve the original runnable specification batch format
    matlabbatch = {struct('spm',struct('stats',struct('fmri_spec',job)))};
    if task.native_space
        save('_tmp_GLM_batch.mat','matlabbatch','space');
    else
        save('_tmp_GLM_batch.mat','matlabbatch');
    end
    % Additional metadata records the post-specification steps needed for
    % concatenated sessions and rWLS; matlabbatch itself stays SPM-compatible.
    isConcat = task.isConcat;
    concatScans = task.concatScans;
    isRWLS = task.isRWLS;
    L2_normalization = true;
    save('_tmp_GLM_batch.mat','isConcat','concatScans','isRWLS','L2_normalization','-append');
    [moved,msg] = movefile('_tmp_GLM_batch.mat','GLM_batch.mat','f');
    if ~moved, error('tmfc_estimate_updated_GLMs:Publish','Failed to publish GLM batch: %s',msg); end
    % Publish SPM.mat last, only after all other outputs have been saved
    [moved,msg] = movefile('_tmp_SPM.mat','SPM.mat','f');
    if ~moved, error('tmfc_estimate_updated_GLMs:Publish','Failed to publish SPM.mat: %s',msg); end
    fprintf('Denoise: subject %d completed.\n',task.subject);
end

% Restore working directory even if estimation is interrupted.
%--------------------------------------------------------------------------
function tmfc_restore_directory(original_dir,source_dir)
    if exist(original_dir,'dir')
        cd(original_dir);
    else
        cd(source_dir);
    end
end

%--------------------------------------------------------------------------
% Select the number of parallel workers
%--------------------------------------------------------------------------
function nW = tmfc_denoise_parallel_workers(options,maxmem,nJobs,showGUI)
    requested = min(double(options.nWorkers),nJobs);
    [nW,p] = tmfc_parallel_pool(options,false);
    nW = min(nW,nJobs);
    if nW < 2, nW = 1; return; end

    % Check RAM before opening a pool (or when reusing an existing pool)
    warned = [false false];
    if isempty(p) || isa(p.Cluster,'parallel.cluster.Local')
        warned = tmfc_denoise_check_ram(nW,maxmem,showGUI,warned);
    else
        warning('tmfc_estimate_updated_GLMs:RemoteRAM','RAM preflight is unavailable for the existing non-local pool.');
    end

    if isempty(p)
        [nAvailable,p,createdPool] = tmfc_parallel_pool(options,true);
        nW = min(nW,nAvailable);
        if nW < 2
            if createdPool, delete(p); end
            nW = 1;
            return;
        end

        % Recheck RAM after the newly started worker processes occupy RAM
        if createdPool
            try
                tmfc_denoise_check_ram(nW,maxmem,showGUI,warned);
            catch ME
                % Cancellation is not a pool failure: do not switch to SEQ
                try, delete(p); end
                rethrow(ME);
            end
        end
    end
    if nW < requested
        fprintf('Denoise: number of active workers reduced from %d to %d.\n',requested,nW);
    end
end

%--------------------------------------------------------------------------
% Conservative RAM preflight. maxmem is a budget, not a hard allocation cap.
%--------------------------------------------------------------------------
function warned = tmfc_denoise_check_ram(nActive,maxmem,showGUI,warned)
    availableRAM = tmfc_available_ram();
    % Track unknown-RAM and memory-budget warnings separately
    if ~isfinite(availableRAM)
        if ~warned(1)
            warning('tmfc_estimate_updated_GLMs:UnknownRAM','Available physical RAM could not be determined. Parallel memory has not been verified.');
            warned(1) = true;
        end
        return;
    end
    budgetBytes = nActive*maxmem;
    if budgetBytes > 0.8*availableRAM && ~warned(2)
        msg = sprintf(['Potentially insufficient RAM for parallel Denoise GLM estimation.\n\n' ...
            'Available physical RAM: %.2f GiB\n' ...
            'Active workers: %d\n' ...
            'maxmem per worker: %.2f GiB\n' ...
            'Estimated computational budget: %.2f GiB\n\n' ...
            'Consider reducing nWorkers or maxmem.\n' ...
            'The budget is not a hard limit on memory use.'], ...
            availableRAM/2^30,nActive,maxmem/2^30,budgetBytes/2^30);
        warning('tmfc_estimate_updated_GLMs:MemoryBudget','%s',msg);
        if showGUI
            answer = questdlg(msg,'Denoise memory warning','Continue','Cancel','Cancel');
            if ~strcmp(answer,'Continue')
                error('tmfc_estimate_updated_GLMs:MemoryCancelled','Denoise cancelled before estimation. Adjust nWorkers or maxmem.');
            end
        end
        warned(2) = true;
    end
end

% Short warning
%--------------------------------------------------------------------------
function shortwarn(msg)
    s = warning('query','backtrace');
    warning('off','backtrace');
    warning(msg);
    warning(s.state,'backtrace');
end
