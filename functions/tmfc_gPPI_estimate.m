function [pKX,W] = tmfc_gPPI_estimate(SPM,beta_idx,beta_paths,tmfc,fmriData,isRWLS,seed_idx)

%--------------------------------------------------------------------------
% Estimate gPPI GLM and save selected PPI beta images
%--------------------------------------------------------------------------
% This is an adaptation of the SPM25 spm_spm estimation procedure and the
% rWLS toolbox v4.1 (Diedrichsen & Shadmehr, 2006).
% Standard GLM and rWLS share data loading, masking and beta estimation.
% Functional data are reused from a subject-level cache or streamed in
% memory-limited chunks. ReML is estimated independently for each ROI.
%
% FORMAT [pKX,W] = tmfc_gPPI_estimate(SPM,beta_idx,beta_paths,tmfc,fmriData,isRWLS,seed_idx)
% SPM        - gPPI GLM structure
% beta_idx   - column indices of selected PPI regressors (may be [])
% beta_paths - output paths for selected beta images (may be {})
% tmfc       - TMFC configuration structure
% fmriData   - subject-level functional data cache (optional)
% isRWLS     - use robust weighted least squares (optional)
% pKX        - pseudoinverse of the filtered and whitened design matrix
% W          - Whitening matrix of the current gPPI GLM
% seed_idx   - linear index of a single-voxel seed to exclude from ReML
%              covariance estimation (optional, [] for multi-voxel seeds)
%__________________________________________________________________________
%
% Original SPM code: Karl Friston & Guillaume Flandin
% Copyright (C) 1994-2022 Wellcome Centre for Human Neuroimaging
% rWLS: Diedrichsen & Shadmehr (2006)
%
%
% TMFC modifications:
% Copyright (C) 2026 Ruslan Masharipov
% License: GPL-3.0-or-later
% Contact: masharipov@ihb.spb.ru

if nargin < 6 || isempty(isRWLS)
    isRWLS = isfield(SPM,'xVi') && isfield(SPM.xVi,'form') && ...
        strcmpi(SPM.xVi.form,'wls');
end

if nargin < 7
    seed_idx = [];
end

if numel(beta_idx) ~= numel(beta_paths)
    error('tmfc_gPPI:BetaSelection','beta_idx and beta_paths must have same length.');
end
if numel(unique(beta_idx)) ~= numel(beta_idx)
    error('tmfc_gPPI:BetaSelection','Duplicate beta indices are not supported.');
end

%-Get design
%--------------------------------------------------------------------------
xX = SPM.xX;
xVi = SPM.xVi;
[nScan,nBeta] = size(xX.X);
if nScan ~= fmriData.nscan
    error('tmfc_gPPI:ScanMismatch','GLM design and cached data have different scan counts.');
end
if ~isequaln(xX.K,fmriData.K)
    error('tmfc_gPPI:FilterMismatch','GLM filter differs across ROIs.');
end
if isempty(SPM.xM.VM)
    maskFiles = {};
else
    maskFiles = {SPM.xM.VM.fname};
end
if ~isequaln(SPM.xM.TH,fmriData.TH) || ...
        ~isequaln(SPM.xM.I,fmriData.implicit) || ...
        ~isequaln(maskFiles,fmriData.maskFiles)
    error('tmfc_gPPI:MaskMismatch','GLM masking settings differ across ROIs.');
end
if any(beta_idx < 1) || any(beta_idx > nBeta) || any(beta_idx ~= fix(beta_idx))
    error('tmfc_gPPI:BetaSelection','Beta column index is outside model design.');
end

%-Estimate temporal non-sphericity (ReML) independently for each ROI
%==========================================================================
if ~isfield(xVi,'V')

    %-First pass with identity whitening (or the design-supplied xX.W)
    %----------------------------------------------------------------------
    if isfield(xX,'W')
        W0 = xX.W;
    else
        W0 = [];
    end
    if isempty(W0)
        xKXs = spm_sp('Set',spm_filter(xX.K,xX.X));
    else
        xKXs = spm_sp('Set',spm_filter(xX.K,W0*xX.X));
    end
    xKXs.X = full(xKXs.X);

    %-Effects-of-interest F-contrast
    %----------------------------------------------------------------------
    if isfield(xVi,'Fcontrast')
        fc = spm_FcUtil('Set','User-specified contrast','F','c',xVi.Fcontrast,xKXs);
    else
        fc = spm_FcUtil('Set','effects of interest','F','iX0',[xX.iB xX.iG],xKXs);
    end
    A = [];
    if isempty(fc(1).c)
        trMV = 1;
    else
        X1o = spm_FcUtil('X1o',fc(1),xKXs);
        trMV = spm_SpUtil('trMV',X1o);
        pKX0 = spm_sp('x-',xKXs);
        Hsqr = spm_FcUtil('Hsqr',fc(1),xKXs);
        A = Hsqr*pKX0;
    end
    trRV = spm_SpUtil('trRV',xKXs);
    if ~isfield(tmfc.defaults,'ufp') || isempty(tmfc.defaults.ufp)
        try
            UFp = spm_get_defaults('stats.fmri.ufp');
            validateattributes(UFp,{'numeric'},{'real','finite','scalar','>=',0,'<=',1});
        catch
            UFp = 0.001;
        end
    else
        UFp = tmfc.defaults.ufp;
        validateattributes(UFp,{'numeric'},{'real','finite','scalar','>=',0,'<=',1});
    end
    disableF = isRWLS || (isfield(xVi,'VM') && ~isempty(xVi.VM));
    % Relax the F-test threshold if no significant voxels are found
    % rWLS and xVi.VM retain the original behavior (UF = 0, no retries)
    if disableF || isempty(A)
        ufp_try = UFp;
    elseif UFp < 0.05
        ufp_try = [UFp 0.05 1];
    elseif UFp < 1
        ufp_try = [UFp 1];
    else
        ufp_try = UFp;
    end

    %-Optional additional covariance mask used by rWLS
    %----------------------------------------------------------------------
    covarianceMask = [];
    if isfield(xVi,'VM') && ~isempty(xVi.VM)
        covarianceMask = tmfc_gPPI_covariance_mask(SPM,xVi.VM,fmriData);
    end

    %-Select voxels and accumulate spatial covariance
    %----------------------------------------------------------------------
    glm_label = '(GLM path unavailable)';
    if isfield(SPM,'swd') && ~isempty(SPM.swd)
        glm_label = SPM.swd;
    end
    for attempt = 1:numel(ufp_try)
        if disableF
            UF = 0;
        else
            UF = spm_invFcdf(1-ufp_try(attempt),[trMV,trRV]);
        end
        Cy = zeros(nScan,nScan);
        nSelected = 0;
        for b=1:numel(fmriData.blocks)
            Y = tmfc_gPPI_chunk_data(fmriData,b);
            if isempty(Y), continue; end
            if isempty(W0) && fmriData.cached
                KY = fmriData.blocks(b).KY;
            elseif isempty(W0)
                KY = spm_filter(xX.K,Y);
            else
                KY = spm_filter(xX.K,W0*Y);
            end
            ResSS = sum(spm_sp('r',xKXs,KY).^2,1);
            if isempty(A)
                j = true(1,size(Y,2));
            else
                ESS = sum((A*KY).^2,1);
                j = ESS/trMV > UF*ResSS/trRV;
            end
            if ~isempty(covarianceMask)
                j = j & reshape(covarianceMask(fmriData.blocks(b).indices),1,[]);
            end
            % Exclude single-voxel seed from ReML covariance estimation
            if ~isempty(seed_idx)
                j = j & (reshape(fmriData.blocks(b).indices,1,[]) ~= seed_idx);
            end
            if any(j)
                weights = sqrt(trRV./ResSS(j));
                if all(j)
                    Y = bsxfun(@times,Y,weights);
                else
                    Y = bsxfun(@times,Y(:,j),weights);
                end
                Cy = Cy + Y*Y';
                nSelected = nSelected + nnz(j);
            end
        end
        if nSelected > 0
            if attempt > 1
                warning('tmfc_gPPI:ReMLFallback', ...
                    'ReML voxel selection: ufp relaxed from %g to %g (%d voxels) in %s.', ...
                    UFp,ufp_try(attempt),nSelected,glm_label);
            end
            break;
        elseif attempt < numel(ufp_try)
            warning('tmfc_gPPI:ReMLRetry', ...
                'No ReML voxels at ufp = %g in %s. Retrying with ufp = %g.', ...
                ufp_try(attempt),glm_label,ufp_try(attempt+1));
        end
    end
    if nSelected == 0
        error('tmfc_gPPI:ReMLMask','No voxels selected for gPPI ReML.');
    end
    Cy = Cy/nSelected;

    %-Estimate covariance separately for each session block
    %----------------------------------------------------------------------
    if isstruct(xX.K)
        V = sparse(nScan,nScan);
        for s=1:numel(xX.K)
            rows = xX.K(s).row;
            Q = {};
            for j=1:numel(xVi.Vi)
                Qj = xVi.Vi{j}(rows,rows);
                if nnz(Qj)
                    Q{end+1} = Qj;
                end
            end
            Xp = xX.X(rows,:);
            if isfield(xX.K(s),'X0')
                Xp = [Xp xX.K(s).X0];
            end
            if isRWLS
                [Vp,~] = tmfc_spm_rwls_reml(Cy(rows,rows),Xp,Q);
            else
                [Vp,~] = spm_reml(Cy(rows,rows),Xp,Q);
            end
            V(rows,rows) = V(rows,rows) + Vp;
        end
    else
        if isRWLS
            [V,~] = tmfc_spm_rwls_reml(Cy,xX.X,xVi.Vi);
        else
            [V,~] = spm_reml(Cy,xX.X,xVi.Vi);
        end
    end
    % Check estimated covariance matrix
    trV = trace(V);
    if ~isfinite(trV) || trV <= 0 || any(~isfinite(nonzeros(V)))
        error('tmfc_gPPI:InvalidReML','Invalid ReML covariance matrix in %s.',glm_label);
    end
    V = V*nScan/trV;
else
    V = xVi.V;
end

%-Get weight/whitening matrix: W*W' = inv(V)
%--------------------------------------------------------------------------
if isfield(xX,'W')
    W = xX.W;
else
    W = spm_sqrtm(spm_inv(V));
    W = W.*(abs(W) > 1e-6);
end

%-Design space and pseudoinverse for WLS
%--------------------------------------------------------------------------
xKXs = spm_sp('Set',spm_filter(xX.K,W*xX.X));
xKXs.X = full(xKXs.X);
pKX = spm_sp('x-',xKXs);

% In ROI-to-ROI-only mode no images are written
% The caller uses pKX*spm_filter(SPM.xX.K,W*Y)
if isempty(beta_idx), return; end

%-Construct only the selected beta rows, as in LSS
%--------------------------------------------------------------------------
rows = (W'*spm_filter(xX.K,pKX(beta_idx,:)'))';

%-Initialise only the requested beta files
%--------------------------------------------------------------------------
VY = fmriData.V;
DIM = fmriData.dim;
M = fmriData.mat;
if spm_mesh_detect(VY)
    g = VY(1).private;
    metadata = g.private.metadata;
    name = {metadata.name};
    if any(ismember(name,'SurfaceID'))
        metadata = metadata(ismember(name,'SurfaceID'));
        metadata = {metadata.name,metadata.value};
    elseif isfield(g,'faces') && ~isempty(g.faces)
        metadata = {'SurfaceID',VY(1).fname};
    else
        error('SurfaceID not found in GIfTI''s metadata.');
    end
    if isempty(spm_file(metadata{2},'path'))
        metadata{2} = fullfile(spm_file(VY(1).fname,'path'),metadata{2});
    end
else
    metadata = {};
end
Vbeta = repmat(struct( ...
    'fname',[], 'dim',DIM, ...
    'dt',[spm_type('float32') spm_platform('bigend')], ...
    'mat',M, 'pinfo',[1 0 0]', 'descrip','spm_spm:beta', ...
    metadata{:}),1,numel(beta_idx));
for j=1:numel(beta_idx)
    Vbeta(j).fname = beta_paths{j};
    Vbeta(j).descrip = sprintf('spm_spm:beta (%04d) - %s', ...
        beta_idx(j),xX.name{beta_idx(j)});
end
Vbeta = spm_data_hdr_write(Vbeta);

%-Estimate selected betas and write the images in chunks
% ReML F-threshold is used only for Cy, not for the beta analysis mask.
%==========================================================================
for b=1:numel(fmriData.blocks)
    ind = fmriData.blocks(b).indices;
    ix = fmriData.blocks(b).range;
    c = NaN(numel(ix),1);
    if ~isempty(ind)
        Y = tmfc_gPPI_chunk_data(fmriData,b);
        beta = rows*Y;
        for j=1:numel(beta_idx)
            c(ind-ix(1)+1) = beta(j,:)';
            Vbeta(j) = spm_data_write(Vbeta(j),c,ix);
        end
    else
        for j=1:numel(beta_idx)
            Vbeta(j) = spm_data_write(Vbeta(j),c,ix);
        end
    end
end
end

%--------------------------------------------------------------------------
% Read a chunk of functional data from the cache or disk
%--------------------------------------------------------------------------
function Y = tmfc_gPPI_chunk_data(fmriData,b)
    if fmriData.cached
        Y = fmriData.blocks(b).Y;
        return;
    end
    ix = fmriData.blocks(b).indices;
    if isempty(ix), Y = zeros(fmriData.nscan,0); return; end
    Y = zeros(fmriData.nscan,numel(ix));
    for j=1:fmriData.nscan
        Y(j,:) = spm_data_read(fmriData.V(j),ix);
    end
end

%--------------------------------------------------------------------------
% Additional mask for rWLS covariance estimation
%--------------------------------------------------------------------------
function mask = tmfc_gPPI_covariance_mask(SPM,VM,fmriData)
    mask = true(fmriData.dim);
    for m=1:numel(VM)
        if ~(isfield(SPM,'xVol') && isfield(SPM.xVol,'G'))
            C = spm_bsplinc(VM(m),[0 0 0 0 0 0]');
            v = true(fmriData.dim);
            [x1,x2] = ndgrid(1:fmriData.dim(1),1:fmriData.dim(2));
            M2 = inv(fmriData.mat\VM(m).mat);
            for z=1:fmriData.dim(3)
                y1 = M2(1,1)*x1+M2(1,2)*x2+(M2(1,3)*z+M2(1,4));
                y2 = M2(2,1)*x1+M2(2,2)*x2+(M2(2,3)*z+M2(2,4));
                y3 = M2(3,1)*x1+M2(3,2)*x2+(M2(3,3)*z+M2(3,4));
                v(:,:,z) = spm_bsplins(C,y1,y2,y3,[0 0 0 0 0 0]') > 0;
            end
        elseif spm_mesh_detect(VM(m))
            v = full(VM(m).private.cdata) > 0;
        else
            v = spm_mesh_project(gifti(SPM.xVol.G),VM(m)) > 0;
        end
        mask = mask & reshape(v,size(mask));
    end
    mask = mask(:);
end