function [raw_size,masked_size,masked_centre,run_info] = tmfc_compute_ROI_masks( ...
    tmfc,ROI_set,sub_mask,subjects_to_process,needs_process,needs_mask, ...
    session_mode,mode,GUI,is_extension,error_prefix)

% ========= Task-Modulated Functional Connectivity (TMFC) toolbox =========
%
% Shared ROI computation for tmfc_create_ROI_set and tmfc_extend_ROI_sets.
% Calling with two inputs checks the output names before any file operations.
% Columns of the returned arrays correspond to subjects_to_process.
% Reuse valid contrast images and restore missing images if necessary.
%
% =========================================================================
% Copyright (C) 2026 Ruslan Masharipov
% License: GPL-3.0-or-later
% Contact: masharipov@ihb.spb.ru

if nargin == 2
    tmfc_check_output_names(tmfc,ROI_set);
    return;
end

ROI_type = ROI_set.type;
moving = strcmp(ROI_type,'moving_spheres_inside_fixed_spheres') || strcmp(ROI_type,'moving_spheres_inside_binary_images');
nROI = numel(ROI_set.ROIs);
nSub = numel(subjects_to_process);
nPendingROI = sum(needs_process(:,subjects_to_process),1);
nActiveROI = max([0 nPendingROI]);

% Select the computation mode and check available workers
if ~ischar(mode) || ~any(strcmpi(mode,{'AUTO','SEQ','PAR_SUB','PAR_ROI'}))
    error('tmfc_compute_ROI_masks:Mode','Invalid ROI computation mode.');
end
requested = upper(mode);
mode = requested;

if (strcmp(mode,'PAR_SUB') && nSub < 2) || (strcmp(mode,'PAR_ROI') && nActiveROI < 2) || (nSub < 2 && nActiveROI < 2)
    mode = 'SEQ';
end

nW = 1;
pool_time = 0;
createdPool = false;

if ~strcmp(mode,'SEQ') && isfield(tmfc,'defaults')
    [nW,p] = tmfc_parallel_pool(tmfc.defaults,false);
    if nW < 2
        mode = 'SEQ';
    elseif strcmp(mode,'AUTO')
        mode = tmfc_select_ROI_mode(ROI_type,nPendingROI,nW,isempty(p));
    end
else
    mode = 'SEQ';
end

% Prevent concurrent processing of the same GLM by multiple workers
if strcmp(mode,'PAR_SUB') && moving
    glm_dirs = cell(1,nSub);
    valid = false(1,nSub);
    for k = 1:nSub
        [glm_dirs{k},valid(k)] = tmfc_canonical_path(fileparts(tmfc.subjects(subjects_to_process(k)).path));
    end
    if ~all(valid) || numel(unique(glm_dirs)) < nSub
        warning('tmfc_compute_ROI_masks:SharedGLM','Cannot ensure unique GLM folders. Switching from PAR_SUB to sequential computations.');
        mode = 'SEQ';
    end
end

% Open a pool only after parallel computations have been selected
if ~strcmp(mode,'SEQ')
    pool_timer = tic;
    [nW,~,createdPool] = tmfc_parallel_pool(tmfc.defaults,true);
    pool_time = toc(pool_timer);
end

if strcmp(mode,'SEQ') || nW < 2
    mode = 'SEQ';
    nW = 1;
elseif strcmp(mode,'PAR_SUB')
    nW = min(nW,nSub);
elseif strcmp(mode,'PAR_ROI')
    nW = min(nW,nActiveROI);
end

% Calculate initial centres of moving spheres before masking
compute_timer = tic;
centre = nan(3,nROI);
if strcmp(ROI_type,'moving_spheres_inside_binary_images')
    for iROI = 1:nROI
        if any(needs_process(iROI,subjects_to_process))
            [~,centre(:,iROI)] = tmfc_ROI_size_and_centre(ROI_set.ROIs(iROI).path);
        end
    end
end

% Prepare subject-specific tasks to minimize data transfer to workers
tasks = cell(1,nSub);
for k = 1:nSub
    iSub = subjects_to_process(k);
    task = struct;
    task.SPM_path = tmfc.subjects(iSub).path;
    task.subject_name = tmfc.subjects(iSub).name;
    task.subject_mask = sub_mask{iSub};
    task.ROI_type = ROI_type;
    task.set_name = ROI_set.set_name;
    task.session_mode = session_mode;
    task.moving = moving;
    task.is_extension = is_extension;
    task.error_prefix = error_prefix;
    if moving, task.F = ROI_set.F; end
    task.indices = find(needs_process(:,iSub))';
    task.ROIs = cell(1,numel(task.indices));
    for j = 1:numel(task.indices)
        iROI = task.indices(j);
        r = ROI_set.ROIs(iROI);
        roi = struct('name',r.name,'masked_path',r.path_masked(iSub).subjects, ...
            'write_mask',needs_mask(iROI,iSub),'source_path','','job',[]);
        if strcmp(ROI_type,'binary_images')
            roi.source_path = r.path;
        elseif strcmp(ROI_type,'subject_specific_binary_images')
            roi.source_path = r.path(iSub).subjects;
        else
            roi.source_path = fullfile(tmfc.project_path,'ROI_sets',ROI_set.set_name, ...
                'Masked_ROIs',task.subject_name,[r.name '_unmasked.nii']);
            job = struct;
            job.spmmat = {task.SPM_path};
            job.name = roi.source_path;
            if strcmp(ROI_type,'fixed_spheres')
                job.roi{1}.sphere.centre = [r.X r.Y r.Z];
                job.roi{1}.sphere.radius = r.radius;
                job.roi{1}.sphere.move.fixed = 1;
                job.expression = 'i1';
            elseif moving
                job.roi{1}.spm.spmmat = {task.SPM_path};
                job.roi{1}.spm.contrast = [];
                job.roi{1}.spm.conjunction = 1;
                job.roi{1}.spm.threshdesc = 'none';
                job.roi{1}.spm.thresh = task.F.threshold;
                job.roi{1}.spm.extent = 0;
                job.roi{1}.spm.mask = struct('contrast',{},'thresh',{},'mtype',{});
                if strcmp(ROI_type,'moving_spheres_inside_fixed_spheres')
                    job.roi{2}.sphere.centre = [r.X r.Y r.Z];
                    job.roi{2}.sphere.radius = r.fixed_radius;
                    job.roi{2}.sphere.move.fixed = 1;
                    job.roi{3}.sphere.centre = [r.X r.Y r.Z];
                    job.roi{3}.sphere.radius = r.moving_radius;
                    job.expression = 'i3';
                else
                    job.roi{2}.mask.image = {r.path};
                    job.roi{2}.mask.threshold = 0.1;
                    job.roi{3}.sphere.centre = centre(:,iROI)';
                    job.roi{3}.sphere.radius = r.radius;
                    job.expression = 'i2&i3';
                end
                job.roi{3}.sphere.move.global.spm = 1;
                job.roi{3}.sphere.move.global.mask = 'i2';
                if task.F.mask == 1, job.expression = ['i1&' job.expression]; end
            else
                error('Unknown ROI type: %s',ROI_type);
            end
            roi.job = job;
        end
        if isempty(roi.job) && strcmpi(roi.source_path,roi.masked_path)
            error('tmfc_compute_ROI_masks:OutputPath','Input ROI and output mask refer to the same file.');
        end
        task.ROIs{j} = roi;
    end
    tasks{k} = task;
end

% Process subjects in waves to update GUI progress between parallel batches
if GUI
    w = waitbar(0,'Please wait...','Name','Creating and masking ROIs','Tag','tmfc_waitbar');
    cleanupObj = onCleanup(@() tmfc_close_waitbar(w));
else
    w = [];
end
results = cell(1,nSub);
if moving && ~strcmp(mode,'PAR_SUB')
    spm('defaults','fmri');
    spm_get_defaults('cmdline',true);
end

if strcmp(mode,'PAR_SUB')
    if GUI, batch_size = nW; else, batch_size = nSub; end
    for first = 1:batch_size:nSub
        last = min(first+batch_size-1,nSub);
        batch = tasks(first:last);
        batch_results = cell(size(batch));
        parfor (k = 1:numel(batch),nW)
            batch_results{k} = tmfc_compute_subject(batch{k},1,true);
        end
        results(first:last) = batch_results;
        tmfc_update_waitbar(w,last,nSub,compute_timer);
    end
else
    for k = 1:nSub
        results{k} = tmfc_compute_subject(tasks{k},nW,false);
        tmfc_update_waitbar(w,k,nSub,compute_timer);
    end
end

% Collect in the original ROI and subject order
raw_size = nan(nROI,nSub);
masked_size = nan(nROI,nSub);
masked_centre = nan(3,nROI,nSub);
sphere_centre = nan(3,nROI,nSub);
contrast_idx = nan(1,nSub);
for k = 1:nSub
    idx = tasks{k}.indices;
    raw_size(idx,k) = results{k}.raw;
    masked_size(idx,k) = results{k}.masked;
    masked_centre(:,idx,k) = results{k}.centre;
    sphere_centre(:,idx,k) = results{k}.sphere_centre;
    contrast_idx(k) = results{k}.contrast_idx;
end
run_info = struct('set_name',ROI_set.set_name,'requested_mode',requested, ...
    'mode',mode,'workers',nW,'created_pool',createdPool,'pool_s',pool_time, ...
    'compute_s',toc(compute_timer),'subjects',subjects_to_process, ...
    'contrast_idx',contrast_idx,'sphere_centres',sphere_centre);
end
%==========================================================================

%--------------------------------------------------------------------------
% Process all ROIs for one subject
%--------------------------------------------------------------------------
function result = tmfc_compute_subject(task,nW,on_worker)
    nROI = numel(task.ROIs);
    cache = [];
    contrast_idx = nan;
    
    if task.moving
        if on_worker
            spm('defaults','fmri');
            spm_get_defaults('cmdline',true);
        end
        contrast_idx = tmfc_prepare_F_contrast(task.SPM_path,task.F.conditions,task.session_mode,task.error_prefix);
        for iROI = 1:nROI
            task.ROIs{iROI}.job.roi{1}.spm.contrast = contrast_idx;
        end
    end
    
    if ~isempty(task.ROIs{1}.job)
        [~,cache] = tmfc_create_spheres(task.ROIs{1}.job,[],true);
    end
    
    ROIs = task.ROIs;
    subject_mask = task.subject_mask;
    raw = nan(1,nROI);
    masked = nan(1,nROI);
    centre = nan(3,nROI);
    sphere_centre = nan(3,nROI);
    nActive = min(nW,nROI);
    
    if nActive > 1
        parfor (iROI = 1:nROI,nActive)
            [raw(iROI),masked(iROI),centre(:,iROI),sphere_centre(:,iROI)] = ...
                tmfc_compute_ROI(ROIs{iROI},subject_mask,cache);
        end
    else
        for iROI = 1:nROI
            [raw(iROI),masked(iROI),centre(:,iROI),sphere_centre(:,iROI)] = ...
                tmfc_compute_ROI(ROIs{iROI},subject_mask,cache);
        end
    end
    
    % Prevent ROI set extension if any masked ROI is empty
    if task.is_extension
        empty = find(masked == 0);
        for iROI = empty
            if ROIs{iROI}.write_mask && exist(ROIs{iROI}.masked_path,'file')
                delete(ROIs{iROI}.masked_path);
            end
        end
        if ~isempty(empty)
            error(['ROI "%s" is empty after masking for subject "%s". ' ...
                'The subject cannot be added to the "%s" ROI set automatically.'], ...
                ROIs{empty(1)}.name,task.subject_name,task.set_name);
        end
    end
    
    result = struct('raw',raw,'masked',masked,'centre',centre, ...
        'sphere_centre',sphere_centre,'contrast_idx',contrast_idx);
end

%--------------------------------------------------------------------------
% Create and mask an individual ROI
%-------------------------------------------------------------------------
function [raw,masked,centre,sphere_centre] = tmfc_compute_ROI(roi,subject_mask,cache)
    sphere_centre = nan(3,1);
    if isempty(roi.job)
        raw = tmfc_resliced_ROI_size(roi.source_path,subject_mask);
    else
        if exist(roi.source_path,'file'), delete(roi.source_path); end
        cleanupObj = onCleanup(@() tmfc_delete_unmasked(roi.source_path));
        out = tmfc_create_spheres(roi.job,cache);
        raw = out.raw_size;
        sphere_centre = out.centres(:,end);
    end
    
    if roi.write_mask
        if exist(roi.masked_path,'file'), delete(roi.masked_path); end
        input_images = {subject_mask;roi.source_path};
        spm_imcalc(input_images,roi.masked_path,'(i1>0).*(i2>0)',{0,0,1,2});
    end
    [masked,centre] = tmfc_ROI_size_and_centre(roi.masked_path);
end

%--------------------------------------------------------------------------
% Delete temporary unmasked ROI image
%--------------------------------------------------------------------------
function tmfc_delete_unmasked(path)
    if exist(path,'file'), delete(path); end
end

%--------------------------------------------------------------------------
% Check ROI output file names for conflicts
%--------------------------------------------------------------------------
function tmfc_check_output_names(tmfc,ROI_set)

names = [{ROI_set.set_name},{tmfc.subjects.name},{ROI_set.ROIs.name}];
for i = 1:numel(names)
    if ~ischar(names{i}) || isempty(names{i}) || any(ismember(names{i},'/\:*?"<>|')) || ...
            any(strcmp(names{i},{'.','..'})) || names{i}(end) == '.' || names{i}(end) == ' '
        error('tmfc_compute_ROI_masks:OutputName','Invalid output name: %s',names{i});
    end
end
subjects = {tmfc.subjects.name};
rois = {ROI_set.ROIs.name};
if numel(unique(cellfun(@lower,subjects,'UniformOutput',false))) ~= numel(subjects) || ...
        numel(unique(cellfun(@lower,rois,'UniformOutput',false))) ~= numel(rois)
    error('tmfc_compute_ROI_masks:OutputName','Subject and ROI names must be unique.');
end

end

%--------------------------------------------------------------------------
% Convert a GLM path to its canonical form
%--------------------------------------------------------------------------
function [path,ok] = tmfc_canonical_path(path)
    ok = false;
    try
        if usejava('jvm')
            f = java.io.File(path);
            path = char(f.getCanonicalPath());
            ok = true;
        else
            [ok,attr] = fileattrib(path);
            if ok, path = attr.Name; end
        end
    catch ME
        if strcmp(ME.identifier,'MATLAB:OperationTerminated')
            rethrow(ME);
        end
        ok = false;
    end
    if ispc, path = lower(path); end
end

%--------------------------------------------------------------------------
% Update progress bar and estimate remaining computation time
%--------------------------------------------------------------------------
function tmfc_update_waitbar(w,k,n,t0)
    if isempty(w) || ~ishghandle(w), return; end
    remaining = round(toc(t0)*(n-k)/k);
    hms = [floor(remaining/3600) floor(mod(remaining,3600)/60) mod(remaining,60)];
    try
        waitbar(k/n,w,sprintf('%.0f%%, %02d:%02d:%02d [hr:min:sec] remaining',100*k/n,hms));
    end
end

%--------------------------------------------------------------------------
% Close progress bar if it still exists
%--------------------------------------------------------------------------
function tmfc_close_waitbar(w)
    if ishghandle(w), delete(w); end
end

%--------------------------------------------------------------------------
% Calculate ROI size in the subject mask voxel grid before masking
%--------------------------------------------------------------------------
function nVoxel = tmfc_resliced_ROI_size(ROI_path,subject_mask_path)
    subject_mask = spm_vol(subject_mask_path);
    ROI_mask = spm_vol(ROI_path);
    nVoxel = 0;
    for p = 1:subject_mask.dim(3)
        B = spm_matrix([0 0 -p 0 0 0 1 1 1]);
        M = inv(B * inv(subject_mask.mat) * ROI_mask.mat);
        d = spm_slice_vol(ROI_mask,M,subject_mask.dim(1:2),1);
        d(isnan(d)) = 0;
        nVoxel = nVoxel + nnz(d);
    end
end

%--------------------------------------------------------------------------
% Calculate ROI size and centroid coordinates
%--------------------------------------------------------------------------
function [nVoxel,centre] = tmfc_ROI_size_and_centre(ROI_path)
    V = spm_vol(ROI_path);
    Y = spm_read_vols(V);
    idx = find(Y > 0);
    nVoxel = numel(idx);
    if nargout > 1
        centre = nan(3,1);
        if nVoxel > 0
            [x,y,z] = ind2sub(V.dim,idx);
            centre = V.mat(1:3,:)*[mean(x); mean(y); mean(z); 1];
        end
    end
end

%--------------------------------------------------------------------------
% Create or reuse an omnibus F-contrast for selected conditions
%--------------------------------------------------------------------------
function idx = tmfc_prepare_F_contrast(SPM_path,conditions,session_mode,error_prefix)

    SPM = load(SPM_path,'SPM').SPM;
    SPM.swd = fileparts(SPM_path);
    cwd = pwd;
    cleanupObj = onCleanup(@() cd(cwd));
    cd(SPM.swd);
    
    cond_col = tmfc_get_F_contrast_columns(SPM,conditions,session_mode);
    weights = zeros(length(cond_col),size(SPM.xX.X,2));
    for iCond = 1:length(cond_col)
        weights(iCond,cond_col(iCond)) = 1;
    end
    
    [c,I,emsg] = spm_conman('ParseCon',weights,SPM.xX.xKXs,'F');
    if ~isempty(emsg) || isempty(c) || ~all(I)
        error([error_prefix ':InvalidContrast'],'Invalid F-contrast.');
    end
    
    % Find the existing contrast with the same weights
    idx = [];
    if isfield(SPM,'xCon') && ~isempty(SPM.xCon)
        idx = find(arrayfun(@(x) strcmpi(x.STAT,'F') && isequal(x.c,c),SPM.xCon),1,'first');
    end
    
    % Add the contrast only if it is not defined
    if isempty(idx)
        xCon = spm_FcUtil('Set','F_omnibus','F','c',c,SPM.xX.xKXs);
        if ~isfield(SPM,'xCon') || isempty(SPM.xCon)
            SPM.xCon = xCon;
        else
            SPM.xCon(end+1) = xCon;
        end
        idx = numel(SPM.xCon);
    end
    
    % Reuse valid contrast images and restore missing images if necessary
    has_F = tmfc_contrast_image_exists(SPM.xCon(idx).Vspm);
    has_ESS = tmfc_contrast_image_exists(SPM.xCon(idx).Vcon);
    if ~has_F || ~has_ESS
        if ~has_F, SPM.xCon(idx).Vspm = []; end
        if ~has_ESS, SPM.xCon(idx).Vcon = []; end
        SPM.xCon(idx).eidf = [];
        % Retain the complete original SPM structure, including SPM.space
        SPM = spm_contrasts(SPM,idx);
        if ~tmfc_contrast_image_exists(SPM.xCon(idx).Vspm) || ~tmfc_contrast_image_exists(SPM.xCon(idx).Vcon)
            error([error_prefix ':MissingContrast'],'F-contrast images are missing after estimation.');
        end
    end
end

%--------------------------------------------------------------------------
% Check whether a contrast image exists and is non-empty
%--------------------------------------------------------------------------
function ok = tmfc_contrast_image_exists(V)
    ok = false;
    if isempty(V) || ~isstruct(V) || ~isfield(V,'fname') || isempty(V.fname), return; end
    if exist(V.fname,'file') ~= 2, return; end
    d = dir(V.fname);
    ok = numel(d) == 1 && ~d.isdir && d.bytes > 0;
end

%--------------------------------------------------------------------------
% Identify design matrix columns for the selected F-contrast conditions
%--------------------------------------------------------------------------
function cond_col = tmfc_get_F_contrast_columns(SPM,conditions,session_mode)
    cond_col = [];
    for iCond = 1:numel(conditions)
        if strcmp(session_mode,'repeated')
            sess_list = 1:length(SPM.Sess);
        else
            sess_list = conditions(iCond).sess;
        end
    
        for sess = sess_list
            cond = conditions(iCond).number;
            pmod = conditions(iCond).pmod;
        
            FCi = SPM.Sess(sess).Fc(cond).i;
        
            % PMs
            if isfield(SPM.Sess(sess).Fc(cond),'p')
                FCp = SPM.Sess(sess).Fc(cond).p;
                FCi = FCi(FCp == pmod);
            end
        
            % Derivatives
            if isfield(conditions,'bf') && ~isempty(conditions(iCond).bf)
                bf = conditions(iCond).bf;    
                if bf > numel(FCi)
                    error('Basis function %d does not exist for condition "%s".',bf, conditions(iCond).name);
                end
                FCi = FCi(bf);
            end
        
            % FCi is local session index. Convert to full design-matrix column
            cond_col = [cond_col, SPM.Sess(sess).col(FCi)];
        end
    end
    
    % Remove duplicate design matrix column indices
    cond_col = sort(unique(cond_col));
end

%--------------------------------------------------------------------------
% Select the optimal ROI computation mode based on workload and pool status
%--------------------------------------------------------------------------
function mode = tmfc_select_ROI_mode(ROI_type,nROI,nW,coldPool)
    mode = 'SEQ';
    nROI = nROI(nROI > 0);
    nSub = numel(nROI);
    if nW < 2 || nSub == 0, return; end
    
    % Compare the number of tasks on the sequential and parallel paths
    costSEQ = sum(nROI);
    costSUB = Inf;
    costROI = Inf;
    if nSub > 1
        costSUB = 0;
        for first = 1:nW:nSub
            last = min(first+nW-1,nSub);
            costSUB = costSUB + max(nROI(first:last));
        end
    end
    if any(nROI > 1)
        costROI = sum(ceil(nROI/nW) + (nROI > 1));
    end
    
    % Prefer subject-level parallelization when all workers can be used
    % and the workload is balanced across subjects
    if (nSub >= nW && all(nROI == nROI(1))) || costSUB <= costROI
        candidate = 'PAR_SUB';
        gain = costSEQ - costSUB;
    else
        candidate = 'PAR_ROI';
        gain = costSEQ - costROI;
    end
    
    % Use conservative workload thresholds for a cold pool (20 s startup)
    if ~coldPool
        useParallel = gain >= 4;
    else
        useParallel = gain >= 400;
        spherical = any(strcmp(ROI_type,{'fixed_spheres', ...
            'moving_spheres_inside_fixed_spheres','moving_spheres_inside_binary_images'}));
        if spherical && strcmp(candidate,'PAR_SUB')
            useParallel = useParallel || nSub - ceil(nSub/nW) >= 24;
        end
    end
    
    if useParallel, mode = candidate; end
end

