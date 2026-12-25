function SPM = tmfc_GLM_estimate(SPM,defaults,isRWLS,write_residuals)
% ========= Task-Modulated Functional Connectivity (TMFC) toolbox =========
%
% Estimate a specified volumetric GLM using classical WLS or rWLS.
% Input SPM is freshly specified; rWLS covariance components (if required)
% must already be prepared. The caller sets SPM.swd and cd(SPM.swd).
% defaults.maxmem - memory budget per worker (bytes)
% defaults.ufp    - initial ReML F-test p-threshold (adaptive fallback)
% isRWLS          - 1 for rWLS, 0 for classical estimation
% write_residuals - 1 to write FIR-style KW residuals in Float32, 0 otherwise
% Returns the estimated SPM structure, with standard parameter, mask,
% residual variance and smoothness outputs. The caller saves SPM.mat.
%
% Copyright (C) 2026 Ruslan Masharipov
% License: GPL-3.0-or-later
% Contact: masharipov@ihb.spb.ru

    % Adapted from SPM25 spm_spm and spm_est_non_sphericity (Karl Friston &
    % Guillaume Flandin, Wellcome Centre for Human Neuroimaging, 1994-2022)
    % and rWLS v4.1 (Diedrichsen & Shadmehr, 2006). GPL-3.0-or-later.

    VY = SPM.xY.VY;
    if spm_mesh_detect(VY)
        error('tmfc_glm_estimate:Surface','GLM estimation currently supports NIfTI volumes only.');
    end
    for j = 1:numel(VY)
        if ~spm_existfile(VY(j).fname)
            error('tmfc_glm_estimate:MissingFile','File not found: %s',VY(j).fname);
        end
        VY(j).private.dat.scl_slope = VY(j).pinfo(1);
        VY(j).private.dat.scl_inter = VY(j).pinfo(2);
    end
    spm_check_orientations(VY);
    DIM = VY(1).dim;
    M = VY(1).mat;
    SPM.xY.VY = VY;
    xX = SPM.xX;
    xVi = SPM.xVi;
    xM = SPM.xM;
    [nScan,nBeta] = size(xX.X);
    if numel(VY) ~= nScan || numel(xM.TH) ~= nScan
        error('tmfc_glm_estimate:ScanMismatch','Design, scan count and masking thresholds must agree.');
    end
    maxmem = defaults.maxmem;
    N = prod(DIM);
    % Split data into chunks
    chunkVox = floor(maxmem/(8*(8*nScan+2*nBeta)));
    if chunkVox < 1
        error('tmfc_glm_estimate:Memory','maxmem is too small for one voxel time series.');
    end
    chunkVox = min(N,chunkVox);
    nChunks = ceil(N/chunkVox);
    blocks = repmat(struct('range',[],'indices',[],'Y',[]),nChunks,1);
    for b = 1:nChunks
        blocks(b).range = (b-1)*chunkVox+1:min(b*chunkVox,N);
    end
    explicitMask = tmfc_glm_explicit_mask(xM.VM,DIM,M);
    nanrep = spm_type(VY(1).dt(1),'nanrep');
    mask = false(DIM);
    needReML = ~isfield(xVi,'V');
    cached = false;

    % Estimate temporal non-sphericity and cache raw functional data
    %----------------------------------------------------------------------
    if needReML
        if isfield(xX,'W'), W0 = xX.W; else, W0 = []; end
        if isempty(W0)
            X0 = spm_filter(xX.K,xX.X);
        else
            X0 = spm_filter(xX.K,W0*xX.X);
        end
        xKXs = spm_sp('Set',X0);
        xKXs.X = full(xKXs.X);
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
            A = spm_FcUtil('Hsqr',fc(1),xKXs)*spm_sp('x-',xKXs);
        end
        trRV = spm_SpUtil('trRV',xKXs);
        UFp = defaults.ufp;
        disableF = isRWLS || (isfield(xVi,'VM') && ~isempty(xVi.VM));
        covarianceMask = [];
        if isfield(xVi,'VM') && ~isempty(xVi.VM)
            covarianceMask = tmfc_glm_explicit_mask(xVi.VM,DIM,M);
        end
        if disableF || isempty(A)
            ufp_try = UFp;
        elseif UFp < 0.05
            ufp_try = [UFp 0.05 1];
        elseif UFp < 1
            ufp_try = [UFp 1];
        else
            ufp_try = UFp;
        end
        % Cache raw functional data within half of maxmem
        cached = true;
        cachedBytes = 0;
        for attempt = 1:numel(ufp_try)
            if disableF
                UF = 0;
            else
                UF = spm_invFcdf(1-ufp_try(attempt),[trMV,trRV]);
            end
            Cy = zeros(nScan,nScan);
            nSelected = 0;
            for b = 1:nChunks
                ix = blocks(b).range;
                if attempt == 1
                    [Y,cmask] = tmfc_glm_read_masked(VY,ix,explicitMask(ix),xM,nanrep);
                    mask(ix) = cmask;
                    blocks(b).indices = ix(cmask);
                    if cached
                        cachedBytes = cachedBytes + 8*numel(Y);
                        if cachedBytes <= maxmem/2
                            blocks(b).Y = Y;
                        else
                            cached = false;
                            for q = 1:b, blocks(q).Y = []; end
                        end
                    end
                else
                    Y = tmfc_glm_read_block(VY,blocks(b),cached);
                end
                if isempty(Y), continue; end
                if isempty(W0)
                    KY = spm_filter(xX.K,Y);
                else
                    KY = spm_filter(xX.K,W0*Y);
                end
                ResSS = sum(spm_sp('r',xKXs,KY).^2,1);
                if isempty(A)
                    selected = true(1,size(Y,2));
                else
                    ESS = sum((A*KY).^2,1);
                    selected = ESS/trMV > UF*ResSS/trRV;
                end
                if ~isempty(covarianceMask)
                    selected = selected & reshape(covarianceMask(blocks(b).indices),1,[]);
                end
                if any(selected)
                    weights = sqrt(trRV./ResSS(selected));
                    Yw = bsxfun(@times,Y(:,selected),weights);
                    Cy = Cy + Yw*Yw';
                    nSelected = nSelected + nnz(selected);
                    clear Yw
                end
                clear Y KY ResSS ESS weights selected
            end
            if ~any(mask(:))
                error('tmfc_glm_estimate:EmptyMask','Please check your data: there are no in-mask voxels.');
            end
            if nSelected > 0
                if attempt > 1
                    warning('tmfc_glm_estimate:ReMLFallback', ...
                        'ReML voxel selection: ufp relaxed from %g to %g (%d voxels) in %s.', ...
                        UFp,ufp_try(attempt),nSelected,SPM.swd);
                end
                break;
            elseif attempt < numel(ufp_try)
                warning('tmfc_glm_estimate:ReMLRetry', ...
                    'No ReML voxels at ufp = %g in %s. Retrying with ufp = %g.', ...
                    ufp_try(attempt),SPM.swd,ufp_try(attempt+1));
            end
        end
        if nSelected == 0
            error('tmfc_glm_estimate:ReMLMask','Please check your data: there are no significant voxels for ReML.');
        end
        Cy = Cy/nSelected;
        [V,h] = tmfc_glm_reml(Cy,xX,xVi,isRWLS);
        % Check estimated covariance matrix
        trV = trace(V);
        if ~isfinite(trV) || trV <= 0 || any(~isfinite(nonzeros(V)))
            error('tmfc_glm_estimate:InvalidReML','Invalid ReML covariance matrix in %s.',SPM.swd);
        end
        xVi.V = V*nScan/trV;
        xVi.h = h;
        xVi.Cy = Cy;
        if isRWLS
            xVi.UFp = Inf;
        elseif ~isempty(covarianceMask)
            xVi.UFp = NaN;
        else
            xVi.UFp = ufp_try(attempt);
        end
        fprintf('GLM: ReML selected %d voxels; raw-data cache: %d.\n',nSelected,cached);
        clear Cy V h X0 W0 xKXs fc A X1o covarianceMask
    end

    % Whitening, parameter covariance and effective degrees of freedom
    %----------------------------------------------------------------------
    if isfield(xX,'W') && ~isempty(xX.W)
        W = xX.W;
    else
        W = spm_sqrtm(spm_inv(xVi.V));
        W = W.*(abs(W)>1e-6);
        xX.W = sparse(W);
    end
    xX.xKXs = spm_sp('Set',spm_filter(xX.K,W*xX.X));
    xX.xKXs.X = full(xX.xKXs.X);
    xX.pKX = spm_sp('x-',xX.xKXs);
    erdf = spm_SpUtil('trRV',xX.xKXs);
    xX.V = spm_filter(xX.K,spm_filter(xX.K,W*xVi.V*W')');
    [xX.trRV,xX.trRVRV] = spm_SpUtil('trRV',xX.xKXs,xX.V);
    xX.erdf = xX.trRV^2/xX.trRVRV;
    xX.Bcov = xX.pKX*xX.V*xX.pKX';

    % Initialize output images
    %----------------------------------------------------------------------
    ext = spm_file_ext;
    VM = tmfc_glm_header(['mask' ext],DIM,M,'uint8','spm_spm:resultant analysis mask');
    VM = spm_data_hdr_write(VM);
    Vbeta = repmat(tmfc_glm_header('',DIM,M,'float32',''),1,nBeta);
    for j = 1:nBeta
        Vbeta(j).fname = [sprintf('beta_%04d',j) ext];
        Vbeta(j).descrip = sprintf('spm_spm:beta (%04d) - %s',j,xX.name{j});
    end
    Vbeta = spm_data_hdr_write(Vbeta);
    VResMS = tmfc_glm_header(['ResMS' ext],DIM,M,'float64','spm_spm:Residual sum-of-squares');
    VResMS = spm_data_hdr_write(VResMS);
    if write_residuals
        VRes = repmat(tmfc_glm_header('',DIM,M,'float32',''),1,nScan);
        for j = 1:nScan
            VRes(j).fname = [sprintf('Res_%04d',j) ext];
            VRes(j).descrip = sprintf('Residuals (%04d)',j);
        end
        VRes = spm_data_hdr_write(VRes);
    end
    nSres = min(nScan,64);
    iRes = round(linspace(1,nScan,nSres))';
    VResI = repmat(tmfc_glm_header('',DIM,M,'float64',''),1,nSres);
    % Store temporary standardized residuals in RAM if possible
    resInMem = 8*N*nSres <= maxmem/8;
    for j = 1:nSres
        VResI(j).fname = [sprintf('ResI_%04d',j) ext];
        VResI(j).descrip = sprintf('spm_spm:ResI (%04d)',j);
        if resInMem, VResI(j).dat = zeros(DIM); end
    end
    VResI = spm_data_hdr_write(VResI);
    if isRWLS
        ResStats = struct('s',zeros(nScan,1),'ss',zeros(nScan,1),'n',0);
    end

    % Estimate parameters and residuals
    %----------------------------------------------------------------------
    for b = 1:nChunks
        ix = blocks(b).range;
        if needReML
            cmask = mask(ix);
            Y = tmfc_glm_read_block(VY,blocks(b),cached);
            blocks(b).Y = [];
        else
            [Y,cmask] = tmfc_glm_read_masked(VY,ix,explicitMask(ix),xM,nanrep);
            mask(ix) = cmask;
        end
        VM = spm_data_write(VM,double(cmask(:)),ix);
        c = NaN(numel(ix),1);
        if isempty(Y)
            for j = 1:nBeta, Vbeta(j) = spm_data_write(Vbeta(j),c,ix); end
            VResMS = spm_data_write(VResMS,c,ix);
            if write_residuals
                for j = 1:nScan, VRes(j) = spm_data_write(VRes(j),c,ix); end
            end
            for j = 1:nSres, VResI(j) = spm_data_write(VResI(j),c,ix); end
            continue;
        end
        KWY = spm_filter(xX.K,W*Y);
        clear Y
        beta = xX.pKX*KWY;
        res = spm_sp('r',xX.xKXs,KWY);
        ResSS = sum(res.^2,1);
        if isRWLS
            wres = bsxfun(@times,res,sqrt(xX.trRV./ResSS));
            ResStats.s = ResStats.s + sum(wres,2);
            ResStats.ss = ResStats.ss + sum(wres.^2,2);
            ResStats.n = ResStats.n + size(res,2);
            clear wres
        end
        for j = 1:nBeta
            c(cmask) = beta(j,:)';
            Vbeta(j) = spm_data_write(Vbeta(j),c,ix);
        end
        c(cmask) = (ResSS/xX.trRV)';
        VResMS = spm_data_write(VResMS,c,ix);
        for j = 1:nSres
            c(cmask) = (res(iRes(j),:)./sqrt(ResSS/erdf))';
            VResI(j) = spm_data_write(VResI(j),c,ix);
        end
        clear res ResSS
        if write_residuals
            res = KWY - xX.xKXs.X*double(single(beta));
            clear KWY beta
            for j = 1:nScan
                c(cmask) = res(j,:)';
                VRes(j) = spm_data_write(VRes(j),c,ix);
            end
            clear res
        else
            clear KWY beta
        end
    end
    clear blocks explicitMask
    if ~any(mask(:))
        error('tmfc_glm_estimate:EmptyMask','Please check your data: there are no in-mask voxels.');
    end

    % Estimate smoothness
    %----------------------------------------------------------------------
    [FWHM,VRpv,R] = spm_est_smoothness(VResI,VM,[nScan erdf]);
    for j = 1:nSres
        if exist(VResI(j).fname,'file'), spm_unlink(VResI(j).fname); end
    end
    clear VResI VRes

    % Update SPM structure
    %----------------------------------------------------------------------
    [x,y,z] = ind2sub(DIM,find(mask));
    xX.nKX = spm_DesMtx('sca',xX.xKXs.X,xX.name);
    SPM.xVol.XYZ = [x y z]';
    SPM.xVol.M = M;
    SPM.xVol.iM = inv(M);
    SPM.xVol.DIM = DIM';
    SPM.xVol.FWHM = FWHM;
    SPM.xVol.R = R;
    SPM.xVol.S = nnz(mask);
    SPM.xVol.VRpv = VRpv;
    SPM.Vbeta = Vbeta;
    SPM.VResMS = VResMS;
    SPM.VM = VM;
    SPM.xVi = xVi;
    SPM.xX = xX;
    SPM.xM = xM;
    SPM.xCon = struct([]);
    if isRWLS
        SPM.SPMid = spm('FnBanner','tmfc_glm_estimate');
    else
        SPM.SPMid = spm('FnBanner','spm_spm');
    end
    SPM.swd = pwd;
    if isRWLS, SPM.ResStats = ResStats; end
end

%--------------------------------------------------------------------------
% Explicit masks
%--------------------------------------------------------------------------
function mask = tmfc_glm_explicit_mask(VM,DIM,M)
    mask = true(DIM);
    for m = 1:numel(VM)
        C = spm_bsplinc(VM(m),[0 0 0 0 0 0]');
        v = true(DIM);
        [x1,x2] = ndgrid(1:DIM(1),1:DIM(2));
        M2 = inv(M\VM(m).mat);
        for z = 1:DIM(3)
            y1 = M2(1,1)*x1+M2(1,2)*x2+(M2(1,3)*z+M2(1,4));
            y2 = M2(2,1)*x1+M2(2,2)*x2+(M2(2,3)*z+M2(2,4));
            y3 = M2(3,1)*x1+M2(3,2)*x2+(M2(3,3)*z+M2(3,4));
            v(:,:,z) = spm_bsplins(C,y1,y2,y3,[0 0 0 0 0 0]') > 0;
        end
        mask = mask & v;
    end
end

%--------------------------------------------------------------------------
% Read and mask functional data
%--------------------------------------------------------------------------
function [Y,cmask] = tmfc_glm_read_masked(VY,ix,cmask,xM,nanrep)
    cmask = reshape(cmask,1,[]);
    Y = zeros(numel(VY),numel(ix));
    for j = 1:numel(VY)
        if ~any(cmask), break; end
        Y(j,cmask) = spm_data_read(VY(j),ix(cmask));
        cmask(cmask) = Y(j,cmask) > xM.TH(j);
        if xM.I && ~nanrep && xM.TH(j)<0
            cmask(cmask) = abs(Y(j,cmask)) > eps;
        end
    end
    cmask(cmask) = any(diff(Y(:,cmask),1));
    Y = Y(:,cmask);
end

%--------------------------------------------------------------------------
% Read masked data from RAM or disk
%--------------------------------------------------------------------------
function Y = tmfc_glm_read_block(VY,block,cached)
    if cached
        Y = block.Y;
    else
        ix = block.indices;
        Y = zeros(numel(VY),numel(ix));
        if isempty(ix), return; end
        for j = 1:numel(VY)
            Y(j,:) = spm_data_read(VY(j),ix);
        end
    end
end

%--------------------------------------------------------------------------
% ReML estimation
%--------------------------------------------------------------------------
function [V,h] = tmfc_glm_reml(Cy,xX,xVi,isRWLS)
    nScan = size(xX.X,1);
    if isstruct(xX.K)
        V = sparse(nScan,nScan);
        h = zeros(numel(xVi.Vi),1);
        for s = 1:numel(xX.K)
            rows = xX.K(s).row;
            Q = {}; p = [];
            for j = 1:numel(xVi.Vi)
                Qj = xVi.Vi{j}(rows,rows);
                if nnz(Qj)
                    Q{end+1} = Qj;
                    p(end+1) = j;
                end
            end
            Xp = xX.X(rows,:);
            if isfield(xX.K(s),'X0'), Xp = [Xp xX.K(s).X0]; end
            if isRWLS
                [Vp,hp] = tmfc_spm_rwls_reml(Cy(rows,rows),Xp,Q);
            else
                [Vp,hp] = spm_reml(Cy(rows,rows),Xp,Q);
            end
            V(rows,rows) = V(rows,rows)+Vp;
            h(p) = hp;
        end
    elseif isRWLS
        [V,h] = tmfc_spm_rwls_reml(Cy,xX.X,xVi.Vi);
    else
        [V,h] = spm_reml(Cy,xX.X,xVi.Vi);
    end
end

%--------------------------------------------------------------------------
% Output image header
%--------------------------------------------------------------------------
function V = tmfc_glm_header(fname,DIM,M,type,description)
    V = struct('fname',fname,'dim',DIM, ...
        'dt',[spm_type(type) spm_platform('bigend')], ...
        'mat',M,'pinfo',[1 0 0]','descrip',description);
end

