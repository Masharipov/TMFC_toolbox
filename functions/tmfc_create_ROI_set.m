function [ROI_set,empty_ROI_list,run_info] = tmfc_create_ROI_set(tmfc,ROI_definition,mode)

% ========= Task-Modulated Functional Connectivity (TMFC) toolbox =========
%
% Creates an ROI set without GUI input. Each ROI is masked separately for
% each subject using the individual first-level mask.nii located in the same
% folder as the subject's SPM.mat file. Empty ROIs are always removed.
% Heavily cropped ROIs can be removed using the optional crop_threshold
% field.
%
% FORMAT [ROI_set,empty_ROI_list] = tmfc_create_ROI_set(tmfc,ROI_definition)
%
% Common inputs:
%   ROI_definition.set_name
%   ROI_definition.type             - 'binary_images'
%                                   - 'subject_specific_binary_images'        
%                                   - 'fixed_spheres'
%                                   - 'moving_spheres_inside_fixed_spheres'
%                                   - 'moving_spheres_inside_binary_images'
%   ROI_definition.ROIs
%   ROI_definition.crop_threshold   - Percentage threshold (0-100), optional
%
% Case 1: binary_images
% Same binary ROI images are used for all subjects.
%   ROI_definition.ROIs(iROI).name
%   ROI_definition.ROIs(iROI).path
%
% Case 2: subject_specific_binary_images
% A corresponding individual binary ROI image is specified for each subject.
% All subjects must have the same number and ordering of ROIs.
%   ROI_definition.ROIs(iROI).name
%   ROI_definition.ROIs(iROI).path(iSub).subjects
%
% Case 3: fixed_spheres
%   ROI_definition.ROIs(iROI).name
%   ROI_definition.ROIs(iROI).X
%   ROI_definition.ROIs(iROI).Y
%   ROI_definition.ROIs(iROI).Z
%   ROI_definition.ROIs(iROI).radius
%
% Case 4: moving_spheres_inside_fixed_spheres
%   ROI_definition.ROIs(iROI).name
%   ROI_definition.ROIs(iROI).X
%   ROI_definition.ROIs(iROI).Y
%   ROI_definition.ROIs(iROI).Z
%   ROI_definition.ROIs(iROI).moving_radius
%   ROI_definition.ROIs(iROI).fixed_radius
%   ROI_definition.F.conditions     - Conditions used to create the omnibus
%                                     F-contrast. Use the structure returned
%                                     by tmfc_get_conditions or tmfc_conditions_GUI.
%   ROI_definition.F.threshold      - Uncorrected voxel-level threshold for
%                                     the F-contrast (e.g. 0.005).
%   ROI_definition.F.mask           - Mask moving spheres by the thresholded
%                                     F-map: 0 = No, 1 = Yes.
%
% Case 5: moving_spheres_inside_binary_images
%   ROI_definition.ROIs(iROI).name
%   ROI_definition.ROIs(iROI).path
%   ROI_definition.ROIs(iROI).radius
%   ROI_definition.F.conditions
%   ROI_definition.F.threshold
%   ROI_definition.F.mask
%
%
% FORMAT [ROI_set,empty_ROI_list,run_info] = tmfc_create_ROI_set(tmfc,ROI_definition,mode)
%
% Optional input mode: 'SEQ', 'PAR_SUB', 'PAR_ROI' or 'AUTO' (default).
% AUTO selects the computation mode based on workload and parallel pool status.
% Optional output run_info provides computational diagnostics, including
% the selected mode, number of workers, execution times and sphere centres.
% This information is not stored in ROI_set.
%
% =========================================================================
% Copyright (C) 2026 Ruslan Masharipov
% License: GPL-3.0-or-later
% Contact: masharipov@ihb.spb.ru

if nargin < 3 || isempty(mode), mode = 'AUTO'; end
if ~ischar(mode) || ~any(strcmpi(mode,{'AUTO','SEQ','PAR_SUB','PAR_ROI'}))
    error('tmfc_create_ROI_set:Mode','Invalid ROI computation mode.');
end

% Initial checks
if ~isfield(tmfc,'subjects')
    error('Select subjects.');
elseif strcmp(tmfc.subjects(1).path, '')
    error('Select subjects.');
elseif ~exist(tmfc.subjects(1).path,'file')
    error('SPM.mat file for the first subject does not exist.')
elseif ~isfield(tmfc,'project_path')
    error('Select TMFC project folder.');
elseif ~isfield(ROI_definition,'set_name') || isempty(ROI_definition.set_name)
    error('ROI set name is not specified.');
elseif ~isfield(ROI_definition,'type') || isempty(ROI_definition.type)
    error('ROI type is not specified.');
elseif ~isfield(ROI_definition,'ROIs') || isempty(ROI_definition.ROIs)
    error('ROIs are not specified.');
end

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

% Optional settings
if ~isfield(ROI_definition,'crop_threshold')
    ROI_definition.crop_threshold = [];
end

if ~isempty(ROI_definition.crop_threshold)
    if ~isnumeric(ROI_definition.crop_threshold) || length(ROI_definition.crop_threshold) ~= 1 || ...
            ROI_definition.crop_threshold < 0 || ROI_definition.crop_threshold > 100
        error('ROI crop threshold must be between 0 and 100.');
    end
end

if ~isfield(ROI_definition,'GUI') || isempty(ROI_definition.GUI)
    ROI_definition.GUI = 0;
end

GUI = ROI_definition.GUI && usejava('desktop');
if isfield(tmfc,'defaults') && isfield(tmfc.defaults,'headless') && ...
        ~isempty(tmfc.defaults.headless) && tmfc.defaults.headless
    GUI = 0;
end
if GUI
    cleanupObj = onCleanup(@unfreeze_after_ctrl_c);
end

ROI_set_name = ROI_definition.set_name;
ROI_type = ROI_definition.type;
nSub = length(tmfc.subjects);
nROI = length(ROI_definition.ROIs);

% Check ROI set name uniqueness
existing_set_names = {};
if isfield(tmfc,'ROI_set') && ~isempty(tmfc.ROI_set)
    existing_set_names = [existing_set_names {tmfc.ROI_set.set_name}];
end
if isfield(tmfc,'ROI_set_legacy') && ~isempty(tmfc.ROI_set_legacy)
    existing_set_names = [existing_set_names {tmfc.ROI_set_legacy.set_name}];
end
if any(strcmpi(ROI_set_name,existing_set_names))
    error('ROI set name "%s" already exists. ROI set names must be unique.',ROI_set_name);
end

% Check ROI name uniqueness
ROI_names = cell(1,nROI);
for iROI = 1:nROI
    check_fields(ROI_definition.ROIs(iROI),{'name'},iROI);
    ROI_names{iROI} = ROI_definition.ROIs(iROI).name;
end
for iROI = 1:nROI-1
    if any(strcmpi(ROI_names{iROI},ROI_names(iROI+1:end)))
        error('ROI name "%s" is duplicated. ROI names within an ROI set must be unique.',ROI_names{iROI});
    end
end

valid_types = {'binary_images','subject_specific_binary_images','fixed_spheres', ...
    'moving_spheres_inside_fixed_spheres','moving_spheres_inside_binary_images'};
if ~any(strcmp(ROI_type,valid_types))
    error('Invalid ROI type.');
end

% Check F-contrast settings
if strcmp(ROI_type,'moving_spheres_inside_fixed_spheres') || strcmp(ROI_type,'moving_spheres_inside_binary_images')
    if ~isfield(ROI_definition,'F') || ...
        ~isstruct(ROI_definition.F) || isempty(ROI_definition.F) || ...
        ~isfield(ROI_definition.F,'conditions') || ...
        ~isfield(ROI_definition.F,'threshold') || ...
        ~isfield(ROI_definition.F,'mask')
        error('F-contrast settings are not specified.');
    end

    conditions = ROI_definition.F.conditions;
    Fthresh = ROI_definition.F.threshold;
    Fmask = ROI_definition.F.mask;

    if ~isstruct(conditions)
        error('F-contrast conditions are invalid.');
    elseif ~isnumeric(Fthresh) || length(Fthresh) ~= 1 || Fthresh < 0 || Fthresh > 1
        error('F-contrast threshold must be between 0 and 1.');
    elseif ~ismember(Fmask,[0 1])
        error('F-contrast mask status must be 0 or 1.');
    end
end

% Define ROI set structure
ROI_set.set_name = ROI_set_name;
ROI_set.type = ROI_type;

% Store F-contrast settings for moving ROIs
if strcmp(ROI_type,'moving_spheres_inside_fixed_spheres') || strcmp(ROI_type,'moving_spheres_inside_binary_images')
    ROI_set.F.conditions = conditions;
    ROI_set.F.threshold = Fthresh;
    ROI_set.F.mask = Fmask;
end

switch ROI_type
    %----------------------------------------------------------------------
    case 'binary_images'
        for iROI = 1:nROI
            check_fields(ROI_definition.ROIs(iROI),{'name','path'},iROI);
            ROI_set.ROIs(iROI).name = ROI_definition.ROIs(iROI).name;
            ROI_set.ROIs(iROI).path = ROI_definition.ROIs(iROI).path;       
            for jSub = 1:nSub
                ROI_set.ROIs(iROI).path_masked(jSub).subjects = fullfile(tmfc.project_path,'ROI_sets',ROI_set_name,'Masked_ROIs', ...
                    tmfc.subjects(jSub).name,[ROI_set.ROIs(iROI).name '_masked.nii']);
            end
            if ~exist(ROI_set.ROIs(iROI).path,'file')
                error('ROI mask does not exist: %s',ROI_set.ROIs(iROI).path);
            end
        end

    %----------------------------------------------------------------------
    case 'subject_specific_binary_images'
        for iROI = 1:nROI
            check_fields(ROI_definition.ROIs(iROI),{'name','path'},iROI);
            ROI_set.ROIs(iROI).name = ROI_definition.ROIs(iROI).name;

            if length(ROI_definition.ROIs(iROI).path) ~= nSub
                error('ROI No %d: number of subject-specific ROI paths must match the number of subjects.',iROI);
            end

            for jSub = 1:nSub
                if ~isfield(ROI_definition.ROIs(iROI).path(jSub),'subjects') || ...
                        isempty(ROI_definition.ROIs(iROI).path(jSub).subjects)
                    error('ROI No %d: subject-specific ROI path is not specified for subject %d.',iROI,jSub);
                end

                ROI_set.ROIs(iROI).path(jSub).subjects = ROI_definition.ROIs(iROI).path(jSub).subjects;

                ROI_set.ROIs(iROI).path_masked(jSub).subjects = fullfile(tmfc.project_path,'ROI_sets',ROI_set_name,'Masked_ROIs', ...
                    tmfc.subjects(jSub).name,[ROI_set.ROIs(iROI).name '_masked.nii']);

                if ~exist(ROI_set.ROIs(iROI).path(jSub).subjects,'file')
                    error('ROI mask does not exist: %s',ROI_set.ROIs(iROI).path(jSub).subjects);
                end
            end
        end    

    %----------------------------------------------------------------------
    case 'fixed_spheres'
        for iROI = 1:nROI
            check_fields(ROI_definition.ROIs(iROI),{'name','X','Y','Z','radius'},iROI);
            ROI_set.ROIs(iROI).name = ROI_definition.ROIs(iROI).name;
            for jSub = 1:nSub
                ROI_set.ROIs(iROI).path_masked(jSub).subjects = fullfile(tmfc.project_path,'ROI_sets',ROI_set_name,'Masked_ROIs', ...
                    tmfc.subjects(jSub).name,[ROI_set.ROIs(iROI).name '_masked.nii']);
            end
            ROI_set.ROIs(iROI).X = ROI_definition.ROIs(iROI).X;
            ROI_set.ROIs(iROI).Y = ROI_definition.ROIs(iROI).Y;
            ROI_set.ROIs(iROI).Z = ROI_definition.ROIs(iROI).Z;
            ROI_set.ROIs(iROI).radius = ROI_definition.ROIs(iROI).radius;
        end

    %----------------------------------------------------------------------
    case 'moving_spheres_inside_fixed_spheres'
        for iROI = 1:nROI
            check_fields(ROI_definition.ROIs(iROI),{'name','X','Y','Z','moving_radius','fixed_radius'},iROI);
            ROI_set.ROIs(iROI).name = ROI_definition.ROIs(iROI).name;
            for jSub = 1:nSub
                ROI_set.ROIs(iROI).path_masked(jSub).subjects = fullfile(tmfc.project_path,'ROI_sets',ROI_set_name,'Masked_ROIs', ...
                    tmfc.subjects(jSub).name,[ROI_set.ROIs(iROI).name '_masked.nii']);
            end
            ROI_set.ROIs(iROI).X = ROI_definition.ROIs(iROI).X;
            ROI_set.ROIs(iROI).Y = ROI_definition.ROIs(iROI).Y;
            ROI_set.ROIs(iROI).Z = ROI_definition.ROIs(iROI).Z;
            ROI_set.ROIs(iROI).moving_radius = ROI_definition.ROIs(iROI).moving_radius;
            ROI_set.ROIs(iROI).fixed_radius = ROI_definition.ROIs(iROI).fixed_radius;
        end

    %----------------------------------------------------------------------
    case 'moving_spheres_inside_binary_images'
        for iROI = 1:nROI
            check_fields(ROI_definition.ROIs(iROI),{'name','path','radius'},iROI);
            ROI_set.ROIs(iROI).name = ROI_definition.ROIs(iROI).name;
            ROI_set.ROIs(iROI).path = ROI_definition.ROIs(iROI).path;
            for jSub = 1:nSub
                ROI_set.ROIs(iROI).path_masked(jSub).subjects = fullfile(tmfc.project_path,'ROI_sets',ROI_set_name,'Masked_ROIs', ...
                    tmfc.subjects(jSub).name,[ROI_set.ROIs(iROI).name '_masked.nii']);
            end
            ROI_set.ROIs(iROI).radius = ROI_definition.ROIs(iROI).radius;

            if ~exist(ROI_set.ROIs(iROI).path,'file')
                error('ROI mask does not exist: %s',ROI_set.ROIs(iROI).path);
            end
        end
end

%--------------------------------------------------------------------------
% Check distinct output directories before creating or deleting files
tmfc_compute_ROI_masks(tmfc,ROI_set);

% Clear & create 'Masked_ROIs' folder
ROI_set_folder = fullfile(tmfc.project_path,'ROI_sets',ROI_set_name);

if isdir(ROI_set_folder)

    % Protect input ROI masks from accidental deletion
    if ismember(ROI_type,{'binary_images', ...
                         'subject_specific_binary_images', ...
                         'moving_spheres_inside_binary_images'})

        % Check JVM availability before validating input paths
        if ~usejava('jvm')
            error('TMFC:UnsafeROISetDeletion', ...
                ['Cannot safely overwrite the existing ROI set folder because ' ...
                'Java support is unavailable in the current MATLAB session. ' ...
                'Select a different ROI set name or remove the existing folder manually.']);
        end
        folder_path = char(java.io.File(ROI_set_folder).getCanonicalPath());
        folder_path = [folder_path filesep];
        for iROI = 1:nROI
            if strcmp(ROI_type,'subject_specific_binary_images')
                input_paths = {ROI_set.ROIs(iROI).path.subjects};
            else
                input_paths = {ROI_set.ROIs(iROI).path};
            end
            for iPath = 1:numel(input_paths)
                input_path = char(java.io.File(input_paths{iPath}).getCanonicalPath());
                if ispc
                    inside_folder = strncmpi(input_path,folder_path,length(folder_path));
                else
                    inside_folder = strncmp(input_path,folder_path,length(folder_path));
                end

                if inside_folder
                    error('TMFC:UnsafeROISetDeletion', ...
                        ['Cannot delete the existing ROI set folder because ' ...
                         'it contains an input ROI mask:\n%s\n' ...
                         'Select a different ROI set name or move the input masks.'], ...
                         input_paths{iPath});
                end
            end
        end
    end
    rmdir(ROI_set_folder,'s');
    pause(0.1);
end

if ~isdir(fullfile(tmfc.project_path,'ROI_sets',ROI_set_name,'Masked_ROIs'))
    mkdir(fullfile(tmfc.project_path,'ROI_sets',ROI_set_name,'Masked_ROIs'));
end


for iSub = 1:nSub
    mkdir(fullfile(tmfc.project_path,'ROI_sets',ROI_set_name,'Masked_ROIs',tmfc.subjects(iSub).name));
end

%--------------------------------------------------------------------------
% Get individual subject masks
sub_mask = cell(nSub,1);

for iSub = 1:nSub
    sub_mask{iSub,1} = fullfile(fileparts(tmfc.subjects(iSub).path),'mask.nii');

    if ~exist(sub_mask{iSub,1},'file')
        error('First-level mask does not exist: %s',sub_mask{iSub,1});
    end
end

% Check spatial grids and native space in command-line mode
if ~GUI
    [same_geometry,native_space] = ...
        tmfc_check_subject_geometry({tmfc.subjects.path});
    if ~same_geometry || native_space
        if native_space
            msg = 'Individual (native) space detected. ';
        else
            msg = 'Subjects have different spatial grids. ';
        end
        warning([msg ...
            'If the data are in individual (native) space, ' ...
            'use subject-specific binary ROIs and ROI-to-ROI analyses. ' ...
            'Group-level seed-to-voxel analyses require a common ' ...
            'anatomical space and spatial grid.']);
    end
end

%--------------------------------------------------------------------------
% Create and mask ROIs; calculate raw and masked ROI sizes
[raw_size,masked_size,masked_centre,run_info] = tmfc_compute_ROI_masks( ...
    tmfc,ROI_set,sub_mask,1:nSub,true(nROI,nSub),true(nROI,nSub), ...
    session_mode,mode,GUI,false,'tmfc_create_ROI_set');

%--------------------------------------------------------------------------
% Store ROI size and centroid information
for iROI = 1:nROI
    sub_size = masked_size(iROI,:)';
    sub_percent = zeros(nSub,1);
    valid = raw_size(iROI,:) > 0;
    sub_percent(valid) = 100*sub_size(valid)./raw_size(iROI,valid)';

    if strcmp(ROI_type,'binary_images') || strcmp(ROI_type,'subject_specific_binary_images') || strcmp(ROI_type,'moving_spheres_inside_binary_images')
        sub_X = reshape(masked_centre(1,iROI,:),[],1);
        sub_Y = reshape(masked_centre(2,iROI,:),[],1);
        sub_Z = reshape(masked_centre(3,iROI,:),[],1);
    end

    sub_size(isnan(sub_size)) = 0;
    sub_percent(isnan(sub_percent)) = 0;
    
    % Store ROI size information for each subject
    ROI_set.ROIs(iROI).raw_size_subjects = raw_size(iROI,:);
    ROI_set.ROIs(iROI).masked_size_subjects = sub_size(:)';
    ROI_set.ROIs(iROI).masked_size_percents_subjects = sub_percent(:)';

    % Use the subject with the greatest proportional ROI cropping
    [ROI_set.ROIs(iROI).masked_size_percents,worst_sub] = min(sub_percent);

    ROI_set.ROIs(iROI).raw_size = raw_size(iROI,worst_sub);
    ROI_set.ROIs(iROI).masked_size = sub_size(worst_sub);

    if strcmp(ROI_type,'binary_images') || strcmp(ROI_type,'subject_specific_binary_images') || strcmp(ROI_type,'moving_spheres_inside_binary_images')
        ROI_set.ROIs(iROI).X = mean(sub_X(isfinite(sub_X)));
        ROI_set.ROIs(iROI).Y = mean(sub_Y(isfinite(sub_Y)));
        ROI_set.ROIs(iROI).Z = mean(sub_Z(isfinite(sub_Z)));
        clear sub_X sub_Y sub_Z
    end

    clear sub_size sub_percent
end

%--------------------------------------------------------------------------
% Check for empty ROIs
empty_ROI_list = {};
empty_ROI_index = 1;

for iROI = 1:length(ROI_set.ROIs)
    if ROI_set.ROIs(iROI).masked_size_percents == 0
        empty_ROI_list{empty_ROI_index,1} = iROI;
        empty_ROI_list{empty_ROI_index,2} = ROI_set.ROIs(iROI).name;
        empty_ROI_index = empty_ROI_index + 1;
    end
end

% Print empty ROIs in command-line mode
if ~GUI && ~isempty(empty_ROI_list)
    fprintf(2,'\nEmpty ROIs removed:\n');
    for iROI = 1:size(empty_ROI_list,1)
        fprintf(2,'No %d: %s\n',empty_ROI_list{iROI,1},empty_ROI_list{iROI,2});
    end
end

% Remove empty ROIs
if ~isempty(empty_ROI_list)

    if size(empty_ROI_list,1) == length(ROI_set.ROIs)
        warning('All ROIs are empty. Select different ROIs.');
        ROI_set = []; return;
    end

    ROI_index = 0;
    for iROI = 1:size(empty_ROI_list,1)
        ROI_set.ROIs(empty_ROI_list{iROI,1}-ROI_index) = [];
        ROI_index = ROI_index + 1;
    end
end

% Remove heavily cropped ROIs
if ~isempty(ROI_definition.crop_threshold)

    crop_ROI_list = {};
    crop_ROI_index = 1;

    for iROI = 1:length(ROI_set.ROIs)
        if ROI_set.ROIs(iROI).masked_size_percents <= ROI_definition.crop_threshold
            crop_ROI_list{crop_ROI_index,1} = iROI;
            crop_ROI_list{crop_ROI_index,2} = ROI_set.ROIs(iROI).name;
            crop_ROI_list{crop_ROI_index,3} = ROI_set.ROIs(iROI).raw_size;
            crop_ROI_list{crop_ROI_index,4} = ROI_set.ROIs(iROI).masked_size;
            crop_ROI_list{crop_ROI_index,5} = ROI_set.ROIs(iROI).masked_size_percents;
            crop_ROI_index = crop_ROI_index + 1;
        end
    end

    if ~isempty(crop_ROI_list)

        fprintf(2,'\nROIs removed at crop threshold <= %g%%:\n',ROI_definition.crop_threshold);

        for iROI = 1:size(crop_ROI_list,1)
            fprintf(2,'No %d: %s :: %d voxels :: %d voxels :: %g %%\n',...
                crop_ROI_list{iROI,1},crop_ROI_list{iROI,2},crop_ROI_list{iROI,3},...
                crop_ROI_list{iROI,4},crop_ROI_list{iROI,5});
        end

        if size(crop_ROI_list,1) == length(ROI_set.ROIs)
            warning('All ROIs have been removed by crop threshold.');
            ROI_set = []; return;
        end

        ROI_index = 0;
        for iROI = 1:size(crop_ROI_list,1)
            ROI_set.ROIs(crop_ROI_list{iROI,1}-ROI_index) = [];
            ROI_index = ROI_index + 1;
        end
    end
end

% Warn about retained single-voxel ROIs
nSingle = nnz([ROI_set.ROIs.masked_size_subjects] == 1);
if nSingle > 0
    msg = sprintf(['ROI set "%s": %d single-voxel ROI mask(s) after masking.\n\n' ...
        'To avoid numerical instability in gPPI and gPPI-FIR, single-voxel seeds ' ...
        'are excluded from ReML covariance estimation, but remain in the connectivity analysis.'], ...
        ROI_set_name,nSingle);
    warning('tmfc_create_ROI_set:SingleVoxelROI','%s',msg);
    if GUI
        uiwait(warndlg(msg,'Single-voxel ROIs','modal'));
    end
end

% Final check
if ~isstruct(ROI_set) || ~isfield(ROI_set,'set_name') || ~isfield(ROI_set,'ROIs')
    ROI_set = [];
end
end

% =========================================================================
%                               Subfunctions
% =========================================================================

%--------------------------------------------------------------------------
% Check required ROI definition fields
%--------------------------------------------------------------------------
function check_fields(ROI,fields,iROI)
    for iField = 1:length(fields)
        if ~isfield(ROI,fields{iField}) || isempty(ROI.(fields{iField}))
            error('ROI No %d: field "%s" is not specified.',iROI,fields{iField});
        end
    end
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
