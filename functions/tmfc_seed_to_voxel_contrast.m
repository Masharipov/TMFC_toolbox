function [sub_check] = tmfc_seed_to_voxel_contrast(tmfc,type,contrast_number,ROI_set_number,start_sub,end_sub,subjects,contrast_mask,defaults_ready)

% ========= Task-Modulated Functional Connectivity (TMFC) toolbox =========
%
% Calculates linear contrasts of seed-to-voxel FC images.
%
% FORMAT [sub_check] = tmfc_seed_to_voxel_contrast(tmfc,type,contrast_number)
%
%   type                   - TMFC analysis type
%                            1: gPPI
%                            2: gPPI-FIR
%                            3: BSC-LSS
%
%   contrast_number        - Indices of contrasts to compute in tmfc struct
%    
%   tmfc.subjects.path            - Paths to individual SPM.mat files
%   tmfc.subjects.name            - Subject names within the TMFC project
%   tmfc.subjects.nVox            - Optional: SPM.xVol.S (original GLM mask voxel count)
%   tmfc.project_path             - Path where all results will be saved
%   tmfc.defaults.parallel        - 0 or 1 (sequential/parallel computing)
%   tmfc.defaults.nWorkers        - Requested maximum number of active workers (default: 4)
%   tmfc.defaults.headless        - True or false (disable GUI and waitbars)
%   tmfc.session_mode             - 'strict' or 'repeated'
%                                   In repeated mode, contrasts are calculated
%                                   using across-run averaged estimates
%
%   tmfc.ROI_set                  - List of selected ROIs
%   tmfc.ROI_set.type             - Type of the ROI set
%   tmfc.ROI_set.set_name         - Name of the ROI set
%   tmfc.ROI_set.ROIs.name        - Name of the selected ROI
%   tmfc.ROI_set.ROIs.path_masked - Paths to ROI images masked by
%                                   individual first-level masks
%
% -------------------------------------------------------------------------
% For gPPI and gPPI-FIR analyses:
% tmfc.ROI_set(ROI_set_number).gPPI.conditions - List of conditions of
%                                                interest for gPPI and
%                                                gPPI-FIR analyses
%                                                (see tmfc_PPI)
% For BSC analysis:
% tmfc.LSS.conditions           - List of conditions of interest
%                                 for BSC-LSS analysis
%                                 (see tmfc_LSS)
% -------------------------------------------------------------------------
%
% Example of the ROI set (see tmfc_select_ROIs_GUI and tmfc_create_ROI_set):
%
%   tmfc.ROI_set(1).set_name = 'two_ROIs';
%   tmfc.ROI_set(1).type = 'binary_images';
%   tmfc.ROI_set(1).ROIs(1).name = 'ROI_1';
%   tmfc.ROI_set(1).ROIs(2).name = 'ROI_2';
%   tmfc.ROI_set(1).ROIs(1).path_masked(1).subjects = '...\Subject_0001\ROI_1_masked.nii';
%   tmfc.ROI_set(1).ROIs(1).path_masked(2).subjects = '...\Subject_0002\ROI_1_masked.nii';                             
%
% FORMAT [sub_check] = tmfc_seed_to_voxel_contrast(tmfc,type,contrast_number,ROI_set_number)
% Run the function for the selected ROI set
%
%   tmfc                   - As above
%   ROI_set_number         - Number of the ROI set in the tmfc structure
%                            (by default, ROI_set_number = 1)
%
% FORMAT [sub_check] = tmfc_seed_to_voxel_contrast(tmfc,type,contrast_number,ROI_set_number,start_sub,end_sub)
% Process a specified range of subjects (inclusive).
%
%   start_sub              - First subject to process (default: 1)
%   end_sub                - Last subject to process (default: last subject)
%
% FORMAT [sub_check] = tmfc_seed_to_voxel_contrast(tmfc,type,contrast_number,ROI_set_number,start_sub,end_sub,subjects,contrast_mask,defaults_ready)
% Select explicit subject/contrast combinations.
%
%   subjects               - Optional explicit list of subjects to process
%                            (takes precedence over start_sub:end_sub)
%   contrast_mask          - Optional logical matrix (nSub x nCon), with
%                            columns corresponding to contrast_number.
%                            True entries specify contrasts to calculate.
%                            By default, all selected contrasts are calculated
%                            for each selected subject.
%   defaults_ready         - Optional flag (default: false). Set to true
%                            only if the required default contrasts have
%                            already been checked and completed by the caller.
%   sub_check              - One entry per project subject; 1 for completed
%                            requested computations, 0 otherwise.
%   
% =========================================================================
% Copyright (C) 2026 Ruslan Masharipov
% License: GPL-3.0-or-later
% Contact: masharipov@ihb.spb.ru

if nargin < 4 || isempty(ROI_set_number)
    ROI_set_number = 1;
end
if nargin < 5 || isempty(start_sub)
    start_sub = 1;
end

validateattributes(type,{'numeric'},{'real','finite','scalar','integer'});
if type == 4
    error('BSC after FIR is no longer supported.');
elseif ~ismember(type,[1 2 3])
    error('TMFC:CustomContrast','Unsupported analysis type.');
end

% Headless mode (default: preserve GUI behavior)
if ~isfield(tmfc.defaults,'headless') || isempty(tmfc.defaults.headless)
    tmfc.defaults.headless = false;
end
validateattributes(tmfc.defaults.headless,{'numeric','logical'},{'real','finite','scalar'});
if tmfc.defaults.headless ~= 0 && tmfc.defaults.headless ~= 1
    error('tmfc_seed_to_voxel_contrast:Headless','headless must be 0 or 1.');
end
showGUI = ~tmfc.defaults.headless && usejava('desktop');

% Check subject names
if ~isfield(tmfc.subjects,'name')
    for iSub = 1:length(tmfc.subjects)
        tmfc.subjects(iSub).name = ['Subject_' num2str(iSub,'%04.f')];
    end
end

% Check session mode
if ~isfield(tmfc,'session_mode')
    session_mode = 'strict';
else
    session_mode = tmfc.session_mode;
end
if ~any(strcmp(session_mode,{'strict','repeated'}))
    error('TMFC:CustomContrast','session_mode must be ''strict'' or ''repeated''.');
end

nSub = length(tmfc.subjects);
if nargin < 6 || isempty(end_sub), end_sub = nSub; end
if nargin < 7 || isempty(subjects)
    validateattributes(start_sub,{'numeric'},{'real','finite','scalar','integer','>=',1,'<=',nSub});
    validateattributes(end_sub,{'numeric'},{'real','finite','scalar','integer','>=',start_sub,'<=',nSub});
    subjects = start_sub:end_sub;
else
    validateattributes(subjects,{'numeric'},{'real','finite','vector','integer','>=',1,'<=',nSub});
    subjects = unique(subjects(:)','stable');
end
nCon = length(contrast_number);
sub_check = zeros(1,nSub);
if nargin < 8 || isempty(contrast_mask)
    contrast_mask = true(nSub,nCon);
elseif ~islogical(contrast_mask) || ~isequal(size(contrast_mask),[nSub nCon])
    error('TMFC:CustomContrast','contrast_mask must be a logical nSub-by-nCon matrix.');
end
if nargin < 9 || isempty(defaults_ready), defaults_ready = false; end
validateattributes(defaults_ready,{'numeric','logical'},{'real','finite','scalar'});
if ~ismember(defaults_ready,[0 1])
    error('TMFC:CustomContrast','defaults_ready must be true or false.');
end
subjects = subjects(any(contrast_mask(subjects,:),2)');
nSubRun = length(subjects);
if isempty(subjects), return; end

% Common contrast specification for all three methods
R = tmfc.ROI_set(ROI_set_number);
switch type
    case 1
        folder = 'gPPI';
        C = R.contrasts.gPPI;
        cond_list = R.gPPI.conditions;
        descrip = 'Linear contrast of PPI beta maps: ';
    case 2
        folder = 'gPPI_FIR';
        C = R.contrasts.gPPI_FIR;
        cond_list = R.gPPI.conditions;
        descrip = 'Linear contrast of PPI beta maps: ';
    case 3
        folder = 'BSC_LSS';
        C = R.contrasts.BSC;
        cond_list = tmfc.LSS.conditions;
        descrip = 'Linear contrast of z-value maps: ';
end
nROI = length(R.ROIs);
nCond = length(cond_list);
if nROI == 0 || nCond == 0
    error('TMFC:CustomContrast','No conditions or ROIs selected.');
end
validateattributes(contrast_number,{'numeric'},{'real','finite','vector','integer','>=',1,'<=',numel(C)});
contrast_number = contrast_number(:)';
if numel(unique(contrast_number)) ~= nCon
    error('TMFC:CustomContrast','Contrast indices must be unique.');
end
subject_names = {tmfc.subjects(subjects).name};
if numel(unique(cellfun(@lower,subject_names,'UniformOutput',false))) ~= nSubRun
    error('TMFC:CustomContrast','Subject names must be unique.');
end
roi_names = {R.ROIs.name};
if numel(unique(cellfun(@lower,roi_names,'UniformOutput',false))) ~= nROI
    error('TMFC:CustomContrast','ROI names must be unique.');
end

% Prepare filenames and weights once, outside the subject and ROI loops
base = fullfile(tmfc.project_path,'ROI_sets',R.set_name,folder,'Seed_to_voxel');
roi_paths = cell(1,nROI);
for kROI = 1:nROI
    roi_paths{kROI} = fullfile(base,roi_names{kROI});
end
file_names = cell(1,nCond);
file_names_old = cell(1,nCond);
for jCond = 1:nCond
    if strcmp(session_mode,'repeated')
        name = ['[All_Runs]_[Cond_' num2str(cond_list(jCond).number) ']_[' ...
            regexprep(cond_list(jCond).name,' ','_') ']'];
        if type ~= 3 && isfield(cond_list,'bf') && ~isempty(cond_list(jCond).bf)
            if cond_list(jCond).bf == 2
                name = [name '_[TimeDeriv]'];
            elseif cond_list(jCond).bf == 3
                name = [name '_[DispDeriv]'];
            end
        end
    elseif type == 3
        name = ['[Run_' num2str(cond_list(jCond).sess) ']_[Cond_' ...
            num2str(cond_list(jCond).number) ']_[' regexprep(cond_list(jCond).name,' ','_') ']'];
    else
        name = strrep(cond_list(jCond).file_name,'[Sess_','[Run_');
    end
    stem = ['_Contrast_' num2str(jCond,'%04.f') '_'];
    file_names{jCond} = [stem name '.nii'];
    if strcmp(session_mode,'strict')
        file_names_old{jCond} = [stem strrep(name,'[Run_','[Sess_') '.nii'];
    end
end
output_names = cell(1,nCon);
output_descrip = cell(1,nCon);
weights = cell(1,nCon);
for jCon = 1:nCon
    iCon = contrast_number(jCon);
    validateattributes(C(iCon).weights,{'numeric'},{'real','finite','size',[1 nCond]});
    weights{jCon} = C(iCon).weights;
    output_names{jCon} = ['_Contrast_' num2str(iCon,'%04.f') '_[' ...
        regexprep(C(iCon).title,' ','_') '].nii'];
    output_descrip{jCon} = [descrip C(iCon).title];
end
spec.roi_paths = roi_paths;
spec.file_names = file_names;
spec.file_names_old = file_names_old;
spec.output_names = output_names;
spec.output_descrip = output_descrip;
spec.weights = weights;

% Initialize SPM and GUI cleanup before any computation or pool creation
spm('defaults','fmri');
spm_get_defaults('cmdline',true);
if showGUI
    cleanupObj = onCleanup(@unfreeze_after_ctrl_c);
end

% Calculate missing default contrasts unless already completed by the caller
if ~defaults_ready
    tmfc_run = tmfc;
    tmfc_run.defaults.analysis = 3;
    tmfc_run.defaults.headless = ~showGUI;
    done = tmfc_default_contrasts(tmfc_run,ROI_set_number,type,subjects,1);
    if any(~done(subjects,2))
        error('TMFC:DefaultContrasts','Required default contrast files are missing.');
    end
end

% Select the parallelization strategy before opening a pool
run_mask = contrast_mask(subjects,:);
work = nCond + sum(run_mask,2)';
[nW,p] = tmfc_parallel_pool(tmfc.defaults,false);
mode = 'SEQ';
if nW > 1
    nInput = nSubRun*nROI*nCond;
    nOutput = nROI*nnz(run_mask);
    % Account for pool startup when selecting the mode
    if isempty(p)
        use_parallel = nInput >= 6000 + 8000/nW;
    else
        use_parallel = nOutput >= 15;
    end
    if use_parallel
        mode = select_mode(work,nROI,nW);
    end
end
if ~strcmp(mode,'SEQ')
    warned = false;
    if isempty(p) || isa(p.Cluster,'parallel.cluster.Local')
        warned = check_ram(tmfc.subjects(subjects),nCond,active_workers(mode,nW,nSubRun,nROI),showGUI,warned);
    end
    [nW,p,createdPool] = tmfc_parallel_pool(tmfc.defaults,true);
    mode = select_mode(work,nROI,nW);
    nW = active_workers(mode,nW,nSubRun,nROI);
    if ~strcmp(mode,'SEQ') && createdPool
        try
            check_ram(tmfc.subjects(subjects),nCond,nW,showGUI,warned);
        catch ME
            try, delete(p); end
            rethrow(ME);
        end
    end
end
if strcmp(mode,'SEQ'), nW = 1; end
fprintf('Seed-to-voxel contrasts: %s; subjects: %d; ROIs: %d; active workers: %d.\n',mode,nSubRun,nROI,nW);

% Initialize waitbar 
showWaitbar = showGUI && nSubRun > 1;
w = [];
D = [];
if showWaitbar
    if strcmp(mode,'PAR_SUB')
        try % MATLAB R2017a and higher
            D = parallel.pool.DataQueue;
            w = waitbar(0,'Please wait...','Name','Compute seed-to-voxel contrasts','Tag','tmfc_waitbar');
            tmfc_parfor_waitbar(w,nSubRun);
            afterEach(D,@tmfc_parfor_waitbar);
        catch % Older MATLAB versions: no parallel waitbar
            D = [];
            if ~isempty(w), try, delete(w); end, end
            w = [];
        end
    else
        w = waitbar(0,'Please wait...','Name','Compute seed-to-voxel contrasts','Tag','tmfc_waitbar');
    end
end

% -------------------------------------------------------------------------
% Subject loop
% -------------------------------------------------------------------------
run_check = zeros(1,nSubRun);
subject_list = tmfc.subjects(subjects);
if strcmp(mode,'PAR_SUB')
    parfor (k = 1:nSubRun,nW)
        run_check(k) = tmfc_contrast_one_sub(subject_list(k),spec,run_mask(k,:),false,1);
        if ~isempty(D), send(D,[]); end
    end
else
    start_time = tic;
    useParROI = strcmp(mode,'PAR_ROI');
    for k = 1:nSubRun
        run_check(k) = tmfc_contrast_one_sub(subject_list(k),spec,run_mask(k,:),useParROI,nW);
        if ~isempty(w)
            update_waitbar(w,k,nSubRun,toc(start_time));
        end
    end
end
sub_check(subjects) = run_check;

if ~isempty(w), try, delete(w); end, end
end

%% ========================================================================
% Calculate all required contrasts for one subject
function ok = tmfc_contrast_one_sub(subject,spec,mask,useParROI,nW)
    ok = 0;
    tmp = load(subject.path,'SPM');
    SPM = tmp.SPM;
    clear tmp
    XYZ = SPM.xVol.XYZ;
    dim = double(SPM.xVol.DIM(:)');
    iXYZ = sub2ind(dim,XYZ(1,:),XYZ(2,:),XYZ(3,:));
    hdr.dim   = SPM.Vbeta(1).dim;
    hdr.dt    = SPM.Vbeta(1).dt;
    hdr.pinfo = SPM.Vbeta(1).pinfo;
    hdr.mat   = SPM.Vbeta(1).mat;
    clear SPM
    if ~isequal(double(hdr.dim(:)'),dim) || any(~isfinite(hdr.mat(:)))
        error('TMFC:CustomContrast','Inconsistent GLM geometry for subject %s.',subject.name);
    end
    selected = find(mask);
    nROI = numel(spec.roi_paths);
    if useParROI
        parfor (kROI = 1:nROI,nW)
            tmfc_contrast_one_roi(subject.name,spec,kROI,selected,XYZ,iXYZ,dim,hdr);
        end
    else
        for kROI = 1:nROI
            tmfc_contrast_one_roi(subject.name,spec,kROI,selected,XYZ,iXYZ,dim,hdr);
        end
    end
    ok = 1;
end

% Load the default images of one ROI and calculate all requested contrasts
function tmfc_contrast_one_roi(subject_name,spec,kROI,selected,XYZ,iXYZ,dim,hdr)
    folder = spec.roi_paths{kROI};
    nCond = numel(spec.file_names);
    seed = zeros(nCond,size(XYZ,2));
    for jCond = 1:nCond
        path = fullfile(folder,[subject_name spec.file_names{jCond}]);
        if exist(path,'file') ~= 2
            if ~isempty(spec.file_names_old{jCond})
                path = fullfile(folder,[subject_name spec.file_names_old{jCond}]);
            end
            if exist(path,'file') ~= 2
                error('TMFC:DefaultContrasts','Required default contrast file is missing: %s',path);
            end
        end
        V = spm_data_hdr_read(path);
        if ~isequal(double(V.dim(:)'),dim) || any(~isfinite(V.mat(:))) || max(abs(V.mat(:)-hdr.mat(:))) > 1e-4
            error('TMFC:CustomContrast','Incompatible image geometry: %s',path);
        end
        seed(jCond,:) = spm_data_read(V,'xyz',XYZ);
    end

    % Calculate linear contrasts 
    image = NaN(dim);
    for jCon = selected(:)'
        contrast = spec.weights{jCon}*seed;
        hdr.fname = fullfile(folder,[subject_name spec.output_names{jCon}]);
        hdr.descrip = spec.output_descrip{jCon};
        image(iXYZ) = contrast;
        write_contrast_image(hdr,image);
    end
end

% Select the strategy with the lowest estimated workload (prefer PAR_SUB on ties)
function mode = select_mode(work,nROI,nW)
    mode = 'SEQ';
    if nW <= 1, return; end
    nSubRun = numel(work);
    costSEQ = sum(work)*nROI;
    costSUB = Inf;
    costROI = Inf;
    if nSubRun > 1
        loads = zeros(1,min(nW,nSubRun));
        for k = 1:nSubRun
            [~,j] = min(loads);
            loads(j) = loads(j)+work(k)*nROI;
        end
        costSUB = max(loads);
    end
    if nROI > 1
        costROI = sum(work)*ceil(nROI/min(nW,nROI));
    end
    [~,best] = min([costSEQ costSUB costROI]);
    modes = {'SEQ','PAR_SUB','PAR_ROI'};
    mode = modes{best};
end

% Limit active workers to the selected strategy's independent tasks
function nW = active_workers(mode,nW,nSubRun,nROI)
    if strcmp(mode,'PAR_SUB')
        nW = min(nW,nSubRun);
    elseif strcmp(mode,'PAR_ROI')
        nW = min(nW,nROI);
    else
        nW = 1;
    end
end

% Estimate only the principal input arrays and coordinates. This is not a
% peak-RAM estimate and does not include full-volume or SPM I/O buffers.
function warned = check_ram(subjects,nCond,nW,showGUI,warned)
    if warned || ~isfield(subjects,'nVox'), return; end
    nVox = zeros(1,numel(subjects));
    for k = 1:numel(subjects)
        v = subjects(k).nVox;
        if ~isnumeric(v) || ~isreal(v) || ~isscalar(v) || ~isfinite(v) || v <= 0
            return;
        end
        nVox(k) = double(v);
    end
    estimatedBytes = 8*(nCond+5)*max(nVox)*nW;
    availableRAM = tmfc_available_ram();
    if isfinite(availableRAM) && estimatedBytes > 0.8*availableRAM
        msg = sprintf(['Potentially insufficient RAM for parallel seed-to-voxel contrasts.\n\n' ...
            'Estimated main arrays: %.2f GiB; available physical RAM: %.2f GiB.\n' ...
            'The estimate excludes full-volume and SPM I/O buffers. Consider reducing nWorkers.'], ...
            estimatedBytes/2^30,availableRAM/2^30);
        warning('tmfc_seed_to_voxel_contrast:MemoryBudget','%s',msg);
        warned = true;
        if showGUI
            answer = questdlg(msg,'Contrast memory warning','Continue','Cancel','Cancel');
            if ~strcmp(answer,'Continue')
                error('tmfc_seed_to_voxel_contrast:MemoryCancelled','Contrast computation cancelled.');
            end
        end
    end
end

% Update waitbar after a completed subject
function update_waitbar(w,count,nSubRun,elapsed_time)
    try
        sec = round(max(0,(nSubRun-count)*elapsed_time/count));
        hms = [floor(sec/3600),floor(mod(sec,3600)/60),mod(sec,60)];
        waitbar(count/nSubRun,w,sprintf('%.0f%%, %02d:%02d:%02d [hr:min:sec] remaining', ...
            100*count/nSubRun,hms(1),hms(2),hms(3)));
    end
end

% Waitbar for parallel mode
function tmfc_parfor_waitbar(waitbarHandle,iterations)
    persistent w nSubRun start_time count
    if nargin == 2
        w = waitbarHandle;
        nSubRun = iterations;
        start_time = tic;
        count = 0;
    else
        count = count+1;
        update_waitbar(w,count,nSubRun,toc(start_time));
    end
end

% Restore main GUI after normal completion, errors or Ctrl+C
function unfreeze_after_ctrl_c()
    try
        delete(findall(0,'type','figure','Tag','tmfc_waitbar'));
        GUI = guidata(findobj('Tag','TMFC_GUI'));
        set([GUI.TMFC_GUI_B1, GUI.TMFC_GUI_B2, GUI.TMFC_GUI_B3, GUI.TMFC_GUI_B4,...
           GUI.TMFC_GUI_B5a, GUI.TMFC_GUI_B5b, GUI.TMFC_GUI_B6, GUI.TMFC_GUI_B7,...
           GUI.TMFC_GUI_B8, GUI.TMFC_GUI_B9,...
           GUI.TMFC_GUI_B12a,GUI.TMFC_GUI_B12b,GUI.TMFC_GUI_B13a,GUI.TMFC_GUI_B13b,...
           GUI.TMFC_GUI_B14a,GUI.TMFC_GUI_B14b], 'Enable', 'on');
    end
end

% Publish only completed contrast images
function write_contrast_image(hdr,image)
    path = hdr.fname;
    temporary = [tempname(fileparts(path)) '.nii'];
    cleanupObj = onCleanup(@() remove_temporary_contrast(temporary));
    hdr.fname = temporary;
    Vout = spm_write_vol(hdr,image);
    clear Vout
    [ok,msg] = movefile(temporary,path,'f');
    if ~ok, error('tmfc_seed_to_voxel_contrast:PublishFailed','%s',msg); end
end

function remove_temporary_contrast(path)
    if exist(path,'file'), try, delete(path); end, end
end
