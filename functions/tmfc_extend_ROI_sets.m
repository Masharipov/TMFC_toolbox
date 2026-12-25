function [tmfc,run_info] = tmfc_extend_ROI_sets(tmfc,mode,ROI_set_numbers)

% ========= Task-Modulated Functional Connectivity (TMFC) toolbox =========
%
% Extends existing ROI sets by creating or recreating subject-specific ROI masks.
% The function can be safely rerun after an interrupted ROI extension.
%
% FORMAT tmfc = tmfc_extend_ROI_sets(tmfc)
%
% =========================================================================
% Copyright (C) 2026 Ruslan Masharipov
% License: GPL-3.0-or-later
% Contact: masharipov@ihb.spb.ru

% Optional mode: 'SEQ', 'PAR_SUB', 'PAR_ROI' or 'AUTO'.
% Optional run_info contains one entry for each ROI set actually processed.
if nargin < 2 || isempty(mode), mode = 'AUTO'; end
if ~ischar(mode) || ~any(strcmpi(mode,{'AUTO','SEQ','PAR_SUB','PAR_ROI'}))
    error('tmfc_extend_ROI_sets:Mode','Invalid ROI computation mode.');
end
run_info = struct([]);

% Nothing to extend
if ~isfield(tmfc,'ROI_set') || isempty(tmfc.ROI_set)
    return;
end

% Extend all ROI sets by default
if nargin < 3 || isempty(ROI_set_numbers)
    ROI_set_numbers = 1:length(tmfc.ROI_set);
end

if ~isfield(tmfc,'subjects') || isempty(tmfc.subjects)
    error('No subjects are present in the TMFC project.');
end

nSub = length(tmfc.subjects);
GUI = usejava('desktop') && ~isempty(findobj(0,'Type','figure','Tag','TMFC_GUI')) && ...
    (~isfield(tmfc,'defaults') || ~isfield(tmfc.defaults,'headless') || ...
    isempty(tmfc.defaults.headless) || ~tmfc.defaults.headless);
if GUI
    cleanupObj = onCleanup(@unfreeze_after_ctrl_c);
end

% Backward compatibility: subject names
if ~isfield(tmfc.subjects,'name')
    for iSub = 1:nSub
        tmfc.subjects(iSub).name = ['Subject_' num2str(iSub,'%04.f')];
    end
end

if ~isfield(tmfc,'session_mode') || isempty(tmfc.session_mode)
    session_mode = 'strict';
else
    session_mode = tmfc.session_mode;
end

for iSet = ROI_set_numbers(:)'

    ROI_set = tmfc.ROI_set(iSet);
    ROI_set_name = ROI_set.set_name;
    nROI = length(ROI_set.ROIs);
    
    % ---------------------------------------------------------------------
    % Backward compatibility: infer ROI type
    if ~isfield(ROI_set,'type') || isempty(ROI_set.type)
        if isfield(ROI_set.ROIs,'path') && ~isfield(ROI_set.ROIs,'radius')
            ROI_set.type = 'binary_images';
        elseif ~isfield(ROI_set.ROIs,'path') && isfield(ROI_set.ROIs,'radius')
            ROI_set.type = 'fixed_spheres';
        elseif isfield(ROI_set.ROIs,'moving_radius')
            ROI_set.type = 'moving_spheres_inside_fixed_spheres';
        else
            ROI_set.type = 'moving_spheres_inside_binary_images';
        end
    end

    ROI_type = ROI_set.type;

    % ---------------------------------------------------------------------
    % Backward compatibility: legacy ROI sets are preserved unchanged
    legacy_ROI_set = false;

    % Legacy binary images / fixed spheres: one common group-masked ROI image for all subjects
    if isfield(ROI_set,'ROIs') && ~isempty(ROI_set.ROIs) && isfield(ROI_set.ROIs(1),'path_masked') && ischar(ROI_set.ROIs(1).path_masked)
        legacy_ROI_set = true;
    end
    
    % Legacy moving ROIs: subject-specific masks existed, but reusable F settings and per-subject ROI-size metadata were not stored
    if ~legacy_ROI_set && (strcmp(ROI_type,'moving_spheres_inside_fixed_spheres') || strcmp(ROI_type,'moving_spheres_inside_binary_images'))
        has_F = isfield(ROI_set,'F') && ...
            isstruct(ROI_set.F) && ~isempty(ROI_set.F) && ...
            isfield(ROI_set.F,'conditions') && ~isempty(ROI_set.F.conditions) && ...
            isfield(ROI_set.F,'threshold') && ~isempty(ROI_set.F.threshold) && ...
            isfield(ROI_set.F,'mask') && ~isempty(ROI_set.F.mask);
        has_subject_sizes = ...
            isfield(ROI_set.ROIs(1),'raw_size_subjects') && ...
            isfield(ROI_set.ROIs(1),'masked_size_subjects') && ...
            isfield(ROI_set.ROIs(1),'masked_size_percents_subjects');
        if ~has_F && ~has_subject_sizes
            legacy_ROI_set = true;
        end
    end

    if legacy_ROI_set
        continue;
    end
    
    % =====================================================================
    % Check subject-specific ROI paths
    % =====================================================================
    if strcmp(ROI_type,'subject_specific_binary_images')
        for iROI = 1:nROI
            for iSub = 1:nSub
                if length(ROI_set.ROIs(iROI).path) < iSub || ~isfield(ROI_set.ROIs(iROI).path(iSub),'subjects') || isempty(ROI_set.ROIs(iROI).path(iSub).subjects) || ~exist(ROI_set.ROIs(iROI).path(iSub).subjects,'file')
                    error('Subject-specific ROI path is missing for ROI "%s", subject "%s".',ROI_set.ROIs(iROI).name,tmfc.subjects(iSub).name);
                end
            end
        end
    end

    % =====================================================================
    % Moving ROIs require stored F-contrast settings
    % =====================================================================
    if strcmp(ROI_type,'moving_spheres_inside_fixed_spheres') || strcmp(ROI_type,'moving_spheres_inside_binary_images')
        has_F = isfield(ROI_set,'F') && ...
            isstruct(ROI_set.F) && ~isempty(ROI_set.F) && ...
            isfield(ROI_set.F,'conditions') && ~isempty(ROI_set.F.conditions) && ...
            isfield(ROI_set.F,'threshold') && ~isempty(ROI_set.F.threshold) && ...
            isfield(ROI_set.F,'mask') && ~isempty(ROI_set.F.mask);
        if ~has_F
            error('F-contrast settings are missing for ROI set "%s".',ROI_set_name);
        end
        conditions = ROI_set.F.conditions;
        Fthresh = ROI_set.F.threshold;
        Fmask = ROI_set.F.mask;
    end

    % ---------------------------------------------------------------------
    % Check ROI output file names for conflicts
    tmfc_compute_ROI_masks(tmfc,ROI_set);

    % Detect missing ROI masks
    needs_mask = false(nROI,nSub);

    for iSub = 1:nSub
        subject_ROI_dir = fullfile(tmfc.project_path,'ROI_sets',ROI_set_name,'Masked_ROIs',tmfc.subjects(iSub).name);
        if ~isdir(subject_ROI_dir)
            mkdir(subject_ROI_dir);
        end

        for iROI = 1:nROI
            expected_path = fullfile(subject_ROI_dir,[ROI_set.ROIs(iROI).name '_masked.nii']);
            current_path = '';

            if isfield(ROI_set.ROIs(iROI),'path_masked') && isstruct(ROI_set.ROIs(iROI).path_masked) && length(ROI_set.ROIs(iROI).path_masked) >= iSub && isfield(ROI_set.ROIs(iROI).path_masked(iSub),'subjects')
                current_path = ROI_set.ROIs(iROI).path_masked(iSub).subjects;
            end

            % Keep an existing ROI mask
            if ~isempty(current_path) && tmfc_mask_exists(current_path)
                continue;
            end

            % Initialize missing subject-specific paths
            if ~isfield(ROI_set.ROIs(iROI),'path_masked') || isempty(ROI_set.ROIs(iROI).path_masked)
                ROI_set.ROIs(iROI).path_masked = struct('subjects',{});
            end

            % Restore the expected subject-specific ROI path
            ROI_set.ROIs(iROI).path_masked(iSub).subjects = expected_path;

            % Create or recreate the ROI mask only if it is missing
            needs_mask(iROI,iSub) = ~tmfc_mask_exists(expected_path);
        end
    end

    % ---------------------------------------------------------------------
    % Detect missing ROI size metadata
    needs_process = needs_mask;

    for iROI = 1:nROI
        has_subject_sizes = isfield(ROI_set.ROIs(iROI),'raw_size_subjects') && isfield(ROI_set.ROIs(iROI),'masked_size_subjects') && isfield(ROI_set.ROIs(iROI),'masked_size_percents_subjects');
        if has_subject_sizes
            for iSub = 1:nSub
                missing_size = ...
                    length(ROI_set.ROIs(iROI).raw_size_subjects) < iSub || ...
                    length(ROI_set.ROIs(iROI).masked_size_subjects) < iSub || ...
                    length(ROI_set.ROIs(iROI).masked_size_percents_subjects) < iSub;

                if ~missing_size
                    missing_size = ...
                        ~isfinite(ROI_set.ROIs(iROI).raw_size_subjects(iSub)) || ...
                        ~isfinite(ROI_set.ROIs(iROI).masked_size_subjects(iSub)) || ...
                        ROI_set.ROIs(iROI).masked_size_subjects(iSub) <= 0 || ...
                        ~isfinite(ROI_set.ROIs(iROI).masked_size_percents_subjects(iSub));
                end

                if missing_size
                    needs_process(iROI,iSub) = true;
                end
            end
        else
            % Missing per-subject metadata: reconstruct it
            needs_process(iROI,:) = true;
        end
    end

    subjects_to_extend = find(any(needs_process,1));

    if isempty(subjects_to_extend)
        tmfc.ROI_set(iSet) = ROI_set;
        continue;
    end

    % ---------------------------------------------------------------------
    % Get individual first-level masks
    sub_mask = cell(nSub,1);

    for iSub = subjects_to_extend
        sub_mask{iSub} = fullfile(fileparts(tmfc.subjects(iSub).path),'mask.nii');
        if ~exist(sub_mask{iSub},'file')
            error('First-level mask does not exist: %s',sub_mask{iSub});
        end
    end

    % =====================================================================
    % Create missing ROI masks and calculate sizes
    % =====================================================================
    [new_raw_size,new_masked_size,new_centre,info] = tmfc_compute_ROI_masks( ...
        tmfc,ROI_set,sub_mask,subjects_to_extend,needs_process,needs_mask, ...
        session_mode,mode,GUI,true,'tmfc_extend_ROI_sets');
    run_info = [run_info info];
    new_percent = zeros(size(new_raw_size));
    valid = new_raw_size > 0;
    new_percent(valid) = 100*new_masked_size(valid)./new_raw_size(valid);

    % =====================================================================
    % Update ROI summary metadata
    % =====================================================================
    for iROI = 1:nROI

        % Update ROI size information
        has_subject_sizes = ...
            isfield(ROI_set.ROIs(iROI),'raw_size_subjects') && ...
            isfield(ROI_set.ROIs(iROI),'masked_size_subjects') && ...
            isfield(ROI_set.ROIs(iROI),'masked_size_percents_subjects');

        % Initialize per-subject metadata
        if ~has_subject_sizes
            ROI_set.ROIs(iROI).raw_size_subjects = nan(1,nSub);
            ROI_set.ROIs(iROI).masked_size_subjects = nan(1,nSub);
            ROI_set.ROIs(iROI).masked_size_percents_subjects = nan(1,nSub);
        end

        processed_idx = find(needs_process(iROI,subjects_to_extend));

        % Store processed subject metadata
        for k = processed_idx
            iSub = subjects_to_extend(k);
            ROI_set.ROIs(iROI).raw_size_subjects(iSub) = new_raw_size(iROI,k);
            ROI_set.ROIs(iROI).masked_size_subjects(iSub) = new_masked_size(iROI,k);
            ROI_set.ROIs(iROI).masked_size_percents_subjects(iSub) = new_percent(iROI,k);
        end

        % Recalculate summary from all current subjects
        [ROI_set.ROIs(iROI).masked_size_percents,worst_sub] = min(ROI_set.ROIs(iROI).masked_size_percents_subjects(1:nSub));
        ROI_set.ROIs(iROI).raw_size = ROI_set.ROIs(iROI).raw_size_subjects(worst_sub);
        ROI_set.ROIs(iROI).masked_size = ROI_set.ROIs(iROI).masked_size_subjects(worst_sub);

        % Update mean centroid for binary ROI types
        if strcmp(ROI_type,'binary_images') || strcmp(ROI_type,'subject_specific_binary_images') || strcmp(ROI_type,'moving_spheres_inside_binary_images')
            sub_X = nan(nSub,1);
            sub_Y = nan(nSub,1);
            sub_Z = nan(nSub,1);

            for jSub = 1:nSub
                k = find(subjects_to_extend == jSub,1);
                if ~isempty(k) && needs_process(iROI,jSub)
                    coord = new_centre(:,iROI,k);
                else
                    [~,coord] = tmfc_ROI_size_and_centre(ROI_set.ROIs(iROI).path_masked(jSub).subjects);
                end
                sub_X(jSub) = coord(1);
                sub_Y(jSub) = coord(2);
                sub_Z(jSub) = coord(3);
            end

            ROI_set.ROIs(iROI).X = mean(sub_X(isfinite(sub_X)));
            ROI_set.ROIs(iROI).Y = mean(sub_Y(isfinite(sub_Y)));
            ROI_set.ROIs(iROI).Z = mean(sub_Z(isfinite(sub_Z)));
            clear sub_X sub_Y sub_Z
        end
    end
    % Warn about newly processed single-voxel ROIs
    nSingle = nnz(new_masked_size == 1);
    if nSingle > 0
        msg = sprintf(['ROI set "%s": %d single-voxel ROI mask(s) after masking.\n\n' ...
            'To avoid numerical instability in gPPI and gPPI-FIR, single-voxel seeds ' ...
            'are excluded from ReML covariance estimation, but remain in the connectivity analysis.'], ...
            ROI_set_name,nSingle);
        warning('tmfc_extend_ROI_sets:SingleVoxelROI','%s',msg);
        if GUI
            uiwait(warndlg(msg,'Single-voxel ROIs','modal'));
        end
    end

    tmfc.ROI_set(iSet) = ROI_set;
end
end

% =========================================================================
%                               Subfunctions
% =========================================================================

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
% Check existence of a previously generated ROI image
%--------------------------------------------------------------------------
function ok = tmfc_mask_exists(mask_path)
    d = dir(mask_path);
    ok = numel(d) == 1 && ~d.isdir && d.bytes > 0;
end

%--------------------------------------------------------------------------
% Close progress bars and restore GUI controls
%--------------------------------------------------------------------------
function unfreeze_after_ctrl_c    
    try
        delete(findall(0,'type','figure','Tag','tmfc_waitbar'));
        GUI = guidata(findobj('Tag','TMFC_GUI'));
        set([GUI.TMFC_GUI_B1, GUI.TMFC_GUI_B2, GUI.TMFC_GUI_B3, GUI.TMFC_GUI_B4,...
           GUI.TMFC_GUI_B5a, GUI.TMFC_GUI_B5b, GUI.TMFC_GUI_B6, GUI.TMFC_GUI_B7,...
           GUI.TMFC_GUI_B8, GUI.TMFC_GUI_B9,...
           GUI.TMFC_GUI_B12a,GUI.TMFC_GUI_B12b,GUI.TMFC_GUI_B13a,GUI.TMFC_GUI_B13b,...
           GUI.TMFC_GUI_B14a, GUI.TMFC_GUI_B14b], 'Enable', 'on');
    end
end
