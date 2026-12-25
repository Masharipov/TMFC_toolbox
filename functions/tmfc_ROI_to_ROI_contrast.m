function [sub_check] = tmfc_ROI_to_ROI_contrast(tmfc,type,contrast_number,ROI_set_number,start_sub,end_sub,subjects,contrast_mask,defaults_ready)

% ========= Task-Modulated Functional Connectivity (TMFC) toolbox =========
%
% Calculates linear contrasts of FC matrices.
%
% FORMAT [sub_check] = tmfc_ROI_to_ROI_contrast(tmfc,type,contrast_number)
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
% FORMAT [sub_check] = tmfc_ROI_to_ROI_contrast(tmfc,type,contrast_number,ROI_set_number)
% Run the function for the selected ROI set
%
%   tmfc                   - As above
%   ROI_set_number         - Number of the ROI set in the tmfc structure
%                            (by default, ROI_set_number = 1)
%
% FORMAT [sub_check] = tmfc_ROI_to_ROI_contrast(tmfc,type,contrast_number,ROI_set_number,start_sub)
% Calculate contrasts starting from the specified subject.
%
% FORMAT [sub_check] = tmfc_ROI_to_ROI_contrast(tmfc,type,contrast_number,ROI_set_number,start_sub,end_sub)
% Calculate contrasts for the specified range of subjects.
%
%   subjects               - Optional explicit list of subjects to process
%   contrast_mask          - Optional logical matrix (nSub x nCon), with
%                            columns corresponding to contrast_number.
%                            True entries specify contrasts to calculate.
%                            By default, all selected contrasts are calculated
%                            for each selected subject.
%   defaults_ready         - Optional flag (default: false). Set to true
%                            only if the required default contrasts have
%                            already been checked and completed by the caller.
%   start_sub              - Index of the first subject to process
%                            (by default, start_sub = 1)
%   end_sub                - Index of the last subject to process
%                            (by default, end_sub = length(tmfc.subjects))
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

if ~ismember(type,[1 2 3])
    error('BSC after FIR is no longer supported.');
end

% Headless mode (default: preserve GUI behavior)
if ~isfield(tmfc,'defaults') || isempty(tmfc.defaults), tmfc.defaults = struct; end
if ~isfield(tmfc.defaults,'headless') || isempty(tmfc.defaults.headless)
    tmfc.defaults.headless = false;
end
validateattributes(tmfc.defaults.headless,{'numeric','logical'},{'real','finite','scalar'});
if tmfc.defaults.headless ~= 0 && tmfc.defaults.headless ~= 1
    error('tmfc_ROI_to_ROI_contrast:Headless','headless must be 0 or 1.');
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

nSub = length(tmfc.subjects);
if nargin < 6 || isempty(end_sub), end_sub = nSub; end
if nargin < 7 || isempty(subjects), subjects = start_sub:end_sub; end
validateattributes(subjects,{'numeric'},{'vector','integer','>=',1,'<=',nSub});
subjects = subjects(:)';
nCon = length(contrast_number);
sub_check = zeros(1,nSub);
if nargin < 8 || isempty(contrast_mask)
    contrast_mask = true(nSub,nCon);
elseif ~islogical(contrast_mask) || ~isequal(size(contrast_mask),[nSub nCon])
    error('TMFC:CustomContrast','contrast_mask must be a logical nSub-by-nCon matrix.');
end
if nargin < 9 || isempty(defaults_ready), defaults_ready = false; end
subjects = subjects(any(contrast_mask(subjects,:),2)');
nSubRun = length(subjects);
if isempty(subjects), return; end

% Restore the main GUI after normal completion, errors or Ctrl+C
if showGUI
    cleanupObj = onCleanup(@unfreeze_after_ctrl_c);
end

% Calculate missing default contrasts unless already completed by the caller
if ~defaults_ready && type >= 1 && type <= 3
    tmfc_run = tmfc;
    tmfc_run.defaults.analysis = 2;
    tmfc_run.defaults.headless = ~showGUI;
    tmfc_default_contrasts(tmfc_run,ROI_set_number,type,subjects,1);
end

% Common contrast specification for all three methods
R = tmfc.ROI_set(ROI_set_number);
switch type
    case 1
        folder = 'gPPI';
        C = R.contrasts.gPPI;
        cond_list = R.gPPI.conditions;
    case 2
        folder = 'gPPI_FIR';
        C = R.contrasts.gPPI_FIR;
        cond_list = R.gPPI.conditions;
    case 3
        folder = 'BSC_LSS';
        C = R.contrasts.BSC;
        cond_list = tmfc.LSS.conditions;
end
nROI = length(R.ROIs);
nCond = length(cond_list);
base = fullfile(tmfc.project_path,'ROI_sets',R.set_name,folder,'ROI_to_ROI');
run_mask = contrast_mask(subjects,:);
subject_names = {tmfc.subjects(subjects).name};

% Prepare filenames once, outside the subject loop
file_names = cell(1,nCond);
file_names_old = cell(1,nCond);
for jCond = 1:nCond
    % Repeated runs
    if strcmp(session_mode,'repeated')
        file_name = ['[All_Runs]_[Cond_' num2str(cond_list(jCond).number) ']_[' ...
            regexprep(cond_list(jCond).name,' ','_') ']'];

        if type ~= 3 && isfield(cond_list,'bf') && ~isempty(cond_list(jCond).bf)
            if cond_list(jCond).bf == 2
                file_name = [file_name '_[TimeDeriv]'];
            elseif cond_list(jCond).bf == 3
                file_name = [file_name '_[DispDeriv]'];
            end
        end
        file_name_old = '';

    % Strict mode
    elseif type == 3
        file_name = ['[Run_' num2str(cond_list(jCond).sess) ']_[Cond_' ...
            num2str(cond_list(jCond).number) ']_[' ...
            regexprep(cond_list(jCond).name,' ','_') ']'];
        file_name_old = ['[Sess_' num2str(cond_list(jCond).sess) ']_[Cond_' ...
            num2str(cond_list(jCond).number) ']_[' ...
            regexprep(cond_list(jCond).name,' ','_') ']'];
    else
        file_name = strrep(cond_list(jCond).file_name,'[Sess_','[Run_');
        file_name_old = strrep(file_name,'[Run_','[Sess_');
    end

    stem = ['_Contrast_' num2str(jCond,'%04.f') '_'];
    file_names{jCond} = [stem file_name '.mat'];
    if ~isempty(file_name_old)
        file_names_old{jCond} = [stem file_name_old '.mat'];
    end
end

output_names = cell(1,nCon);
weights = cell(1,nCon);
for jCon = find(any(run_mask,1))
    iCon = contrast_number(jCon);
    weights{jCon} = C(iCon).weights;
    output_names{jCon} = ['_Contrast_' num2str(iCon,'%04.f') '_[' ...
        regexprep(C(iCon).title,' ','_') '].mat'];
end


% Select the parallelization strategy before opening a pool
[nW,p] = tmfc_parallel_pool(tmfc.defaults,false);
nW = min(nW,nSubRun);
mode = 'SEQ';

if nSubRun > 1 && nW > 1 && numel(unique(cellfun(@lower,subject_names,'UniformOutput',false))) == nSubRun
    % Number of matrix sets (gPPI/gPPI-FIR: 2; BSC-LSS: 1)
    nMatrixSets = 1;
    if type == 1 || type == 2
        nMatrixSets = 2;
    end

    % Estimate workload from the number of matrix elements loaded and saved for each subject
    nContrasts = sum(run_mask,2);
    load_sub = nMatrixSets*nROI^2*(nCond + nContrasts);

    % Estimate sequential and parallel workloads
    nWaves = ceil(nSubRun/nW);
    load_sorted = sort(load_sub,'descend');
    costSEQ = sum(load_sub);
    costPAR = sum(load_sorted(1:nWaves));
    gain = costSEQ - costPAR;

    % Use an existing pool or open a new pool only for large workloads
    if ~isempty(p) || gain >= 100e6
        if isempty(p)
            nW = tmfc_parallel_pool(tmfc.defaults,true);
        end
        nW = min(nW,nSubRun);
        if nW > 1, mode = 'PAR_SUB'; end
    end
end
if strcmp(mode,'SEQ'), nW = 1; end
fprintf('ROI-to-ROI contrasts: %s; subjects: %d; ROIs: %d; active workers: %d.\n',mode,nSubRun,nROI,nW);

% Initialize waitbar
w = [];
D = [];
if showGUI
    if strcmp(mode,'PAR_SUB')
        try % MATLAB R2017a and higher
            D = parallel.pool.DataQueue;
            w = waitbar(0,'Please wait...','Name','Compute ROI-to-ROI contrasts','Tag','tmfc_waitbar');
            tmfc_parfor_waitbar(w,nSubRun);
            afterEach(D,@tmfc_parfor_waitbar);
        catch ME % Older MATLAB versions: no parallel waitbar
            if strcmp(ME.identifier,'MATLAB:OperationTerminated'), rethrow(ME); end
            D = [];
            if ~isempty(w), try, delete(w); end, end
            w = [];
        end
    else
        w = waitbar(0,'Please wait...','Name','Compute ROI-to-ROI contrasts','Tag','tmfc_waitbar');
    end
end

% -------------------------------------------------------------------------
% Subject loop
% -------------------------------------------------------------------------
run_check = zeros(1,nSubRun);
if strcmp(mode,'PAR_SUB')
    parfor (k = 1:nSubRun,nW)
        run_check(k) = tmfc_contrast_one_sub(subject_names{k},type,base,nROI, ...
            file_names,file_names_old,output_names,weights,run_mask(k,:));
        if ~isempty(D), send(D,[]); end
    end
else
    start_time = tic;
    for k = 1:nSubRun
        run_check(k) = tmfc_contrast_one_sub(subject_names{k},type,base,nROI, ...
            file_names,file_names_old,output_names,weights,run_mask(k,:));
        if ~isempty(w)
            update_waitbar(w,k,nSubRun,toc(start_time));
        end
    end
end
sub_check(subjects) = run_check;

% Close waitbar
if ~isempty(w), try, delete(w); end, end
end

% =========================================================================
% Calculate all required contrasts for one subject
function ok = tmfc_contrast_one_sub(subject_name,type,base,nROI,file_names,file_names_old,output_names,weights,mask)

ok = 0;
nCond = length(file_names);

switch type
    %===========================gPPI and gPPI-FIR===========================
    case {1,2}
        asym_path = fullfile(base,'asymmetrical');
        symm_path = fullfile(base,'symmetrical');

        % Load default contrasts for conditions of interest
        for jCond = 1:nCond
            file_asym = find_default_contrast(asym_path,subject_name,file_names{jCond},file_names_old{jCond});
            file_symm = find_default_contrast(symm_path,subject_name,file_names{jCond},file_names_old{jCond});

            % Load asymmetrical and symmetrical matrices
            tmp = load(file_asym,'ppi_matrix');
            ppi_matrix = tmp.ppi_matrix;
            tmp = load(file_symm,'symm_ppi_matrix');
            symm_ppi_matrix = tmp.symm_ppi_matrix;
            clear tmp

            % Preallocate using the class of the first loaded matrix
            if jCond == 1
                matrices = zeros(nCond,numel(ppi_matrix),'like',ppi_matrix);
                symm_matrices = zeros(nCond,numel(symm_ppi_matrix),'like',symm_ppi_matrix);
            end
            matrices(jCond,:) = ppi_matrix(:)';
            symm_matrices(jCond,:) = symm_ppi_matrix(:)';
            clear ppi_matrix symm_ppi_matrix
        end

        % Calculate and save contrasts
        for jCon = find(mask)
            ppi_matrix = reshape(weights{jCon}*matrices,[nROI,nROI]);
            symm_ppi_matrix = reshape(weights{jCon}*symm_matrices,[nROI,nROI]);
            save_contrast_matrix(fullfile(asym_path,[subject_name output_names{jCon}]),struct('ppi_matrix',ppi_matrix));
            save_contrast_matrix(fullfile(symm_path,[subject_name output_names{jCon}]),struct('symm_ppi_matrix',symm_ppi_matrix));
            clear ppi_matrix symm_ppi_matrix
        end

    %===============================BSC-LSS================================
    case 3
        % Load default contrasts for conditions of interest
        for jCond = 1:nCond
            file = find_default_contrast(base,subject_name,file_names{jCond},file_names_old{jCond});
            tmp = load(file,'z_matrix');
            z_matrix = tmp.z_matrix;
            clear tmp

            if jCond == 1
                matrices = zeros(nCond,numel(z_matrix),'like',z_matrix);
            end
            matrices(jCond,:) = z_matrix(:)';
            clear z_matrix
        end

        % Calculate and save contrasts
        for jCon = find(mask)
            z_matrix = reshape(weights{jCon}*matrices,[nROI,nROI]);
            save_contrast_matrix(fullfile(base,[subject_name output_names{jCon}]),struct('z_matrix',z_matrix));
            clear z_matrix
        end
end
ok = 1;
end

% Find the default contrast file, including legacy [Sess_] filenames
function path = find_default_contrast(folder,subject_name,file_name,file_name_old)
    path = fullfile(folder,[subject_name file_name]);
    if exist(path,'file'), return; end

    % Backward compatibility
    if ~isempty(file_name_old)
        path = fullfile(folder,[subject_name file_name_old]);
        if exist(path,'file'), return; end
    end

    % If ROI-to-ROI analysis has not been performed for the default contrasts
    error('TMFC:DefaultContrasts','Required default contrast files are missing.');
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
        delete(findall(0,'type','figure','Tag', 'tmfc_waitbar'));
        GUI = guidata(findobj('Tag','TMFC_GUI')); 
        set([GUI.TMFC_GUI_B1, GUI.TMFC_GUI_B2, GUI.TMFC_GUI_B3, GUI.TMFC_GUI_B4,...
           GUI.TMFC_GUI_B5a, GUI.TMFC_GUI_B5b, GUI.TMFC_GUI_B6, GUI.TMFC_GUI_B7,...
           GUI.TMFC_GUI_B8, GUI.TMFC_GUI_B9,...
           GUI.TMFC_GUI_B12a,GUI.TMFC_GUI_B12b,GUI.TMFC_GUI_B13a,GUI.TMFC_GUI_B13b,...
           GUI.TMFC_GUI_B14a, GUI.TMFC_GUI_B14b], 'Enable', 'on');
    end 
end

% Publish only completed contrast matrices
function save_contrast_matrix(path,data)
    temporary = [tempname(fileparts(path)) '.mat'];
    cleanupObj = onCleanup(@() remove_temporary_contrast(temporary));
    save(temporary,'-struct','data');
    [ok,msg] = movefile(temporary,path,'f');
    if ~ok, error('tmfc_ROI_to_ROI_contrast:PublishFailed','%s',msg); end
end

function remove_temporary_contrast(path)
    if exist(path,'file'), try, delete(path); end, end
end
